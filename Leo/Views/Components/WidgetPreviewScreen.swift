#if DEBUG
import SwiftUI

/// Debug only (`-previewWidgets`): the widget designs at their iPhone sizes, using what the
/// app last saved for the widgets. Adding a real widget needs a long press, which the
/// Simulator doesn't do reliably.
struct WidgetPreviewScreen: View {
    @State private var snapshot = TodaySnapshot.load()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Home Screen").font(.headline)
                HStack(spacing: 20) {
                    tile(width: 170, height: 170) { SmallMacrosView(snapshot: snapshot) }
                    Spacer(minLength: 0)
                }
                tile(width: 364, height: 170) { MediumMacrosView(snapshot: snapshot) }

                Text("Lock Screen").font(.headline).padding(.top, 8)
                HStack(spacing: 14) {
                    lock(width: 76, height: 76) { CircularMacrosView(snapshot: snapshot) }
                    lock(width: 172, height: 76) { RectangularMacrosView(snapshot: snapshot) }
                }
                lock(width: 300, height: 30) { InlineMacrosView(snapshot: snapshot).font(.subheadline) }
            }
            .padding(20)
        }
        .background(Color(white: 0.45).gradient)
        .task {
            // Let the journal publish first, then show what the widgets would read.
            try? await Task.sleep(for: .seconds(1))
            snapshot = TodaySnapshot.load()
        }
    }

    private func tile<Content: View>(width: CGFloat, height: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(width: width, height: height)
            .background(WidgetPalette.background, in: .rect(cornerRadius: 22, style: .continuous))
    }

    private func lock<Content: View>(width: CGFloat, height: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(6)
            .frame(width: width, height: height)
            .foregroundStyle(.white)
            .background(.black.opacity(0.35), in: .rect(cornerRadius: 14, style: .continuous))
            .environment(\.colorScheme, .dark)
    }
}
#endif
