import Foundation

nonisolated enum JournalStats {
    /// Consecutive days with at least one entry, ending today — or yesterday,
    /// so the streak doesn't look broken before today's first meal.
    static func streak(loggedDates: [Date], today: Date = .now, calendar: Calendar = .current) -> Int {
        let days = Set(loggedDates.map { calendar.startOfDay(for: $0) })
        var day = calendar.startOfDay(for: today)
        if !days.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    /// Average of the recorded (non-zero) values, or nil when none were recorded.
    static func average(_ values: [Int]) -> Double? {
        let recorded = values.filter { $0 > 0 }
        guard !recorded.isEmpty else { return nil }
        return Double(recorded.reduce(0, +)) / Double(recorded.count)
    }
}
