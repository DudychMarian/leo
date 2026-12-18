import SwiftUI

/// Shown once before the first estimate: what leaves the device and who processes it.
/// App Review requires clear disclosure and consent before personal data goes to a third-party AI.
struct AIConsentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAgree: () -> Void
    var onDecline: () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "sparkles")
                        .scaledFont(44)
                        .foregroundStyle(.tint)
                    Text("Estimate calories with AI")
                        .font(.title.bold())
                    VStack(alignment: .leading, spacing: 14) {
                        Point(symbol: "arrow.up.doc", text: "When you finish a line, its text (and photo, if any) is sent to Leo's server.")
                        Point(symbol: "cpu", text: "The server passes them to Anthropic's Claude AI, which works out the foods, calories and macros.")
                        Point(symbol: "trash", text: "Leo's server doesn't store them. Anthropic may keep them briefly under its API data policy, and doesn't use them to train models.")
                        Point(symbol: "iphone", text: "Everything else in your journal stays on this phone.")
                    }
                    Text("You can turn this off any time in Settings. Estimates are approximate and not medical advice.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button {
                        onAgree()
                        dismiss()
                    } label: {
                        Text("Allow and estimate")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.haptic(.borderedProminent))
                    .controlSize(.large)
                    Button("Not now") { dismiss(); onDecline() }
                }
                .padding(24)
                .background(.bar)
            }
        }
        .presentationDetents([.large])
    }
}

private struct Point: View {
    let symbol: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 24)
            Text(text)
        }
    }
}
