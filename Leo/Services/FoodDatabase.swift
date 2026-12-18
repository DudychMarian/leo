import Foundation

/// Food search and barcodes through Leo's server, which asks Open Food Facts, USDA FoodData
/// Central and FatSecret and caches the answers for everyone.
nonisolated enum FoodDatabase {
    struct Macros: Codable, Hashable, Sendable {
        let calories: Double
        let protein: Double
        let carbs: Double
        let fat: Double

        var nutrition: Nutrition { Nutrition(calories: calories, protein: protein, carbs: carbs, fat: fat) }
    }

    struct Food: Codable, Hashable, Identifiable, Sendable {
        let id: String
        let source: String
        let name: String
        let brand: String?
        let barcode: String?
        let serving: String
        let servingGrams: Double?
        let perServing: Macros
        let per100g: Macros?
        /// This food's page at its source.
        var url: String? = nil
        var details: Details? = nil
        /// Every database that knows this barcode, the one used first.
        var references: [Reference]? = nil
        /// Every serving size the databases publish for this barcode.
        var servings: [ServingSize]? = nil

        var displayName: String {
            guard let brand, !brand.isEmpty, !name.localizedCaseInsensitiveContains(brand) else { return name }
            return "\(brand) \(name)"
        }

        var sourceName: String {
            switch source {
            case "openfoodfacts": "Open Food Facts"
            case "usda": "USDA"
            case "fatsecret": "FatSecret"
            default: source
            }
        }
    }

    /// Label data sent with barcode lookups. Values per 100 g are in grams.
    struct Details: Codable, Hashable, Sendable {
        var quantity: String?
        var ingredients: String?
        var nutriscore: String?
        var nova: Int?
        var categories: String?
        var countries: String?
        var imageUrl: String?
        var sugars: Double?
        var fiber: Double?
        var saturatedFat: Double?
        var salt: Double?
        /// YYYY-MM-DD
        var updated: String?
    }

    struct ServingSize: Codable, Hashable, Sendable {
        let name: String
        /// Grams, or ml for drinks.
        let grams: Double
        let source: String
    }

    struct Reference: Codable, Hashable, Sendable {
        let source: String
        let name: String
        let url: String?
        let per100g: Macros?

        var sourceName: String { FoodDatabase.sourceName(source) }
    }

    static func sourceName(_ source: String) -> String {
        switch source {
        case "openfoodfacts": "Open Food Facts"
        case "usda": "USDA FoodData Central"
        case "fatsecret": "FatSecret"
        default: source
        }
    }

    private struct SearchResponse: Decodable { let foods: [Food] }
    private struct BarcodeResponse: Decodable { let food: Food }

    static func search(_ query: String) async throws -> [Food] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        let data = try await LeoAPI.send("foods/search?q=\(encoded)", timeout: 15)
        return try JSONDecoder().decode(SearchResponse.self, from: data).foods
    }

    /// nil when no database knows the product.
    static func barcode(_ code: String) async throws -> Food? {
        do {
            let data = try await LeoAPI.send("foods/barcode/\(code)", timeout: 15)
            return try JSONDecoder().decode(BarcodeResponse.self, from: data).food
        } catch let failure as LeoAPI.Failure where failure.status == 404 {
            return nil
        }
    }
}
