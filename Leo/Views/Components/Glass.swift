import SwiftUI

extension View {
    /// Liquid Glass on iOS 26, a frosted material before that.
    @ViewBuilder
    func leoGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = true) -> some View {
        if #available(iOS 26, *) {
            glassEffect(glass(tint: tint, interactive: interactive), in: shape)
        } else {
            background {
                if let tint { shape.fill(tint) } else { shape.fill(.ultraThinMaterial) }
            }
            .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
        }
    }
}

@available(iOS 26, *)
private func glass(tint: Color?, interactive: Bool) -> Glass {
    var glass = Glass.regular
    if let tint { glass = glass.tint(tint) }
    return interactive ? glass.interactive() : glass
}
