import Charts
import SwiftUI

/// One look for every chart in Leo: smooth lines over a soft brand-colour fill,
/// rounded gradient bars, quiet dashed grid lines and a green goal pill.
enum LeoChart {
    /// Fill under a line: the line's colour fading to nothing.
    static func area(_ color: Color = .accentColor) -> LinearGradient {
        LinearGradient(colors: [color.opacity(0.28), color.opacity(0.08), color.opacity(0)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// A line that deepens towards its newest point.
    static func line(_ color: Color = .accentColor) -> LinearGradient {
        LinearGradient(colors: [color.opacity(0.55), color], startPoint: .leading, endPoint: .trailing)
    }

    /// A bar that is brightest at its top.
    static func bar(_ color: Color) -> LinearGradient {
        LinearGradient(colors: [color, color.opacity(0.55)], startPoint: .top, endPoint: .bottom)
    }

    static let lineStroke = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
    static let goalStroke = StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [3, 4])
    static let grid = Color.primary.opacity(0.07)

    /// Quiet dashed horizontal grid lines with small labels; no vertical lines.
    static func yAxis(count: Int = 3, position: AxisMarkPosition = .trailing) -> some AxisContent {
        AxisMarks(position: position, values: .automatic(desiredCount: count)) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 4])).foregroundStyle(grid)
            AxisValueLabel().font(.caption2.weight(.medium)).foregroundStyle(Color.secondary)
        }
    }
}

/// "Goal 2,000" in a small green capsule, for the end of a goal line.
struct ChartGoalPill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Color.goalGreen)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.goalGreen.opacity(0.14), in: .capsule)
    }
}

/// The marker on a line's newest or selected point: a dot with a soft halo.
struct ChartGlowDot: View {
    var color: Color = .accentColor
    var size: CGFloat = 10

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Color.leoCard, lineWidth: 2))
            .background(Circle().fill(color.opacity(0.22)).frame(width: size * 2.6, height: size * 2.6))
            .shadow(color: color.opacity(0.35), radius: 4, y: 1)
    }
}

/// A floating label for a picked point or bar.
struct ChartBubble<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) { content }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.leoCard, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
            .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
    }
}

/// Puts a bubble at the top of a chart's overlay, centred over `x` but kept inside the chart.
/// Living in the overlay keeps it above every line, bar and goal line, so it stays fully solid.
struct ChartBubbleLayer<Content: View>: View {
    let x: CGFloat
    let width: CGFloat
    @ViewBuilder var content: Content
    @State private var size: CGSize = .zero

    var body: some View {
        content
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .position(x: min(max(x, size.width / 2), max(width - size.width / 2, size.width / 2)),
                      y: size.height / 2 - 14)
            .allowsHitTesting(false)
            .transition(.scale(scale: 0.85, anchor: .bottom).combined(with: .opacity))
    }
}

extension View {
    /// Draws a chart in from left to right when it appears, and again when `trigger` changes.
    func chartReveal<T: Equatable>(_ trigger: T) -> some View {
        modifier(ChartReveal(trigger: trigger))
    }
}

private struct ChartReveal<T: Equatable>: ViewModifier {
    let trigger: T
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .mask(alignment: .leading) {
                GeometryReader { geo in
                    // Extra room on every side, so halos and labels at the edges aren't clipped.
                    Rectangle()
                        .frame(width: (geo.size.width + 40) * progress, height: geo.size.height + 80)
                        .offset(x: -20, y: -40)
                }
            }
            .onAppear { reveal() }
            .onChange(of: trigger) { progress = 0; reveal() }
    }

    private func reveal() {
        if reduceMotion { progress = 1; return }
        withAnimation(.easeOut(duration: 0.9).delay(0.05)) { progress = 1 }
    }
}
