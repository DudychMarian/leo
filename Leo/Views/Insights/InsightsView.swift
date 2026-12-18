import SwiftUI
import SwiftData
import Charts

struct InsightsView: View {
    @Environment(\.dismiss) private var dismissSheet
    enum Period: String, CaseIterable, Identifiable {
        case week, month, all
        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .week: "7 days"
            case .month: "30 days"
            case .all: "All time"
            }
        }

        var days: Int? {
            switch self {
            case .week: 7
            case .month: 30
            case .all: nil
            }
        }
    }

    @Environment(\.calendar) private var calendar
    @Query(sort: \Meal.date) private var meals: [Meal]
    @State private var period: Period = .week

    private var periodMeals: [Meal] {
        guard let days = period.days,
              let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: .now))
        else { return meals }
        return meals.filter { $0.date >= start }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Period", selection: $period) {
                        ForEach(Period.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if meals.isEmpty {
                        ContentUnavailableView(
                            "No insights yet",
                            systemImage: "chart.bar",
                            description: Text("Log a few meals and your patterns will show up here.")
                        )
                        .padding(.top, 40)
                    } else {
                        summary(for: periodMeals)
                        if !periodMeals.isEmpty {
                            mealsChart(for: periodMeals)
                        }
                    }
                }
                .padding()
            }
            .background(PageBackground())
            .navigationTitle("Insights")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismissSheet() }
                }
            }
        }
    }

    private func summary(for meals: [Meal]) -> some View {
        let streak = JournalStats.streak(loggedDates: self.meals.map(\.date), calendar: calendar)
        let perDay = Dictionary(grouping: meals.filter(\.hasNutrition)) { calendar.startOfDay(for: $0.date) }
            .mapValues { $0.reduce(Nutrition.zero) { $0 + $1.nutrition } }
        let avgCalories = perDay.isEmpty ? nil : perDay.values.map(\.calories).reduce(0, +) / Double(perDay.count)
        let avgProtein = perDay.isEmpty ? nil : perDay.values.map(\.protein).reduce(0, +) / Double(perDay.count)
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatCard(title: "Avg kcal per day", value: avgCalories.map(\.rounded0) ?? "–", systemImage: "flame.fill")
            StatCard(title: "Avg protein per day", value: avgProtein.map { "\($0.rounded0) g" } ?? "–", systemImage: "fish")
            StatCard(title: "Day streak", value: streak.formatted(), systemImage: "flame")
            StatCard(title: "Entries", value: meals.count.formatted(), systemImage: "fork.knife")
        }
    }

    private func mealsChart(for meals: [Meal]) -> some View {
        let unit: Calendar.Component = period == .all ? .weekOfYear : .day
        return Card(title: period == .all ? "Entries per week" : "Entries per day") {
            Chart(meals) { meal in
                BarMark(
                    x: .value("Date", meal.date, unit: unit),
                    y: .value("Entries", 1)
                )
                .foregroundStyle(by: .value("Meal", meal.kind.title))
            }
            .chartForegroundStyleScale(
                domain: MealKind.allCases.map(\.title),
                range: MealKind.allCases.map(\.color)
            )
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 220)
        }
    }

    private func format(_ value: Double?) -> String {
        guard let value else { return "–" }
        return value.formatted(.number.precision(.fractionLength(1)))
    }
}

private struct StatCard: View {
    let title: LocalizedStringKey
    let value: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
            Text(value)
                .font(.title.bold())
                .monospacedDigit()
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct Card<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
    }
}

#if DEBUG
#Preview {
    InsightsView()
        .modelContainer(SampleData.previewContainer)
}
#endif
