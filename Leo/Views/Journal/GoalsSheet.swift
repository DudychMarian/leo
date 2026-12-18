import SwiftUI

/// Today against your goals: a calorie bar and a ring per macro.
/// Floats above the macro pill; any tap closes it.
struct GoalsCard: View {
    let total: Nutrition
    var day: Date = .now
    @State private var activity = HealthService.Activity()
    @AppStorage(GoalKeys.calories) private var calorieGoal = GoalKeys.defaultCalories
    @AppStorage(GoalKeys.protein) private var proteinGoal = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.carbs) private var carbsGoal = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.fat) private var fatGoal = GoalKeys.defaultFat

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Goals")
                .font(.headline)

            do {
            VStack(spacing: 12) {
                HStack {
                    Label { Text("Calories") } icon: { FlameIcon() }
                    Spacer()
                    Text("\(total.calories.rounded0) / \(calorieGoal.rounded0)")
                        .monospacedDigit()
                }
                .font(.callout.weight(.medium))
                GoalBarTrack(progress: calorieGoal > 0 ? total.calories / calorieGoal : 0)
            }
            }

            do {
                HStack(spacing: 0) {
                    MacroRing(label: "Carbs", value: total.carbs, goal: carbsGoal)
                    MacroRing(label: "Protein", value: total.protein, goal: proteinGoal)
                    MacroRing(label: "Fat", value: total.fat, goal: fatGoal)
                }
                .padding(.horizontal, 12)
            }

            if !activity.isEmpty {
                ActivityRow(activity: activity)
            }
        }
        .task(id: day) { activity = await HealthService.activity(on: day) }
        .animation(.snappy, value: activity)
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .leoGlass(in: .rect(cornerRadius: 32))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Tap to close")
    }
}

/// Burned calories, steps and workouts from Apple Health.
private struct ActivityRow: View {
    let activity: HealthService.Activity

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack(spacing: 0) {
                if let burned = activity.burned {
                    stat("flame.fill", .orange, burned.rounded0, "active kcal")
                }
                if let resting = activity.resting {
                    stat("bed.double.fill", .macroFat, resting.rounded0, "resting kcal")
                }
                if let steps = activity.steps {
                    stat("figure.walk", .blue, steps.rounded0, "steps")
                }
                if let workouts = activity.workouts {
                    stat("figure.run", .green,
                         "\((activity.workoutMinutes ?? 0).rounded0) min",
                         workouts == 1 ? "1 workout" : "\(workouts) workouts")
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func stat(_ icon: String, _ tint: Color, _ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.callout)
                .foregroundStyle(tint)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

extension Color {
    /// On track.
    static let goalGreen = Color(red: 0.30, green: 0.85, blue: 0.48)
    /// Over the goal.
    static let goalCoral = Color(red: 0.98, green: 0.42, blue: 0.42)
}

/// Green while you're within the goal, coral once you're more than 10% over.
func goalColor(_ progress: Double) -> Color { progress > 1.1 ? .goalCoral : .goalGreen }

/// The calorie flame, used wherever calories appear.
struct FlameIcon: View {
    var body: some View {
        Image(systemName: "flame.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(
                LinearGradient(colors: [.yellow, .orange], startPoint: .bottom, endPoint: .top),
                .orange
            )
    }
}

private struct GoalBarTrack: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.08))
                Capsule()
                    .fill(goalColor(progress))
                    .frame(width: max(7, proxy.size.width * min(progress, 1)))
                    .opacity(progress > 0 ? 1 : 0)
            }
        }
        .frame(height: 7)
    }
}

/// A ring showing grams eaten against the goal, with the grams in the middle.
private struct MacroRing: View {
    let label: LocalizedStringKey
    let value: Double
    let goal: Double

    private var progress: Double { goal > 0 ? value / goal : 0 }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(.primary.opacity(0.08), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(progress, 1))
                    .stroke(goalColor(progress), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value.rounded0)
                    .font(.headline)
                    .monospacedDigit()
            }
            .frame(width: 68, height: 68)
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue("\(value.rounded0) of \(goal.rounded0) grams")
    }
}

/// A small ring showing today's calories against the goal.
struct CalorieDial: View {
    let value: Double
    let goal: Double

    private var progress: Double { goal > 0 ? value / goal : 0 }

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: 3.5)
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(goalColor(progress), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}
