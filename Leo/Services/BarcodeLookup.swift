import Foundation

/// Looks up packaged foods by barcode in the free Open Food Facts database.
enum BarcodeLookup {
    struct Product: Hashable {
        let name: String
        let servingDescription: String
        /// Nutrition for one serving (or 100 g when no serving size is published).
        let perServing: Nutrition
        var per100g: Nutrition? = nil
        /// Grams (or ml) in one serving, when known.
        var servingGrams: Double? = nil
        /// Every serving size the databases know, besides 100 g.
        var servings: [FoodDatabase.ServingSize] = []
        var details: FoodDatabase.Details? = nil
        /// Where the numbers come from, first one used. Empty for foods the user added.
        var references: [FoodDatabase.Reference] = []
    }

    private struct Response: Decodable {
        let status: Int
        let product: Product?

        struct Product: Decodable {
            let productName: String?
            let brands: String?
            let servingSize: String?
            let nutriments: [String: Double]?

            enum CodingKeys: String, CodingKey {
                case productName = "product_name"
                case brands
                case servingSize = "serving_size"
                case nutriments
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                productName = try? container.decode(String.self, forKey: .productName)
                brands = try? container.decode(String.self, forKey: .brands)
                servingSize = try? container.decode(String.self, forKey: .servingSize)
                // Nutriments mix numbers and strings; keep only the numbers.
                if let raw = try? container.decode([String: LossyDouble].self, forKey: .nutriments) {
                    nutriments = raw.compactMapValues(\.value)
                } else {
                    nutriments = nil
                }
            }
        }
    }

    private struct LossyDouble: Decodable {
        let value: Double?
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Double.self) {
                value = number
            } else if let text = try? container.decode(String.self) {
                value = Double(text)
            } else {
                value = nil
            }
        }
    }

    /// Returns nil when the product isn't in the databases or has no nutrition data.
    /// Asks Leo's server first (Open Food Facts, USDA and FatSecret, cached for everyone);
    /// if the server can't be reached, asks Open Food Facts directly.
    static func lookup(_ barcode: String) async throws -> Product? {
        let digits = barcode.filter(\.isNumber)
        do {
            guard let food = try await FoodDatabase.barcode(digits) else { return nil }
            let references = food.references ?? [FoodDatabase.Reference(source: food.source, name: food.displayName, url: food.url, per100g: food.per100g)]
            return Product(
                name: food.displayName,
                servingDescription: food.serving,
                perServing: food.perServing.nutrition,
                per100g: food.per100g?.nutrition,
                servingGrams: food.servingGrams,
                servings: food.servings ?? [],
                details: food.details,
                references: references
            )
        } catch {
            return try await lookupDirectly(digits)
        }
    }

    private static func lookupDirectly(_ digits: String) async throws -> Product? {
        guard !digits.isEmpty,
              let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(digits).json?fields=product_name,brands,serving_size,nutriments")
        else { return nil }

        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Leo Food Journal iOS", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              response.status == 1,
              let product = response.product,
              let nutriments = product.nutriments
        else { return nil }

        func value(_ key: String, per suffix: String) -> Double? { nutriments["\(key)_\(suffix)"] }
        let usesServing = value("energy-kcal", per: "serving") != nil
        let suffix = usesServing ? "serving" : "100g"
        guard let calories = value("energy-kcal", per: suffix) else { return nil }

        let name = [product.brands?.components(separatedBy: ",").first, product.productName]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        return Product(
            name: name.isEmpty ? String(localized: "Scanned product") : name,
            servingDescription: usesServing ? (product.servingSize ?? String(localized: "1 serving")) : "100 g",
            perServing: Nutrition(
                calories: calories,
                protein: value("proteins", per: suffix) ?? 0,
                carbs: value("carbohydrates", per: suffix) ?? 0,
                fat: value("fat", per: suffix) ?? 0
            ),
            references: [FoodDatabase.Reference(
                source: "openfoodfacts",
                name: name,
                url: "https://world.openfoodfacts.org/product/\(digits)",
                per100g: nil
            )]
        )
    }
}
