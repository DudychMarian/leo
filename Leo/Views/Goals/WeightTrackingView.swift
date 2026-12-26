import SwiftUI
import SwiftData
import Charts
import PhotosUI

/// Current weight, history chart, statistics, goal, Apple Health and every weigh-in.
struct WeightTrackingView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.date, order: .reverse) private var entries: [WeightEntry]
    @AppStorage(ProfileKeys.targetWeight) private var targetWeight = 0.0
    @AppStorage(ProfileKeys.weightUnit) private var unitRaw = WeightUnit.kg.rawValue
    @AppStorage(HealthKeys.readWeight) private var readHealth = false
    @AppStorage(HealthKeys.writeWeight) private var writeHealth = false

    enum Span: String, CaseIterable, Identifiable {
        case month = "30d", quarter = "90d", year = "1y", all = "All"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .month: 30
            case .quarter: 90
            case .year: 365
            case .all: nil
            }
        }
    }

    @State private var span = Span.quarter
    /// The weigh-in under your finger while you hold and slide across the chart.
    @State private var scrubbed: WeightEntry?
    @State private var editing: WeightEntry?
    @State private var isLogging = false
    @Environment(\.dismiss) private var dismiss

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }
    private var latest: WeightEntry? { entries.first }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    sectionTitle("History")
                    historyCard
                    sectionTitle("Statistics")
                    statisticsCard
                    if targetWeight > 0 {
                        sectionTitle("Goal")
                        goalCard
                    }
                    if HealthService.isAvailable {
                        sectionTitle("Apple Health")
                        healthCard
                    }
                    sectionTitle("All Entries")
                    entriesCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 110)
            }
            .background(PageBackground())

            Button { isLogging = true } label: {
                Label("Log Weight", systemImage: "plus")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(GoalStyle.violet, in: .capsule)
                    .shadow(color: Color(red: 0.55, green: 0.25, blue: 0.95).opacity(0.35), radius: 14, y: 6)
            }
            .buttonStyle(.haptic(.plain))
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .navigationTitle("Weight Tracking")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
                    .fontWeight(.medium)
                    .tint(.accentColor)
            }
        }
        .sheet(item: $editing) { entry in
            WeightEntryEditor(entry: entry)
        }
        .sheet(isPresented: $isLogging) {
            WeightEntryEditor(entry: nil)
        }
        .task { await HealthWeights.importNew(into: context) }
        .refreshable { await HealthWeights.importNew(into: context) }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: "scalemass.fill")
                .scaledFont(17)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(LinearGradient(colors: [Color(red: 0.47, green: 0.22, blue: 0.98), Color(red: 0.66, green: 0.30, blue: 0.93)],
                                           startPoint: .top, endPoint: .bottom),
                            in: .rect(cornerRadius: 10, style: .continuous))
            Text(latest.map { unit.format($0.kilograms) } ?? String(localized: "No weigh-ins yet"))
                .scaledFont(latest == nil ? 24 : 34, weight: .bold, relativeTo: .largeTitle)
                .monospacedDigit()
            if let latest {
                Text("Last updated \(latest.date.formatted(date: .abbreviated, time: .omitted))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    // MARK: History

    private var shown: [WeightEntry] {
        guard let days = span.days, let start = Calendar.current.date(byAdding: .day, value: -days, to: .now) else {
            return entries.reversed()
        }
        return entries.filter { $0.date >= start }.reversed()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Span.allCases) { option in
                    Button(option.rawValue) { withAnimation(.snappy) { span = option } }
                        .font(.subheadline.weight(span == option ? .semibold : .regular))
                        .foregroundStyle(span == option ? .white : .secondary)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44)
                        .frame(height: 28)
                        .background(span == option ? Color.accentColor : Color.primary.opacity(0.06), in: .rect(cornerRadius: 8, style: .continuous))
                        .buttonStyle(.haptic(.plain))
                }
            }
            if shown.isEmpty {
                Text("No weigh-ins in this period.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                chart
            }
        }
        .goalCard()
    }

    private var chart: some View {
        let values = shown.map { unit.value($0.kilograms) } + (targetWeight > 0 ? [unit.value(targetWeight)] : [])
        let low = ((values.min() ?? 0) - 2).rounded(.down), high = ((values.max() ?? 1) + 1).rounded(.up)
        return Chart {
            ForEach(shown) { entry in
                AreaMark(x: .value("Date", entry.date),
                         yStart: .value("Base", low),
                         yEnd: .value("Weight", unit.value(entry.kilograms)))
                    .foregroundStyle(LeoChart.area())
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("Date", entry.date), y: .value("Weight", unit.value(entry.kilograms)))
                    .foregroundStyle(LeoChart.line())
                    .lineStyle(LeoChart.lineStroke)
                    .interpolationMethod(.catmullRom)
                    .opacity(scrubbed == nil ? 1 : 0.55)
            }
            if scrubbed == nil, let last = shown.last {
                PointMark(x: .value("Date", last.date), y: .value("Weight", unit.value(last.kilograms)))
                    .symbol { ChartGlowDot() }
            }
            if let scrubbed {
                RuleMark(x: .value("Selected", scrubbed.date))
                    .foregroundStyle(Color.accentColor.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                PointMark(x: .value("Date", scrubbed.date), y: .value("Weight", unit.value(scrubbed.kilograms)))
                    .symbol { ChartGlowDot(size: 12) }
            }
            if targetWeight > 0 {
                RuleMark(y: .value("Goal", unit.value(targetWeight)))
                    .foregroundStyle(Color.goalGreen.opacity(0.9))
                    .lineStyle(LeoChart.goalStroke)
                    .annotation(position: .top, alignment: .trailing, spacing: 4) {
                        ChartGoalPill(text: "Goal \(unit.format(targetWeight))")
                    }
            }
        }
        .chartYScale(domain: low...high)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.secondary)
            }
        }
        .chartYAxis { LeoChart.yAxis(count: 5, position: .leading) }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(.rect)
                    // Hold first, then slide: a plain swipe still scrolls the page.
                    .gesture(
                        LongPressGesture(minimumDuration: 0.25)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { value in
                                switch value {
                                case .second(true, let drag?):
                                    scrub(to: drag.location.x, proxy: proxy, geo: geo)
                                default:
                                    break
                                }
                            }
                            .onEnded { _ in withAnimation(.snappy(duration: 0.2)) { scrubbed = nil } }
                    )
                if let scrubbed, let frame = proxy.plotFrame.map({ geo[$0] }),
                   let px = proxy.position(forX: scrubbed.date) {
                    ChartBubbleLayer(x: frame.minX + px, width: geo.size.width) {
                        scrubBubble(scrubbed)
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: scrubbed?.id)
        #if DEBUG
        // Screenshot aid: open with the first weigh-in already selected.
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-previewWeightScrub") { scrubbed = shown.first } }
        #endif
        .chartReveal(span)
        .frame(height: 200)
        .accessibilityLabel("Weight history")
    }

    /// Snaps to the weigh-in nearest the finger.
    private func scrub(to x: CGFloat, proxy: ChartProxy, geo: GeometryProxy) {
        guard let plot = proxy.plotFrame else { return }
        let plotX = x - geo[plot].minX
        guard let date: Date = proxy.value(atX: plotX) else { return }
        let nearest = shown.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        if nearest?.id != scrubbed?.id { scrubbed = nearest }
    }

    private func scrubBubble(_ entry: WeightEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(unit.format(entry.kilograms))
                .font(.headline)
                .monospacedDigit()
            if entry.isFromHealth {
                Label("Apple Health", systemImage: "heart.fill")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.pink)
            } else {
                Label("Logged in Leo", systemImage: "pencil")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.leoCard, in: .rect(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
        .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    // MARK: Statistics

    private func change(days: Int) -> Double? {
        guard let latest, let start = Calendar.current.date(byAdding: .day, value: -days, to: latest.date) else { return nil }
        // The last weigh-in on or before the start, or else the first one in the period.
        let before = entries.first { $0.date <= start } ?? entries.last { $0.date > start && $0.id != latest.id }
        guard let before, before.id != latest.id else { return nil }
        return latest.kilograms - before.kilograms
    }

    private var statisticsCard: some View {
        VStack(spacing: 0) {
            statRow("30-Day Change", change(days: 30))
            Divider().padding(.leading, 18)
            statRow("90-Day Change", change(days: 90))
            Divider().padding(.leading, 18)
            plainRow("Lowest", entries.map(\.kilograms).min(), color: .green)
            Divider().padding(.leading, 18)
            plainRow("Highest", entries.map(\.kilograms).max(), color: Color(red: 1, green: 0.42, blue: 0.24))
        }
        .goalCard(padding: 0)
    }

    private func statRow(_ title: LocalizedStringKey, _ value: Double?) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let value {
                // Up is good when gaining; down is good otherwise.
                let isGood = (UserDefaults.standard.string(forKey: ProfileKeys.direction) == WeightDirection.gain.rawValue) ? value >= 0 : value <= 0
                Text(unit.format(value, signed: true)).font(.callout.weight(.medium)).foregroundStyle(isGood ? Color.green : .orange).monospacedDigit()
            } else {
                Text("—").foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 50)
    }

    private func plainRow(_ title: LocalizedStringKey, _ value: Double?, color: Color) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.map { unit.format($0) } ?? "—").font(.callout.weight(.medium)).foregroundStyle(value == nil ? .secondary : color).monospacedDigit()
        }
        .padding(.horizontal, 18)
        .frame(height: 50)
    }

    // MARK: Goal

    private var goalCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "target").font(.title3).foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 1) {
                Text("Target: \(unit.format(targetWeight))").font(.body)
                if let latest {
                    let left = targetWeight - latest.kilograms
                    Text(abs(left) < 0.1 ? String(localized: "You're there") : String(localized: "\(unit.format(left, signed: true)) to go"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(height: 62)
        .goalCard(padding: 0)
    }

    // MARK: Apple Health

    private var healthCard: some View {
        VStack(spacing: 0) {
            Toggle(isOn: Binding(get: { readHealth }, set: { on in
                readHealth = on
                guard on else { return }
                Task {
                    await HealthWeights.requestAccess(read: true, write: writeHealth)
                    await HealthWeights.importNew(into: context)
                }
            })) {
                Label { Text("Read weight from Health") } icon: { Image(systemName: "heart.fill").foregroundStyle(.red) }
            }
            .padding(.horizontal, 18)
            .frame(height: 58)
            Divider().padding(.leading, 18)
            Toggle(isOn: Binding(get: { writeHealth }, set: { on in
                writeHealth = on
                guard on else { return }
                Task {
                    await HealthWeights.requestAccess(read: readHealth, write: true)
                    for entry in entries where !entry.isFromHealth { await HealthWeights.save(entry) }
                }
            })) {
                Label { Text("Write weight to Health") } icon: { Image(systemName: "heart.fill").foregroundStyle(.red) }
            }
            .padding(.horizontal, 18)
            .frame(height: 58)
        }
        .tint(.green)
        .toggleStyle(HapticSwitchStyle())
        .goalCard(padding: 0)
    }

    // MARK: Entries

    private var entriesCard: some View {
        VStack(spacing: 0) {
            if entries.isEmpty {
                Text("Log your first weigh-in to start your history.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(entries) { entry in
                Button { editing = entry } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(entry.date, format: .dateTime.day().month(.abbreviated).year()).font(.body.weight(.semibold))
                                Text("at \(entry.date.formatted(date: .omitted, time: .shortened))").font(.footnote).foregroundStyle(.tertiary)
                            }
                            HStack(spacing: 8) {
                                Text(unit.format(entry.kilograms)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                                if entry.isFromHealth {
                                    HStack(spacing: 3) {
                                        Image(systemName: "heart.fill").scaledFont(8)
                                        Text("Apple Health")
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color(red: 0.93, green: 0.25, blue: 0.38))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(red: 0.93, green: 0.25, blue: 0.38).opacity(0.12), in: .rect(cornerRadius: 4))
                                }
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .contentShape(.rect)
                }
                .buttonStyle(.haptic(.plain))
                if entry.id != entries.last?.id {
                    Divider().padding(.leading, 18)
                }
            }
        }
        .goalCard(padding: 0)
    }

    private func sectionTitle(_ text: LocalizedStringKey) -> some View {
        GoalStyle.section(text).padding(.top, 4)
    }
}

// MARK: - Log or edit one weigh-in

struct WeightEntryEditor: View {
    let entry: WeightEntry?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @AppStorage(ProfileKeys.weightUnit) private var unitRaw = WeightUnit.kg.rawValue

    @State private var date: Date
    @State private var kilograms: Double
    @State private var note: String
    @State private var isPickingDate = false
    @State private var isConfirmingDelete = false
    /// The weigh-in's id, made up front so photos can be added before saving.
    @State private var photoID: UUID
    @State private var photos: [URL] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var addedPhotos = false

    init(entry: WeightEntry?) {
        self.entry = entry
        _date = State(initialValue: entry?.date ?? .now)
        _kilograms = State(initialValue: entry?.kilograms ?? 0)
        _note = State(initialValue: entry?.note ?? "")
        _photoID = State(initialValue: entry?.id ?? UUID())
    }

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    label("Date")
                    Button { withAnimation(.snappy) { isPickingDate.toggle() } } label: {
                        HStack {
                            Text(date, format: .dateTime.day().month(.wide).year())
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(isPickingDate ? 90 : 0))
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .contentShape(.rect)
                        .goalCard(padding: 0)
                    }
                    .buttonStyle(.haptic(.plain))
                    if isPickingDate {
                        DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                            .datePickerStyle(.graphical)
                            .goalCard(padding: 10)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(unit.value(kilograms).formatted(.number.precision(.fractionLength(1))))
                            .scaledFont(56, weight: .bold)
                            .monospacedDigit()
                            .contentTransition(.numericText(value: kilograms))
                        Text(unit == .kg ? "kg" : "lbs").scaledFont(20, weight: .semibold).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
                    WeightRuler(kilograms: $kilograms, unit: unit)
                        .padding(.horizontal, -20)

                    unitSwitch
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)

                    label("Notes")
                    TextField("", text: $note, axis: .vertical)
                        .lineLimit(4...8)
                        .frame(minHeight: 84, alignment: .topLeading)
                        .padding(16)
                        .goalCard(padding: 0)

                    label("Progress Photos (optional)").padding(.top, 8)
                    if !photos.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(photos, id: \.self) { url in
                                    AsyncImage(url: url) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: { Color.primary.opacity(0.06) }
                                        .frame(width: 84, height: 112)
                                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                                        .contextMenu {
                                            Button("Delete Photo", systemImage: "trash", role: .destructive) {
                                                ProgressPhotos.remove(url)
                                                photos = ProgressPhotos.files(for: photoID)
                                            }
                                        }
                                }
                            }
                        }
                    }
                    PhotosPicker(selection: $picked, maxSelectionCount: 6, matching: .images) {
                        AddPhotosRow()
                    }
                    .buttonStyle(.haptic(.plain))

                    if let entry, entry.isFromHealth {
                        Label("From Apple Health. Changes here stay in Leo.", systemImage: "heart.fill")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Button(action: save) {
                        Text(entry == nil ? "Save Weight" : "Save Changes")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(kilograms > 20 ? Color.accentColor : Color.accentColor.mix(with: .white, by: 0.68), in: .capsule)
                    }
                    .buttonStyle(.haptic(.plain))
                    .disabled(kilograms <= 20)
                    .padding(.top, 12)
                    if entry != nil {
                        Button("Delete Entry", role: .destructive) { isConfirmingDelete = true }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 6)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(PageBackground())
            .navigationTitle(entry == nil ? "Log Weight" : "Edit Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
            }
            .confirmationDialog("Delete this weigh-in?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: delete)
            }
            .onAppear {
                if kilograms == 0 { kilograms = weights.last?.kilograms ?? 70 }
                photos = ProgressPhotos.files(for: photoID)
            }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            ProgressPhotos.add(data, to: photoID)
                            addedPhotos = true
                        }
                    }
                    picked = []
                    photos = ProgressPhotos.files(for: photoID)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    /// lbs / kg, with the chosen one in a purple pill.
    private var unitSwitch: some View {
        HStack(spacing: 0) {
            ForEach([WeightUnit.lb, WeightUnit.kg], id: \.self) { option in
                Button {
                    withAnimation(.snappy) { unitRaw = option.rawValue }
                } label: {
                    Text(option == .kg ? "kg" : "lbs")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(unit == option ? .white : .secondary)
                        .frame(width: 64, height: 32)
                        .background(unit == option ? Color.accentColor : .clear, in: .capsule)
                }
                .buttonStyle(.haptic(.plain))
                .accessibilityAddTraits(unit == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.07), in: .capsule)
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary).padding(.leading, 4)
    }

    private func cancel() {
        // A new weigh-in that was never saved shouldn't leave photos behind.
        if entry == nil, addedPhotos { ProgressPhotos.removeAll(for: photoID) }
        dismiss()
    }

    private func save() {
        let kg = (kilograms * 10).rounded() / 10
        let target: WeightEntry
        if let entry {
            entry.date = date
            entry.kilograms = kg
            entry.note = note
            target = entry
        } else {
            target = WeightEntry(date: date, kilograms: kg, note: note)
            target.id = photoID
            context.insert(target)
        }
        try? context.save()
        Task { await HealthWeights.save(target) }
        dismiss()
    }

    private func delete() {
        guard let entry else { return }
        ProgressPhotos.removeAll(for: entry.id)
        HealthWeights.delete(entry)
        context.delete(entry)
        try? context.save()
        dismiss()
    }
}

private struct AddPhotosRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "camera.fill").foregroundStyle(.secondary)
            Text("Add Progress Photos").foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .contentShape(.rect)
        .goalCard(padding: 0)
    }
}
