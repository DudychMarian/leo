import Foundation

/// Calories in kcal, macros in grams.
nonisolated struct Nutrition: Codable, Hashable, Sendable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double

    static let zero = Nutrition(calories: 0, protein: 0, carbs: 0, fat: 0)

    static func + (lhs: Nutrition, rhs: Nutrition) -> Nutrition {
        Nutrition(
            calories: lhs.calories + rhs.calories,
            protein: lhs.protein + rhs.protein,
            carbs: lhs.carbs + rhs.carbs,
            fat: lhs.fat + rhs.fat
        )
    }

    static func * (lhs: Nutrition, factor: Double) -> Nutrition {
        Nutrition(calories: lhs.calories * factor, protein: lhs.protein * factor, carbs: lhs.carbs * factor, fat: lhs.fat * factor)
    }
}

/// One food or drink inside a meal.
nonisolated struct FoodItem: Codable, Hashable, Identifiable, Sendable {
    enum Source: String, Codable, Sendable {
        case ai, barcode, manual, saved
        /// Picked from a food database search (Open Food Facts, USDA, FatSecret).
        case database

        // Unknown values (from a newer app version, say) read as manual instead of failing.
        init(from decoder: Decoder) throws {
            self = Source(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .manual
        }
    }

    enum Confidence: String, Codable, Sendable {
        case low, medium, high

        init(from decoder: Decoder) throws {
            self = Confidence(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .medium
        }
    }

    var id: UUID = UUID()
    var name: String
    var quantity: String
    var nutrition: Nutrition
    var source: Source
    var confidence: Confidence?
}

/// Daily targets. Stored in UserDefaults through @AppStorage keys below.
enum GoalKeys {
    static let calories = "goal.calories"
    static let protein = "goal.protein"
    static let carbs = "goal.carbs"
    static let fat = "goal.fat"

    /// Extra daily goals; 0 means not set.
    static let fiber = "goal.fiber"
    static let sugar = "goal.sugar"
    static let sodium = "goal.sodium"
    static let water = "goal.water"

    static let defaultCalories = 2000.0
    static let defaultProtein = 120.0
    static let defaultCarbs = 220.0
    static let defaultFat = 70.0
}

/// How Leo leans when sources disagree, from "Underestimate More" to "Overestimate More".
enum EstimateBias: String, CaseIterable, Identifiable {
    case muchLower, lower, balanced, higher, muchHigher
    var id: String { rawValue }

    var title: String {
        switch self {
        case .muchLower: String(localized: "Underestimate More")
        case .lower: String(localized: "Underestimate")
        case .balanced: String(localized: "No Bias")
        case .higher: String(localized: "Overestimate")
        case .muchHigher: String(localized: "Overestimate More")
        }
    }

    /// Two-line label under the slider.
    var shortTitle: String {
        switch self {
        case .muchLower: String(localized: "Under\nMore")
        case .lower: String(localized: "Under")
        case .balanced: String(localized: "No\nBias")
        case .higher: String(localized: "Over")
        case .muchHigher: String(localized: "Over\nMore")
        }
    }

    var detail: String {
        switch self {
        case .muchLower: String(localized: "Goes below the lowest likely number. For gaining phases, when eating too little is the bigger risk.")
        case .lower: String(localized: "Picks the lower end when sources disagree. Suits keeping your weight or gaining slowly.")
        case .balanced: String(localized: "Uses the most likely number with no adjustment. Best for precise tracking.")
        case .higher: String(localized: "Picks the higher end when sources disagree, so hidden oils and big portions don't slip through. Suits losing weight.")
        case .muchHigher: String(localized: "Goes above the highest likely number for an extra safety margin. For strict cutting phases.")
        }
    }

    /// What a meal estimated at 500–700 calories would be logged as.
    var example: Int {
        switch self {
        case .muchLower: 400
        case .lower: 560
        case .balanced: 600
        case .higher: 670
        case .muchHigher: 850
        }
    }
}

enum AIKeys {
    static let consent = "ai.consent"
    static let bias = "ai.bias"
    static let autoEstimate = "ai.autoEstimate"
    /// Set once the consent sheet has been shown, so Done only asks once.
    static let asked = "ai.asked"
}

extension Double {
    /// "1,234" for calories, "12" for grams. Halves round up (1,932.5 shows as 1,933),
    /// not to the nearest even number as the default format does.
    var rounded0: String { rounded(.toNearestOrAwayFromZero).formatted(.number.precision(.fractionLength(0))) }
}

/// A web page an AI estimate took its numbers from.
nonisolated struct EstimateSource: Codable, Hashable, Identifiable, Sendable {
    var title: String
    var url: String

    var id: String { url }
    var link: URL? { URL(string: url) }
    var host: String {
        let host = link?.host() ?? url
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// What Leo is doing while it estimates, shown next to the note.
nonisolated enum EstimateStage: String, Sendable {
    case searching, reading, calculating

    var label: LocalizedStringResource {
        switch self {
        case .searching: "Searching"
        case .reading: "Reading"
        case .calculating: "Calculating"
        }
    }
}

/// How sure an estimate is, from its 0–100 score.
nonisolated enum ConfidenceLevel {
    case low, medium, high, veryHigh

    init(score: Int) {
        self = score >= 90 ? .veryHigh : score >= 70 ? .high : score >= 40 ? .medium : .low
    }

    var label: LocalizedStringResource {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .veryHigh: "Very High"
        }
    }
}
