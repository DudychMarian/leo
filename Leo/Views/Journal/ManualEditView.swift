import SwiftUI
import SwiftData

/// Lets the user correct a meal's foods by hand. The totals follow the items.
struct ManualEditView: View {
    let meal: Meal
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var items: [EditableItem] = []
    @State private var isSearching = false
    @FocusState private var focused: Field?

    private enum Field: Hashable {
        case name(UUID), calories(UUID), carbs(UUID), protein(UUID), fat(UUID)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    totals
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Items")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.secondary)
                        ForEach($items) { $item in
                            itemCard($item)
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        }
                        Button { isSearching = true } label: {
                            Label("Search Foods", systemImage: "magnifyingglass")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .editCard(padding: 0)
                        }
                        .buttonStyle(.haptic(.plain))
                        .foregroundStyle(Color.accentColor)
                        Button {
                            let new = EditableItem()
                            withAnimation(.snappy) { items.append(new) }
                            focused = .name(new.id)
                        } label: {
                            Label("Add Item", systemImage: "plus.circle.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .editCard(padding: 0)
                        }
                        .buttonStyle(.haptic(.plain))
                        .foregroundStyle(Color.accentColor)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PageBackground())
            .navigationTitle("Edit Manually")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", action: save)
                        .buttonStyle(.haptic(.borderedProminent))
                        .disabled(items.contains { $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
                }
            }
        }
        .onAppear {
            if items.isEmpty { items = meal.items.map(EditableItem.init) }
        }
        .sheet(isPresented: $isSearching) {
            FoodSearchSheet { item in
                withAnimation(.snappy) { items.append(EditableItem(item)) }
            }
        }
    }

    private var total: Nutrition {
        items.reduce(.zero) { $0 + $1.nutrition }
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 12) {
                caloriesRow {
                    Text(total.calories.rounded0)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .inputBox()
                }
                HStack(spacing: 10) {
                    readOnlyField(icon: AnyView(dot(.macroCarbs)), label: "Carbs", value: grams(total.carbs))
                    readOnlyField(icon: AnyView(dot(.macroProtein)), label: "Protein", value: grams(total.protein))
                    readOnlyField(icon: AnyView(dot(.macroFat)), label: "Fat", value: grams(total.fat))
                }
            }
            .editCard()
            Text("Calculated automatically from items below")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
        }
    }

    private func readOnlyField(icon: AnyView, label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                icon.font(.footnote)
                Text(label).font(.footnote).foregroundStyle(.secondary)
            }
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }

    private func itemCard(_ item: Binding<EditableItem>) -> some View {
        let id = item.wrappedValue.id
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Name").font(.footnote).foregroundStyle(.secondary)
                TextField("e.g. Banana (1 medium)", text: item.name)
                    .focused($focused, equals: .name(id))
                    .inputBox()
            }
            Divider()
            caloriesRow {
                TextField("0", value: item.calories, format: .number.precision(.fractionLength(0...1)))
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                    .focused($focused, equals: .calories(id))
                    .inputBox()
            }
            HStack(spacing: 10) {
                numberField(icon: AnyView(dot(.macroCarbs)), label: "Carbs", value: item.carbs, field: .carbs(id))
                numberField(icon: AnyView(dot(.macroProtein)), label: "Protein", value: item.protein, field: .protein(id))
                numberField(icon: AnyView(dot(.macroFat)), label: "Fat", value: item.fat, field: .fat(id))
            }
            Button(role: .destructive) {
                withAnimation(.snappy) { items.removeAll { $0.id == id } }
            } label: {
                Text("Remove")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.red.opacity(0.12), in: .rect(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.haptic(.plain))
            .foregroundStyle(.red)
        }
        .editCard()
    }

    private func numberField(icon: AnyView, label: LocalizedStringKey, value: Binding<Double>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                icon.font(.footnote)
                Text(label).font(.footnote).foregroundStyle(.secondary)
            }
            TextField("0", value: value, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($focused, equals: field)
                .inputBox()
        }
    }

    private func caloriesRow<Field: View>(@ViewBuilder field: () -> Field) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                FlameIcon().font(.footnote)
                Text("Calories").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(width: 96, alignment: .leading)
            field()
        }
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 7, height: 7)
    }

    private func grams(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    private func save() {
        meal.items = items.map { $0.foodItem }
        try? context.save()
        dismiss()
    }
}

/// A food item while it is being edited.
private struct EditableItem: Identifiable {
    var id = UUID()
    var name = ""
    var calories = 0.0
    var protein = 0.0
    var carbs = 0.0
    var fat = 0.0
    private var original: FoodItem?

    init() {}

    init(_ item: FoodItem) {
        id = item.id
        name = item.quantity.isEmpty ? item.name : "\(item.name) (\(item.quantity))"
        calories = item.nutrition.calories
        protein = item.nutrition.protein
        carbs = item.nutrition.carbs
        fat = item.nutrition.fat
        original = item
    }

    var nutrition: Nutrition { Nutrition(calories: calories, protein: protein, carbs: carbs, fat: fat) }

    /// Keeps the original item untouched when nothing changed, so an AI item stays an AI item.
    var foodItem: FoodItem {
        if let original, original.nutrition == nutrition,
           name == (original.quantity.isEmpty ? original.name : "\(original.name) (\(original.quantity))") {
            return original
        }
        return FoodItem(id: id, name: name.trimmingCharacters(in: .whitespaces), quantity: "", nutrition: nutrition, source: .manual, confidence: nil)
    }
}

private extension View {
    func editCard(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }

    func inputBox() -> some View {
        padding(.horizontal, 14)
            .frame(height: 44)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
    }
}
