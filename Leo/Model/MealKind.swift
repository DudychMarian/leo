import SwiftUI

nonisolated enum MealKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case breakfast, lunch, dinner, snack, drink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        case .snack: "Snack"
        case .drink: "Drink"
        }
    }

    var symbol: String {
        switch self {
        case .breakfast: "sun.horizon"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        case .snack: "carrot"
        case .drink: "cup.and.saucer"
        }
    }

    var color: Color {
        switch self {
        case .breakfast: .orange
        case .lunch: .green
        case .dinner: .indigo
        case .snack: .pink
        case .drink: .teal
        }
    }

    /// A sensible default based on the time of day.
    static func suggested(for date: Date, calendar: Calendar = .current) -> MealKind {
        switch calendar.component(.hour, from: date) {
        case 5..<11: .breakfast
        case 11..<15: .lunch
        case 17..<22: .dinner
        default: .snack
        }
    }
}
