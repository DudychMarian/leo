import SwiftUI
import SwiftData

struct RootView: View {
    @State private var estimates = EstimateCenter()
    @Environment(\.scenePhase) private var scenePhase
    private var account = AccountStore.shared

    /// Simulator test runs with sample data skip the sign-in screen.
    private var skipsSignIn: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-skipSignIn")
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if account.isSignedIn || skipsSignIn {
                JournalView()
                    .environment(estimates)
                    .modifier(HealthSync())
                    .transition(.opacity)
            } else {
                SignInView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut, value: account.isSignedIn)
        #if DEBUG
        // Simulator check of the widget designs; the journal underneath still publishes today's totals.
        .overlay {
            if ProcessInfo.processInfo.arguments.contains("-previewWidgets") { WidgetPreviewScreen() }
        }
        #endif
        // Send local changes a few seconds after they're saved.
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            SyncEngine.shared.requestSync()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            SyncEngine.shared.requestSync()
        }
        // Pick up changes from other devices whenever Leo comes to the front.
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task {
                await account.checkAppleCredential()
                await SyncEngine.shared.sync(pull: true)
            }
        }
    }
}

/// Keeps Apple Health in step with the journal whenever an entry or a Health setting changes.
private struct HealthSync: ViewModifier {
    @Query(sort: \Meal.date) private var meals: [Meal]
    @AppStorage(HealthKeys.enabled) private var enabled = false

    private var entries: [HealthService.Entry] {
        meals.filter(\.hasNutrition).map {
            HealthService.Entry(
                id: $0.id,
                date: $0.date,
                name: $0.title.isEmpty ? ($0.note.isEmpty ? $0.kind.title : $0.note) : $0.title,
                nutrition: $0.nutrition
            )
        }
    }

    private var signature: Int {
        var hasher = Hasher()
        hasher.combine(enabled)
        for entry in entries {
            hasher.combine(entry.id)
            hasher.combine(entry.date)
            hasher.combine(entry.name)
            hasher.combine(entry.nutrition)
        }
        return hasher.finalize()
    }

    func body(content: Content) -> some View {
        content.task(id: signature) {
            guard enabled else { return }
            // Wait for edits to settle so typing doesn't rewrite Health on every change.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await HealthService.sync(entries)
        }
    }
}

#if DEBUG
#Preview {
    RootView()
        .modelContainer(SampleData.previewContainer)
}
#endif
