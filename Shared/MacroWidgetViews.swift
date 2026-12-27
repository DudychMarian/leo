import SwiftUI
import UIKit

/// Leo's colours for the widgets (the app's own palette, light and dark).
nonisolated enum WidgetPalette {
    static let accent = dynamic(light: (0.184, 0.004, 1.0), dark: (0.490, 0.420, 1.0))
    static let carbs = Color(red: 0.93, green: 0.29, blue: 0.47)
    static let protein = Color(red: 0.96, green: 0.68, blue: 0.10)
    static let fat = Color(red: 0.72, green: 0.30, blue: 0.93)
    static let onTrack = Color(red: 0.20, green: 0.78, blue: 0.35)
    static let over = Color(red: 0.93, green: 0.29, blue: 0.47)
    static let background = dynamic(light: (0.984, 0.965, 0.937), dark: (0.110, 0.102, 0.122))
    static let track = Color.primary.opacity(0.08)

    private static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(UIColor { @Sendable traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

private func grams(_ value: Double) -> String { Int(value.rounded()).formatted() }

/// Calories eaten against the goal, with what's left in the middle.
struct CalorieRing: View {
    let snapshot: TodaySnapshot
    var lineWidth: CGFloat = 9
    var numberSize: CGFloat = 18

    private var isOver: Bool { snapshot.caloriesLeft < 0 }

    var body: some View {
        ZStack {
            Circle().stroke(WidgetPalette.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(snapshot.calorieProgress, 1))
                .stroke(isOver ? WidgetPalette.over : WidgetPalette.onTrack,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -1) {
                Text(Int(abs(snapshot.caloriesLeft).rounded()).formatted())
                    .font(.system(size: numberSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(isOver ? "over" : "left")
                    .font(.system(size: numberSize * 0.6, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(lineWidth + 2)
        }
    }
}

/// A coloured letter and a number, like the journal's bottom bar: "C 128".
struct MacroValue: View {
    let letter: String
    let value: Double
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            Text(letter).font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(color)
            Text(grams(value)).font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
        }
    }
}

/// One macro with its progress bar: "Carbs  128 / 220 g".
struct MacroBarRow: View {
    let title: String
    let value: Double
    let goal: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer(minLength: 4)
                Text("\(grams(value)) / \(grams(goal)) g")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(WidgetPalette.track)
                    Capsule().fill(color)
                        .frame(width: max(6, proxy.size.width * min(goal > 0 ? value / goal : 0, 1)))
                        .opacity(value > 0 ? 1 : 0)
                }
            }
            .frame(height: 6)
        }
    }
}

private struct TodayLabel: View {
    var body: some View {
        Text("Today")
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(WidgetPalette.accent)
    }
}

// MARK: Home Screen

struct SmallMacrosView: View {
    let snapshot: TodaySnapshot

    var body: some View {
        VStack(spacing: 10) {
            CalorieRing(snapshot: snapshot, lineWidth: 10, numberSize: 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                MacroValue(letter: "C", value: snapshot.carbs, color: WidgetPalette.carbs)
                Spacer(minLength: 2)
                MacroValue(letter: "P", value: snapshot.protein, color: WidgetPalette.protein)
                Spacer(minLength: 2)
                MacroValue(letter: "F", value: snapshot.fat, color: WidgetPalette.fat)
            }
        }
    }
}

struct MediumMacrosView: View {
    let snapshot: TodaySnapshot

    var body: some View {
        HStack(spacing: 18) {
            CalorieRing(snapshot: snapshot, lineWidth: 11, numberSize: 22)
                .frame(width: 112, height: 112)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    TodayLabel()
                    Spacer(minLength: 4)
                    Text("\(Int(snapshot.calories.rounded()).formatted()) / \(Int(snapshot.calorieGoal).formatted()) kcal")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                MacroBarRow(title: "Carbs", value: snapshot.carbs, goal: snapshot.carbsGoal, color: WidgetPalette.carbs)
                MacroBarRow(title: "Protein", value: snapshot.protein, goal: snapshot.proteinGoal, color: WidgetPalette.protein)
                MacroBarRow(title: "Fat", value: snapshot.fat, goal: snapshot.fatGoal, color: WidgetPalette.fat)
            }
        }
    }
}

// MARK: Lock Screen

struct CircularMacrosView: View {
    let snapshot: TodaySnapshot

    var body: some View {
        Gauge(value: min(max(snapshot.calorieProgress, 0), 1)) {
            Text("kcal")
        } currentValueLabel: {
            Text(Int(abs(snapshot.caloriesLeft).rounded()).formatted())
                .font(.system(.body, design: .rounded).weight(.semibold))
                .minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircular)
    }
}

struct RectangularMacrosView: View {
    let snapshot: TodaySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot.caloriesLeft >= 0
                 ? "\(Int(snapshot.caloriesLeft.rounded()).formatted()) kcal left"
                 : "\(Int((-snapshot.caloriesLeft).rounded()).formatted()) kcal over")
                .font(.system(.headline, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("C \(grams(snapshot.carbs))  P \(grams(snapshot.protein))  F \(grams(snapshot.fat))")
                .font(.system(.caption, design: .rounded).weight(.medium))
                .monospacedDigit()
            ProgressView(value: min(max(snapshot.calorieProgress, 0), 1))
                .tint(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InlineMacrosView: View {
    let snapshot: TodaySnapshot

    var body: some View {
        Text("\(Int(snapshot.calories.rounded()).formatted()) kcal · C\(grams(snapshot.carbs)) P\(grams(snapshot.protein)) F\(grams(snapshot.fat))")
    }
}
