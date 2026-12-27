import SwiftUI

/// Share of calories from carbs, protein and fat, in whole percent (always adds up to 100).
struct MacroSplit: Equatable {
    var carbs: Int
    var protein: Int
    var fat: Int { 100 - carbs - protein }

    init(carbs: Int, protein: Int) {
        self.carbs = carbs
        self.protein = protein
    }

    /// The split a set of macros already has.
    init(_ macros: MacroBalancer.Macros) {
        let total = max(macros.calories, 1)
        let carbs = Int((macros.carbs * 4 / total * 100).rounded())
        let protein = Int((macros.protein * 4 / total * 100).rounded())
        self.init(carbs: min(max(carbs, 0), 100), protein: min(max(protein, 0), 100 - min(max(carbs, 0), 100)))
    }

    /// Grams for a calorie total. Fat takes what is left, so the total stays exact.
    func macros(calories: Double) -> MacroBalancer.Macros {
        let carbs = (calories * Double(self.carbs) / 100 / 4).rounded()
        let protein = (calories * Double(self.protein) / 100 / 4).rounded()
        let fat = max(0, ((calories - carbs * 4 - protein * 4) / 9).rounded())
        return MacroBalancer.Macros(protein: protein, carbs: carbs, fat: fat)
    }

    func percent(_ kind: MacroKind) -> Int {
        switch kind {
        case .carbs: carbs
        case .protein: protein
        case .fat: fat
        }
    }
}

/// Ready-made splits, shown as cards. Numbers read C · P · F.
enum MacroPreset: String, CaseIterable, Identifiable {
    case highProtein, balanced, lowerCarb
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .highProtein: "High protein"
        case .balanced: "Balanced"
        case .lowerCarb: "Lower carb"
        }
    }

    var split: MacroSplit {
        switch self {
        case .highProtein: MacroSplit(carbs: 40, protein: 35)
        case .balanced: MacroSplit(carbs: 40, protein: 30)
        case .lowerCarb: MacroSplit(carbs: 25, protein: 35)
        }
    }

    /// Leo suggests more protein while losing, and an even split otherwise.
    static func pick(for direction: WeightDirection) -> MacroPreset {
        direction == .lose ? .highProtein : .balanced
    }
}

/// Choose how a fixed calorie goal splits into carbs, protein and fat.
struct MacroSplitSheet: View {
    let calories: Double
    let original: MacroBalancer.Macros
    let weight: Double
    let direction: WeightDirection
    let onSave: (MacroBalancer.Macros) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var split: MacroSplit
    /// What the "Your own" card shows: the split you started with, then whatever you drag to.
    @State private var ownSplit: MacroSplit

    init(calories: Double, macros: MacroBalancer.Macros, weight: Double, direction: WeightDirection,
         onSave: @escaping (MacroBalancer.Macros) -> Void) {
        self.calories = calories
        self.original = macros
        self.weight = weight
        self.direction = direction
        self.onSave = onSave
        let start = MacroSplit(macros)
        _split = State(initialValue: start)
        _ownSplit = State(initialValue: start)
    }

    /// Until the split is changed, the grams you already had are kept exactly.
    private var macros: MacroBalancer.Macros {
        split == MacroSplit(original) ? original : split.macros(calories: calories)
    }
    private var selectedPreset: MacroPreset? { MacroPreset.allCases.first { $0.split == split } }

    var body: some View {
        ZStack(alignment: .bottom) {
            PageBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    lockCard
                    presetGrid
                    splitCard
                    thoughtsCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 110)
            }
            PrimaryButton(title: "Use these macros") {
                onSave(macros)
                dismiss()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: split)
        .animation(.snappy, value: split)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            FlameIcon()
                .frame(width: 44, height: 44)
                .background(Color.orange.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text("Edit macros").font(.title2.bold())
                Text("Choose how your calories split up").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            CloseButton { dismiss() }
        }
    }

    private var lockCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 36)
                .background(Color.primary.opacity(0.06), in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                Text("Calories locked at \(calories.rounded0)").font(.headline)
                Text("Set by your goal. Changing the split only moves calories between carbs, protein and fat. The total stays the same.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .goalCard(padding: 16)
    }

    // MARK: Presets

    private var presetGrid: some View {
        let pick = MacroPreset.pick(for: direction)
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                presetCard(MacroPreset.highProtein.title, MacroPreset.highProtein.split, isPick: pick == .highProtein,
                           isSelected: selectedPreset == .highProtein) { split = MacroPreset.highProtein.split }
                presetCard(MacroPreset.balanced.title, MacroPreset.balanced.split, isPick: pick == .balanced,
                           isSelected: selectedPreset == .balanced) { split = MacroPreset.balanced.split }
            }
            GridRow {
                presetCard(MacroPreset.lowerCarb.title, MacroPreset.lowerCarb.split, isPick: false,
                           isSelected: selectedPreset == .lowerCarb) { split = MacroPreset.lowerCarb.split }
                presetCard("Your own", ownSplit, isPick: false, isSelected: selectedPreset == nil) { split = ownSplit }
            }
        }
    }

    private func presetCard(_ title: LocalizedStringKey, _ split: MacroSplit, isPick: Bool, isSelected: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).foregroundStyle(.primary)
                SplitBar(split: split, height: 6, gap: 3)
                HStack(spacing: 6) {
                    Text("\(split.carbs) · \(split.protein) · \(split.fat)")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if isPick {
                        Text("Leo's pick")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.12), in: .capsule)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isSelected ? Color.primary : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 1))
            .contentShape(.rect)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityLabel(Text(title))
        .accessibilityValue("Carbs \(split.carbs)%, protein \(split.protein)%, fat \(split.fat)%")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Split

    private var splitCard: some View {
        VStack(spacing: 6) {
            SplitSlider(split: Binding { split } set: { split = $0; ownSplit = $0 })
                .padding(.bottom, 10)
            ForEach(Array(MacroKind.allCases.enumerated()), id: \.element) { index, kind in
                if index > 0 { Divider() }
                macroRow(kind)
            }
        }
        .goalCard(padding: 16)
    }

    private func grams(_ macros: MacroBalancer.Macros, _ kind: MacroKind) -> Double {
        switch kind {
        case .carbs: macros.carbs
        case .protein: macros.protein
        case .fat: macros.fat
        }
    }

    private func macroRow(_ kind: MacroKind) -> some View {
        let new = grams(macros, kind)
        let old = grams(original, kind)
        let changed = abs(new - old) >= 1
        return HStack(spacing: 14) {
            Image(systemName: kind.icon)
                .font(.title3)
                .foregroundStyle(kind.color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Text(kind.title)) · \(split.percent(kind))%")
                    .font(.headline)
                    .monospacedDigit()
                if changed {
                    Text("was \(Text("\(old.rounded0) g").strikethrough())")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Unchanged").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(new.rounded0)
                        .scaledFont(24, weight: .bold)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: new))
                    Text("g").font(.footnote).foregroundStyle(.secondary)
                }
                Text("\((new * kind.kcalPerGram).rounded0) cal")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    // MARK: Thoughts

    private struct Thought: Identifiable {
        let icon: String
        let lead: String
        let rest: String
        var id: String { lead }
    }

    private var thoughts: [Thought] {
        var list: [Thought] = []
        let protein = macros.protein
        if weight > 0 {
            let perKg = protein / weight
            if perKg >= 1.6 {
                let why = direction == .lose
                    ? String(localized: "you'll hold on to muscle while the fat comes off.")
                    : String(localized: "that's plenty to build and keep muscle.")
                list.append(Thought(icon: "fish.fill", lead: String(localized: "Your protein looks great."),
                                    rest: String(localized: "At \(protein.rounded0) g a day, \(why)")))
            } else if perKg >= 1.2 {
                list.append(Thought(icon: "fish.fill", lead: String(localized: "Protein is OK."),
                                    rest: String(localized: "\(protein.rounded0) g a day works; around \((weight * 1.6).rounded0) g would protect muscle better.")))
            } else {
                list.append(Thought(icon: "exclamationmark.triangle.fill", lead: String(localized: "Protein is on the low side."),
                                    rest: String(localized: "Aim for at least \((weight * 1.2).rounded0) g a day to keep muscle.")))
            }
        }
        let carbsOK = (35...65).contains(split.carbs)
        let fatOK = (20...40).contains(split.fat)
        if carbsOK && fatOK {
            list.append(Thought(icon: "checkmark.circle.fill", lead: String(localized: "Carbs and fat are both in a healthy range."),
                                rest: String(localized: "Enough carbs to fuel your day and enough fat to keep meals satisfying.")))
        } else {
            if split.fat < 20 {
                list.append(Thought(icon: "exclamationmark.triangle.fill", lead: String(localized: "Fat is quite low."),
                                    rest: String(localized: "Below 20% can leave you hungry and affect hormones. Try at least 20%.")))
            } else if split.fat > 40 {
                list.append(Thought(icon: "drop.fill", lead: String(localized: "That's a lot of fat."),
                                    rest: String(localized: "It's fine for low-carb eating, but portions get small fast.")))
            }
            if split.carbs < 35 {
                list.append(Thought(icon: "carrot.fill", lead: String(localized: "Carbs are low."),
                                    rest: String(localized: "Some people like it; you may feel flat in hard workouts.")))
            } else if split.carbs > 65 {
                list.append(Thought(icon: "carrot.fill", lead: String(localized: "Carbs are high."),
                                    rest: String(localized: "More protein or fat would keep you fuller for longer.")))
            }
        }
        return list
    }

    private var thoughtsCard: some View {
        let list = thoughts
        let isGood = !list.contains { $0.icon == "exclamationmark.triangle.fill" }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image("AbstractSpark")
                    .resizable()
                    .scaledToFit()
                    .padding(7)
                    .frame(width: 40, height: 40)
                    .background(Color.leoCard, in: .circle)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(isGood ? "This looks like a solid split" : "A few things to check").font(.headline)
                    Text("Leo's thoughts, as you change it").font(.footnote).foregroundStyle(.secondary)
                }
            }
            ForEach(list) { thought in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: thought.icon)
                        .font(.footnote)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 30, height: 30)
                        .background(Color.accentColor.opacity(0.1), in: .circle)
                    Text(highlighted(thought.lead, thought.rest))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .goalCard(padding: 16)
    }

    private func highlighted(_ lead: String, _ rest: String) -> AttributedString {
        var head = AttributedString(lead)
        head.font = .callout.weight(.semibold)
        head.backgroundColor = Color.yellow.opacity(0.35)
        var tail = AttributedString(" " + rest)
        tail.font = .callout
        tail.foregroundColor = Color.primary.opacity(0.8)
        return head + tail
    }
}

// MARK: - Bars

/// Three coloured segments, C · P · F, sized by share.
private struct SplitBar: View {
    let split: MacroSplit
    var height: CGFloat
    var gap: CGFloat

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - gap * 2
            HStack(spacing: gap) {
                ForEach(MacroKind.allCases) { kind in
                    Capsule()
                        .fill(kind.color)
                        .frame(width: max(width * CGFloat(split.percent(kind)) / 100, 0))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A bar with two handles: the first divides carbs from protein, the second protein from fat.
private struct SplitSlider: View {
    @Binding var split: MacroSplit
    /// No macro goes below this share.
    private let minimum = 5
    private let knob: CGFloat = 32
    private let track: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let first = CGFloat(split.carbs) / 100 * width
            let second = CGFloat(split.carbs + split.protein) / 100 * width
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(MacroKind.allCases) { kind in
                        Rectangle()
                            .fill(kind.color)
                            .frame(width: width * CGFloat(split.percent(kind)) / 100)
                    }
                }
                .frame(height: track)
                .clipShape(.capsule)

                handle(at: first, width: width, label: "Carbs and protein") { percent in
                    let carbs = min(max(percent, minimum), split.carbs + split.protein - minimum)
                    split = MacroSplit(carbs: carbs, protein: split.carbs + split.protein - carbs)
                } adjust: { step in
                    let carbs = min(max(split.carbs + step, minimum), split.carbs + split.protein - minimum)
                    split = MacroSplit(carbs: carbs, protein: split.carbs + split.protein - carbs)
                }
                handle(at: second, width: width, label: "Protein and fat") { percent in
                    let boundary = min(max(percent, split.carbs + minimum), 100 - minimum)
                    split = MacroSplit(carbs: split.carbs, protein: boundary - split.carbs)
                } adjust: { step in
                    let boundary = min(max(split.carbs + split.protein + step, split.carbs + minimum), 100 - minimum)
                    split = MacroSplit(carbs: split.carbs, protein: boundary - split.carbs)
                }
            }
            .frame(height: knob)
            .coordinateSpace(.named("split"))
        }
        .frame(height: knob)
        .padding(.horizontal, 4)
    }

    private func handle(at x: CGFloat, width: CGFloat, label: LocalizedStringKey,
                        drag: @escaping (Int) -> Void, adjust: @escaping (Int) -> Void) -> some View {
        Circle()
            .fill(Color(UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? .systemGray2 : .white }))
            .frame(width: knob, height: knob)
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.08)))
            .contentShape(.rect.inset(by: -10))
            .offset(x: x - knob / 2)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("split"))
                .onChanged { value in drag(Int((value.location.x / max(width, 1) * 100).rounded())) })
            .accessibilityElement()
            .accessibilityLabel(Text(label))
            .accessibilityValue("Carbs \(split.carbs)%, protein \(split.protein)%, fat \(split.fat)%")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: adjust(1)
                case .decrement: adjust(-1)
                @unknown default: break
                }
            }
    }
}
