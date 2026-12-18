import Foundation
import SwiftData

/// One weigh-in.
@Model
final class WeightEntry {
    var id: UUID = UUID()
    var date: Date = Date.now
    var kilograms: Double = 0
    var note: String = ""
    /// "health" when it came from Apple Health, empty when logged in Leo.
    var source: String = ""
    /// The Apple Health sample it came from, so it is imported once.
    var healthID: String = ""

    init(date: Date = .now, kilograms: Double, note: String = "", source: String = "", healthID: String = "") {
        self.date = date
        self.kilograms = kilograms
        self.note = note
        self.source = source
        self.healthID = healthID
    }

    var isFromHealth: Bool { source == "health" }
}

/// Personal details and preferences, stored in UserDefaults through @AppStorage.
enum ProfileKeys {
    static let name = "profile.name"
    static let sex = "profile.sex"
    static let birthYear = "profile.birthYear"
    /// Seconds since 1970; 0 means only the birth year is known.
    static let birthday = "profile.birthday"

    /// Age in whole years, from the birthday if set, otherwise the birth year.
    static func age(birthYear: Int, birthday: Double) -> Int {
        if birthday != 0 {
            return Calendar.current.dateComponents([.year], from: Date(timeIntervalSince1970: birthday), to: .now).year ?? 0
        }
        return birthYear > 0 ? Calendar.current.component(.year, from: .now) - birthYear : 0
    }
    static let heightCm = "profile.heightCm"
    static let activity = "profile.activity"
    /// 0 means no weight goal.
    static let targetWeight = "goal.targetWeight"
    /// Seconds since 1970; 0 means no date.
    static let targetDate = "goal.targetDate"
    /// WeightDirection raw value.
    static let direction = "goal.direction"
    /// "kg" or "lb", for showing weights.
    static let weightUnit = "pref.weightUnit"
    /// Free-text notes from "About you", as a JSON array of strings.
    static let notes = "profile.notes"
}

enum PreferenceKeys {
    /// Tidy Up Entries: show each line's tidied text instead of exactly what was typed.
    static let summarizeText = "pref.summarizeText"
    static let suggestFoods = "pref.suggestFoods"
    static let useLocation = "pref.useLocation"
    static let locationName = "pref.locationName"
    static let barCalories = "pref.goalBar.calories"
    static let barCarbs = "pref.goalBar.carbs"
    static let barProtein = "pref.goalBar.protein"
    static let barFat = "pref.goalBar.fat"
    static let appearance = "device.appearance"
    /// Empty means follow the iPhone's language.
    static let dictationLanguage = "device.dictationLanguage"
}

enum Sex: String, CaseIterable, Identifiable {
    case unspecified, female, male, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .unspecified: String(localized: "Prefer not to say")
        case .female: String(localized: "Female")
        case .male: String(localized: "Male")
        case .other: String(localized: "Other")
        }
    }
    var icon: String {
        switch self {
        case .male: "figure.stand"
        case .female: "figure.stand.dress"
        case .other: "person.fill"
        case .unspecified: "eye.slash.fill"
        }
    }
}

enum ActivityLevel: String, CaseIterable, Identifiable {
    case sedentary, light, moderate, active
    var id: String { rawValue }

    /// "veryActive" (Extremely Active) was removed; anyone who chose it becomes Very Active.
    init?(rawValue: String) {
        switch rawValue {
        case "sedentary": self = .sedentary
        case "light": self = .light
        case "moderate": self = .moderate
        case "active", "veryActive": self = .active
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .sedentary: "Sedentary"
        case .light: "Lightly Active"
        case .moderate: "Moderately Active"
        case .active: "Very Active"
        }
    }

    var detail: String {
        switch self {
        case .sedentary: "Little to no exercise"
        case .light: "Exercise 1–3 days/week"
        case .moderate: "Exercise 3–5 days/week"
        case .active: "Exercise 6–7 days/week"
        }
    }

    var icon: String {
        switch self {
        case .sedentary: "figure.stand"
        case .light: "figure.walk"
        case .moderate: "figure.run"
        case .active: "flame.fill"
        }
    }

    /// Multiplier from resting to daily energy use.
    var factor: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        }
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Suggests daily targets from the health profile and weight goal.
enum GoalPlanner {
    struct Plan {
        let calories: Double
        let protein: Double
        let carbs: Double
        let fat: Double
    }

    /// Mifflin–St Jeor resting energy times the activity factor, then adjusted so the
    /// weight goal is reached by its date (at most 1,000 kcal a day either way, never below 1,200).
    static func plan(weight: Double, heightCm: Double, age: Int, sex: Sex, activity: ActivityLevel,
                     targetWeight: Double, targetDate: Date?) -> Plan? {
        guard weight > 0, heightCm > 0, age > 0 else { return nil }
        var calories = EnergyProfile(weight: weight, heightCm: heightCm, age: age, sex: sex, activity: activity).burn
        if targetWeight > 0, let targetDate {
            let days = max(Calendar.current.dateComponents([.day], from: .now, to: targetDate).day ?? 0, 7)
            let daily = (targetWeight - weight) * 7700 / Double(days)
            calories += min(max(daily, -1000), 1000)
        }
        calories = max(1200, (calories / 10).rounded() * 10)
        let protein = (weight * 1.8).rounded()
        let fat = (calories * 0.25 / 9).rounded()
        let carbs = max(0, ((calories - protein * 4 - fat * 9) / 4).rounded())
        return Plan(calories: calories, protein: protein, carbs: carbs, fat: fat)
    }
}
