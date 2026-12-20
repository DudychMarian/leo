import SwiftUI
import SwiftData

/// Nutrition details for one journal line: totals, foods, how Leo worked it out, and its sources.
struct MealDetailView: View {
    let meal: Meal
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(EstimateCenter.self) private var estimates
    @State private var isEditing = false
    @State private var isConfirmingDelete = false
    @State private var isDeleted = false
    @State private var expandedItems: Set<UUID> = []
    @State private var isShowingSources = false

    var body: some View {
        if isDeleted {
            Color.clear
        } else {
            content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                Text(meal.displayTitle)
                    .font(.title.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -6)

                if let data = meal.photo, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 24, style: .continuous))
                        .accessibilityLabel("Meal photo")
                }

                if estimates.isRunning(meal) {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(estimates.stage(for: meal).map { String(localized: $0.label) } ?? String(localized: "Thinking"))
                            .foregroundStyle(.secondary)
                    }
                }

                if meal.hasNutrition {
                    totalCard
                }
                if !meal.estimateDescription.isEmpty {
                    section("Detailed description") {
                        Text(meal.estimateDescription)
                            .font(.subheadline)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                    }
                }
                if meal.hasNutrition {
                    itemsSection
                }
                if !meal.estimateReasoning.isEmpty {
                    reasoningSection
                }
                if !meal.sources.isEmpty {
                    sourcesSection
                }

            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 32)
        }
        .background(PageBackground())
        .toolbar(.hidden, for: .navigationBar)
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $isEditing) {
            // The same Edit entry screen as long-press → Edit in the journal.
            MealEditorView(mode: .edit(meal))
        }
        .confirmationDialog("Delete this entry?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: delete)
        } message: {
            Text("This can't be undone.")
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 10) {
            Text("Nutrition Details")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Menu {
                Button("Edit", systemImage: "pencil") { isEditing = true }
                Button("Estimate again", systemImage: "sparkles") { estimates.estimate(meal, in: context) }
                Button("Delete entry", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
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
            .accessibilityLabel("Close")
        }
    }

    private var totalCard: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                FlameIcon()
                    .font(.title)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(meal.nutrition.calories.rounded0)
                        .scaledFont(36, weight: .bold, design: .rounded)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("total calories")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            MacroRow(nutrition: meal.nutrition, size: .large)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var itemsSection: some View {
        section("Items") {
            VStack(spacing: 10) {
                ForEach(meal.items) { item in
                    let isOpen = expandedItems.contains(item.id)
                    VStack(alignment: .leading, spacing: 16) {
                        Button {
                            withAnimation(.snappy) {
                                if isOpen { expandedItems.remove(item.id) } else { expandedItems.insert(item.id) }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Text(item.quantity.isEmpty ? item.name : "\(item.name) (\(item.quantity))")
                                    .font(.subheadline)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text("\(item.nutrition.calories.rounded0) kcal")
                                    .font(.subheadline.weight(.medium))
                                    .monospacedDigit()
                                Image(systemName: "chevron.down")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.haptic(.plain))
                        .accessibilityHint(isOpen ? "Hides the macros" : "Shows the macros")

                        if isOpen {
                            MacroRow(nutrition: item.nutrition, size: .small)
                                .transition(.opacity)
                        }
                    }
                    .card()
                }
            }
        }
    }

    private var reasoningSection: some View {
        section("Leo's thought process") {
            VStack(alignment: .leading, spacing: 14) {
                if meal.estimateConfidence > 0 {
                    HStack(spacing: 12) {
                        ConfidenceRing(score: meal.estimateConfidence)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Confidence level")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text(ConfidenceLevel(score: meal.estimateConfidence).label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ConfidenceRing.color(for: meal.estimateConfidence))
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(meal.estimateReasoning)
                    .font(.subheadline)
                    .textSelection(.enabled)
                Button {
                    isEditing = true
                } label: {
                    Label("Something off? Tap to edit", systemImage: "pencil")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.macroFat)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    /// One source per site (meals saved before the server did this can list a site twice).
    private var uniqueSources: [EstimateSource] {
        var seen = Set<String>()
        return meal.sources.filter { seen.insert($0.host).inserted }
    }

    private var sourcesSection: some View {
        section("References") {
            VStack(spacing: 0) {
                Button {
                    withAnimation(.snappy) { isShowingSources.toggle() }
                } label: {
                    HStack {
                        SourceStack(sources: uniqueSources)
                        Spacer()
                        Text(uniqueSources.count == 1 ? "1 source" : "\(uniqueSources.count) sources")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isShowingSources ? 180 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.haptic(.plain))

                if isShowingSources {
                    VStack(spacing: 8) {
                        ForEach(uniqueSources) { source in
                            if let link = source.link {
                                Link(destination: link) {
                                    HStack(spacing: 10) {
                                        SourceBadge(source: source)
                                        Text(source.host)
                                            .font(.subheadline)
                                            .foregroundStyle(Color.accentColor)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.up.right")
                                            .font(.footnote)
                                            .foregroundStyle(Color.accentColor.opacity(0.7))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
                                }
                                .accessibilityLabel(source.title)
                            }
                        }
                    }
                    .padding(.top, 16)
                    .transition(.opacity)
                }
            }
            .card()
        }
    }

    // MARK: Helpers

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func delete() {
        isDeleted = true
        dismiss()
        context.delete(meal)
        try? context.save()
    }
}

/// A ring with the 0–100 confidence score inside.
private struct ConfidenceRing: View {
    let score: Int

    static func color(for score: Int) -> Color {
        switch ConfidenceLevel(score: score) {
        case .veryHigh, .high: .green
        case .medium: .orange
        case .low: .red
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(Self.color(for: score).opacity(0.2), lineWidth: 5)
            Circle()
                .trim(from: 0, to: Double(score) / 100)
                .stroke(Self.color(for: score), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score)")
                .font(.footnote.weight(.bold))
                .monospacedDigit()
        }
        .frame(width: 48, height: 48)
    }
}

/// Overlapping initials of the first few source sites.
private struct SourceStack: View {
    let sources: [EstimateSource]

    var body: some View {
        HStack(spacing: -8) {
            ForEach(sources.prefix(6)) { SourceBadge(source: $0) }
        }
        .accessibilityHidden(true)
    }
}

/// The site's own icon, or a coloured circle with its first letter while loading or if it has none.
struct SourceBadge: View {
    let source: EstimateSource
    private static let palette: [Color] = [.macroProtein, .macroCarbs, .macroFat, .pink, .indigo, .teal]

    private var iconURL: URL? {
        // Only the site's name is sent, never the page or anything about the meal.
        URL(string: "https://www.google.com/s2/favicons?sz=64&domain=\(source.host)")
    }

    var body: some View {
        AsyncImage(url: iconURL) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFit()
                    .padding(3)
                    .background(.white, in: .circle)
                    .clipShape(.circle)
            } else {
                letter
            }
        }
        .frame(width: 26, height: 26)
        .overlay(Circle().stroke(Color(.secondarySystemGroupedBackground), lineWidth: 2))
    }

    private var letter: some View {
        let letter = source.host.first.map { String($0).uppercased() } ?? "?"
        let color = Self.palette[source.host.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Self.palette.count]
        return Text(letter)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(color, in: .circle)
    }
}

extension View {
    /// A rounded panel on the grouped background.
    func card() -> some View {
        padding(18)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

/// Carbs, protein and fat side by side, each with a small coloured icon.
struct MacroRow: View {
    enum Size { case large, small }
    let nutrition: Nutrition
    var size: Size = .large

    var body: some View {
        HStack {
            stat("Carbs", nutrition.carbs, .macroCarbs)
            stat("Protein", nutrition.protein, .macroProtein)
            stat("Fat", nutrition.fat, .macroFat)
        }
    }

    private func stat(_ label: LocalizedStringKey, _ grams: Double, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(grams.formatted(.number.precision(.fractionLength(1)))) g")
                .font(size == .large ? .headline : .subheadline.weight(.semibold))
                .monospacedDigit()
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
