import Foundation
import Security

/// The signed-in session token, kept in the Keychain (this device only, never in backups).
nonisolated enum Session {
    private static let service = "com.example.leo.session"
    private static let account = "token"

    static var token: String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func store(_ token: String?) {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(match as CFDictionary)
        guard let token else { return }
        var add = match
        add[kSecValueData as String] = Data(token.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// Calls Leo's server with the session attached.
nonisolated enum LeoAPI {
    struct Failure: LocalizedError {
        let status: Int
        let message: String
        var errorDescription: String? { message }
        var isSignedOut: Bool { status == 401 }
    }

    private struct ErrorBody: Decodable { let error: String }

    /// e.g. 2026-12-09T08:00:00.123Z, the format Postgres hands back.
    static let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(LeoAPI.iso))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(text, strategy: LeoAPI.iso) { return date }
            if let date = try? Date(text, strategy: .iso8601) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(text)"))
        }
        return decoder
    }()

    static func send(
        _ path: String,
        method: String = "GET",
        json: (any Encodable)? = nil,
        body: Data? = nil,
        contentType: String? = nil,
        timeout: TimeInterval = 30
    ) async throws -> Data {
        // A path may carry an already-encoded query ("foods/search?q=…").
        let parts = path.split(separator: "?", maxSplits: 1).map(String.init)
        var url = AppConfig.apiBaseURL.appending(path: parts[0])
        if parts.count > 1, let withQuery = URL(string: url.absoluteString + "?" + parts[1]) { url = withQuery }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        if let token = Session.token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        } else if let devToken = AppConfig.devToken {
            request.setValue(devToken, forHTTPHeaderField: "x-leo-token")
        }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.httpBody = try encoder.encode(json)
        } else if let body {
            request.setValue(contentType ?? "application/octet-stream", forHTTPHeaderField: "content-type")
            request.httpBody = body
        }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            throw Failure(status: 0, message: String(localized: "You're offline."))
        } catch let error as URLError where error.code == .cannotConnectToHost || error.code == .cannotFindHost || error.code == .timedOut {
            throw Failure(status: 0, message: String(localized: "Leo's server can't be reached right now."))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data).error)
                ?? String(localized: "Leo's server isn't available right now.")
            throw Failure(status: status, message: message)
        }
        return data
    }
}
