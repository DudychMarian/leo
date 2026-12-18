import SwiftUI
import SwiftData

/// Applies the Appearance setting to the whole app. It is set on the window rather than with
/// preferredColorScheme, so sheets that are already open (like Settings) switch straight away.
private struct AppearanceRoot: View {
    @AppStorage(PreferenceKeys.appearance) private var appearance = Appearance.system.rawValue

    var body: some View {
        RootView()
            .leoSymbols()
            .onChange(of: appearance, initial: true) { apply() }
            .appHaptics()
    }

    private func apply() {
        let style: UIUserInterfaceStyle = switch Appearance(rawValue: appearance) ?? .system {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                UIView.transition(with: window, duration: 0.25, options: .transitionCrossDissolve) {
                    window.overrideUserInterfaceStyle = style
                }
            }
        }
    }
}

@main
struct LeoApp: App {
    let container: ModelContainer

    init() {
        let inMemory = ProcessInfo.processInfo.arguments.contains("-inMemoryStore")
        do {
            let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
            container = try ModelContainer(for: Meal.self, SavedMeal.self, CustomFood.self, WeightEntry.self, configurations: configuration)
        } catch {
            fatalError("Could not open the journal store: \(error)")
        }
        #if DEBUG
        SampleData.seedIfRequested(in: container.mainContext)
        #endif
        SyncEngine.shared.container = container
    }

    var body: some Scene {
        WindowGroup {
            AppearanceRoot()
        }
        .modelContainer(container)
    }
}
