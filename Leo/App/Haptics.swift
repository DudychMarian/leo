import SwiftUI
import UIKit

/// The light tap you feel when pressing buttons and switches across Leo.
@MainActor
enum Haptics {
    private static let generator = UIImpactFeedbackGenerator(style: .light)

    static func tap() {
        generator.impactOccurred(intensity: 0.75)
        generator.prepare()
    }
}

/// Any button style, plus a light tap when the button fires.
/// Used as `.buttonStyle(.haptic(.plain))`, and as the app-wide default with `.haptic(.automatic)`.
struct HapticButtonStyle<Base: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let base: Base

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            Haptics.tap()
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(base)
    }
}

extension PrimitiveButtonStyle {
    static func haptic<Base: PrimitiveButtonStyle>(_ base: Base) -> HapticButtonStyle<Base> where Self == HapticButtonStyle<Base> {
        HapticButtonStyle(base: base)
    }
}

/// A standard switch with a light tap when it flips.
struct HapticSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: Binding(get: { configuration.isOn }, set: { on in
            Haptics.tap()
            configuration.isOn = on
        })) {
            configuration.label
        }
        .toggleStyle(.switch)
    }
}

extension View {
    /// Turns on haptics for every button and switch below this view that doesn't pick its own style.
    func appHaptics() -> some View {
        buttonStyle(.haptic(.automatic)).toggleStyle(HapticSwitchStyle())
    }
}
