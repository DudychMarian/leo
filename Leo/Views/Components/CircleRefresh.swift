import SwiftUI

extension View {
    /// Pull to refresh with Leo's own indicator: a ring that draws itself as you pull,
    /// pops when it is ready, then spins until `action` finishes. Put it on a ScrollView.
    func circleRefreshable(_ action: @escaping () async -> Void) -> some View {
        modifier(CircleRefresh(action: action))
    }
}

private struct CircleRefresh: ViewModifier {
    let action: () async -> Void

    /// How far to pull before letting go refreshes.
    private static let threshold: CGFloat = 72
    /// The gap the content keeps open above it while refreshing.
    private static let restHeight: CGFloat = 60
    /// Even a quick refresh shows the spin for this long, so it never just flickers.
    private static var minimumSpin: Duration {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-slowRefresh") { return .seconds(6) }
        #endif
        return .milliseconds(900)
    }

    @State private var pull: CGFloat = 0
    @State private var isArmed = false
    @State private var isRefreshing = false

    func body(content: Content) -> some View {
        content
            .contentMargins(.top, isRefreshing ? Self.restHeight : 0, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
            } action: { _, newPull in
                pull = newPull
                if !isRefreshing, newPull >= Self.threshold, !isArmed { isArmed = true }
            }
            .onScrollPhaseChange { _, phase in
                // The finger has lifted: refresh if it was pulled far enough.
                guard phase != .interacting else { return }
                if isArmed && !isRefreshing { start() } else if !isRefreshing { isArmed = false }
            }
            .overlay(alignment: .top) {
                let visibleHeight = isRefreshing ? Self.restHeight : min(pull, Self.threshold + 12)
                RefreshCircle(
                    progress: isRefreshing ? 1 : min(1, pull / Self.threshold),
                    isArmed: isArmed,
                    isSpinning: isRefreshing
                )
                .frame(height: max(visibleHeight, 1))
                .opacity(isRefreshing ? 1 : min(1, Double(pull - 8) / 28))
                .allowsHitTesting(false)
                .accessibilityHidden(!isRefreshing)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: isArmed) { _, armed in armed }
            .sensoryFeedback(.success, trigger: isRefreshing) { was, now in was && !now }
    }

    private func start() {
        withAnimation(.spring(duration: 0.45, bounce: 0.25)) { isRefreshing = true }
        Task { @MainActor in
            let started = ContinuousClock.now
            await action()
            try? await Task.sleep(until: started + Self.minimumSpin)
            withAnimation(.smooth(duration: 0.4)) {
                isRefreshing = false
                isArmed = false
            }
        }
    }
}

/// The ring: drawn by the pull, full and a little bigger when ready, an endless spinning arc while refreshing.
private struct RefreshCircle: View {
    let progress: CGFloat
    let isArmed: Bool
    let isSpinning: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !isSpinning)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let arc = isSpinning ? 0.42 + 0.22 * sin(t * 2.6) : progress
            let angle: Double = isSpinning
                ? (reduceMotion ? t * 180 : t * 400).truncatingRemainder(dividingBy: 360)
                : -90 + Double(progress) * 200

            ZStack {
                Circle()
                    .stroke(Color.accentColor.opacity(0.16), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: arc)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(angle))
            }
            .frame(width: 24, height: 24)
            .scaleEffect(isArmed || isSpinning ? 1.0 : 0.82 + 0.18 * progress)
            .animation(.spring(duration: 0.35, bounce: 0.5), value: isArmed)
        }
        .accessibilityLabel("Refreshing")
    }
}
