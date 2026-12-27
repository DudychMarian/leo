import SwiftUI
import SwiftData
import Speech

// MARK: - Saved meals

struct SavedMealsManagerView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedMeal.lastUsed, order: .reverse) private var saved: [SavedMeal]

    var body: some View {
        Group {
            if saved.isEmpty {
                ContentUnavailableView(
                    "No saved meals yet",
                    systemImage: "fork.knife",
                    description: Text("Open an entry and use ••• → Save as quick meal to reuse it with one tap.")
                )
            } else {
                List {
                    ForEach(saved) { meal in
                        VStack(alignment: .leading, spacing: 4) {
                            Label(meal.name, systemImage: meal.kind.symbol)
                            MacroLine(nutrition: meal.nutrition)
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(saved[index]) }
                        try? context.save()
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PageBackground())
        .navigationTitle("Saved Meals")
    }
}

// MARK: - Preferences

struct BiasView: View {
    @AppStorage(AIKeys.bias) private var biasRaw = EstimateBias.balanced.rawValue
    private var bias: EstimateBias { EstimateBias(rawValue: biasRaw) ?? .balanced }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Image("AbstractPaw")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 90)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)

                Text("Calorie Estimate Bias").font(.title3.bold())
                Text("Food data online isn't always exact. Choose which way Leo should lean when sources disagree, based on your goal.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)

                HStack(alignment: .top, spacing: 14) {
                    Circle().fill(bias.color).frame(width: 22, height: 22).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(bias.title).font(.headline)
                        Text(bias.detail).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .goalCard()

                GoalStyle.section("Adjust Bias")
                BiasSlider(selection: Binding { bias } set: { biasRaw = $0.rawValue })
                    .goalCard()

                GoalStyle.section("Example")
                HStack(spacing: 12) {
                    Image(systemName: "takeoutbag.and.cup.and.straw.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    Text("A restaurant meal estimated at 500–700 cal is logged as \(bias.example) cal")
                        .font(.subheadline)
                        .contentTransition(.numericText(value: Double(bias.example)))
                }
                .goalCard()

                Text("Only affects new estimates.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
            .animation(.snappy, value: bias)
        }
        .background(PageBackground())
        .navigationTitle("Estimate Bias")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: bias)
    }
}

extension EstimateBias {
    var color: Color {
        switch self {
        case .muchLower: Color(red: 0.10, green: 0.42, blue: 0.85)
        case .lower: Color(red: 0.33, green: 0.52, blue: 0.75)
        case .balanced: .gray
        case .higher: Color(red: 0.93, green: 0.45, blue: 0.22)
        case .muchHigher: Color(red: 0.98, green: 0.32, blue: 0.13)
        }
    }
}

/// Five-step slider: drag the knob or tap a label.
private struct BiasSlider: View {
    @Binding var selection: EstimateBias
    private let steps = EstimateBias.allCases
    private let knob = CGSize(width: 44, height: 30)

    private var index: Int { steps.firstIndex(of: selection) ?? 2 }

    var body: some View {
        VStack(spacing: 14) {
            GeometryReader { geo in
                let travel = geo.size.width - knob.width
                let x = travel * CGFloat(index) / CGFloat(steps.count - 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1)).frame(height: 6)
                    Capsule().fill(selection.color).frame(width: x + knob.width / 2, height: 6)
                    Capsule()
                        .fill(Color(UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? .systemGray2 : .white }))
                        .frame(width: knob.width, height: knob.height)
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                        .offset(x: x)
                }
                .frame(height: knob.height)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    let position = (value.location.x - knob.width / 2) / max(travel, 1)
                    let i = Int((position * CGFloat(steps.count - 1)).rounded())
                    selection = steps[min(max(i, 0), steps.count - 1)]
                })
            }
            .frame(height: 30)

            HStack(alignment: .top, spacing: 0) {
                ForEach(steps) { step in
                    Button { selection = step } label: {
                        VStack(spacing: 4) {
                            Circle()
                                .fill(step.color.opacity(step == selection ? 1 : 0.35))
                                .frame(width: 8, height: 8)
                            Text(step.shortTitle)
                                .font(.caption)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(step == selection ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.haptic(.plain))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Calorie estimate bias")
        .accessibilityValue(selection.title)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if index < steps.count - 1 { selection = steps[index + 1] }
            case .decrement: if index > 0 { selection = steps[index - 1] }
            @unknown default: break
            }
        }
    }
}

struct RemindersView: View {
    var body: some View {
        Form {
            Section {
                ForEach(Reminders.kinds) { kind in
                    ReminderRow(kind: kind)
                }
            } footer: {
                Text("A gentle nudge at the same time every day.")
            }
        }
        .tint(.green)
        .scrollContentBackground(.hidden)
        .background(PageBackground())
        .navigationTitle("Reminders")
    }
}

private struct ReminderRow: View {
    let kind: MealKind
    @AppStorage private var isOn: Bool
    @AppStorage private var minutes: Int
    @State private var isShowingDenied = false
    @Environment(\.openURL) private var openURL

    init(kind: MealKind) {
        self.kind = kind
        _isOn = AppStorage(wrappedValue: false, "reminder.\(kind.rawValue).on")
        _minutes = AppStorage(wrappedValue: Reminders.defaultMinutes(for: kind), "reminder.\(kind.rawValue).minutes")
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Label(kind.title, systemImage: kind.symbol)
        }
        .toggleStyle(HapticSwitchStyle())
        .onChange(of: isOn) { Task { await sync() } }
        .onChange(of: minutes) { Task { await sync() } }
        .alert("Notifications are off", isPresented: $isShowingDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Allow notifications for Leo in Settings to get reminders.")
        }

        if isOn {
            DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                .padding(.leading, 36)
        }
    }

    private func sync() async {
        guard isOn else {
            Reminders.cancel(kind)
            return
        }
        if await Reminders.requestPermission() {
            await Reminders.schedule(kind, minutesAfterMidnight: minutes)
        } else {
            isOn = false
            isShowingDenied = true
        }
    }
}

// MARK: - Device

struct DictationLanguageView: View {
    @AppStorage(PreferenceKeys.dictationLanguage) private var language = ""

    private let locales: [(id: String, name: String)] = SFSpeechRecognizer.supportedLocales()
        .map { ($0.identifier, Locale.current.localizedString(forIdentifier: $0.identifier) ?? $0.identifier) }
        .sorted { $0.name < $1.name }

    var body: some View {
        List {
            row(id: "", name: String(localized: "Auto-detect"), detail: String(localized: "Use your iPhone's language"))
            Section("Languages") {
                ForEach(locales, id: \.id) { row(id: $0.id, name: $0.name, detail: nil) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PageBackground())
        .navigationTitle("Dictation Language")
    }

    private func row(id: String, name: String, detail: String?) -> some View {
        Button {
            language = id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                if language == id { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
        }
    }
}

// MARK: - About

struct ChangelogView: View {
    private let entries: [(version: String, notes: [String])] = [
        ("1.0.0", [
            "Type, say or photograph what you ate; Leo estimates calories and macros.",
            "Tap a line to edit it; Leo updates the numbers from what you change.",
            "Reuse past entries straight from the keyboard bar.",
            "Goals, weight tracking, reminders and CSV export.",
        ]),
    ]

    var body: some View {
        List(entries, id: \.version) { entry in
            Section("Version \(entry.version)") {
                ForEach(entry.notes, id: \.self) { Text($0) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PageBackground())
        .navigationTitle("Changelog")
    }
}

struct AboutView: View {
    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "pawprint.fill")
                        .font(.largeTitle)
                        .foregroundStyle(Color.accentColor)
                    Text("Leo").font(.title2.bold())
                    Text("A food journal you write like a note.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            Section {
                LabeledContent("Version", value: AppConfig.version)
                Link("Privacy Policy", destination: AppConfig.privacyPolicyURL)
            } footer: {
                Text("Calorie estimates are approximate and not medical advice. Your journal stays on this iPhone; only estimates and barcode lookups use the internet.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(PageBackground())
        .navigationTitle("About")
    }
}
