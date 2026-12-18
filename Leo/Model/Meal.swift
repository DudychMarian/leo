import Foundation
import SwiftData

/// One journal entry. Every stored property has a default so the store
/// can later be synced with CloudKit without a migration.
@Model
final class Meal {
    var id: UUID = UUID()
    var date: Date = Date.now
    var kindRaw: String = MealKind.snack.rawValue
    /// What the user typed, e.g. "2 eggs on toast and a flat white".
    var note: String = ""
    /// Short label, e.g. "Eggs on toast". Empty means "use the meal type".
    var title: String = ""
    /// `note` rewritten by the estimate to read cleanly (no weights or filler).
    /// Shown instead of the note when Tidy Up Entries is on; empty until an estimate provides it.
    var tidyNote: String = ""
    /// Tidied from the long-press menu: shows the tidy text even with Tidy Up Entries off. This device only.
    var tidyPinned: Bool = false
    @Attribute(.externalStorage) var photo: Data?
    var thumbnail: Data?
    /// The foods in this meal, with their nutrition.
    var items: [FoodItem] = []
    /// What the AI understood was logged: food, brand, portion.
    var estimateDescription: String = ""
    /// How the AI arrived at its numbers, shown on request.
    var estimateReasoning: String = ""
    /// 0–100 for an AI estimate; 0 when there is none.
    var estimateConfidence: Int = 0
    /// Web pages the AI estimate used.
    var sources: [EstimateSource] = []
    var createdAt: Date = Date.now

    init(
        date: Date = .now,
        kind: MealKind,
        note: String = "",
        title: String = "",
        photo: Data? = nil,
        thumbnail: Data? = nil,
        items: [FoodItem] = [],
        estimateDescription: String = "",
        estimateReasoning: String = "",
        estimateConfidence: Int = 0,
        sources: [EstimateSource] = []
    ) {
        self.date = date
        self.kindRaw = kind.rawValue
        self.note = note
        self.title = title
        self.photo = photo
        self.thumbnail = thumbnail
        self.items = items
        self.estimateDescription = estimateDescription
        self.estimateReasoning = estimateReasoning
        self.estimateConfidence = estimateConfidence
        self.sources = sources
    }

    var kind: MealKind {
        get { MealKind(rawValue: kindRaw) ?? .snack }
        set { kindRaw = newValue.rawValue }
    }

    var nutrition: Nutrition { items.reduce(.zero) { $0 + $1.nutrition } }
    var hasNutrition: Bool { !items.isEmpty }
    var displayTitle: String { title.isEmpty ? kind.title : title }

    /// Takes over another entry's text and finished estimate, so a repeat needs no new AI call.
    func reuseEstimate(of other: Meal) {
        note = other.note
        title = other.title
        tidyNote = other.tidyNote
        items = other.items.map { item in
            var copy = item
            copy.id = UUID()
            return copy
        }
        estimateDescription = other.estimateDescription
        estimateReasoning = other.estimateReasoning
        estimateConfidence = other.estimateConfidence
        sources = other.sources
    }
}

/// A meal the user saved to log again with one tap.
@Model
final class SavedMeal {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = MealKind.snack.rawValue
    var items: [FoodItem] = []
    var lastUsed: Date = Date.now
    var useCount: Int = 0

    init(name: String, kind: MealKind, items: [FoodItem]) {
        self.name = name
        self.kindRaw = kind.rawValue
        self.items = items
    }

    var kind: MealKind { MealKind(rawValue: kindRaw) ?? .snack }
    var nutrition: Nutrition { items.reduce(.zero) { $0 + $1.nutrition } }
}

/// A packaged food the user added by hand after a barcode wasn't found.
/// Kept so the next scan of the same barcode works instantly.
@Model
final class CustomFood {
    var barcode: String = ""
    var name: String = ""
    var servingDescription: String = "1 serving"
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0

    init(barcode: String, name: String, servingDescription: String, nutrition: Nutrition) {
        self.barcode = barcode
        self.name = name
        self.servingDescription = servingDescription
        self.calories = nutrition.calories
        self.protein = nutrition.protein
        self.carbs = nutrition.carbs
        self.fat = nutrition.fat
    }

    var nutrition: Nutrition { Nutrition(calories: calories, protein: protein, carbs: carbs, fat: fat) }
}
