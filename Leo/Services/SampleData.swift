#if DEBUG
import Foundation
import SwiftData

/// Launch with `-seedSampleData` (and `-inMemoryStore`) to fill the journal,
/// e.g. for App Store screenshots or SwiftUI previews.
enum SampleData {
    static func seedIfRequested(in context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedSampleData") else { return }
        seed(in: context)
    }

    static func seed(in context: ModelContext) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let monthStart = calendar.dateInterval(of: .month, for: today)?.start ?? today
        for (offset, kg) in [(0, 84.2), (4, 84.9), (8, 85.5)] {
            let day = calendar.date(byAdding: .day, value: offset, to: monthStart) ?? today
            context.insert(WeightEntry(date: min(day, .now), kilograms: kg))
        }
        func food(_ name: String, _ quantity: String, _ kcal: Double, _ p: Double, _ c: Double, _ f: Double) -> FoodItem {
            FoodItem(name: name, quantity: quantity, nutrition: Nutrition(calories: kcal, protein: p, carbs: c, fat: f), source: .ai, confidence: .medium)
        }
        let templates: [(Int, MealKind, String, String, [FoodItem])] = [
            (8, .breakfast, "Overnight oats with berries and a spoon of peanut butter", "Overnight oats",
             [food("Overnight oats", "1 jar", 310, 11, 48, 7), food("Mixed berries", "80 g", 40, 1, 9, 0), food("Peanut butter", "1 tbsp", 95, 4, 3, 8)]),
            (10, .drink, "Flat white", "Flat white", [food("Flat white", "1 regular", 110, 6, 9, 6)]),
            (13, .lunch, "Chicken, rice and roasted veg leftovers", "Chicken & rice",
             [food("Roast chicken breast", "150 g", 250, 46, 0, 6), food("White rice", "1 cup", 205, 4, 45, 0), food("Roasted vegetables", "1 cup", 120, 3, 14, 6)]),
            (16, .snack, "Apple and a handful of almonds", "Apple & almonds",
             [food("Apple", "1 medium", 95, 0, 25, 0), food("Almonds", "25 g", 145, 5, 5, 12)]),
            (19, .dinner, "Salmon, new potatoes and green beans", "Salmon dinner",
             [food("Baked salmon", "1 fillet", 360, 34, 0, 23), food("New potatoes", "200 g", 150, 4, 34, 0), food("Green beans", "100 g", 35, 2, 7, 0)]),
        ]
        for dayOffset in 0..<10 {
            guard let day = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
            for (index, template) in templates.enumerated() where (dayOffset + index) % 4 != 3 {
                guard let date = calendar.date(bySettingHour: template.0, minute: 15 * (index % 3), second: 0, of: day),
                      date <= .now else { continue }
                context.insert(Meal(
                    date: date,
                    kind: template.1,
                    note: template.2,
                    title: template.3,
                    items: template.4,
                    estimateDescription: template.4.isEmpty ? "" : "\(template.2). Typical home portions, one serving of each food.",
                    estimateReasoning: template.4.isEmpty ? "" : "Sample entry: typical portions, values from common nutrition databases.",
                    estimateConfidence: template.4.isEmpty ? 0 : [94, 72, 58][index % 3],
                    sources: template.4.isEmpty ? [] : [
                        EstimateSource(title: "FoodData Central", url: "https://fdc.nal.usda.gov/"),
                        EstimateSource(title: "Open Food Facts", url: "https://world.openfoodfacts.org/"),
                    ]
                ))
            }
        }
        try? context.save()
    }

    @MainActor
    static var previewContainer: ModelContainer {
        let container = try! ModelContainer(for: Meal.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        seed(in: container.mainContext)
        return container
    }
}
#endif
