import SwiftUI
import WidgetKit

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: TodaySnapshot
}

/// Reads what the app last saved. The app asks for a redraw whenever today's meals or goals
/// change; a second entry at midnight starts the new day at zero without opening the app.
struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        let saved = TodaySnapshot.load()
        // The gallery shows example numbers until something has been logged.
        completion(TodayEntry(date: .now, snapshot: context.isPreview && saved.meals == 0 ? .sample : saved))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date.now
        let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(24 * 60 * 60)
        let entries = [
            TodayEntry(date: now, snapshot: TodaySnapshot.load(at: now)),
            TodayEntry(date: midnight, snapshot: TodaySnapshot.load(at: midnight)),
        ]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}

struct TodayMacrosView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    var body: some View {
        switch family {
        case .systemMedium: MediumMacrosView(snapshot: entry.snapshot)
        case .accessoryCircular: CircularMacrosView(snapshot: entry.snapshot)
        case .accessoryRectangular: RectangularMacrosView(snapshot: entry.snapshot)
        case .accessoryInline: InlineMacrosView(snapshot: entry.snapshot)
        default: SmallMacrosView(snapshot: entry.snapshot)
        }
    }
}

struct TodayMacrosWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodaySnapshot.widgetKind, provider: TodayProvider()) { entry in
            TodayMacrosView(entry: entry)
                .containerBackground(WidgetPalette.background, for: .widget)
        }
        .configurationDisplayName("Today's macros")
        .description("Calories left and today's carbs, protein and fat.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct LeoWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayMacrosWidget()
    }
}

#Preview(as: .systemMedium) {
    TodayMacrosWidget()
} timeline: {
    TodayEntry(date: .now, snapshot: .sample)
}
