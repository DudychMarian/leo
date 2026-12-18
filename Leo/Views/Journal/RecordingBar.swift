import SwiftUI

/// Shown while dictating: a live waveform, ✓ to keep the words, ✕ to throw them away.
struct RecordingBar: View {
    let levels: [Float]
    /// What's been heard so far; it only goes into the line when Keep is tapped.
    let transcript: String
    let isListening: Bool
    let onKeep: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !transcript.isEmpty {
                Text(transcript)
                    .font(.callout)
                    .lineLimit(4)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .leoGlass(in: .rect(cornerRadius: 22, style: .continuous), interactive: false)
                    .contentTransition(.opacity)
                    .animation(.snappy, value: transcript)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityLabel("Heard: \(transcript)")
            }
            HStack(spacing: 12) {
                Group {
                    if isListening {
                        Waveform(levels: levels)
                            .accessibilityLabel("Listening")
                    } else {
                        Text(transcript.isEmpty ? "Didn't catch that" : "Tap ✓ to add")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 22)
                .leoGlass(in: .capsule, interactive: false)

                roundButton("Keep", systemImage: "checkmark", tint: .goalGreen, action: onKeep)
                    .disabled(transcript.isEmpty && !isListening)
                roundButton("Cancel", systemImage: "xmark", tint: .goalCoral, action: onCancel)
            }
        }
        .animation(.snappy, value: transcript.isEmpty)
    }

    private func roundButton(_ title: LocalizedStringKey, systemImage: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .scaledFont(16, weight: .semibold)
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .leoGlass(in: .circle)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityLabel(Text(title))
    }
}

/// Newest sound on the right, sliding left. Quiet moments are dots; speech grows into bars.
/// Drawn from the right edge, so it only ever fills the space it's given.
private struct Waveform: View {
    let levels: [Float]
    private let barWidth: CGFloat = 3
    private let gap: CGFloat = 3

    var body: some View {
        Canvas { context, size in
            var x = size.width - barWidth
            for level in levels.reversed() {
                guard x >= 0 else { break }
                let height = height(for: level, max: size.height)
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: barWidth, height: height)
                context.fill(Capsule().path(in: rect), with: .foreground)
                x -= barWidth + gap
            }
        }
        .foregroundStyle(.primary.opacity(0.75))
        .frame(height: 20)
    }

    private func height(for level: Float, max: CGFloat) -> CGFloat {
        // Levels arrive already scaled to the room (see Dictation), so quiet is a dot and speech a bar.
        return barWidth + CGFloat(level) * (max - barWidth)
    }
}
