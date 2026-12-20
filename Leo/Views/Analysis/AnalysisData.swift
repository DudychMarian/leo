import Foundation

/// The span of time the Analysis page looks at.
enum AnalysisPeriod: String, CaseIterable, Identifiable {
    case day, week, month, year
    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: String(localized: "Day")
        case .week: String(localized: "Week")
        case .month: String(localized: "Month")
        case .year: String(localized: "Year")
        }
    }

    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    /// The period `offset` steps back from the current one (0 = today, this week…).
    func interval(offset: Int, calendar: Calendar, now: Date = .now) -> DateInterval {
        let shifted = calendar.date(byAdding: component, value: offset, to: now) ?? now
        return calendar.dateInterval(of: component, for: shifted) ?? DateInterval(start: calendar.startOfDay(for: now), duration: 86_400)
    }

    func label(offset: Int, calendar: Calendar, now: Date = .now) -> String {
        let range = interval(offset: offset, calendar: calendar, now: now)
        switch self {
        case .day:
            if offset == 0 { return String(localized: "Today") }
            if offset == -1 { return String(localized: "Yesterday") }
            return range.start.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        case .week:
            if offset == 0 { return String(localized: "This week") }
            if offset == -1 { return String(localized: "Last week") }
            let last = range.end.addingTimeInterval(-1)
            return "\(range.start.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))"
        case .month:
            return range.start.formatted(.dateTime.month(.wide).year())
        case .year:
            return range.start.formatted(.dateTime.year())
        }
    }
}

/// Everything the Analysis page shows for one period, worked out once.
struct AnalysisSummary {
    struct Day: Identifiable {
        let date: Date
        let meals: [Meal]
        let total: Nutrition
        var id: Date { date }
    }

    struct Bucket: Identifiable {
        let date: Date
        let calories: Double
        var id: Date { date }
    }

    struct FoodCount: Identifiable {
        let name: String
        let count: Int
        let calories: Double
        /// The different names logged for this food, when Leo grouped several.
        let variants: [String]
        var id: String { name }
    }

    let period: AnalysisPeriod
    let range: DateInterval
    /// Days in the period up to today.
    let dayCount: Int
    /// Logged days, newest first.
    let days: [Day]
    let mealCount: Int
    /// Everything eaten in the period, and the average per logged day.
    let total: Nutrition
    let average: Nutrition
    let caloriesOnTarget: Int
    /// Calories per day, or per month for a year, for the chart.
    let buckets: [Bucket]
    let topFoods: [FoodCount]
    /// Every food name in the period, once, for grouping.
    let foodNames: [String]
    /// Weigh-ins in the period, oldest first, and the last one before it.
    let weights: [WeightEntry]
    let weightBefore: WeightEntry?

    var loggedDays: Int { days.count }
    var weightChange: Double? {
        guard let last = weights.last, let first = weightBefore ?? weights.first, last !== first else { return nil }
        return last.kilograms - first.kilograms
    }

    init(period: AnalysisPeriod, offset: Int, meals: [Meal], weights allWeights: [WeightEntry],
         calorieGoal: Double, groups: [String: String] = [:], calendar: Calendar, now: Date = .now) {
        self.period = period
        let range = period.interval(offset: offset, calendar: calendar, now: now)
        self.range = range
        let until = min(range.end, calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? range.end)
        dayCount = max(1, calendar.dateComponents([.day], from: range.start, to: until).day ?? 1)

        let inRange = meals.filter { $0.hasNutrition && range.contains($0.date) && $0.date < range.end }
        mealCount = inRange.count
        let grouped = Dictionary(grouping: inRange) { calendar.startOfDay(for: $0.date) }
        days = grouped.map { date, meals in
            let sorted = meals.sorted { $0.date < $1.date }
            return Day(date: date, meals: sorted, total: sorted.reduce(.zero) { $0 + $1.nutrition })
        }
        .sorted { $0.date > $1.date }

        let sum = days.reduce(Nutrition.zero) { $0 + $1.total }
        total = sum
        let n = Double(max(days.count, 1))
        average = Nutrition(calories: sum.calories / n, protein: sum.protein / n, carbs: sum.carbs / n, fat: sum.fat / n)
        caloriesOnTarget = days.filter { abs($0.total.calories - calorieGoal) <= calorieGoal * 0.1 }.count

        if period == .year {
            let byMonth = Dictionary(grouping: days) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
            buckets = byMonth.map { month, days in
                Bucket(date: month, calories: days.map(\.total.calories).reduce(0, +) / Double(days.count))
            }
            .sorted { $0.date < $1.date }
        } else {
            buckets = days.map { Bucket(date: $0.date, calories: $0.total.calories) }.sorted { $0.date < $1.date }
        }

        var counts: [String: (count: Int, calories: Double, name: String, variants: [String])] = [:]
        var names: [String: String] = [:]
        for item in inRange.flatMap(\.items) {
            let raw = FoodGroups.key(item.name)
            guard !raw.isEmpty else { continue }
            names[raw] = names[raw] ?? item.name.trimmingCharacters(in: .whitespaces)
            // Leo's group when it has one, otherwise the name as logged.
            let group = groups[raw]
            let key = group.map(FoodGroups.key) ?? raw
            var entry = counts[key] ?? (0, 0, group ?? item.name, [])
            entry.count += 1
            entry.calories += item.nutrition.calories
            if !entry.variants.contains(where: { FoodGroups.key($0) == raw }) { entry.variants.append(item.name) }
            counts[key] = entry
        }
        foodNames = Array(names.values)
        topFoods = counts.values
            .sorted { $0.count == $1.count ? $0.calories > $1.calories : $0.count > $1.count }
            .prefix(8)
            .map { FoodCount(name: $0.name, count: $0.count, calories: $0.calories, variants: $0.variants.count > 1 ? $0.variants : []) }

        weights = allWeights.filter { range.contains($0.date) && $0.date < range.end }.sorted { $0.date < $1.date }
        weightBefore = allWeights.filter { $0.date < range.start }.max { $0.date < $1.date }
    }
}

/// The JSON handed to an outside AI (Copy as JSON) and, in a shorter form, to Leo's recommendations.
enum AnalysisExport {
    struct Profile {
        var sex: Sex
        var age: Int
        var heightCm: Double
        var activity: ActivityLevel?
        var targetWeightKg: Double
        var targetDate: Date?
        var notes: [String]
    }

    struct Goals {
        var calories, protein, carbs, fat: Double
    }

    enum Detail { case full, compact, totals }

    static func json(summary: AnalysisSummary, label: String, profile: Profile, goals: Goals,
                     currentWeight: Double?, detail: Detail = .full, pretty: Bool = true) -> String {
        let day = DateFormatter.analysisDay
        let time = DateFormatter.analysisTime
        var root: [(String, Any)] = []
        root.append(("app", "Leo food journal"))
        if detail == .full { root.append(("exported_at", ISO8601DateFormatter().string(from: .now))) }
        root.append(("period", ordered([
            ("type", summary.period.rawValue),
            ("label", label),
            ("start", day.string(from: summary.range.start)),
            ("end", day.string(from: summary.range.end.addingTimeInterval(-1))),
        ])))

        var person: [(String, Any)] = []
        if profile.sex != .unspecified { person.append(("sex", profile.sex.rawValue)) }
        if profile.age > 0 { person.append(("age", profile.age)) }
        if profile.heightCm > 0 { person.append(("height_cm", round1(profile.heightCm))) }
        if let activity = profile.activity { person.append(("activity", activity.title)) }
        if let currentWeight { person.append(("current_weight_kg", round1(currentWeight))) }
        if profile.targetWeightKg > 0 { person.append(("target_weight_kg", round1(profile.targetWeightKg))) }
        if let date = profile.targetDate { person.append(("target_date", day.string(from: date))) }
        if !profile.notes.isEmpty { person.append(("notes", profile.notes)) }
        root.append(("profile", ordered(person)))

        root.append(("daily_goals", ordered([
            ("calories", Int(goals.calories.rounded())),
            ("protein_g", round1(goals.protein)),
            ("carbs_g", round1(goals.carbs)),
            ("fat_g", round1(goals.fat)),
        ])))

        root.append(("summary", ordered([
            ("days_in_period", summary.dayCount),
            ("days_logged", summary.loggedDays),
            ("meals_logged", summary.mealCount),
            ("total_eaten", nutrition(summary.total)),
            ("goal_for_logged_days", ordered([
                ("days", summary.loggedDays),
                ("calories", Int((goals.calories * Double(summary.loggedDays)).rounded())),
                ("protein_g", round1(goals.protein * Double(summary.loggedDays))),
                ("carbs_g", round1(goals.carbs * Double(summary.loggedDays))),
                ("fat_g", round1(goals.fat * Double(summary.loggedDays))),
            ])),
            ("average_per_logged_day", nutrition(summary.average)),
            ("days_within_10_percent_of_calorie_goal", summary.caloriesOnTarget),
            ("most_eaten_foods", summary.topFoods.map { food in
                ordered([("name", food.name), ("times", food.count), ("calories_total", Int(food.calories.rounded()))]
                        + (food.variants.isEmpty ? [] : [("logged_as", food.variants)]))
            }),
        ])))

        root.append(("days", summary.days.sorted { $0.date < $1.date }.map { entry -> OrderedJSON.Object in
            var fields: [(String, Any)] = [("date", day.string(from: entry.date)), ("totals", nutrition(entry.total))]
            if detail != .totals {
                fields.append(("meals", entry.meals.map { meal -> OrderedJSON.Object in
                    var m: [(String, Any)] = [
                        ("time", time.string(from: meal.date)),
                        ("type", meal.kind.title),
                        ("title", meal.displayTitle),
                    ]
                    if detail == .full {
                        if !meal.note.isEmpty { m.append(("as_logged", meal.note)) }
                        m.append(("foods", meal.items.map { item in
                            ordered([("name", item.name), ("quantity", item.quantity)] + nutritionFields(item.nutrition) + [("source", item.source.rawValue)])
                        }))
                    } else {
                        m.append(("foods", meal.items.map { "\($0.name) (\($0.quantity))" }))
                    }
                    m.append(("totals", nutrition(meal.nutrition)))
                    if detail == .full, meal.estimateConfidence > 0 { m.append(("estimate_confidence", meal.estimateConfidence)) }
                    return ordered(m)
                }))
            }
            return ordered(fields)
        }))

        var weighIns = summary.weights
        if let before = summary.weightBefore { weighIns.insert(before, at: 0) }
        root.append(("weigh_ins", weighIns.map { entry -> OrderedJSON.Object in
            var w: [(String, Any)] = [("date", day.string(from: entry.date))]
            if detail == .full { w.append(("time", time.string(from: entry.date))) }
            w.append(("kg", round1(entry.kilograms)))
            if detail == .full {
                w.append(("source", entry.isFromHealth ? "Apple Health" : "Leo"))
                if !entry.note.isEmpty { w.append(("note", entry.note)) }
                if entry === summary.weightBefore { w.append(("before_period", true)) }
            }
            return ordered(w)
        }))

        return OrderedJSON.encode(ordered(root), pretty: pretty)
    }

    /// The shortest form that fits what the server accepts.
    static func digest(summary: AnalysisSummary, label: String, profile: Profile, goals: Goals, currentWeight: Double?) -> String {
        for detail in [Detail.compact, .totals] {
            let text = json(summary: summary, label: label, profile: profile, goals: goals, currentWeight: currentWeight, detail: detail, pretty: false)
            if text.count <= 23_000 { return text }
        }
        return String(json(summary: summary, label: label, profile: profile, goals: goals, currentWeight: currentWeight, detail: .totals, pretty: false).prefix(23_000))
    }

    private static func nutritionFields(_ n: Nutrition) -> [(String, Any)] {
        [("calories", Int(n.calories.rounded())), ("protein_g", round1(n.protein)), ("carbs_g", round1(n.carbs)), ("fat_g", round1(n.fat))]
    }

    private static func nutrition(_ n: Nutrition) -> OrderedJSON.Object { ordered(nutritionFields(n)) }

    private static func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    private static func ordered(_ pairs: [(String, Any)]) -> OrderedJSON.Object { OrderedJSON.Object(pairs) }
}

/// JSONSerialization sorts or scrambles keys; this keeps them in the order written, so the JSON reads top-down.
enum OrderedJSON {
    struct Object {
        let pairs: [(String, Any)]
        init(_ pairs: [(String, Any)]) { self.pairs = pairs }
    }

    static func encode(_ value: Any, pretty: Bool) -> String {
        var out = ""
        write(value, into: &out, indent: pretty ? 0 : nil)
        return out
    }

    private static func write(_ value: Any, into out: inout String, indent: Int?) {
        let pad = { (level: Int) in String(repeating: "  ", count: level) }
        switch value {
        case let object as Object:
            if object.pairs.isEmpty { out += "{}"; return }
            out += "{"
            for (index, pair) in object.pairs.enumerated() {
                if let indent { out += "\n" + pad(indent + 1) }
                out += quote(pair.0) + (indent == nil ? ":" : ": ")
                write(pair.1, into: &out, indent: indent.map { $0 + 1 })
                if index < object.pairs.count - 1 { out += "," }
            }
            if let indent { out += "\n" + pad(indent) }
            out += "}"
        case let array as [Any]:
            if array.isEmpty { out += "[]"; return }
            out += "["
            for (index, element) in array.enumerated() {
                if let indent { out += "\n" + pad(indent + 1) }
                write(element, into: &out, indent: indent.map { $0 + 1 })
                if index < array.count - 1 { out += "," }
            }
            if let indent { out += "\n" + pad(indent) }
            out += "]"
        case let string as String:
            out += quote(string)
        case let bool as Bool:
            out += bool ? "true" : "false"
        case let int as Int:
            out += String(int)
        case let double as Double:
            out += double == double.rounded() && abs(double) < 1e15 ? String(Int(double)) : String(double)
        default:
            out += "null"
        }
    }

    private static func quote(_ string: String) -> String {
        var out = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 { out += String(format: "\\u%04x", scalar.value) } else { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }
}

/// Leo's answer to "which of these foods are the same?", kept on this iPhone so each name is
/// asked about once. Keys are lowercased names; values are group names such as "Oat latte".
@MainActor @Observable
final class FoodGroups {
    static let shared = FoodGroups()
    private static let storageKey = "analysis.foodGroups"

    private(set) var map: [String: String]
    /// True while Leo is grouping new names, for the Most eaten animation.
    private(set) var isAsking = false

    private init() {
        let data = UserDefaults.standard.data(forKey: Self.storageKey) ?? Data()
        map = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    nonisolated static func key(_ name: String) -> String {
        name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct Request: Encodable { let names: [String]; let known: [String] }
    private struct Response: Decodable { let groups: [String: String] }

    /// The name without amounts, sizes, brackets and filler words: "2 x Large Oat Latte (350 ml)" → "oat latte".
    nonisolated static func plain(_ name: String) -> String {
        let filler: Set<String> = ["a", "an", "the", "of", "with", "and", "small", "medium", "large", "regular", "x", "g", "kg", "ml", "l", "oz", "cup", "cups", "slice", "slices", "portion", "serving"]
        let noBrackets = name.lowercased().replacingOccurrences(of: #"\(.*?\)"#, with: " ", options: .regularExpression)
        return noBrackets
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty && !filler.contains($0) }
            .joined(separator: " ")
    }

    /// Groups new names: first from the saved answers (same food with a different amount or size),
    /// then asks Leo only about the rest, sending the saved group names so new foods join them.
    /// Fails quietly: Most eaten then shows names as logged.
    func resolve(_ names: [String]) async {
        guard !isAsking else { return }
        var unknown = Array(Set(names.filter { map[Self.key($0)] == nil }.map { $0.trimmingCharacters(in: .whitespaces) })).sorted()
        guard !unknown.isEmpty else { return }

        var saved: [String: String] = [:]
        for (name, group) in map { saved[Self.plain(name)] = group }
        for group in Set(map.values) { saved[Self.plain(group)] = saved[Self.plain(group)] ?? group }
        unknown = unknown.filter { name in
            let plain = Self.plain(name)
            guard !plain.isEmpty, let group = saved[plain] else { return true }
            map[Self.key(name)] = group
            return false
        }
        save()
        guard !unknown.isEmpty else { return }

        isAsking = true
        defer { isAsking = false }
        for start in stride(from: 0, to: unknown.count, by: 150) {
            let chunk = Array(unknown[start..<min(start + 150, unknown.count)])
            let known = Array(Set(map.values)).sorted().prefix(200)
            guard let data = try? await LeoAPI.send("group-foods", method: "POST", json: Request(names: chunk, known: Array(known)), timeout: 45),
                  let answer = try? JSONDecoder().decode(Response.self, from: data) else { return }
            for (name, group) in answer.groups { map[Self.key(name)] = group }
            save()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(map) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
    }
}

extension DateFormatter {
    static let analysisDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let analysisTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()
}
