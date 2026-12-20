import SwiftUI
import SwiftData
import Speech

struct SettingsView: View {
    @Environment(\.dismiss) private var dismissSheet
    @Environment(\.modelContext) private var context
    @Query(sort: \Meal.date) private var meals: [Meal]
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query private var savedMeals: [SavedMeal]

    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.activity) private var activityRaw = ActivityLevel.moderate.rawValue
    @AppStorage(ProfileKeys.targetWeight) private var targetWeight = 0.0
    @AppStorage(ProfileKeys.targetDate) private var targetDate = 0.0
    @AppStorage(GoalKeys.calories) private var calorieGoal = GoalKeys.defaultCalories
    @AppStorage(GoalKeys.protein) private var proteinGoal = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.carbs) private var carbsGoal = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.fat) private var fatGoal = GoalKeys.defaultFat

    @AppStorage(AIKeys.bias) private var biasRaw = EstimateBias.balanced.rawValue
    @AppStorage(PreferenceKeys.useLocation) private var useLocation = false
    @AppStorage(PreferenceKeys.locationName) private var locationName = ""
    @AppStorage(PreferenceKeys.suggestFoods) private var suggestFoods = true
    @AppStorage(PreferenceKeys.summarizeText) private var tidyEntries = false
    @AppStorage(PreferenceKeys.appearance) private var appearance = Appearance.system.rawValue
    @AppStorage(PreferenceKeys.dictationLanguage) private var dictationLanguage = ""
    @AppStorage(HealthKeys.enabled) private var healthEnabled = false

    @State private var explanation: Explanation?
    @State private var locationError: String?
    @State private var isFindingLocation = false
    @State private var isConfirmingDeleteAll = false
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingDeleteAccount = false
    @State private var accountError: String?
    private var account = AccountStore.shared
    @State private var isConfirmingClearCache = false
    @State private var didClearCache = false

    private struct Explanation: Identifiable {
        let title: String
        let message: String
        var id: String { title }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    profileCard
                    analysisSection
                    goalsSection
                    healthSection
                    weightSection
                    savedMealsSection
                    preferencesSection
                    if HealthService.isAvailable { healthKitSection }
                    deviceSection
                    infoCards
                    dataCard
                    if let validity = SigningInfo.validity {
                        SigningExpiryCard(validity: validity)
                    }
                    Text("Version \(AppConfig.version)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 32)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
            .alert(item: $explanation) { item in
                Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
            }
            .alert("Location", isPresented: Binding { locationError != nil } set: { if !$0 { locationError = nil } }) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(locationError ?? "")
            }
            .confirmationDialog("Delete all data?", isPresented: $isConfirmingDeleteAll, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive, action: deleteAll)
            } message: {
                Text("Your journal, photos, saved meals and weigh-ins will be removed from this iPhone. This can't be undone.")
            }
            .confirmationDialog("Sign out of Leo?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    Task {
                        await account.signOut()
                        dismissSheet()
                    }
                }
            } message: {
                Text("Your journal stays in your account. It will be removed from this iPhone until you sign in again.")
            }
            .confirmationDialog("Delete your account?", isPresented: $isConfirmingDeleteAccount, titleVisibility: .visible) {
                Button("Delete Account and Data", role: .destructive) {
                    Task {
                        do {
                            try await account.deleteAccount()
                            dismissSheet()
                        } catch {
                            accountError = error.localizedDescription
                        }
                    }
                }
            } message: {
                Text("Your account, journal, photos, weigh-ins, saved meals and goals will be permanently deleted from Leo's server and this iPhone. This can't be undone. Data Leo saved to Apple Health stays there.")
            }
            .alert("Couldn't delete your account", isPresented: Binding { accountError != nil } set: { if !$0 { accountError = nil } }) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(accountError ?? "")
            }
            .confirmationDialog("Clear local cache?", isPresented: $isConfirmingClearCache, titleVisibility: .visible) {
                Button("Clear cache", role: .destructive, action: clearCache)
            } message: {
                Text("Removes downloaded lookups and temporary files. Your journal isn't touched.")
            }
            .alert("Cache cleared", isPresented: $didClearCache) {
                Button("OK", role: .cancel) {}
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            Text("Settings")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                dismissSheet()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .leoGlass(in: .circle)
            }
            .buttonStyle(.haptic(.plain))
            .accessibilityLabel("Close")
        }
    }

    private var profileCard: some View {
        SettingsCard {
            HStack {
                Text("Name").foregroundStyle(.secondary)
                TextField("Your name", text: $name)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.givenName)
                    .submitLabel(.done)
            }
            .settingsRow()
            if account.isSignedIn {
                RowDivider()
                HStack {
                    Text("Email").foregroundStyle(.secondary)
                    Spacer()
                    Text(account.email ?? String(localized: "Hidden by Apple"))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .settingsRow()
            }
        }
    }

    private var analysisSection: some View {
        SettingsSection("Analysis") {
            NavRow {
                AnalysisView()
            } label: {
                RowLabel(
                    icon: "chart.bar.xaxis",
                    tint: .accentColor,
                    title: Text("Your Analysis"),
                    subtitle: Text("Goals, weight, top foods and Leo's tips")
                )
            }
        }
    }

    private var goalsSection: some View {
        SettingsSection("Goals") {
            NavRow {
                GoalsPage()
            } label: {
                RowLabel(icon: "flag.fill", tint: .accentColor, title: Text(goalTitle)) {
                    HStack(spacing: 5) {
                        FlameIcon()
                        Text("\(calorieGoal.rounded0) cal")
                        dot
                        macro("C", carbsGoal, .macroCarbs)
                        dot
                        macro("P", proteinGoal, .macroProtein)
                        dot
                        macro("F", fatGoal, .macroFat)
                    }
                    .monospacedDigit()
                }
            }
        }
    }

    private var healthSection: some View {
        SettingsSection("Health Profile") {
            NavRow {
                ProfileEditor()
            } label: {
                RowLabel(
                    icon: "figure.run",
                    tint: .pink,
                    title: Text(ActivityLevel(rawValue: activityRaw)?.title ?? String(localized: "Your details")),
                    subtitle: Text(burnSummary)
                )
            }
        }
    }

    private var weightSection: some View {
        SettingsSection("Weight Tracking") {
            NavRow {
                WeightTrackingView()
            } label: {
                RowLabel(icon: "scalemass.fill", tint: .macroFat, title: Text(currentWeight.map { "\(kg($0)) kg" } ?? String(localized: "No weigh-ins yet"))) {
                    if let change = monthChange {
                        Text("\(change >= 0 ? "↑ +" : "↓ −")\(kg(abs(change))) kg this month")
                            .foregroundStyle(change >= 0 ? Color.orange : Color.goalGreen)
                    } else {
                        Text("Log your weight to see trends")
                    }
                }
            }
        }
    }

    private var savedMealsSection: some View {
        SettingsSection("Saved Meals") {
            NavRow {
                SavedMealsManagerView()
            } label: {
                RowLabel(
                    icon: "fork.knife",
                    tint: .orange,
                    title: Text("Manage Saved Meals"),
                    subtitle: Text(savedMeals.count == 1 ? "1 saved meal" : "\(savedMeals.count) saved meals")
                )
            }
        }
    }

    private var preferencesSection: some View {
        SettingsSection("Preferences") {
            NavRow {
                BiasView()
            } label: {
                RowLabel(icon: "flame.fill", tint: .red, title: Text("Calorie Estimate Bias"),
                         subtitle: Text(EstimateBias(rawValue: biasRaw)?.title ?? ""))
            }
            RowDivider()
            Toggle(isOn: locationBinding) {
                RowLabel(icon: "location.fill", tint: .green, title: Text("Use Location for Restaurants")) {
                    if isFindingLocation {
                        Text("Finding your town…")
                    } else if useLocation, !locationName.isEmpty {
                        Text(locationName)
                    }
                }
            }
            .tint(.green)
            .toggleStyle(HapticSwitchStyle())
            .settingsRow()
            RowDivider()
            NavRow {
                RemindersView()
            } label: {
                RowLabel(icon: "bell.fill", tint: .blue, title: Text("Reminders"), subtitle: Text(remindersSummary))
            }
            RowDivider()
            Toggle(isOn: $suggestFoods) {
                RowLabel(icon: "clock.arrow.circlepath", tint: .indigo, title: Text("Suggest Foods")) {
                    whatIsThis(
                        "Suggest Foods",
                        "As you type, Leo offers a matching entry from your history above the keyboard. Tap it to log it again instantly with the same numbers."
                    )
                }
            }
            .tint(.green)
            .toggleStyle(HapticSwitchStyle())
            .settingsRow()
            RowDivider()
            Toggle(isOn: $tidyEntries) {
                RowLabel(icon: "text.badge.checkmark", tint: .teal, title: Text("Tidy Up Entries")) {
                    whatIsThis(
                        "Tidy Up Entries",
                        "After Leo estimates a line, it shows a cleaned-up version that's easier to read: spelling fixed, and weights, grams and filler words left out. Tap a line to see and edit exactly what you typed."
                    )
                }
            }
            .tint(.green)
            .toggleStyle(HapticSwitchStyle())
            .settingsRow()
        }
    }

    private var healthKitSection: some View {
        SettingsSection("Apple Health") {
            healthToggle("heart.fill", .red, "Apple Health",
                         subtitle: "Sends meals and reads your activity", isOn: healthMasterBinding)
            if healthEnabled {
                RowDivider()
                Button {
                    explanation = Explanation(
                        title: String(localized: "Not seeing data?"),
                        message: String(localized: "Open the Health app, tap your picture, then Privacy → Apps → Leo, and turn on the categories you want. Leo can only read what you allow there. Activity shows in the goals panel on the journal.")
                    )
                } label: {
                    Label("Not seeing data?", systemImage: "questionmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                        .settingsRow()
                }
                .buttonStyle(.haptic(.plain))
            }
        }
    }

    private func healthToggle(_ icon: String, _ tint: Color, _ title: LocalizedStringKey,
                              subtitle: LocalizedStringKey? = nil, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            RowLabel(icon: icon, tint: tint, title: Text(title)) {
                if let subtitle { Text(subtitle) }
            }
        }
        .tint(.green)
            .toggleStyle(HapticSwitchStyle())
        .settingsRow()
    }

    /// Turning Health on shows Apple's permission sheet first.
    private var healthMasterBinding: Binding<Bool> {
        Binding { healthEnabled } set: { on in
            guard on else {
                healthEnabled = false
                return
            }
            Task {
                do {
                    try await HealthService.requestAccess()
                    healthEnabled = true
                } catch {
                    healthEnabled = false
                    explanation = Explanation(
                        title: String(localized: "Apple Health"),
                        message: error.localizedDescription
                    )
                }
            }
        }
    }

    private var deviceSection: some View {
        SettingsSection("Device Settings") {
            HStack {
                RowLabel(icon: "circle.lefthalf.filled", tint: .indigo, title: Text("Appearance"))
                Spacer()
                Menu {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                } label: {
                    MenuValue(Appearance(rawValue: appearance)?.title ?? "")
                }
                .tint(.secondary)
            }
            .settingsRow()
            RowDivider()
            NavRow {
                DictationLanguageView()
            } label: {
                HStack {
                    RowLabel(icon: "mic.fill", tint: .blue, title: Text("Dictation Language"))
                    Spacer()
                    Text(dictationLanguageName).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var infoCards: some View {
        VStack(spacing: 24) {
            SettingsCard {
                NavRow {
                    ChangelogView()
                } label: {
                    RowLabel(icon: "list.bullet.rectangle.portrait.fill", tint: .macroFat, title: Text("Changelog"))
                }
            }
            SettingsCard {
                NavRow {
                    AboutView()
                } label: {
                    RowLabel(icon: "heart.fill", tint: .macroFat, title: Text("About the App"))
                }
            }
        }
    }

    private var dataCard: some View {
        SettingsCard {
            if let url = mailURL(subject: "Leo support") {
                Link(destination: url) {
                    ActionLabel(icon: "envelope.fill", title: "Contact Support", tint: .blue)
                }
                RowDivider()
            }
            Button { isConfirmingClearCache = true } label: {
                ActionLabel(icon: "trash.fill", title: "Clear Local Cache", tint: .orange)
            }
            RowDivider()
            ShareLink(item: JournalExport(meals: meals), preview: SharePreview("Leo journal export")) {
                ActionLabel(icon: "square.and.arrow.up", title: "Export Data", tint: .blue)
            }
            .disabled(meals.isEmpty)
            RowDivider()
            if account.isSignedIn {
                Button { isConfirmingDeleteAccount = true } label: {
                    ActionLabel(icon: "person.crop.circle.badge.xmark", title: "Delete Account", tint: .red)
                }
                RowDivider()
                Button { isConfirmingSignOut = true } label: {
                    ActionLabel(icon: "rectangle.portrait.and.arrow.right", title: "Sign Out", tint: .red)
                }
            } else {
                Button { isConfirmingDeleteAll = true } label: {
                    ActionLabel(icon: "trash.slash.fill", title: "Delete All Data", tint: .red)
                }
            }
        }
        .buttonStyle(.haptic(.plain))
        .disabled(account.isWorking)
    }

    // MARK: Values

    private var currentWeight: Double? { weights.last?.kilograms }

    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0.0
    @AppStorage(ProfileKeys.birthYear) private var birthYear = 0
    @AppStorage(ProfileKeys.birthday) private var birthday = 0.0
    @AppStorage(ProfileKeys.sex) private var sexRaw = Sex.unspecified.rawValue

    /// "Burns about 2,620 cal a day", from the health profile.
    private var burnSummary: String {
        let profile = EnergyProfile(weight: currentWeight ?? 0, heightCm: heightCm,
                                    age: ProfileKeys.age(birthYear: birthYear, birthday: birthday),
                                    sex: Sex(rawValue: sexRaw) ?? .unspecified,
                                    activity: ActivityLevel(rawValue: activityRaw) ?? .moderate)
        return profile.isComplete
            ? String(localized: "Burns about \(profile.burn.rounded0) cal a day")
            : String(localized: "Add your height, age and weight")
    }

    /// Latest weigh-in minus the first one this calendar month.
    private var monthChange: Double? {
        let calendar = Calendar.current
        let thisMonth = weights.filter { calendar.isDate($0.date, equalTo: .now, toGranularity: .month) }
        guard let first = thisMonth.first, let last = thisMonth.last, thisMonth.count > 1 else { return nil }
        return last.kilograms - first.kilograms
    }

    private var goalTitle: String {
        guard targetWeight > 0, let current = currentWeight else { return String(localized: "Daily goals") }
        let difference = targetWeight - current
        let date = targetDate > 0
            ? " by " + Date(timeIntervalSince1970: targetDate).formatted(.dateTime.day().month(.abbreviated))
            : ""
        if abs(difference) < 0.1 { return String(localized: "Maintain \(kg(targetWeight)) kg") }
        return difference < 0
            ? String(localized: "Lose \(kg(-difference)) kg\(date)")
            : String(localized: "Gain \(kg(difference)) kg\(date)")
    }

    private var remindersSummary: String {
        let on = Reminders.kinds.filter { UserDefaults.standard.bool(forKey: "reminder.\($0.rawValue).on") }.count
        return on == 0 ? String(localized: "Off") : String(localized: "\(on) on")
    }

    private var dictationLanguageName: String {
        dictationLanguage.isEmpty
            ? String(localized: "Auto-detect")
            : Locale.current.localizedString(forIdentifier: dictationLanguage) ?? dictationLanguage
    }

    private var locationBinding: Binding<Bool> {
        Binding { useLocation } set: { on in
            useLocation = on
            guard on else { return }
            isFindingLocation = true
            Task {
                do {
                    locationName = try await LocationProvider.currentPlaceName()
                } catch {
                    useLocation = false
                    locationError = error.localizedDescription
                }
                isFindingLocation = false
            }
        }
    }

    // MARK: Helpers

    private func kg(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }

    private var dot: some View {
        Circle().fill(.tertiary).frame(width: 3, height: 3)
    }

    private func macro(_ letter: String, _ grams: Double, _ color: Color) -> some View {
        HStack(spacing: 2) {
            Text(letter).foregroundStyle(color).fontWeight(.semibold)
            Text("\(grams.rounded0)g")
        }
    }

    private func whatIsThis(_ title: String, _ message: String) -> some View {
        Button {
            explanation = Explanation(title: title, message: message)
        } label: {
            Label("What is this?", systemImage: "info.circle")
        }
        .buttonStyle(.haptic(.plain))
    }

    private func mailURL(subject: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = AppConfig.supportEmail
        parts.queryItems = [URLQueryItem(name: "subject", value: subject)]
        return parts.url
    }

    private func clearCache() {
        URLCache.shared.removeAllCachedResponses()
        let temp = FileManager.default.temporaryDirectory
        if let files = try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil) {
            for file in files { try? FileManager.default.removeItem(at: file) }
        }
        didClearCache = true
    }

    private func deleteAll() {
        try? context.delete(model: Meal.self)
        try? context.delete(model: SavedMeal.self)
        try? context.delete(model: CustomFood.self)
        try? context.delete(model: WeightEntry.self)
        try? context.save()
    }
}

// MARK: - Building blocks

/// How long this install keeps opening: a free Apple ID signs the app for 7 days.
struct SigningExpiryCard: View {
    let validity: SigningInfo.Validity

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let left = validity.expires.timeIntervalSince(now)
            let tint = color(for: left)
            SettingsCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: left > 0 ? "hourglass" : "exclamationmark.triangle.fill")
                            .scaledFont(17, weight: .semibold)
                            .foregroundStyle(tint)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(left > 0 ? "App works for \(Self.countdown(left))" : "App signing has expired")
                                .font(.body.weight(.medium))
                                .contentTransition(.numericText())
                            Text(left > 0
                                 ? "Until \(validity.expires.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())). Then build again from Xcode to renew it."
                                 : "Build again from Xcode to renew it and keep using Leo.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ProgressView(value: validity.remaining(at: now))
                        .tint(tint)
                        .animation(.smooth, value: validity.remaining(at: now))
                }
                .padding(18)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func color(for left: TimeInterval) -> Color {
        switch left {
        case ..<86_400: .red
        case ..<(2 * 86_400): .orange
        default: .green
        }
    }

    /// "6 days 4 h", "5 h 12 min", "8 min".
    static func countdown(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        let days = minutes / 1440, hours = minutes % 1440 / 60, mins = minutes % 60
        if days > 0 { return days == 1 ? "1 day \(hours) h" : "\(days) days \(hours) h" }
        if hours > 0 { return "\(hours) h \(mins) min" }
        return "\(max(mins, 1)) min"
    }
}

/// A titled group of rows on a rounded card.
struct SettingsSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 18)
                .accessibilityAddTraits(.isHeader)
            SettingsCard { content }
        }
    }
}

struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

struct RowDivider: View {
    var body: some View {
        Divider().padding(.leading, 18)
    }
}

/// Icon, title and an optional line under it.
struct RowLabel<Subtitle: View>: View {
    let icon: String
    let tint: Color
    let title: Text
    @ViewBuilder let subtitle: Subtitle

    init(icon: String, tint: Color, title: Text, @ViewBuilder subtitle: () -> Subtitle) {
        self.icon = icon
        self.tint = tint
        self.title = title
        self.subtitle = subtitle()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.callout.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title.foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                subtitle
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension RowLabel where Subtitle == EmptyView {
    init(icon: String, tint: Color, title: Text) {
        self.init(icon: icon, tint: tint, title: title) { EmptyView() }
    }
}

extension RowLabel where Subtitle == Text {
    init(icon: String, tint: Color, title: Text, subtitle: Text) {
        self.init(icon: icon, tint: tint, title: title) { subtitle }
    }
}

/// A row that opens another page.
struct NavRow<Destination: View, Label: View>: View {
    @ViewBuilder let destination: Destination
    @ViewBuilder let label: Label

    var body: some View {
        NavigationLink {
            destination
        } label: {
            HStack {
                label
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
            .settingsRow()
        }
        .buttonStyle(.haptic(.plain))
    }
}

/// A row that opens a link outside the app.
private struct LinkRow<Label: View>: View {
    let url: URL
    @ViewBuilder let label: Label

    var body: some View {
        Link(destination: url) {
            HStack {
                label
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
            .settingsRow()
        }
        .buttonStyle(.haptic(.plain))
    }
}

/// A coloured action, like "Export Data".
private struct ActionLabel: View {
    let icon: String
    let title: LocalizedStringKey
    let tint: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.callout.weight(.semibold))
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
        }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .settingsRow()
    }
}

/// The current choice of a menu, with the up-down chevron.
private struct MenuValue: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 4) {
            Text(text)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.footnote.weight(.semibold))
        }
        .font(.subheadline)
        .foregroundStyle(Color.secondary)
        .tint(.secondary)
    }
}

extension View {
    func settingsRow() -> some View {
        padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(minHeight: 56)
    }
}
