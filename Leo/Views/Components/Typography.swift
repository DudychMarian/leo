import SwiftUI

/// Leo's type and icon rules, following Apple's Human Interface Guidelines:
/// - Text uses the system text styles so it follows the iPhone's text size setting.
/// - Display numbers that need a custom size still scale, relative to a text style.
/// - Icons are filled SF Symbols everywhere; outline is kept only for "not selected" states.
/// - Readable secondary text is at least Footnote (13 pt); Caption (12 pt) is the smallest.

private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

extension View {
    /// A fixed point size that still grows and shrinks with the iPhone's text size setting.
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default,
                    relativeTo style: Font.TextStyle? = nil) -> some View {
        let style = style ?? (size >= 28 ? .largeTitle : size >= 20 ? .title3 : .body)
        return modifier(ScaledFont(size: size, weight: weight, design: design, relativeTo: style))
    }

    /// Leo's single icon style: filled symbols.
    func leoSymbols() -> some View {
        symbolVariant(.fill)
    }
}
