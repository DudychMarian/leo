import Foundation

/// Lose, keep or gain weight.
enum WeightDirection: String, CaseIterable, Identifiable {
    case lose, maintain, gain
    var id: String { rawValue }

    var phrase: String {
        switch self {
        case .lose: String(localized: "lose weight")
        case .maintain: String(localized: "maintain weight")
        case .gain: String(localized: "gain weight")
        }
    }
}

/// How fast to change weight.
enum Pace: String, CaseIterable, Identifiable {
    case gentle, steady, fast
    var id: String { rawValue }

    var title: String {
        switch self {
        case .gentle: String(localized: "Gentle")
        case .steady: String(localized: "Steady")
        case .fast: String(localized: "Fast")
        }
    }

    /// Kilograms a week.
    func kilogramsPerWeek(_ direction: WeightDirection) -> Double {
        switch (direction, self) {
        case (.gain, .gentle): 0.15
        case (.gain, .steady): 0.25
        case (.gain, .fast): 0.5
        case (_, .gentle): 0.3
        case (_, .steady): 0.5
        case (_, .fast): 0.8
        }
    }
}

/// What you burn, what a goal means in calories, and when you'd get there.
/// Resting energy is Mifflin–St Jeor; 7,700 kcal is about 1 kg of body weight.
struct EnergyProfile: Equatable {
    var weight: Double
    var heightCm: Double
    var age: Int
    var sex: Sex
    var activity: ActivityLevel

    static let kcalPerKilogram = 7700.0
    static let lowestCalories = 1200.0

    var isComplete: Bool { weight > 0 && heightCm > 0 && age > 0 }

    var resting: Double {
        let offset: Double = switch sex {
        case .male: 5
        case .female: -161
        case .unspecified, .other: -78
        }
        return max(0, 10 * weight + 6.25 * heightCm - 5 * Double(age) + offset)
    }

    /// Everything you burn in a day.
    var burn: Double { resting * activity.factor }
    /// Daily life, walking and workouts on top of resting energy.
    var active: Double { burn - resting }

    /// Calories a day that change weight by `kgPerWeek` (negative to lose).
    func calories(kgPerWeek: Double) -> Double {
        let raw = burn + kgPerWeek * Self.kcalPerKilogram / 7
        return max(Self.lowestCalories, Self.round10(raw))
    }

    /// Kilograms a week from eating `calories` a day (negative is loss).
    func kgPerWeek(eating calories: Double) -> Double {
        (calories - burn) * 7 / Self.kcalPerKilogram
    }

    /// When you'd reach `target` eating `calories`, or nil if you'd never get there.
    func arrival(at target: Double, eating calories: Double, from start: Date = .now) -> Date? {
        let change = target - weight
        let perWeek = kgPerWeek(eating: calories)
        guard abs(change) > 0.05, perWeek != 0, (change < 0) == (perWeek < 0) else { return nil }
        let days = change / perWeek * 7
        guard days < 365 * 5 else { return nil }
        return Calendar.current.date(byAdding: .day, value: Int(days.rounded()), to: start)
    }

    /// Calories a day to reach `target` by `date`, kept within 1,000 of what you burn.
    func calories(toReach target: Double, by date: Date) -> Double {
        let days = max(Double(Calendar.current.dateComponents([.day], from: .now, to: date).day ?? 0), 7)
        let daily = (target - weight) * Self.kcalPerKilogram / days
        return max(Self.lowestCalories, Self.round10(burn + min(max(daily, -1000), 1000)))
    }

    /// Leo's suggested calories: a steady pace towards the goal.
    func suggestedCalories(direction: WeightDirection) -> Double {
        switch direction {
        case .maintain: Self.round10(burn)
        case .lose: calories(kgPerWeek: -Pace.steady.kilogramsPerWeek(.lose))
        case .gain: calories(kgPerWeek: Pace.steady.kilogramsPerWeek(.gain))
        }
    }

    // MARK: Macro ranges

    /// What most people eat, in grams a day.
    func proteinRange() -> ClosedRange<Double> { Self.round5(weight * 1.2)...Self.round5(weight * 2.2) }
    func proteinChoices() -> (easier: Double, pick: Double, muscle: Double) {
        (Self.round5(weight * 1.4), Self.round5(weight * 1.6), Self.round5(weight * 1.9))
    }

    static func carbsRange(calories: Double) -> ClosedRange<Double> { round5(calories * 0.45 / 4)...round5(calories * 0.65 / 4) }
    static func fatRange(calories: Double) -> ClosedRange<Double> { round5(calories * 0.20 / 9)...round5(calories * 0.35 / 9) }

    static func round10(_ value: Double) -> Double { (value / 10).rounded() * 10 }
    static func round5(_ value: Double) -> Double { (value / 5).rounded() * 5 }
}

/// Splits calories between macros, keeping the calorie goal when one macro changes.
enum MacroBalancer {
    struct Macros: Equatable {
        var protein: Double
        var carbs: Double
        var fat: Double
        var calories: Double { protein * 4 + carbs * 4 + fat * 9 }
    }

    /// New protein: carbs and fat share what's left in their current proportion.
    static func setProtein(_ protein: Double, in macros: Macros, calories: Double) -> Macros {
        let left = max(0, calories - protein * 4)
        let carbKcal = macros.carbs * 4, fatKcal = macros.fat * 9
        let share = carbKcal + fatKcal > 0 ? carbKcal / (carbKcal + fatKcal) : 0.6
        // Keep fat at 20% of calories or more, the low end of what's healthy.
        let fat = min(max(left * (1 - share) / 9, calories * 0.2 / 9), left / 9).rounded()
        return Macros(protein: protein, carbs: max(0, ((left - fat * 9) / 4).rounded()), fat: fat)
    }

    /// New carbs: fat fills the rest.
    static func setCarbs(_ carbs: Double, in macros: Macros, calories: Double) -> Macros {
        Macros(protein: macros.protein, carbs: carbs, fat: max(0, ((calories - macros.protein * 4 - carbs * 4) / 9).rounded()))
    }

    /// New fat: carbs fill the rest.
    static func setFat(_ fat: Double, in macros: Macros, calories: Double) -> Macros {
        Macros(protein: macros.protein, carbs: max(0, ((calories - macros.protein * 4 - fat * 9) / 4).rounded()), fat: fat)
    }

    /// New calories: protein stays, carbs and fat scale to fit.
    static func setCalories(_ calories: Double, in macros: Macros) -> Macros {
        setProtein(macros.protein, in: macros, calories: calories)
    }
}

/// Extra daily goals beyond calories and macros.
enum ExtraGoal: String, CaseIterable, Identifiable {
    case water, fiber, sugar, sodium
    var id: String { rawValue }

    var key: String {
        switch self {
        case .water: GoalKeys.water
        case .fiber: GoalKeys.fiber
        case .sugar: GoalKeys.sugar
        case .sodium: GoalKeys.sodium
        }
    }

    var title: String {
        switch self {
        case .water: String(localized: "Water")
        case .fiber: String(localized: "Fibre")
        case .sugar: String(localized: "Sugar")
        case .sodium: String(localized: "Sodium")
        }
    }

    var unit: String {
        switch self {
        case .water: "L"
        case .fiber, .sugar: "g"
        case .sodium: "mg"
        }
    }

    var icon: String {
        switch self {
        case .water: "drop.fill"
        case .fiber: "leaf.fill"
        case .sugar: "cube.fill"
        case .sodium: "aqi.medium"
        }
    }

    /// Fibre and water are minimums; sugar and sodium are limits.
    var isLimit: Bool { self == .sugar || self == .sodium }

    var step: Double {
        switch self {
        case .water: 0.25
        case .fiber, .sugar: 1
        case .sodium: 100
        }
    }

    /// Three choices, the middle one Leo's pick.
    func choices(calories: Double, weight: Double) -> [Double] {
        switch self {
        case .water:
            let pick = weight > 0 ? max(1.5, ((weight * 0.033) * 4).rounded() / 4) : 2.5
            return [pick - 0.5, pick, pick + 0.5]
        case .fiber:
            let pick = (calories * 14 / 1000).rounded()
            return [max(20, pick - 6), pick, pick + 7]
        case .sugar:
            let pick = EnergyProfile.round5(calories * 0.10 / 4)
            return [EnergyProfile.round5(calories * 0.05 / 4), pick, pick + 10]
        case .sodium:
            return [1500, 2000, 2300]
        }
    }

    /// The recommended range, for the "what's recommended" card.
    func range(calories: Double, weight: Double) -> ClosedRange<Double> {
        switch self {
        case .water: let c = choices(calories: calories, weight: weight); return c[0]...c[2]
        case .fiber: return (calories * 14 / 1000).rounded()...(calories * 17 / 1000).rounded()
        case .sugar: return EnergyProfile.round5(calories * 0.05 / 4)...EnergyProfile.round5(calories * 0.10 / 4)
        case .sodium: return 1500...2300
        }
    }

    func format(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...2)))) \(unit)"
    }
}

/// Shows weights in the unit the person picked.
enum WeightUnit: String, CaseIterable, Identifiable {
    case kg, lb
    var id: String { rawValue }

    static var current: WeightUnit { WeightUnit(rawValue: UserDefaults.standard.string(forKey: ProfileKeys.weightUnit) ?? "") ?? .kg }

    func value(_ kilograms: Double) -> Double { self == .kg ? kilograms : kilograms * 2.20462 }
    func kilograms(_ value: Double) -> Double { self == .kg ? value : value / 2.20462 }

    func format(_ kilograms: Double, signed: Bool = false) -> String {
        let number = value(kilograms).formatted(.number.precision(.fractionLength(1)).sign(strategy: signed ? .always(includingZero: false) : .automatic))
        return "\(number) \(rawValue == "lb" ? "lbs" : "kg")"
    }
}
