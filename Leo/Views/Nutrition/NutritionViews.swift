import SwiftUI

/// "520 kcal · P 26 · C 51 · F 20"
struct MacroLine: View {
    let nutrition: Nutrition
    var showsCalories = true

    var body: some View {
        HStack(spacing: 8) {
            if showsCalories {
                Text("\(nutrition.calories.rounded0) kcal")
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
            }
            Text("P \(nutrition.protein.rounded0)")
            Text("C \(nutrition.carbs.rounded0)")
            Text("F \(nutrition.fat.rounded0)")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(nutrition.calories.rounded0) calories, \(nutrition.protein.rounded0) grams protein, \(nutrition.carbs.rounded0) grams carbs, \(nutrition.fat.rounded0) grams fat"
        )
    }
}

struct FoodItemRow: View {
    let item: FoodItem

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .foregroundStyle(.primary)
                HStack(spacing: 6) {
                    Text(item.quantity)
                    if item.confidence == .low {
                        Label("Rough guess", systemImage: "questionmark.circle")
                            .labelStyle(.titleAndIcon)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(item.nutrition.calories.rounded0) kcal")
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                MacroCaption(nutrition: item.nutrition)
            }
        }
        .contentShape(.rect)
    }
}

/// "C 27 · P 1 · F 0" in Leo's macro colours, always in that order.
struct MacroCaption: View {
    let nutrition: Nutrition

    var body: some View {
        HStack(spacing: 4) {
            part("C", nutrition.carbs, .macroCarbs)
            Text("·")
            part("P", nutrition.protein, .macroProtein)
            Text("·")
            part("F", nutrition.fat, .macroFat)
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }

    private func part(_ letter: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 2) {
            Text(letter).fontWeight(.semibold).foregroundStyle(color)
            Text(value.rounded0)
        }
    }
}

/// Totals for a meal: calories big, macros underneath.
struct NutritionTotals: View {
    let nutrition: Nutrition

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(nutrition.calories.rounded0)
                .font(.largeTitle.bold())
                .monospacedDigit()
                .contentTransition(.numericText())
            Text("kcal")
                .foregroundStyle(.secondary)
            Spacer()
            MacroColumn(label: "Carbs", grams: nutrition.carbs)
            MacroColumn(label: "Protein", grams: nutrition.protein)
            MacroColumn(label: "Fat", grams: nutrition.fat)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MacroColumn: View {
    let label: LocalizedStringKey
    let grams: Double

    var body: some View {
        VStack(spacing: 2) {
            Text("\(grams.rounded0) g")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 52)
    }
}

/// Add or change one food's name, portion and nutrition by hand.
/// Used by Edit entry ("Add food manually", tapping a food) and by Build a Meal.
struct FoodItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: FoodItem
    /// Nutrition for one of whatever the portion says; the amount stepper multiplies it.
    @State private var base: Nutrition
    @State private var amount: Double = 1
    @FocusState private var focus: Field?
    @AppStorage(AIKeys.consent) private var aiConsent = false
    /// "No syrup", "made with oat milk"…: the AI applies it to this food.
    @State private var changeText = ""
    @State private var isAdjusting = false
    @State private var adjustNote: String?
    @State private var adjustError: String?
    @State private var beforeAdjust: (item: FoodItem, base: Nutrition, amount: Double)?
    let isNew: Bool
    let onSave: (FoodItem) -> Void
    let onDelete: (() -> Void)?

    private enum Field: Hashable { case name, portion, change, calories, carbs, protein, fat }

    init(item: FoodItem?, onSave: @escaping (FoodItem) -> Void, onDelete: (() -> Void)? = nil) {
        let start = item ?? FoodItem(name: "", quantity: "1 serving", nutrition: .zero, source: .manual)
        _item = State(initialValue: start)
        _base = State(initialValue: start.nutrition)
        isNew = item == nil
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var canSave: Bool { !item.name.trimmingCharacters(in: .whitespaces).isEmpty }

    /// What the macros add up to (4 kcal per gram of carbs or protein, 9 per gram of fat).
    private var macroCalories: Double {
        item.nutrition.carbs * 4 + item.nutrition.protein * 4 + item.nutrition.fat * 9
    }

    private var showsMacroHint: Bool {
        let fromMacros = macroCalories
        guard fromMacros >= 5 else { return false }
        return abs(fromMacros - item.nutrition.calories) > max(15, fromMacros * 0.15)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    nameCard
                    if aiConsent && canSave { changeCard }
                    caloriesCard
                    macroTiles
                    if showsMacroHint { macroHint }
                    if let onDelete, !isNew {
                        Button(role: .destructive) {
                            onDelete()
                            dismiss()
                        } label: {
                            Label("Remove food", systemImage: "trash")
                                .font(.callout.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Color.red.opacity(0.12), in: .rect(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.haptic(.plain))
                        .foregroundStyle(.red)
                        .padding(.top, 6)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .animation(.snappy, value: showsMacroHint)
                .animation(.snappy, value: adjustNote)
                .animation(.snappy, value: adjustError)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PageBackground())
            .navigationTitle(isNew ? "Add food" : "Edit food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }.fontWeight(.semibold)
                }
            }
            .onAppear { if isNew { focus = .name } }
        }
    }

    // MARK: Parts

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Food name", text: $item.name)
                .font(.title3.weight(.semibold))
                .focused($focus, equals: .name)
                .submitLabel(.next)
                .onSubmit { focus = .portion }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
            Divider().padding(.leading, 16)
            HStack(spacing: 12) {
                TextField("Portion, e.g. 1 cup or 150 g", text: $item.quantity)
                    .focused($focus, equals: .portion)
                    .submitLabel(.next)
                    .onSubmit { focus = .calories }
                amountStepper
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(minHeight: 50)
        }
        .background(Color.leoCard, in: .rect(cornerRadius: 18, style: .continuous))
    }

    /// Describe a change in words and the AI updates the name, portion and numbers.
    private var changeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                TextField("Describe a change, e.g. no syrup", text: $changeText)
                    .focused($focus, equals: .change)
                    .submitLabel(.go)
                    .onSubmit { Task { await applyChange() } }
                    .disabled(isAdjusting)
                if isAdjusting {
                    ProgressView()
                        .frame(width: 30, height: 30)
                } else {
                    Button {
                        Task { await applyChange() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.haptic(.plain))
                    .foregroundStyle(trimmedChange.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
                    .disabled(trimmedChange.isEmpty)
                    .accessibilityLabel("Apply change")
                }
            }
            if let adjustNote {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(adjustNote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if beforeAdjust != nil {
                        Button("Undo", action: undoChange)
                            .font(.footnote.weight(.semibold))
                            .buttonStyle(.haptic(.plain))
                            .foregroundStyle(.tint)
                    }
                }
                .transition(.opacity)
            }
            if let adjustError {
                Text(adjustError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.leoCard, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { focus = .change }
    }

    /// Half, one, one and a half… scales every number from the portion as entered.
    private var amountStepper: some View {
        HStack(spacing: 0) {
            stepButton("minus", enabled: amount > 0.5) { setAmount(amount - 0.5) }
            Text("\u{00D7}\(amount.formatted(.number.precision(.fractionLength(0...1))))")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 40)
                .contentTransition(.numericText(value: amount))
            stepButton("plus", enabled: amount < 10) { setAmount(amount + 0.5) }
        }
        .background(Color.primary.opacity(0.06), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Amount")
        .accessibilityValue("\(amount.formatted()) times the portion")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: setAmount(min(10, amount + 0.5))
            case .decrement: setAmount(max(0.5, amount - 0.5))
            @unknown default: break
            }
        }
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .frame(width: 32, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.haptic(.plain))
        .foregroundStyle(enabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
        .disabled(!enabled)
    }

    private var caloriesCard: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("0", value: caloriesBinding, format: .number.precision(.fractionLength(0)))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .monospacedDigit()
                    .fixedSize()
                    .focused($focus, equals: .calories)
                Text("kcal")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Text("Calories")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color.leoCard, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { focus = .calories }
    }

    private var macroTiles: some View {
        HStack(spacing: 10) {
            macroTile("Carbs", value: binding(\.carbs), color: .macroCarbs, field: .carbs)
            macroTile("Protein", value: binding(\.protein), color: .macroProtein, field: .protein)
            macroTile("Fat", value: binding(\.fat), color: .macroFat, field: .fat)
        }
    }

    private func macroTile(_ title: LocalizedStringKey, value: Binding<Double>, color: Color, field: Field) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                TextField("0", value: value, format: .number.precision(.fractionLength(0...1)))
                    .font(.title2.weight(.semibold))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .fixedSize()
                    .focused($focus, equals: field)
                Text("g")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.leoCard, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(color.opacity(focus == field ? 0.8 : 0), lineWidth: 1.5)
        }
        .contentShape(.rect)
        .onTapGesture { focus = field }
    }

    private var macroHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "function")
                .foregroundStyle(.secondary)
            Text("Macros add up to \(macroCalories.rounded0) kcal")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Use") {
                withAnimation(.snappy) { caloriesBinding.wrappedValue = macroCalories.rounded() }
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.haptic(.plain))
            .foregroundStyle(.tint)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.leoCard.opacity(0.6), in: .rect(cornerRadius: 14, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: Values

    private var caloriesBinding: Binding<Double> { binding(\.calories) }

    /// Typing a number sets it for the current amount; the base keeps up so the stepper still scales from it.
    private func binding(_ keyPath: WritableKeyPath<Nutrition, Double>) -> Binding<Double> {
        Binding {
            item.nutrition[keyPath: keyPath]
        } set: { newValue in
            item.nutrition[keyPath: keyPath] = newValue
            base[keyPath: keyPath] = amount > 0 ? newValue / amount : newValue
        }
    }

    private func setAmount(_ newAmount: Double) {
        let clamped = min(10, max(0.5, newAmount))
        withAnimation(.snappy) {
            amount = clamped
            item.nutrition = base * clamped
        }
    }

    private var trimmedChange: String { changeText.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The portion as it would be saved, so the AI sees "1.5 × 1 cup" when the stepper is at ×1.5.
    private var effectiveQuantity: String {
        let quantity = item.quantity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard amount != 1 else { return quantity }
        let times = amount.formatted(.number.precision(.fractionLength(0...1)))
        return quantity.isEmpty ? "\(times) servings" : "\(times) \u{00D7} \(quantity)"
    }

    private struct AdjustFood: Codable {
        let name: String
        let quantity: String
        let calories: Double
        let protein_g: Double
        let carbs_g: Double
        let fat_g: Double
    }
    private struct AdjustRequest: Encodable { let food: AdjustFood; let change: String }
    private struct AdjustResponse: Decodable { let food: AdjustFood; let note: String? }

    private func applyChange() async {
        let change = trimmedChange
        guard !change.isEmpty, !isAdjusting, canSave else { return }
        focus = nil
        isAdjusting = true
        adjustError = nil
        defer { isAdjusting = false }
        let n = item.nutrition
        let request = AdjustRequest(
            food: AdjustFood(name: item.name.trimmingCharacters(in: .whitespacesAndNewlines), quantity: effectiveQuantity,
                             calories: n.calories, protein_g: n.protein, carbs_g: n.carbs, fat_g: n.fat),
            change: change
        )
        let answer: AdjustResponse
        do {
            let data = try await LeoAPI.send("adjust", method: "POST", json: request, timeout: 45)
            answer = try JSONDecoder().decode(AdjustResponse.self, from: data)
        } catch let failure as LeoAPI.Failure {
            adjustError = failure.message
            return
        } catch {
            adjustError = String(localized: "Couldn't apply that change. Try again.")
            return
        }
        beforeAdjust = (item, base, amount)
        let f = answer.food
        withAnimation(.snappy) {
            item.name = f.name
            item.quantity = f.quantity
            item.nutrition = Nutrition(calories: f.calories, protein: f.protein_g, carbs: f.carbs_g, fat: f.fat_g)
            // The answer is for the whole portion, so the stepper starts again from ×1.
            base = item.nutrition
            amount = 1
            item.source = .manual
            let note = answer.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            adjustNote = note.isEmpty ? String(localized: "Updated: \(change)") : note
            changeText = ""
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func undoChange() {
        guard let before = beforeAdjust else { return }
        withAnimation(.snappy) {
            item = before.item
            base = before.base
            amount = before.amount
            adjustNote = nil
            beforeAdjust = nil
        }
    }

    private func save() {
        var edited = item
        edited.name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.quantity = edited.quantity.trimmingCharacters(in: .whitespacesAndNewlines)
        // Say how much in the portion, so "1 cup" eaten twice reads "2 × 1 cup".
        if amount != 1 {
            let times = amount.formatted(.number.precision(.fractionLength(0...1)))
            edited.quantity = edited.quantity.isEmpty ? "\(times) servings" : "\(times) \u{00D7} \(edited.quantity)"
        }
        if isNew || edited != item || amount != 1 { edited.source = .manual }
        onSave(edited)
        dismiss()
    }
}

struct NumberField: View {
    let title: LocalizedStringKey
    let unit: String
    @Binding var value: Double

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField(title, value: $value, format: .number.precision(.fractionLength(0...1)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                Text(unit)
                    .foregroundStyle(.secondary)
            }
        } label: {
            Text(title)
        }
    }
}
