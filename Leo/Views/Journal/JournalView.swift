import SwiftUI
import SwiftData
import PhotosUI

/// The journal is one page per day. You type what you ate as lines, like a note,
/// and Leo fills in the calories next to each line.
struct JournalView: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.modelContext) private var context
    @Environment(EstimateCenter.self) private var estimates
    @Query(sort: \Meal.date) private var allMeals: [Meal]

    @AppStorage(AIKeys.consent) private var aiConsent = false
    @AppStorage(PreferenceKeys.summarizeText) private var tidyEntries = false
    @AppStorage(AIKeys.asked) private var aiAsked = false
    @AppStorage(AIKeys.autoEstimate) private var autoEstimate = true

    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var draft = ""
    @FocusState private var isTyping: Bool
    /// The line being edited in place, its text while editing, and its keyboard focus.
    @State private var editingLine: Meal?
    @State private var lineDraft = ""
    private var isEditingLine: Bool { editingLine != nil }

    @State private var detailMeal: Meal?
    @State private var editingMeal: Meal?
    @State private var isShowingFullEditor = false
    @State private var isShowingBuilder = false
    /// A logged meal opened in the meal builder to change its ingredients.
    @State private var buildingMeal: Meal?
    @State private var isShowingSettings = false
    @State private var isPickingDay = false
    @State private var pendingConsentMeal: Meal?
    @State private var isShowingGoals = false
    @State private var isShowingCamera = false
    /// A photo line waiting for its optional note; Done on that line starts the estimate.
    @State private var pendingPhoto: Meal?
    /// Keeps the recording bar up until ✓ or ✕, even if recognition stops on its own after a pause.
    @State private var isHoldingDictation = false
    /// After ✓, a final result arriving late still updates the line.
    @State private var applyLateDictation = false
    /// The line held down right now, and the line whose long-press menu is open.
    @GestureState private var pressedMealID: PersistentIdentifier?
    @State private var menuMeal: Meal?
    /// Room around a row and its corner radius when it's long-pressed.
    private static let cardInset = CGSize(width: 16, height: 12)
    private static let cardRadius: CGFloat = 18
    @State private var isShowingBarcode = false
    @State private var isPickingPhoto = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var dictation = Dictation()
    @State private var draftBeforeDictation = ""
    /// How far the day pages are dragged sideways during an edge swipe.
    @State private var dragOffset: CGFloat = 0

    private var isToday: Bool { calendar.isDateInToday(selectedDay) }
    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var dayMeals: [Meal] { meals(on: selectedDay) }

    private func meals(on day: Date) -> [Meal] {
        let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        return allMeals.filter { $0.date >= day && $0.date < end }
    }

    private var previousDay: Date { calendar.date(byAdding: .day, value: -1, to: selectedDay) ?? selectedDay }
    private var nextDay: Date { calendar.date(byAdding: .day, value: 1, to: selectedDay) ?? selectedDay }

    private var dayTitle: String {
        if isToday { return String(localized: "Today") }
        if calendar.isDateInYesterday(selectedDay) { return String(localized: "Yesterday") }
        if calendar.isDateInTomorrow(selectedDay) { return String(localized: "Tomorrow") }
        // Short and capitalised, like "7 DEC"; the year is added only for another year.
        let sameYear = calendar.isDate(selectedDay, equalTo: .now, toGranularity: .year)
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return (sameYear ? selectedDay.formatted(style) : selectedDay.formatted(style.year()))
            .replacingOccurrences(of: ".", with: "")
            .uppercased()
    }

    private var loggedDays: Set<Date> { Set(allMeals.map { calendar.startOfDay(for: $0.date) }) }

    private var dayTotal: Nutrition { dayMeals.reduce(.zero) { $0 + $1.nutrition } }

    @AppStorage(GoalKeys.calories) private var calorieGoal = GoalKeys.defaultCalories
    @AppStorage(GoalKeys.carbs) private var carbsGoal = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.protein) private var proteinGoal = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.fat) private var fatGoal = GoalKeys.defaultFat

    /// What the Home Screen and Lock Screen widgets show: today, whichever day is open here.
    private var todaySnapshot: TodaySnapshot {
        let today = calendar.startOfDay(for: .now)
        let meals = meals(on: today)
        let total = meals.reduce(Nutrition.zero) { $0 + $1.nutrition }
        return TodaySnapshot(day: today, calories: total.calories.rounded(), carbs: total.carbs.rounded(),
                             protein: total.protein.rounded(), fat: total.fat.rounded(),
                             calorieGoal: calorieGoal, carbsGoal: carbsGoal, proteinGoal: proteinGoal,
                             fatGoal: fatGoal, meals: meals.count)
    }

    /// Days in a row with at least one entry, counting back from today (or yesterday, if today is still empty).
    private var streak: Int {
        let days = loggedDays
        var day = calendar.startOfDay(for: .now)
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        var count = 0
        while days.contains(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }

    /// New lines are logged "now" today, or at midday on a past day.
    private var dateForNewEntry: Date {
        if isToday { return .now }
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: selectedDay) ?? selectedDay
    }

    /// Leo stickers from tapping the logo; each removes itself after its animation.
    @State private var stickers: [CatSticker] = []

    private func dropSticker() {
        let sticker = CatSticker.random()
        stickers.append(sticker)
        Task {
            try? await Task.sleep(for: .seconds(2.1))
            stickers.removeAll { $0.id == sticker.id }
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            PageBackground()

            VStack(spacing: 0) {
                header
                pager
            }

            if dictation.isListening || isHoldingDictation {
                RecordingBar(
                    levels: dictation.levels,
                    transcript: dictation.transcript,
                    isListening: dictation.isListening,
                    onKeep: keepDictation,
                    onCancel: {
                        dictation.cancel()
                        isHoldingDictation = false
                        applyLateDictation = false
                    }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if isEditingLine || (isTyping && !trimmedDraft.isEmpty) {
                TypingBar(
                    suggestion: suggestion(for: isEditingLine ? lineDraft : draft, excluding: editingLine),
                    isListening: dictation.isListening,
                    onSuggestion: reuse,
                    onMic: { Task { await toggleDictation() } },
                    onDone: { if isEditingLine { commitLineEdit() } else { commitDraft() } }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if isTyping {
                ComposerBar(
                    total: dayTotal,
                    isListening: dictation.isListening,
                    onGoals: { isTyping = false; dictation.stop(); isShowingGoals = true },
                    onMic: { Task { await toggleDictation() } },
                    onCamera: { isTyping = false; dictation.stop(); isShowingGoals = false; isShowingCamera = true },
                    onBarcode: { isShowingBarcode = true },
                    onLibrary: { isPickingPhoto = true },
                    onFullEntry: { isTyping = false; isShowingFullEditor = true },
                    onBuildMeal: { isTyping = false; dictation.stop(); isShowingBuilder = true },
                    onHideKeyboard: { isTyping = false; dictation.stop() }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                if isShowingGoals {
                    // Tapping anywhere outside the card closes it.
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture { isShowingGoals = false }
                }
                VStack(spacing: 12) {
                    if isShowingCamera {
                        CameraCard { image in
                            isShowingCamera = false
                            if let prepared = ImageProcessing.prepare(image) { addPhotoEntry(prepared) }
                        } onClose: {
                            isShowingCamera = false
                        }
                        .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                    }
                    if isShowingGoals {
                        GoalsCard(total: dayTotal, day: selectedDay)
                            .onTapGesture { isShowingGoals = false }
                            .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                    }
                    MacroPill(total: dayTotal) { isShowingCamera = false; isShowingGoals.toggle() }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay { StickerLayer(stickers: stickers) }
        .animation(.snappy, value: isTyping)
        .animation(.snappy, value: dictation.isListening)
        .animation(.snappy, value: isEditingLine)
        .animation(.snappy, value: trimmedDraft.isEmpty)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: isShowingGoals)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: isShowingCamera)
        .sheet(item: $detailMeal) { meal in
            NavigationStack { MealDetailView(meal: meal) }
        }
        .sheet(item: $editingMeal) { meal in
            MealEditorView(mode: .edit(meal))
        }
        .onChange(of: todaySnapshot, initial: true) { _, snapshot in
            TodaySnapshot.publish(snapshot)
        }
        #if DEBUG
        .task {
            // Simulator check: open the newest meal's editor (long press is unreliable there).
            if ProcessInfo.processInfo.arguments.contains("-previewEditEntry") {
                var newest = FetchDescriptor<Meal>(sortBy: [SortDescriptor(\.date, order: .reverse)])
                newest.fetchLimit = 1
                editingMeal = try? context.fetch(newest).first
            }
        }
        #endif
        .sheet(isPresented: $isShowingFullEditor) {
            MealEditorView(mode: .new(date: dateForNewEntry))
        }
        .sheet(isPresented: $isShowingBuilder) {
            MealBuilderView(mode: .new(date: dateForNewEntry))
        }
        .sheet(item: $buildingMeal) { meal in
            MealBuilderView(mode: .edit(meal))
        }
        .sheet(isPresented: $isShowingSettings) { SettingsView() }
        .sheet(isPresented: $isPickingDay) {
            MonthCalendarSheet(selectedDay: $selectedDay, loggedDays: loggedDays)
        }
        .fullScreenCover(isPresented: $isShowingBarcode) {
            BarcodeSheet { added in addBarcodeEntry(added) }
        }
        .photosPicker(isPresented: $isPickingPhoto, selection: $pickedPhoto, matching: .images, photoLibrary: .shared())
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let prepared = ImageProcessing.prepare(data) {
                    addPhotoEntry(prepared)
                }
                pickedPhoto = nil
            }
        }
        // Heard words wait in the recording bar. They join the line only after the checkmark;
        // a final result that lands just after it still makes it in.
        .onChange(of: dictation.transcript) { _, heard in
            guard applyLateDictation, !heard.isEmpty else { return }
            applyDictation(heard)
        }
        .alert("Dictation", isPresented: Binding(get: { dictation.errorMessage != nil }, set: { if !$0 { dictation.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(dictation.errorMessage ?? "")
        }
        // Tidy Up Entries only changes how lines read: fill in tidy text for lines without it,
        // with a text-only request that never re-estimates anything.
        .task(id: tidyKey) {
            guard tidyEntries, aiConsent else { return }
            await LineTidier.tidy(dayMeals.filter { !estimates.isRunning($0) }, in: context)
        }
        .sheet(item: $pendingConsentMeal) { meal in
            AIConsentSheet(onAgree: {
                aiConsent = true
                estimates.estimate(meal, in: context)
            })
        }
    }

    /// Long-press Tidy Up: rewrites just this line's wording again. Nothing is re-estimated.
    /// The long-press menu: the same actions the system menu had, with Leo's colours.
    private func entryMenu(_ meal: Meal) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            menuButton("Edit", symbol: "pencil") { editingMeal = meal }
            menuButton("Edit Ingredients", symbol: "list.bullet") { buildingMeal = meal }
            menuButton("Estimate again", symbol: "sparkles") { estimates.estimate(meal, in: context) }
            let canTidy = LineTidier.canTidy(meal) && aiConsent && !estimates.isRunning(meal)
            let canShowOriginal = meal.tidyPinned && !tidyEntries && !meal.tidyNote.isEmpty
            if canTidy || canShowOriginal {
                Divider().padding(.vertical, 4)
                if canTidy {
                    menuButton("Tidy Up", symbol: "text.badge.checkmark") { tidyUp(meal) }
                }
                if canShowOriginal {
                    menuButton("Show Original", symbol: "arrow.uturn.backward") {
                        meal.tidyPinned = false
                        try? context.save()
                    }
                }
            }
            Divider().padding(.vertical, 4)
            menuButton("Delete", symbol: "trash", isDestructive: true) { delete(meal) }
        }
        .padding(.vertical, 8)
        .frame(width: 260)
    }

    private func menuButton(_ title: LocalizedStringKey, symbol: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            menuMeal = nil
            // Let the menu finish closing before a sheet opens from the same row.
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                action()
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(isDestructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(Color.accentColor))
                    .frame(width: 24)
                Text(title)
                    .foregroundStyle(isDestructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(.primary))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.haptic(.plain))
    }

    private func tidyUp(_ meal: Meal) {
        meal.tidyPinned = true
        meal.tidyNote = ""
        Task { await LineTidier.tidy([meal], in: context) }
    }

    private var tidyKey: String {
        guard tidyEntries else { return "off" }
        return dayMeals.filter { LineTidier.needsTidy($0) && !estimates.isRunning($0) }
            .map(\.id.uuidString).joined(separator: ",")
    }

    // MARK: Header

    private var header: some View {
        // "Today" sits in its own layer so the logo and buttons never push it off centre.
        ZStack {
            Button { isPickingDay = true } label: {
                Text(dayTitle)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .leoGlass(in: .capsule)
            }
            .buttonStyle(.haptic(.plain))
            .accessibilityHint("Choose a day")

            HStack {
                Button(action: dropSticker) {
                    // Same lettering as the app icon: SF Rounded, heavy, slightly spaced.
                    Text("LEO")
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .kerning(1.8)
                        .foregroundStyle(Color.accentColor)
                        .frame(minHeight: 40)
                        .contentShape(.rect)
                }
                .buttonStyle(LogoPressStyle())
                .sensoryFeedback(.impact(weight: .medium, intensity: 0.9), trigger: stickers.count)
                .accessibilityLabel("Leo")
                Spacer()
                trailingControls
            }
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private var trailingControls: some View {
        Group {
            HStack(spacing: 12) {
                Label("\(streak)", systemImage: "pawprint.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("\(streak) day streak")
                Button("Settings", systemImage: "gearshape.fill") { isShowingSettings = true }
                    .labelStyle(.iconOnly)
                    .font(.callout)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .leoGlass(in: .capsule)
        }
    }

    // MARK: Page

    /// Whether the current drag is changing the day (sideways) or scrolling (up and down), decided once per drag.
    @State private var swipeAxis: Axis?

    /// The day before, the chosen day and the day after side by side; a sideways swipe anywhere drags them under your finger.
    private var pager: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            HStack(spacing: 0) {
                DayPreview(meals: meals(on: previousDay))
                    .frame(width: width)
                page
                    .frame(width: width)
                DayPreview(meals: meals(on: nextDay))
                    .frame(width: width)
            }
            .offset(x: -width + dragOffset)
            .contentShape(.rect)
            .simultaneousGesture(
                DragGesture(minimumDistance: 14, coordinateSpace: .global)
                    .onChanged { value in
                        if swipeAxis == nil {
                            let dx = abs(value.translation.width), dy = abs(value.translation.height)
                            swipeAxis = dx > dy * 1.2 ? .horizontal : .vertical
                        }
                        guard swipeAxis == .horizontal else { return }
                        if isTyping { isTyping = false }
                        if isEditingLine { commitLineEdit() }
                        dragOffset = value.translation.width
                    }
                    .onEnded { value in
                        defer { swipeAxis = nil }
                        guard swipeAxis == .horizontal else { return }
                        finishSwipe(translation: value.translation.width,
                                    predicted: value.predictedEndTranslation.width, width: width)
                    }
            )
        }
        .clipped()
    }

    /// Pull down: retry this day's estimates that failed or never finished, then fetch the latest from the server.
    private func refresh() async {
        for meal in dayMeals where aiConsent && !estimates.isRunning(meal)
            && (estimates.failure(for: meal) != nil || !meal.hasNutrition) {
            estimates.estimate(meal, in: context)
        }
        await SyncEngine.shared.sync(pull: true)
    }

    private func finishSwipe(translation: CGFloat, predicted: CGFloat, width: CGFloat) {
        let passedHalf = abs(translation) > width * 0.35 || abs(predicted) > width * 0.6
        let step = translation > 0 ? -1 : 1
        guard passedHalf else {
            withAnimation(.snappy) { dragOffset = 0 }
            return
        }
        withAnimation(.snappy(duration: 0.25)) {
            dragOffset = step == 1 ? -width : width
        } completion: {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                selectedDay = step == 1 ? nextDay : previousDay
                dragOffset = 0
            }
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(dayMeals) { meal in
                    EntryLine(
                        meal: meal,
                        // The finger lifting after a long press opened the menu isn't a tap.
                        onOpen: { if menuMeal == nil { detailMeal = meal } },
                        onRetry: { estimates.estimate(meal, in: context) },
                        editText: editingLine?.id == meal.id ? $lineDraft : nil,
                        onEdit: { if menuMeal == nil { startLineEdit(meal) } },
                        onCommit: commitLineEdit
                    )
                    // Leo's own long press: a soft brand-tinted card grows in while held, then a small
                    // menu opens on the row. The system context menu lifted the row on a dark platter
                    // and the list cut it off at the top. Negative padding keeps the layout.
                    .padding(.horizontal, Self.cardInset.width)
                    .padding(.vertical, Self.cardInset.height)
                    .background {
                        RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
                            .fill(Color.accentColor.opacity(pressedMealID == meal.id || menuMeal?.id == meal.id ? 0.1 : 0))
                    }
                    .scaleEffect(pressedMealID == meal.id ? 0.98 : 1)
                    .animation(.snappy(duration: 0.25), value: pressedMealID)
                    .animation(.snappy(duration: 0.25), value: menuMeal?.id)
                    .contentShape(.rect)
                    // Alongside the row's own taps, so a quick tap still opens or edits the line.
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.4)
                            .updating($pressedMealID) { _, state, _ in state = meal.id }
                            .onEnded { _ in
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                menuMeal = meal
                            },
                        // While a line is edited in place, its text field gets every touch.
                        including: editingLine?.id == meal.id ? .subviews : .all
                    )
                    .popover(
                        isPresented: Binding(
                            get: { menuMeal?.id == meal.id },
                            set: { if !$0, menuMeal?.id == meal.id { menuMeal = nil } }
                        ),
                        attachmentAnchor: .rect(.bounds),
                        arrowEdge: .top
                    ) {
                        entryMenu(meal)
                            .presentationCompactAdaptation(.popover)
                    }
                    .padding(.horizontal, -Self.cardInset.width)
                    .padding(.vertical, -Self.cardInset.height)
                }
                composer
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 120)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .circleRefreshable { await refresh() }
        .contentShape(.rect)
        .onTapGesture {
            // Not when the finger lifts after a long press opened a line's menu.
            guard menuMeal == nil else { return }
            if isEditingLine { commitLineEdit() } else { isTyping = true }
        }
    }

    private var composer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            TextField(dayMeals.isEmpty ? "What did you eat?" : "Add something…", text: $draft, axis: .vertical)
                .font(.callout)
                .focused($isTyping)
                .submitLabel(.done)
                .onChange(of: draft) { _, text in
                    // Return finishes the line, like Done.
                    if text.contains("\n") {
                        draft = text.replacingOccurrences(of: "\n", with: " ")
                        commitDraft()
                    }
                }
            if !trimmedDraft.isEmpty {
                PendingCircle()
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .animation(.snappy, value: trimmedDraft.isEmpty)
    }

    // MARK: Actions

    private func commitDraft() {
        let text = trimmedDraft
        guard !text.isEmpty else { return }
        let date = dateForNewEntry
        let meal = Meal(date: date, kind: MealKind.suggested(for: date), note: text)
        let cached = exactMatch(for: text, excluding: nil)
        if let cached { meal.reuseEstimate(of: cached) }
        withAnimation(.snappy) { context.insert(meal) }
        try? context.save()
        draft = ""
        draftBeforeDictation = ""
        dictation.stop()
        if cached == nil { startEstimate(meal) }
    }

    private func startLineEdit(_ meal: Meal) {
        guard !estimates.isRunning(meal) else { return }
        if editingLine != nil { commitLineEdit() }
        isTyping = false
        dictation.stop()
        isShowingGoals = false
        isShowingCamera = false
        lineDraft = meal.note.isEmpty && meal.photo == nil ? meal.title : meal.note
        // The field takes focus when it appears (see EntryLine).
        editingLine = meal
    }

    /// Saves an edited line. When the text changed, Leo estimates it again, starting from
    /// the old text and numbers so it only changes what the new words change.
    private func commitLineEdit() {
        guard let meal = editingLine else { return }
        editingLine = nil
        let text = lineDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if meal.id == pendingPhoto?.id {
            // A new photo line: whatever was added (maybe nothing) goes with the photo to the estimate.
            pendingPhoto = nil
            dictation.stop()
            meal.note = text
            meal.tidyNote = ""
            try? context.save()
            startEstimate(meal)
            return
        }
        let oldText = meal.note.isEmpty && meal.photo == nil ? meal.title : meal.note
        if text.isEmpty {
            dictation.stop()
            if meal.photo == nil {
                // An emptied line means the entry is gone.
                delete(meal)
            } else if !meal.note.isEmpty {
                // Keep a photo entry; just drop its text.
                meal.note = ""
                meal.tidyNote = ""
                try? context.save()
            }
            return
        }
        guard text != oldText else { return }

        dictation.stop()
        if let cached = exactMatch(for: text, excluding: meal) {
            meal.reuseEstimate(of: cached)
            try? context.save()
            return
        }
        let previous = meal.hasNutrition ? NutritionEstimator.Previous(text: oldText, items: meal.items) : nil
        meal.note = text
        meal.tidyNote = ""
        try? context.save()
        if let previous, aiConsent, autoEstimate {
            estimates.estimate(meal, in: context, previous: previous)
        } else {
            startEstimate(meal)
        }
    }

    // MARK: Reuse

    /// The latest past entry that matches what's typed, offered above the keyboard.
    private func suggestion(for text: String, excluding: Meal?) -> Meal? {
        guard UserDefaults.standard.object(forKey: PreferenceKeys.suggestFoods) as? Bool ?? true else { return nil }
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard query.count >= 3 else { return nil }
        let words = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return allMeals.last { meal in
            guard meal.id != excluding?.id, meal.hasNutrition, !meal.note.isEmpty,
                  !estimates.isRunning(meal) else { return false }
            let note = meal.note.lowercased()
            if note == query, excluding != nil { return false }
            if note.contains(query) { return true }
            // Every typed word starts a word in the old entry, e.g. "flat wh" → "Flat white".
            let noteWords = note.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            return words.allSatisfy { word in noteWords.contains { $0.hasPrefix(word) } }
        }
    }

    /// An earlier entry with exactly this text, whose estimate can be reused without asking the AI again.
    private func exactMatch(for text: String, excluding: Meal?) -> Meal? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allMeals.last {
            $0.id != excluding?.id && $0.hasNutrition && !estimates.isRunning($0)
                && $0.note.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
        }
    }

    /// Logs a past entry again (or, while editing a line, turns that line into it), with its numbers.
    private func reuse(_ source: Meal) {
        dictation.stop()
        if let meal = editingLine {
            editingLine = nil
            meal.reuseEstimate(of: source)
        } else {
            let date = dateForNewEntry
            let meal = Meal(date: date, kind: MealKind.suggested(for: date))
            meal.reuseEstimate(of: source)
            withAnimation(.snappy) { context.insert(meal) }
            draft = ""
            draftBeforeDictation = ""
        }
        try? context.save()
    }

    /// A photo becomes a line of its own, with the cursor next to it for an optional note
    /// (anything typed so far is already there). Done on the line starts the estimate.
    private func addPhotoEntry(_ prepared: ImageProcessing.Prepared) {
        let date = dateForNewEntry
        let meal = Meal(
            date: date,
            kind: MealKind.suggested(for: date),
            note: trimmedDraft,
            photo: prepared.photo,
            thumbnail: prepared.thumbnail
        )
        withAnimation(.snappy) { context.insert(meal) }
        try? context.save()
        draft = ""
        pendingPhoto = meal
        startLineEdit(meal)
    }

    /// A scanned product already has its nutrition, so no estimate is needed.
    private func addBarcodeEntry(_ added: BarcodeSheet.Added) {
        let date = dateForNewEntry
        let item = added.item
        let meal = Meal(
            date: date,
            kind: MealKind.suggested(for: date),
            note: item.name,
            title: item.name,
            items: [item],
            estimateDescription: added.description,
            estimateReasoning: added.reasoning,
            estimateConfidence: added.confidence,
            sources: added.sources
        )
        withAnimation(.snappy) { context.insert(meal) }
        try? context.save()
    }

    /// The checkmark: stop listening and put what was heard into the line.
    private func keepDictation() {
        let heard = dictation.transcript
        applyLateDictation = true
        dictation.stop()
        isHoldingDictation = false
        if !heard.isEmpty { applyDictation(heard) }
    }

    private func applyDictation(_ heard: String) {
        let text = draftBeforeDictation.isEmpty ? heard : draftBeforeDictation + " " + heard
        if isEditingLine { lineDraft = text } else { draft = text }
    }

    private func toggleDictation() async {
        guard !dictation.isStarting else { return }
        if !dictation.isListening {
            applyLateDictation = false
            isHoldingDictation = true
            if isEditingLine {
                draftBeforeDictation = lineDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                draftBeforeDictation = trimmedDraft
                isTyping = true
            }
        }
        await dictation.toggle()
        // The microphone didn't start (no permission, unavailable): don't leave the bar up.
        if !dictation.isListening && dictation.transcript.isEmpty { isHoldingDictation = false }
    }

    private func startEstimate(_ meal: Meal) {
        guard autoEstimate else { return }
        if aiConsent {
            estimates.estimate(meal, in: context)
        } else if !aiAsked {
            // Ask once, the first time a line is finished.
            aiAsked = true
            isTyping = false
            pendingConsentMeal = meal
        }
    }

    private func delete(_ meal: Meal) {
        withAnimation { context.delete(meal) }
        try? context.save()
    }
}

/// One journal line: what you wrote on the left, Leo's progress or the calories on the right.
private struct EntryLine: View {
    @Environment(EstimateCenter.self) private var estimates
    let meal: Meal
    let onOpen: () -> Void
    let onRetry: () -> Void
    @AppStorage(PreferenceKeys.summarizeText) private var tidyEntries = false
    /// Set while this line is being edited in place.
    var editText: Binding<String>?
    var onEdit: () -> Void = {}
    var onCommit: () -> Void = {}
    @FocusState private var isFocused: Bool
    /// Set when this line's estimate finishes while it's on screen, so the calories animate in.
    @State private var justFinished = false

    var body: some View {
        HStack(alignment: meal.thumbnail == nil ? .firstTextBaseline : .center, spacing: 16) {
            if let data = meal.thumbnail, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 38, height: 38)
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    .onTapGesture { if meal.hasNutrition { onOpen() } }
                    .accessibilityHidden(true)
            }
            if let editText {
                TextField(meal.photo == nil ? "What did you eat?" : "Add a note (optional)", text: editText, axis: .vertical)
                    .font(.callout)
                    .lineSpacing(4)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .task {
                        // Focus once the field exists; setting it earlier is ignored.
                        isFocused = true
                    }
                    .onChange(of: isFocused) { _, focused in
                        // Leaving the line (keyboard swiped away, another field tapped) keeps what was typed.
                        if !focused { onCommit() }
                    }
                    .onChange(of: editText.wrappedValue) { _, text in
                        // Return saves, like Done.
                        if text.contains("\n") {
                            editText.wrappedValue = text.replacingOccurrences(of: "\n", with: " ")
                            onCommit()
                        }
                    }
            } else {
                TidyText(text: lineText, shimmerKey: showsTidy ? meal.tidyNote : "")
                    .contentShape(.rect)
                    .onTapGesture(perform: onEdit)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Edit this line")
            }
            if isChanged {
                PendingCircle()
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            } else {
            trailing
                .padding(.vertical, 6)
                .padding(.leading, 8)
                .contentShape(.rect)
                .onTapGesture { if meal.hasNutrition { onOpen() } }
                .accessibilityAddTraits(meal.hasNutrition ? .isButton : [])
                .accessibilityHint(meal.hasNutrition ? "Shows the nutrition details" : "")
                .padding(.vertical, -6)
            }
        }
        .animation(.snappy, value: isChanged)
    }

    /// True while the line is being edited and its text differs from what's saved.
    private var isChanged: Bool {
        guard let editText else { return false }
        let saved = meal.note.isEmpty && meal.photo == nil ? meal.title : meal.note
        return editText.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) != saved
    }

    private var showsTidy: Bool { tidyEntries || meal.tidyPinned }

    private var lineText: String {
        if showsTidy, !meal.tidyNote.isEmpty { return meal.tidyNote }
        if !meal.note.isEmpty { return meal.note }
        if !meal.title.isEmpty { return meal.title }
        return meal.photo != nil ? String(localized: "Meal photo") : meal.displayTitle
    }

    @ViewBuilder
    private var trailing: some View {
        Group {
            if estimates.isRunning(meal) {
                StageLabel(stage: estimates.stage(for: meal))
                    .transition(.blurReplace)
            } else if estimates.failure(for: meal) != nil {
                Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .transition(.blurReplace)
            } else if meal.hasNutrition {
                CalorieReveal(calories: meal.nutrition.calories, animatesIn: justFinished)
                    .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.5), value: estimates.isRunning(meal))
        .onChange(of: estimates.isRunning(meal)) { wasRunning, isRunning in
            if wasRunning && !isRunning { justFinished = true }
        }
    }
}

/// The calories beside a line. Right after an estimate they roll up from zero with a soft glow;
/// otherwise they just show.
private struct CalorieReveal: View {
    let calories: Double
    let animatesIn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double?
    @State private var glow = false
    @State private var landed = 0

    var body: some View {
        let value = shown ?? calories
        HStack(spacing: 3) {
            Text(value.rounded0)
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
            Text("kcal")
        }
        .font(.callout)
        .foregroundStyle(glow ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
        .scaleEffect(glow ? 1.06 : 1, anchor: .trailing)
        .sensoryFeedback(.success, trigger: landed)
        .onAppear {
            guard animatesIn, !reduceMotion else { return }
            shown = 0
            glow = true
            Task { @MainActor in
                withAnimation(.spring(duration: 0.9, bounce: 0.12)) { shown = calories }
                landed += 1
                try? await Task.sleep(for: .seconds(0.9))
                withAnimation(.smooth(duration: 0.6)) { glow = false }
                shown = nil
            }
        }
        .onChange(of: calories) { _, new in
            // A later edit or re-estimate rolls to the new number.
            withAnimation(.spring(duration: 0.7, bounce: 0.1)) { shown = new }
            shown = nil
        }
    }
}

/// A dashed ring beside a line that has been typed but not saved with Done yet.
private struct PendingCircle: View {
    var body: some View {
        Circle()
            .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3.5, 4]))
            .frame(width: 22, height: 22)
            .padding(.leading, 8)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            .accessibilityLabel("Not saved yet")
    }
}

/// "Searching", "Reading", "Calculating" while Leo works: a soft light sweeps across the word,
/// and each new stage blurs in over the last.
private struct StageLabel: View {
    let stage: EstimateStage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var text: String { stage.map { String(localized: $0.label) } ?? String(localized: "Thinking") }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "sparkle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
            Text(text)
                .id(text)
                .transition(.blurReplace(.upUp))
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .shimmer(isActive: !reduceMotion)
        .animation(.smooth(duration: 0.45), value: text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// A band of light that sweeps across the content every couple of seconds.
private struct Shimmer: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if isActive {
                TimelineView(.animation) { context in
                    let period = 1.6
                    let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                    GeometryReader { geo in
                        let band = geo.size.width * 0.6
                        LinearGradient(colors: [.clear, .white.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: band)
                            .offset(x: -band + (geo.size.width + band * 2) * phase)
                            .blendMode(.plusLighter)
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        }
    }
}

private extension View {
    func shimmer(isActive: Bool) -> some View { modifier(Shimmer(isActive: isActive)) }
}

/// The day's calories and macros, floating at the bottom of the page.
/// A gentle shrink while pressed, with no dimming or flash.
private struct SoftPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

private struct MacroPill: View {
    let total: Nutrition
    let onTap: () -> Void
    @AppStorage(GoalKeys.calories) private var calorieGoal = GoalKeys.defaultCalories

    var body: some View {
        Button {
            Haptics.tap()
            onTap()
        } label: {
            HStack(spacing: 14) {
                HStack(spacing: 5) {
                    CalorieDial(value: total.calories, goal: calorieGoal)
                    Text(total.calories.rounded0)
                        .fontWeight(.semibold)
                        .contentTransition(.numericText(value: total.calories))
                }
                dot
                macro("C", total.carbs, .macroCarbs)
                dot
                macro("P", total.protein, .macroProtein)
                dot
                macro("F", total.fat, .macroFat)
            }
            .font(.callout)
            .monospacedDigit()
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            // Not interactive: the glass press highlight plus the plain style's dimming flashed grey.
            .leoGlass(in: .capsule, interactive: false)
            .animation(.spring(duration: 0.9, bounce: 0.12), value: total.calories)
        }
        .buttonStyle(SoftPressStyle())
        .accessibilityLabel("\(total.calories.rounded0) of \(calorieGoal.rounded0) calories, \(total.protein.rounded0) grams protein, \(total.carbs.rounded0) grams carbs, \(total.fat.rounded0) grams fat")
        .accessibilityHint("Opens your goals")
    }

    private var dot: some View {
        Circle().fill(.quaternary).frame(width: 4, height: 4)
    }

    private func macro(_ letter: String, _ grams: Double, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(letter)
                .font(.footnote.weight(.bold))
                .foregroundStyle(color)
            Text(grams.rounded0)
                .fontWeight(.semibold)
                .contentTransition(.numericText(value: grams))
        }
    }
}

/// Warm, soft paper behind the page: light peach fading to white.
/// Leo's page background: warm cream at the top, near-white in the middle, a hint of lilac at the bottom.
/// In dark mode the same idea in deep tones, so white or grey cards sit on it cleanly.
struct PageBackground: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .pageTop, location: 0),
                .init(color: .pageMiddle, location: 0.45),
                .init(color: .pageBottom, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

extension Color {
    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        // @Sendable: SwiftUI also resolves colours on its background render thread during animations,
        // where a main-actor closure crashes the app.
        Color(UIColor { @Sendable traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    // Dark mode is a soft warm charcoal rather than near-black, so glass and text keep some depth.
    static let pageTop = adaptive(light: 0xFBF4EA, dark: 0x2B2622)
    static let pageMiddle = adaptive(light: 0xFEFCF9, dark: 0x211F20)
    static let pageBottom = adaptive(light: 0xF5F0FA, dark: 0x25212C)
    /// A raised card on the page: white in light mode, a lifted charcoal in dark mode.
    static let leoCard = adaptive(light: 0xFFFFFF, dark: 0x34302E)
}

/// A read-only view of a neighbouring day, shown while you swipe towards it.
private struct DayPreview: View {
    let meals: [Meal]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if meals.isEmpty {
                Text("Nothing logged")
                    .foregroundStyle(.tertiary)
            }
            ForEach(meals) { meal in
                EntryLine(meal: meal, onOpen: {}, onRetry: {})
                    .allowsHitTesting(false)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension Color {
    static let warmPeach = Color(red: 1.0, green: 0.72, blue: 0.48)
    static let macroCarbs = Color(red: 0.93, green: 0.29, blue: 0.47)
    static let macroProtein = Color(red: 0.96, green: 0.68, blue: 0.10)
    static let macroFat = Color(red: 0.72, green: 0.30, blue: 0.93)
}

#if DEBUG
#Preview {
    RootView()
        .modelContainer(SampleData.previewContainer)
}
#endif

/// A journal line's text. When the tidied wording arrives, a soft colour shimmer sweeps across
/// the line while the old words blur into the new ones.
private struct TidyText: View {
    let text: String
    /// Changes when new tidy text arrives; empty means nothing to celebrate.
    let shimmerKey: String

    @State private var sweep: CGFloat = -1
    @State private var isShimmering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            label(text)
                .id(text)
                .transition(.blurReplace)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.55), value: text)
        .overlay {
            if isShimmering {
                GeometryReader { proxy in
                    LinearGradient(
                        colors: [.clear, .purple.opacity(0.9), .pink.opacity(0.9), .orange.opacity(0.8), .clear],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * 0.7)
                    .offset(x: sweep * proxy.size.width * 1.7 - proxy.size.width * 0.35)
                }
                .mask(alignment: .leading) { label(text).frame(maxWidth: .infinity, alignment: .leading) }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .onChange(of: shimmerKey) { _, key in
            guard !key.isEmpty, !reduceMotion else { return }
            sweep = -0.2
            withAnimation(.easeOut(duration: 0.2)) { isShimmering = true }
            withAnimation(.easeInOut(duration: 1.1)) { sweep = 1 }
            Task {
                try? await Task.sleep(for: .milliseconds(1100))
                withAnimation(.easeOut(duration: 0.3)) { isShimmering = false }
            }
        }
        .sensoryFeedback(.selection, trigger: shimmerKey) { _, new in !new.isEmpty }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }
}
