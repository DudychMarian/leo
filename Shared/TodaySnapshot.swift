import Foundation
import WidgetKit

/// Today's calories, macros and goals. The app writes it to the shared App Group whenever
/// they change; the widgets read it. Compiled into both the app and the widget extension.
nonisolated struct TodaySnapshot: Codable, Equatable, Sendable {
    var day: Date
    var calories: Double
    var carbs: Double
    var protein: Double
    var fat: Double
    var calorieGoal: Double
    var carbsGoal: Double
    var proteinGoal: Double
    var fatGoal: Double
    var meals: Int

    /// The widget kind, used to ask WidgetKit for a redraw.
    static let widgetKind = "LeoTodayMacros"

    static var appGroup: String {
        #if LEO_PERSONAL
        "group.com.dudychmarian.leo"
        #else
        "group.com.example.leo"
        #endif
    }

    private static let key = "today.snapshot"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    /// Shown in the widget gallery and while a widget first loads.
    static let sample = TodaySnapshot(day: .now, calories: 1130, carbs: 128, protein: 75, fat: 33,
                                      calorieGoal: 2000, carbsGoal: 220, proteinGoal: 120, fatGoal: 70, meals: 3)

    static func empty(on day: Date) -> TodaySnapshot {
        TodaySnapshot(day: Calendar.current.startOfDay(for: day), calories: 0, carbs: 0, protein: 0, fat: 0,
                      calorieGoal: 2000, carbsGoal: 220, proteinGoal: 120, fatGoal: 70, meals: 0)
    }

    /// The saved snapshot as it stands at `date`: once the day it was written for has passed,
    /// the totals go back to zero and the goals stay.
    static func load(at date: Date = .now) -> TodaySnapshot {
        guard let data = defaults?.data(forKey: key),
              var snapshot = try? JSONDecoder().decode(TodaySnapshot.self, from: data) else {
            return .empty(on: date)
        }
        if !Calendar.current.isDate(snapshot.day, inSameDayAs: date) {
            snapshot.day = Calendar.current.startOfDay(for: date)
            snapshot.calories = 0
            snapshot.carbs = 0
            snapshot.protein = 0
            snapshot.fat = 0
            snapshot.meals = 0
        }
        return snapshot
    }

    /// Saves the snapshot and redraws the widgets, but only when something actually changed.
    static func publish(_ snapshot: TodaySnapshot) {
        guard let defaults else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(snapshot), defaults.data(forKey: key) != data else { return }
        defaults.set(data, forKey: key)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    var caloriesLeft: Double { calorieGoal - calories }
    var calorieProgress: Double { calorieGoal > 0 ? calories / calorieGoal : 0 }
}
