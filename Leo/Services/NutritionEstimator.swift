import Foundation

/// Calls Leo's backend, which asks Claude to break a meal into foods with calories and macros.
enum NutritionEstimator {
    struct Result {
        let title: String
        let tidy: String
        let description: String
        let reasoning: String
        let confidence: Int
        let items: [FoodItem]
        let sources: [EstimateSource]
    }

    enum EstimateError: LocalizedError {
        case server(String)
        case offline
        case badResponse

        var errorDescription: String? {
            switch self {
            case .server(let message): message
            case .offline: String(localized: "You're offline. Connect to the internet to estimate calories.")
            case .badResponse: String(localized: "Leo couldn't read the estimate. Try again.")
            }
        }
    }

    /// What a line said and how it was estimated before the user edited it.
    struct Previous: Encodable {
        struct Item: Encodable {
            let name: String
            let quantity: String
            let calories: Double
            let protein_g: Double
            let carbs_g: Double
            let fat_g: Double
        }
        let text: String
        let items: [Item]

        init(text: String, items: [FoodItem]) {
            self.text = text
            self.items = items.map {
                Item(name: $0.name, quantity: $0.quantity, calories: $0.nutrition.calories,
                     protein_g: $0.nutrition.protein, carbs_g: $0.nutrition.carbs, fat_g: $0.nutrition.fat)
            }
        }
    }

    private struct RequestBody: Encodable {
        let text: String?
        let image: String?
        let bias: String
        let previous: Previous?
        let location: String?
    }

    private struct ResponseBody: Decodable {
        struct Item: Decodable {
            let name: String
            let quantity: String
            let calories: Double
            let proteinG: Double
            let carbsG: Double
            let fatG: Double
            let confidence: String
        }
        let title: String
        let tidy: String?
        let description: String?
        let reasoning: String
        let confidence: Int
        let items: [Item]
        let sources: [EstimateSource]
    }

    /// One line of the server's stream: a stage, the result, or an error.
    private struct StreamLine: Decodable {
        let stage: String?
        let result: ResponseBody?
        let error: String?
    }

    /// The town saved by "Use Location for Restaurants", when that's on.
    private static func placeName() -> String? {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: PreferenceKeys.useLocation),
              let name = defaults.string(forKey: PreferenceKeys.locationName), !name.isEmpty else { return nil }
        return name
    }

    private struct ErrorBody: Decodable {
        let error: String
    }

    static func estimate(
        text: String,
        photo: Data?,
        bias: EstimateBias,
        previous: Previous? = nil,
        onStage: (EstimateStage) -> Void = { _ in }
    ) async throws -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let image = photo.flatMap(ImageProcessing.estimateJPEG(from:))?.base64EncodedString()

        var request = URLRequest(url: AppConfig.estimateURL, timeoutInterval: 150)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        if let session = Session.token {
            request.setValue("Bearer \(session)", forHTTPHeaderField: "authorization")
        } else if let devToken = AppConfig.devToken {
            request.setValue(devToken, forHTTPHeaderField: "x-leo-token")
        }
        request.httpBody = try JSONEncoder().encode(
            RequestBody(
                text: trimmed.isEmpty ? nil : trimmed,
                image: image,
                bias: bias.rawValue,
                previous: previous,
                location: Self.placeName()
            )
        )

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            throw EstimateError.offline
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let http = response as? HTTPURLResponse else { throw EstimateError.badResponse }
        guard http.statusCode == 200 else {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            let message = (try? decoder.decode(ErrorBody.self, from: data).error)
                ?? String(localized: "The estimate service isn't available right now.")
            throw EstimateError.server(message)
        }

        // The server streams one JSON object per line: stages while it works, then the result.
        var finished: ResponseBody?
        for try await line in bytes.lines {
            guard let parsed = try? decoder.decode(StreamLine.self, from: Data(line.utf8)) else { continue }
            if let error = parsed.error { throw EstimateError.server(error) }
            if let stage = parsed.stage.flatMap(EstimateStage.init(rawValue:)) { onStage(stage) }
            if let result = parsed.result { finished = result }
        }
        guard let body = finished else { throw EstimateError.badResponse }

        let items = body.items.map {
            FoodItem(
                name: $0.name,
                quantity: $0.quantity,
                nutrition: Nutrition(calories: $0.calories, protein: $0.proteinG, carbs: $0.carbsG, fat: $0.fatG),
                source: .ai,
                confidence: FoodItem.Confidence(rawValue: $0.confidence)
            )
        }
        return Result(
            title: body.title,
            tidy: body.tidy ?? "",
            description: body.description ?? "",
            reasoning: body.reasoning,
            confidence: min(max(body.confidence, 0), 100),
            items: items,
            sources: body.sources
        )
    }
}
