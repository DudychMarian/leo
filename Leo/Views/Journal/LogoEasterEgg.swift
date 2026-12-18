import SwiftUI

/// Easter egg: tap the Leo logo and a paw pops onto the screen somewhere random.
struct CatSticker: Identifiable, Equatable {
    let id = UUID()
    /// Position as a share of the screen (0...1), so it works at any size.
    let x: Double
    let y: Double
    let angle: Double
    let size: Double

    static func random() -> CatSticker {
        CatSticker(x: .random(in: 0.18...0.82), y: .random(in: 0.16...0.78),
                   angle: .random(in: -30...30), size: .random(in: 56...96))
    }
}

/// The logo pushes in while held, like a real button.
struct LogoPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .rotationEffect(.degrees(configuration.isPressed ? -6 : 0))
            .animation(.spring(response: 0.25, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// Shows the stickers above everything; never blocks taps.
struct StickerLayer: View {
    let stickers: [CatSticker]

    var body: some View {
        GeometryReader { geo in
            ForEach(stickers) { sticker in
                StickerView(sticker: sticker)
                    .position(x: geo.size.width * sticker.x, y: geo.size.height * sticker.y)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One sticker: slaps on with a bounce, wobbles, floats up a little, then peels away.
private struct StickerView: View {
    let sticker: CatSticker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: Phase = .hidden

    enum Phase { case hidden, shown, leaving }

    var body: some View {
        DieCutSticker()
            .frame(width: sticker.size, height: sticker.size)
            .scaleEffect(scale)
            .rotationEffect(.degrees(angle))
            .offset(y: phase == .leaving && !reduceMotion ? -40 : 0)
            .opacity(phase == .shown ? 1 : 0)
            .task {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.55)) {
                    phase = .shown
                }
                try? await Task.sleep(for: .seconds(1.4))
                withAnimation(.easeIn(duration: 0.45)) { phase = .leaving }
            }
    }

    private var scale: Double {
        guard !reduceMotion else { return 1 }
        switch phase {
        case .hidden: return 0.2
        case .shown: return 1
        case .leaving: return 0.6
        }
    }

    private var angle: Double {
        guard !reduceMotion else { return sticker.angle }
        switch phase {
        case .hidden: return sticker.angle - 50
        case .shown: return sticker.angle
        case .leaving: return sticker.angle + 25
        }
    }
}

/// The paw from the streak counter, in the accent colour with a soft glow.
private struct DieCutSticker: View {
    var body: some View {
        Image(systemName: "pawprint.fill")
            .resizable()
            .scaledToFit()
            .foregroundStyle(Color.accentColor)
            .shadow(color: Color.accentColor.opacity(0.35), radius: 10, y: 4)
    }
}
