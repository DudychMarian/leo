import SwiftUI

/// Sits above the keyboard while you write: the day's calories, voice, camera, more ways to log, and hide keyboard.
struct ComposerBar: View {
    let total: Nutrition
    let isListening: Bool
    let onGoals: () -> Void
    let onMic: () -> Void
    let onCamera: () -> Void
    let onBarcode: () -> Void
    let onLibrary: () -> Void
    let onFullEntry: () -> Void
    let onBuildMeal: () -> Void
    let onHideKeyboard: () -> Void


    var body: some View {
        HStack(spacing: 10) {
            Button(action: onGoals) {
                HStack(spacing: 6) {
                    FlameIcon()
                    Text(total.calories.rounded0)
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .leoGlass(in: .capsule)
            }
            .buttonStyle(.haptic(.plain))
            .accessibilityLabel("\(total.calories.rounded0) calories today")
            .accessibilityHint("Opens your goals")

            CircleButton(
                title: isListening ? "Stop dictation" : "Dictate",
                systemImage: isListening ? "waveform" : "mic.fill",
                tint: isListening ? .white : .accentColor,
                fill: isListening ? Color.accentColor : nil,
                action: onMic
            )
            .symbolEffect(.variableColor.iterative, isActive: isListening)

            Menu {
                Button("Take Photo", systemImage: "camera", action: onCamera)
                Button("Choose from Library", systemImage: "photo.on.rectangle", action: onLibrary)
                Button("Scan Barcode", systemImage: "barcode.viewfinder", action: onBarcode)
            } label: {
                CircleLabel(systemImage: "camera.fill", tint: .macroCarbs)
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Photo or barcode")

            Menu {
                Button(action: onBuildMeal) {
                    Label("Build a Meal", systemImage: "fork.knife")
                    Text("Add ingredients, save as one line")
                }
                Button(action: onFullEntry) {
                    Label("Detailed Entry", systemImage: "square.and.pencil")
                    Text("Photo, barcode and every detail")
                }
            } label: {
                CircleLabel(systemImage: "plus", tint: .macroFat)
            }
            .menuOrder(.fixed)
            .accessibilityLabel("More ways to log")

            CircleButton(title: "Hide keyboard", systemImage: "keyboard.chevron.compact.down", tint: .primary, action: onHideKeyboard)
        }
    }
}

/// Sits above the keyboard once there's something typed: a past entry to reuse, voice, and Done.
struct TypingBar: View {
    let suggestion: Meal?
    let isListening: Bool
    let onSuggestion: (Meal) -> Void
    let onMic: () -> Void
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let suggestion {
                Button { onSuggestion(suggestion) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .scaledFont(17, weight: .medium)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(suggestion.note)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text("\(suggestion.nutrition.calories.rounded0) kcal")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .leoGlass(in: .capsule)
                }
                .buttonStyle(.haptic(.plain))
                .accessibilityLabel("Log \(suggestion.note) again, \(suggestion.nutrition.calories.rounded0) calories")
                .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .leading)))
            } else {
                Spacer(minLength: 0)
            }

            CircleButton(
                title: isListening ? "Stop dictation" : "Dictate",
                systemImage: isListening ? "waveform" : "mic.fill",
                tint: isListening ? .white : .accentColor,
                fill: isListening ? Color.accentColor : nil,
                action: onMic
            )

            Button(action: onDone) {
                Label("Done", systemImage: "checkmark")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .leoGlass(in: .capsule, tint: .accentColor)
            }
            .buttonStyle(.haptic(.plain))
        }
        .animation(.snappy, value: suggestion?.id)
    }
}

private struct CircleButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color
    var fill: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CircleLabel(systemImage: systemImage, tint: tint, fill: fill)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityLabel(Text(title))
    }
}

private struct CircleLabel: View {
    let systemImage: String
    var tint: Color
    var fill: Color? = nil

    var body: some View {
        Image(systemName: systemImage)
            .scaledFont(16, weight: .semibold)
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .leoGlass(in: .circle, tint: fill)
    }
}

