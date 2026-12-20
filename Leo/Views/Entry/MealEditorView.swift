import SwiftUI
import SwiftData
import PhotosUI

struct MealEditorView: View {
    enum Mode {
        case new(date: Date)
        case edit(Meal)
    }

    let mode: Mode
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var recentMeals: [Meal]

    @AppStorage(AIKeys.consent) private var aiConsent = false
    @AppStorage(AIKeys.bias) private var biasRaw = EstimateBias.balanced.rawValue
    @AppStorage(AIKeys.autoEstimate) private var autoEstimate = true
    @AppStorage(AIKeys.asked) private var aiAsked = false
    @State private var estimateFailed = false

    // Entry fields
    @State private var date: Date
    @State private var kind: MealKind
    @State private var note: String
    @State private var title: String
    @State private var items: [FoodItem]
    @State private var reasoning: String
    @State private var confidence: Int
    @State private var sources: [EstimateSource]
    @State private var stage: EstimateStage?
    @State private var photo: Data?
    @State private var thumbnail: Data?
    @State private var previewImage: UIImage?
    /// The estimate's tidied text and the note it was made from; dropped on save if the note changed since.
    @State private var tidy: String
    @State private var tidySource: String
    /// The description the AI foods were worked out from. When it differs, Done estimates again.
    @State private var estimatedNote: String

    // Photo picking
    @State private var pickerItem: PhotosPickerItem?
    @State private var isShowingCamera = false
    @State private var isShowingLibrary = false
    @State private var isLoadingPhoto = false
    @State private var photoError = false

    // Nutrition
    @State private var isEstimating = false
    @State private var estimateError: String?
    @State private var saveAfterConsent = false
    @State private var isShowingConsent = false
    @State private var isShowingBarcode = false
    @State private var isShowingSaved = false
    @State private var editingItem: FoodItem?
    @State private var isAddingItem = false
    @State private var isSearchingFoods = false
    @State private var isNamingSavedMeal = false
    @State private var savedMealName = ""
    /// What to change, in the user's words ("it was 3 eggs, no salad"); Leo redoes the foods.
    @State private var changeRequest = ""
    @FocusState private var noteFocused: Bool
    @FocusState private var changeFocused: Bool

    init(mode: Mode) {
        self.mode = mode
        var recent = FetchDescriptor<Meal>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        recent.fetchLimit = 200
        _recentMeals = Query(recent)

        switch mode {
        case .new(let date):
            _date = State(initialValue: date)
            _kind = State(initialValue: MealKind.suggested(for: date))
            _note = State(initialValue: "")
            _title = State(initialValue: "")
            _items = State(initialValue: [])
            _reasoning = State(initialValue: "")
            _confidence = State(initialValue: 0)
            _sources = State(initialValue: [])
            _photo = State(initialValue: nil)
            _thumbnail = State(initialValue: nil)
            _previewImage = State(initialValue: nil)
            _tidy = State(initialValue: "")
            _tidySource = State(initialValue: "")
            _estimatedNote = State(initialValue: "")
        case .edit(let meal):
            _date = State(initialValue: meal.date)
            _kind = State(initialValue: meal.kind)
            _note = State(initialValue: meal.note)
            _title = State(initialValue: meal.title)
            _items = State(initialValue: meal.items)
            _reasoning = State(initialValue: meal.estimateReasoning)
            _confidence = State(initialValue: meal.estimateConfidence)
            _sources = State(initialValue: meal.sources)
            _photo = State(initialValue: meal.photo)
            _thumbnail = State(initialValue: meal.thumbnail)
            _previewImage = State(initialValue: meal.photo.flatMap(UIImage.init(data:)))
            _tidy = State(initialValue: meal.tidyNote)
            _tidySource = State(initialValue: meal.note)
            _estimatedNote = State(initialValue: meal.note.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private var isNew: Bool {
        if case .new = mode { return true }
        return false
    }

    private var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canEstimate: Bool { (photo != nil || !trimmedNote.isEmpty) && !isEstimating }
    private var canSave: Bool { photo != nil || !trimmedNote.isEmpty || !items.isEmpty }
    private var total: Nutrition { items.reduce(.zero) { $0 + $1.nutrition } }
    private var bias: EstimateBias { EstimateBias(rawValue: biasRaw) ?? .balanced }

    private var suggestions: [FoodItem] {
        let existing = Set(items.map { $0.name.lowercased() })
        return FoodSuggestions.recentFoods(from: recentMeals).filter { !existing.contains($0.name.lowercased()) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    titleBlock
                    if isNew && !suggestions.isEmpty { suggestionChips }
                    if previewImage != nil || isLoadingPhoto { photoCard }
                    if !items.isEmpty { totalCard }
                    if !items.isEmpty { changeCard }
                    actionsRow
                    itemsSection
                    if !reasoning.isEmpty { reasoningSection }
                    nameSection
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 32)
                .animation(.snappy, value: items)
                .animation(.snappy, value: isEstimating)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
            .presentationDragIndicator(.visible)
            .onAppear { if isNew && photo == nil { noteFocused = true } }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await loadPickedPhoto(item) }
            }
            .photosPicker(isPresented: $isShowingLibrary, selection: $pickerItem, matching: .images, photoLibrary: .shared())
            .fullScreenCover(isPresented: $isShowingCamera) {
                CameraPicker { image in
                    apply(ImageProcessing.prepare(image))
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $isShowingConsent) {
                AIConsentSheet(onAgree: {
                    aiConsent = true
                    Task { await runEstimate(thenSave: saveAfterConsent) }
                }, onDecline: {
                    // Declining from Done still saves the entry, just without calories.
                    if saveAfterConsent { save() }
                })
            }
            .fullScreenCover(isPresented: $isShowingBarcode) {
                BarcodeSheet { added in
                    withAnimation { items.append(added.item) }
                    // Keep where the scanned numbers came from with the meal's other references.
                    let known = Set(sources.map(\.url))
                    sources += added.sources.filter { !known.contains($0.url) }
                }
            }
            .sheet(isPresented: $isShowingSaved) {
                SavedMealsSheet { saved in useSavedMeal(saved) }
            }
            .sheet(item: $editingItem) { item in
                FoodItemEditor(item: item) { edited in
                    if let index = items.firstIndex(where: { $0.id == edited.id }) { items[index] = edited }
                    followRename(from: item.name, to: edited.name)
                } onDelete: {
                    items.removeAll { $0.id == item.id }
                }
            }
            .sheet(isPresented: $isSearchingFoods) {
                FoodSearchSheet { item in withAnimation { items.append(item) } }
            }
            .sheet(isPresented: $isAddingItem) {
                FoodItemEditor(item: nil) { item in withAnimation { items.append(item) } }
            }
            .alert("Couldn't use that photo", isPresented: $photoError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try a different photo.")
            }
            .alert("Couldn't estimate", isPresented: Binding(get: { estimateError != nil }, set: { if !$0 { estimateError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(estimateError ?? "")
            }
            .alert("Save as quick meal", isPresented: $isNamingSavedMeal) {
                TextField("Name", text: $savedMealName)
                Button("Save", action: saveAsQuickMeal)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Log these foods again with one tap from Saved meals.")
            }
        }
        .interactiveDismissDisabled(canSave)
    }

    // MARK: Sections

    /// The same header as Nutrition Details: a headline, then round glass buttons.
    private var header: some View {
        HStack(spacing: 10) {
            Text(isNew ? "New entry" : "Edit entry")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Menu {
                Button("Estimate again", systemImage: "sparkles") {
                    noteFocused = false
                    Task { await estimateTapped(thenSave: false) }
                }
                .disabled(!canEstimate)
                Button("Save as quick meal", systemImage: "star") {
                    savedMealName = title.isEmpty ? kind.title : title
                    isNamingSavedMeal = true
                }
                .disabled(items.isEmpty)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .leoGlass(in: .circle)
            }
            .tint(.primary)
            .accessibilityLabel("More")
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .leoGlass(in: .circle)
            }
            .buttonStyle(.haptic(.plain))
            .accessibilityLabel("Cancel")
            Button {
                Task { await saveTapped() }
            } label: {
                Image(systemName: "checkmark")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .leoGlass(in: .circle, tint: .accentColor)
            }
            .buttonStyle(.haptic(.plain))
            .disabled(!canSaveNow)
            .opacity(canSaveNow ? 1 : 0.4)
            .accessibilityLabel("Done")
        }
    }

    private var canSaveNow: Bool { canSave && !isLoadingPhoto && !isEstimating }

    /// What was eaten, as the page's title, with type and time underneath.
    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("What did you eat?", text: $note, axis: .vertical)
                .font(.title.bold())
                .lineLimit(1...6)
                .focused($noteFocused)
            HStack(spacing: 10) {
                Menu {
                    Picker("Type", selection: $kind) {
                        ForEach(MealKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                } label: {
                    Label(kind.title, systemImage: kind.symbol)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(.tint.opacity(0.14), in: .capsule)
                }
                .buttonStyle(.haptic(.plain))
                .accessibilityLabel("Meal type, \(kind.title)")
                Spacer(minLength: 4)
                DatePicker("When", selection: $date, in: ...Date.now.addingTimeInterval(60 * 60))
                    .labelsHidden()
            }
        }
        .padding(.top, -6)
    }

    /// The same calorie card as Nutrition Details.
    private var totalCard: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                FlameIcon()
                    .font(.title)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(total.calories.rounded0)
                        .scaledFont(36, weight: .bold, design: .rounded)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("total calories")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            MacroRow(nutrition: total, size: .large)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .card()
        .accessibilityElement(children: .combine)
    }

    /// Recent foods, one tap to add (new entries only).
    private var suggestionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions) { suggestion in
                    Button {
                        withAnimation { items.append(suggestion) }
                    } label: {
                        Label(suggestion.name, systemImage: "plus")
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.secondarySystemGroupedBackground), in: .capsule)
                    }
                    .buttonStyle(.haptic(.plain))
                    .accessibilityHint("Adds \(suggestion.name), \(suggestion.nutrition.calories.rounded0) calories")
                }
            }
        }
        .scrollClipDisabled()
    }

    /// Describe a correction and Leo redoes the foods to match.
    private var changeCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(.tint)
            TextField("Change with AI, e.g. \u{201C}3 eggs, no salad\u{201D}", text: $changeRequest, axis: .vertical)
                .lineLimit(1...4)
                .focused($changeFocused)
                .submitLabel(.send)
                .onSubmit { Task { await applyChange() } }
                .disabled(isEstimating)
            if !changeRequest.trimmingCharacters(in: .whitespaces).isEmpty {
                Button {
                    Task { await applyChange() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.tint)
                }
                .buttonStyle(.haptic(.plain))
                .disabled(isEstimating)
                .accessibilityLabel("Apply change")
            }
        }
        .card()
    }

    @ViewBuilder
    private var photoCard: some View {
        if let previewImage {
            Image(uiImage: previewImage)
                .resizable()
                .scaledToFill()
                .frame(height: 220)
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: 24, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button("Remove photo", systemImage: "xmark.circle.fill") {
                        withAnimation {
                            photo = nil
                            thumbnail = nil
                            self.previewImage = nil
                            pickerItem = nil
                        }
                    }
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.45))
                    .buttonStyle(.haptic(.plain))
                    .padding(12)
                }
                .accessibilityLabel("Meal photo")
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 80)
                .card()
        }
    }

    /// One compact row: estimate, add a photo, scan, or use a saved meal.
    private var actionsRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Menu {
                    if CameraPicker.isAvailable {
                        Button("Take Photo", systemImage: "camera") { isShowingCamera = true }
                    }
                    Button("Choose Photo", systemImage: "photo.on.rectangle") { isShowingLibrary = true }
                } label: {
                    ActionTile(title: "Photo", systemImage: "camera")
                }
                .buttonStyle(.haptic(.plain))

                Button { isShowingBarcode = true } label: {
                    ActionTile(title: "Barcode", systemImage: "barcode.viewfinder")
                }
                .buttonStyle(.haptic(.plain))

                Button { isShowingSaved = true } label: {
                    ActionTile(title: "Saved", systemImage: "star")
                }
                .buttonStyle(.haptic(.plain))
            }
            if isEstimating {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(stage.map { String(localized: $0.label) } ?? String(localized: "Thinking"))
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .padding(.horizontal, 4)
                .transition(.opacity)
            }
        }
    }

    /// Each food on its own card, as in Nutrition Details; tap one to change it.
    private var itemsSection: some View {
        section("Items") {
            VStack(spacing: 10) {
                ForEach(items) { item in
                    Button { editingItem = item } label: {
                        HStack(spacing: 12) {
                            Text(item.quantity.isEmpty ? item.name : "\(item.name) (\(item.quantity))")
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text("\(item.nutrition.calories.rounded0) kcal")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(.rect)
                        .card()
                    }
                    .buttonStyle(.haptic(.plain))
                    .accessibilityHint("Opens the food to change it")
                }
                VStack(spacing: 12) {
                    if items.isEmpty {
                        Text(autoEstimate && aiConsent
                             ? "Tap Done and Leo works out the calories."
                             : "Use … → Estimate again, scan a barcode, or add foods yourself.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: 0) {
                        Button { isSearchingFoods = true } label: {
                            Label("Search", systemImage: "magnifyingglass")
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        Divider().frame(height: 22)
                        Button { isAddingItem = true } label: {
                            Label("Add manually", systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 28)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.haptic(.plain))
                    .foregroundStyle(Color.accentColor)
                }
                .card()
            }
        }
    }

    /// The same section as Nutrition Details: confidence, then Leo's reasoning.
    private var reasoningSection: some View {
        section("Leo's thought process") {
            VStack(alignment: .leading, spacing: 14) {
                if confidence > 0 {
                    HStack(spacing: 12) {
                        ConfidenceRing(score: confidence)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Confidence level")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text(ConfidenceLevel(score: confidence).label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ConfidenceRing.color(for: confidence))
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(reasoning)
                    .font(.subheadline)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private var nameSection: some View {
        section("Name") {
            TextField("Optional", text: $title)
                .font(.subheadline)
                .card()
        }
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: Actions

    private func estimateTapped(thenSave: Bool) async {
        guard aiConsent else {
            aiAsked = true
            saveAfterConsent = thenSave
            isShowingConsent = true
            return
        }
        await runEstimate(thenSave: thenSave)
    }

    private func runEstimate(thenSave: Bool) async {
        isEstimating = true
        stage = nil
        defer { isEstimating = false; stage = nil }
        do {
            let result = try await NutritionEstimator.estimate(text: trimmedNote, photo: photo, bias: bias) { stage = $0 }
            withAnimation {
                // Replace earlier AI items, keep anything scanned or added by hand.
                items = items.filter { $0.source != .ai } + result.items
                if title.isEmpty { title = result.title }
                tidy = result.tidy
                tidySource = trimmedNote
                estimatedNote = trimmedNote
                reasoning = result.reasoning
                confidence = result.confidence
                sources = result.sources
            }
            if thenSave { save() }
        } catch {
            estimateError = error.localizedDescription
        }
    }

    /// Redoes the foods from what's there now plus the user's correction.
    private func applyChange() async {
        let request = changeRequest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty, !isEstimating else { return }
        guard aiConsent else {
            aiAsked = true
            saveAfterConsent = false
            isShowingConsent = true
            return
        }
        changeFocused = false
        // Send what's logged now as the earlier estimate, so Leo only changes what the correction changes.
        let before = trimmedNote.isEmpty ? items.map(\.name).formatted(.list(type: .and)) : trimmedNote
        let previous = NutritionEstimator.Previous(text: before, items: items)
        let text = "\(before). Change: \(request)"
        isEstimating = true
        stage = nil
        defer { isEstimating = false; stage = nil }
        do {
            let result = try await NutritionEstimator.estimate(text: text, photo: photo, bias: bias, previous: previous) { stage = $0 }
            withAnimation {
                items = result.items
                // The journal line follows the new foods; tidy runs again later.
                note = result.items.map(\.name).formatted(.list(type: .and))
                tidy = ""
                tidySource = ""
                estimatedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
                reasoning = result.reasoning
                confidence = result.confidence
                sources = result.sources
                changeRequest = ""
            }
        } catch {
            estimateError = error.localizedDescription
        }
    }

    private func saveTapped() async {
        let rewritten = !trimmedNote.isEmpty && trimmedNote != estimatedNote && items.contains { $0.source == .ai }
        let wantsEstimate = autoEstimate && canEstimate && (items.isEmpty || rewritten)
        // First Done on a new install: ask once, then estimate and save.
        if wantsEstimate && !aiConsent && !aiAsked {
            await estimateTapped(thenSave: true)
            return
        }
        if wantsEstimate && aiConsent && !estimateFailed {
            estimateError = nil
            await runEstimate(thenSave: false)
            // If the estimate failed, the alert explains why; a second Done saves without calories.
            if estimateError != nil { estimateFailed = true; return }
        }
        save()
    }

    private func useSavedMeal(_ saved: SavedMeal) {
        withAnimation {
            items += saved.items.map { item in
                var copy = item
                copy.id = UUID()
                copy.source = .saved
                return copy
            }
            if title.isEmpty { title = saved.name }
            if isNew { kind = saved.kind }
        }
    }

    private func saveAsQuickMeal() {
        let name = savedMealName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        context.insert(SavedMeal(name: name, kind: kind, items: items))
        try? context.save()
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem) async {
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            photoError = true
            return
        }
        apply(ImageProcessing.prepare(data))
    }

    private func apply(_ prepared: ImageProcessing.Prepared?) {
        guard let prepared else {
            photoError = true
            return
        }
        photo = prepared.photo
        thumbnail = prepared.thumbnail
        previewImage = UIImage(data: prepared.photo)
    }

    /// A food renamed in its editor ("Peaches in syrup" to "Peaches, drained") renames it in the
    /// entry's title and journal line too, so they don't keep naming what was changed.
    private func followRename(from old: String, to new: String) {
        let old = old.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !old.isEmpty, !new.isEmpty, old.caseInsensitiveCompare(new) != .orderedSame else { return }
        func renamed(_ text: String) -> String? {
            guard text.range(of: old, options: .caseInsensitive) != nil else { return nil }
            return text.replacingOccurrences(of: old, with: new, options: .caseInsensitive)
        }
        if let newTitle = renamed(title) { title = newTitle }
        if let newNote = renamed(note) {
            note = newNote
        } else if items.count == 1, photo == nil, !note.isEmpty {
            // A one-food line that words it differently ("tinned peaches") follows the food's new name.
            note = new
        } else {
            return
        }
        // The tidy wording was made from the old note; the journal tidies the new one again.
        tidy = ""
        tidySource = ""
        estimatedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentTidy = tidySource == trimmedNote ? tidy : ""
        switch mode {
        case .new:
            let meal = Meal(
                date: date,
                kind: kind,
                note: trimmedNote,
                title: cleanTitle,
                photo: photo,
                thumbnail: thumbnail,
                items: items,
                estimateReasoning: reasoning,
                estimateConfidence: confidence,
                sources: sources
            )
            meal.tidyNote = currentTidy
            context.insert(meal)
        case .edit(let meal):
            meal.date = date
            meal.kind = kind
            meal.note = trimmedNote
            meal.tidyNote = currentTidy
            meal.title = cleanTitle
            meal.photo = photo
            meal.thumbnail = thumbnail
            meal.items = items
            meal.estimateReasoning = reasoning
            meal.estimateConfidence = confidence
            meal.sources = sources
        }
        try? context.save()
        dismiss()
    }
}

nonisolated private struct ActionTile: View {
    let title: LocalizedStringKey
    let systemImage: String
    var isProminent = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(isProminent ? AnyShapeStyle(Color.white) : AnyShapeStyle(.tint))
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(
            isProminent ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.1)),
            in: .rect(cornerRadius: 14, style: .continuous)
        )
        .contentShape(.rect)
    }
}

#if DEBUG
#Preview {
    MealEditorView(mode: .new(date: .now))
        .modelContainer(SampleData.previewContainer)
}
#endif
