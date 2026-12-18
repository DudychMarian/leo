import Foundation

/// Foods you've logged before, most frequent first, to fill entries faster.
enum FoodSuggestions {
    static func recentFoods(from meals: [Meal], limit: Int = 12) -> [FoodItem] {
        var counts: [String: (item: FoodItem, count: Int, last: Date)] = [:]
        for meal in meals {
            for item in meal.items {
                let key = item.name.lowercased()
                if let existing = counts[key] {
                    let newer = meal.date > existing.last
                    counts[key] = (newer ? item : existing.item, existing.count + 1, max(existing.last, meal.date))
                } else {
                    counts[key] = (item, 1, meal.date)
                }
            }
        }
        return counts.values
            .sorted { ($0.count, $0.last) > ($1.count, $1.last) }
            .prefix(limit)
            .map { entry in
                var copy = entry.item
                copy.id = UUID()
                copy.source = .saved
                return copy
            }
    }
}
