import SwiftUI

/// Search Open Food Facts, USDA and FatSecret (through Leo's server), pick a food and how much,
/// and add it without asking the AI.
struct FoodSearchSheet: View {
    let onAdd: (FoodItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [FoodDatabase.Food] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var picked: FoodDatabase.Food?
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    Label(errorMessage, systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.secondary)
                } else if results.isEmpty, !isSearching, query.trimmingCharacters(in: .whitespaces).count >= 2 {
                    ContentUnavailableView.search(text: query)
                }
                ForEach(results) { food in
                    Button { picked = food } label: { FoodResultRow(food: food) }
                        .buttonStyle(.haptic(.plain))
                }
            }
            .overlay {
                if isSearching && results.isEmpty { ProgressView() }
                if query.isEmpty {
                    ContentUnavailableView(
                        "Search foods",
                        systemImage: "magnifyingglass",
                        description: Text("Brands, supermarket products and everyday foods from Open Food Facts and USDA.")
                    )
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Banana, Greek yogurt, Coca-Cola…")
            .searchFocused($isSearchFocused)
            .onAppear { isSearchFocused = true }
            .task(id: query) { await search() }
            .navigationTitle("Search Foods")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(item: $picked) { food in
                FoodAmountView(food: food) { item in
                    onAdd(item)
                    dismiss()
                }
            }
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else {
            results = []
            errorMessage = nil
            return
        }
        // Wait until typing pauses.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await FoodDatabase.search(text)
            guard !Task.isCancelled else { return }
            results = found
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

private struct FoodResultRow: View {
    let food: FoodDatabase.Food

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(food.name).lineLimit(2)
                Text([food.brand, food.serving].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(food.perServing.calories.rounded0) kcal").monospacedDigit()
                MacroCaption(nutrition: food.perServing.nutrition)
            }
        }
        .contentShape(.rect)
    }
}

/// Choose how much: servings, or grams when the weight is known.
private struct FoodAmountView: View {
    let food: FoodDatabase.Food
    let onAdd: (FoodItem) -> Void

    private enum Unit: Hashable { case servings, grams }
    @State private var unit = Unit.servings
    @State private var servings = 1.0
    @State private var grams = 100.0

    private var per100g: Nutrition? {
        if let per100g = food.per100g { return per100g.nutrition }
        if let weight = food.servingGrams, weight > 0 { return food.perServing.nutrition * (100 / weight) }
        return nil
    }

    private var nutrition: Nutrition {
        if unit == .grams, let per100g { return per100g * (grams / 100) }
        return food.perServing.nutrition * servings
    }

    private var quantity: String {
        if unit == .grams { return "\(grams.rounded0) g" }
        let count = servings.formatted(.number.precision(.fractionLength(0...2)))
        return servings == 1 ? food.serving : "\(count) × \(food.serving)"
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(food.displayName).font(.headline)
                    Text("Per \(food.serving): \(food.perServing.calories.rounded0) kcal")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Section("How much?") {
                if per100g != nil {
                    Picker("Amount in", selection: $unit) {
                        Text("Servings").tag(Unit.servings)
                        Text("Grams").tag(Unit.grams)
                    }
                    .pickerStyle(.segmented)
                }
                if unit == .servings {
                    Stepper(value: $servings, in: 0.25...20, step: 0.25) {
                        Text("\(servings.formatted(.number.precision(.fractionLength(0...2)))) × \(food.serving)")
                    }
                } else {
                    NumberField(title: "Weight", unit: "g", value: $grams)
                }
            }
            Section {
                HStack {
                    Text("\(nutrition.calories.rounded0) kcal")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                    Spacer()
                    MacroCaption(nutrition: nutrition)
                }
            } footer: {
                Text("From \(food.sourceName). Values are as published and may not match every recipe or country.")
            }
            Section {
                Button {
                    onAdd(FoodItem(name: food.displayName, quantity: quantity, nutrition: nutrition, source: .database, confidence: .high))
                } label: {
                    Text("Add").frame(maxWidth: .infinity)
                }
                .buttonStyle(.haptic(.borderedProminent))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("Amount")
        .navigationBarTitleDisplayMode(.inline)
    }
}
