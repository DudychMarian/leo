import SwiftUI
import SwiftData

/// Build a meal from its ingredients (breakfast, a recipe, a plate) and save it as one journal line.
/// Type an ingredient and Leo estimates it; tap one to fix its numbers; search the food database for exact products.
struct MealBuilderView: View {
    enum Mode {
        case new(date: Date)
        case edit(Meal)
    }

    let mode: Mode
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(AIKeys.bias) private var biasRaw = EstimateBias.balanced.rawValue

    @State private var kind: MealKind
    @State private var name: String
    @State private var items: [FoodItem]
    /// Typed ingredients still being estimated, in the order they were added.
    @State private var pending: [Pending] = []
    @State private var newIngredient = ""
    @State private var editingItem: FoodItem?
    @State private var isSearching = false
    /// The ingredient whose Delete is showing after a swipe; one at a time.
    @State private var swipedItem: UUID?
    @FocusState private var isAddFocused: Bool

    struct Pending: Identifiable {
        let id = UUID()
        let text: String
        var failed = false
    }

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .new(let date):
            _kind = State(initialValue: MealKind.suggested(for: date))
            _name = State(initialValue: "")
            _items = State(initialValue: [])
        case .edit(let meal):
            _kind = State(initialValue: meal.kind)
            _name = State(initialValue: meal.title == meal.kind.title ? "" : meal.title)
            _items = State(initialValue: meal.items)
        }
    }

    private var total: Nutrition { items.reduce(.zero) { $0 + $1.nutrition } }
    private var isEstimating: Bool { pending.contains { !$0.failed } }
    private var canSave: Bool { !items.isEmpty && !isEstimating }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    kindPicker
                    nameField
                    totalsCard
                    ingredientsSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PageBackground())
            .navigationTitle(isEditing ? "Edit Meal" : "Build a Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .sheet(item: $editingItem) { item in
                FoodItemEditor(item: item) { updated in
                    if let index = items.firstIndex(where: { $0.id == updated.id }) { items[index] = updated }
                } onDelete: {
                    withAnimation(.snappy) { items.removeAll { $0.id == item.id } }
                }
            }
            .sheet(isPresented: $isSearching) {
                FoodSearchSheet { item in withAnimation(.snappy) { items.append(item) } }
            }
            .onAppear { if !isEditing { isAddFocused = true } }
        }
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    // MARK: Sections

    private var kindPicker: some View {
        ScrollViewReader { reader in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MealKind.allCases) { option in
                    Button {
                        withAnimation(.snappy) {
                            kind = option
                            reader.scrollTo(option, anchor: .center)
                        }
                    } label: {
                        Label(option.title, systemImage: option.symbol)
                            .font(.subheadline.weight(kind == option ? .semibold : .regular))
                            .foregroundStyle(kind == option ? .white : .primary)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(kind == option ? Color.accentColor : Color.primary.opacity(0.06), in: .capsule)
                    }
                    .buttonStyle(.haptic(.plain))
                    .id(option)
                }
            }
        }
        .scrollClipDisabled()
        // The chosen type (picked from the time of day) is always in view.
        .onAppear { reader.scrollTo(kind, anchor: .center) }
        }
    }

    private var nameField: some View {
        TextField(kind.title, text: $name)
            .font(.title2.weight(.semibold))
            .submitLabel(.next)
            .onSubmit { isAddFocused = true }
            .accessibilityLabel("Meal name")
    }

    private var totalsCard: some View {
        HStack(spacing: 0) {
            stat("kcal", total.calories, .primary)
            stat("Carbs", total.carbs, .macroCarbs, unit: "g")
            stat("Protein", total.protein, .macroProtein, unit: "g")
            stat("Fat", total.fat, .macroFat, unit: "g")
        }
        .padding(.vertical, 14)
        .background(Color.leoCard, in: .rect(cornerRadius: 18, style: .continuous))
        .animation(.snappy, value: total)
    }

    private func stat(_ title: LocalizedStringKey, _ value: Double, _ color: Color, unit: String = "") -> some View {
        VStack(spacing: 2) {
            Text(value.rounded0 + unit)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(color == .primary ? .secondary : color)
        }
        .frame(maxWidth: .infinity)
    }

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ingredients")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                ForEach(items) { item in
                    ingredientRow(item)
                        .swipeToDelete(id: item.id, open: $swipedItem) { remove(item) }
                    divider
                }
                ForEach(pending) { entry in
                    pendingRow(entry)
                    divider
                }
                addRow
            }
            .background(Color.leoCard)
            .clipShape(.rect(cornerRadius: 18, style: .continuous))

            Button { isSearching = true } label: {
                Label("Search food database", systemImage: "magnifyingglass")
                    .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.haptic(.plain))
            .foregroundStyle(Color.accentColor)
            .padding(.leading, 4)
            .padding(.top, 6)

            Text("Type each ingredient with its amount, like \u{201C}2 eggs\u{201D} or \u{201C}30g oats\u{201D}. Tap one to change it, swipe left to remove it.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private var divider: some View {
        Divider().padding(.leading, 16)
    }

    private func remove(_ item: FoodItem) {
        withAnimation(.snappy) { items.removeAll { $0.id == item.id } }
    }

    private func ingredientRow(_ item: FoodItem) -> some View {
        Button {
            if swipedItem != nil { swipedItem = nil } else { editingItem = item }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.name)
                        .font(.callout)
                        .foregroundStyle(.primary)
                    if !item.quantity.isEmpty {
                        Text(item.quantity)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text("\(item.nutrition.calories.rounded0) kcal")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.haptic(.plain))
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editingItem = item }
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
        }
        .transition(.opacity)
    }

    private func pendingRow(_ entry: Pending) -> some View {
        HStack(spacing: 12) {
            Text(entry.text)
                .foregroundStyle(entry.failed ? .secondary : .primary)
            Spacer(minLength: 8)
            if entry.failed {
                Button("Retry") { retry(entry) }
                    .font(.callout.weight(.medium))
                    .buttonStyle(.haptic(.plain))
                Button {
                    withAnimation(.snappy) { pending.removeAll { $0.id == entry.id } }
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.haptic(.plain))
                .accessibilityLabel("Remove")
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .transition(.opacity)
    }

    private var addRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            TextField("Add an ingredient", text: $newIngredient)
                .focused($isAddFocused)
                .submitLabel(.done)
                .onSubmit(addTyped)
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
    }

    // MARK: Actions

    /// Adds what was typed and keeps the field ready for the next ingredient.
    private func addTyped() {
        let text = newIngredient.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        newIngredient = ""
        let entry = Pending(text: text)
        withAnimation(.snappy) { pending.append(entry) }
        isAddFocused = true
        estimate(entry)
    }

    private func retry(_ entry: Pending) {
        guard let index = pending.firstIndex(where: { $0.id == entry.id }) else { return }
        pending[index].failed = false
        estimate(pending[index])
    }

    private func estimate(_ entry: Pending) {
        let bias = EstimateBias(rawValue: biasRaw) ?? .balanced
        Task {
            do {
                let result = try await NutritionEstimator.estimate(text: entry.text, photo: nil, bias: bias)
                withAnimation(.snappy) {
                    pending.removeAll { $0.id == entry.id }
                    items.append(contentsOf: result.items)
                }
            } catch {
                if let index = pending.firstIndex(where: { $0.id == entry.id }) {
                    withAnimation(.snappy) { pending[index].failed = true }
                }
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = items.map(\.name)
        // The line reads as the meal's name, or else as its ingredients.
        let note = trimmed.isEmpty ? names.formatted(.list(type: .and)) : trimmed
        switch mode {
        case .new(let date):
            let meal = Meal(date: date, kind: kind, note: note, title: trimmed.isEmpty ? kind.title : trimmed, items: items)
            meal.estimateDescription = names.joined(separator: ", ")
            withAnimation(.snappy) { context.insert(meal) }
        case .edit(let meal):
            meal.kind = kind
            meal.title = trimmed.isEmpty ? kind.title : trimmed
            meal.items = items
            meal.note = note
            meal.tidyNote = ""
            meal.estimateDescription = names.joined(separator: ", ")
        }
        try? context.save()
        dismiss()
    }
}

// MARK: Swipe to delete

private extension View {
    /// Swipe left to show a Delete button inside the card; a long swipe deletes at once.
    func swipeToDelete(id: UUID, open: Binding<UUID?>, onDelete: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(id: id, open: open, onDelete: onDelete))
    }
}

private struct SwipeToDelete: ViewModifier {
    let id: UUID
    @Binding var open: UUID?
    let onDelete: () -> Void

    @State private var offset: CGFloat = 0
    @State private var isSwiping = false
    @State private var width: CGFloat = 0
    private let buttonWidth: CGFloat = 80

    private var restingOffset: CGFloat { open == id ? -buttonWidth : 0 }

    func body(content: Content) -> some View {
        content
            .background(Color.leoCard)
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset < 0 {
                    Button(action: delete) {
                        Image(systemName: "trash.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: max(buttonWidth, -offset))
                            .frame(maxHeight: .infinity)
                            .background(Color.deleteRed)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete")
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // A UIKit pan that only starts on a sideways drag, so up and down still scrolls the page.
            .gesture(SidewaysPan(onChange: dragChanged, onEnd: dragEnded))
            .onChange(of: open) { _, newValue in
                if newValue != id, !isSwiping { withAnimation(.snappy) { offset = 0 } }
            }
            .accessibilityAction(named: "Delete", delete)
    }

    private func dragChanged(_ dx: CGFloat) {
        if !isSwiping {
            isSwiping = true
            if open != id { open = nil }
        }
        let proposed = restingOffset + dx
        offset = proposed > 0 ? proposed * 0.15 : proposed
    }

    private func dragEnded(_ dx: CGFloat, _ velocity: CGFloat) {
        guard isSwiping else { return }
        isSwiping = false
        let end = restingOffset + dx + velocity * 0.15
        if -end > width * 0.6 {
            delete()
        } else if -end > buttonWidth / 2 {
            open = id
            withAnimation(.snappy) { offset = -buttonWidth }
        } else {
            open = nil
            withAnimation(.snappy) { offset = 0 }
        }
    }

    private func delete() {
        Haptics.tap()
        withAnimation(.snappy(duration: 0.2)) { offset = -width }
        open = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { onDelete() }
    }
}

private extension Color {
    /// A warm red that sits with the app's macro colours, lighter in dark mode.
    static let deleteRed = Color(UIColor { @Sendable traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.93, green: 0.36, blue: 0.40, alpha: 1)
            : UIColor(red: 0.90, green: 0.27, blue: 0.32, alpha: 1)
    })
}

/// A pan gesture that begins only when the finger moves more sideways than up or down.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let onChange: (CGFloat) -> Void
    let onEnd: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let dx = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: onChange(dx)
        case .ended, .cancelled, .failed: onEnd(dx, pan.velocity(in: pan.view).x)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.2
        }
    }
}
