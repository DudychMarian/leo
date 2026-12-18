import SwiftUI

/// Today's totals against the daily targets from Settings → Goals.
struct GoalBar: View {
    let total: Nutrition
    @AppStorage(GoalKeys.calories) private var calorieGoal = GoalKeys.defaultCalories
    @AppStorage(GoalKeys.protein) private var proteinGoal = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.carbs) private var carbsGoal = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.fat) private var fatGoal = GoalKeys.defaultFat

    private var remaining: Double { calorieGoal - total.calories }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(total.calories.rounded0)
                    .font(.title.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("/ \(calorieGoal.rounded0) kcal")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Text(remaining >= 0 ? "\(remaining.rounded0) left" : "\((-remaining).rounded0) over")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(remaining >= 0 ? Color.secondary : Color.orange)
                    .monospacedDigit()
            }
            ProgressBar(value: total.calories, goal: calorieGoal, height: 10)
            HStack(spacing: 16) {
                MacroProgress(label: "Protein", value: total.protein, goal: proteinGoal)
                MacroProgress(label: "Carbs", value: total.carbs, goal: carbsGoal)
                MacroProgress(label: "Fat", value: total.fat, goal: fatGoal)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(total.calories.rounded0) of \(calorieGoal.rounded0) calories. Protein \(total.protein.rounded0) of \(proteinGoal.rounded0) grams, carbs \(total.carbs.rounded0) of \(carbsGoal.rounded0), fat \(total.fat.rounded0) of \(fatGoal.rounded0)."
        )
    }
}

private struct MacroProgress: View {
    let label: LocalizedStringKey
    let value: Double
    let goal: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("\(value.rounded0)/\(goal.rounded0) g")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .monospacedDigit()
            }
            .font(.footnote)
            ProgressBar(value: value, goal: goal, height: 6)
        }
    }
}

struct ProgressBar: View {
    let value: Double
    let goal: Double
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let fraction = goal > 0 ? min(value / goal, 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.tertiary)
                Capsule()
                    .fill(value > goal ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.tint))
                    .frame(width: max(fraction > 0 ? height : 0, proxy.size.width * fraction))
            }
        }
        .frame(height: height)
        .animation(.snappy, value: value)
    }
}
