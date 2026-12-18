import SwiftUI
import SwiftData

/// Meals saved for one-tap logging, most recently used first.
struct SavedMealsSheet: View {
    let onPick: (SavedMeal) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedMeal.lastUsed, order: .reverse) private var saved: [SavedMeal]

    var body: some View {
        NavigationStack {
            Group {
                if saved.isEmpty {
                    ContentUnavailableView(
                        "No saved meals yet",
                        systemImage: "star",
                        description: Text("After adding foods to an entry, use ··· → Save as quick meal to reuse it here.")
                    )
                } else {
                    List {
                        ForEach(saved) { meal in
                            Button {
                                meal.lastUsed = .now
                                meal.useCount += 1
                                onPick(meal)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(meal.name, systemImage: meal.kind.symbol)
                                        .foregroundStyle(.primary)
                                    MacroLine(nutrition: meal.nutrition)
                                }
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets { context.delete(saved[index]) }
                            try? context.save()
                        }
                    }
                }
            }
            .navigationTitle("Saved meals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
