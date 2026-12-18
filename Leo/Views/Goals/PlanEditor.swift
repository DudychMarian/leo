import SwiftUI

/// "I want to lose weight and reach 78 kg by 19 Mar." Tap a word to change it.
struct PlanEditor: View {
    let context: GoalContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(GoalKeys.calories) private var savedCalories = GoalKeys.defaultCalories
    @AppStorage(GoalKeys.protein) private var savedProtein = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.carbs) private var savedCarbs = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.fat) private var savedFat = GoalKeys.defaultFat
    @AppStorage(ProfileKeys.targetWeight) private var savedTarget = 0.0
    @AppStorage(ProfileKeys.targetDate) private var savedDate = 0.0
    @AppStorage(ProfileKeys.direction) private var savedDirection = ""

    @State private var direction: WeightDirection
    @State private var target: Double
    @State private var date: Date
    @State private var picker: Picker?
    @State private var isShowingBreakdown = false
    @State private var customMacros: MacroBalancer.Macros?
    @State private var editingMacro: MacroKind?
    @State private var isEditingSplit = false

    enum Picker: Identifiable { case weight, pace; var id: Self { self } }

    init(context: GoalContext) {
        self.context = context
        let current = context.current
        let direction = context.direction
        let target = context.target > 0 ? context.target : (direction == .gain ? current + 3 : max(current - 5, 40))
        _direction = State(initialValue: direction)
        _target = State(initialValue: target)
        let fallback = context.profile.isComplete
            ? (context.profile.arrival(at: target, eating: context.profile.suggestedCalories(direction: direction)) ?? Calendar.current.date(byAdding: .month, value: 3, to: .now)!)
            : Calendar.current.date(byAdding: .month, value: 3, to: .now)!
        _date = State(initialValue: context.targetDate.map { max($0, Calendar.current.date(byAdding: .day, value: 7, to: .now)!) } ?? fallback)
    }

    // MARK: Plan maths

    private var profile: EnergyProfile { context.profile }

    private var planCalories: Double {
        guard profile.isComplete else { return context.calories }
        switch direction {
        case .maintain: return EnergyProfile.round10(profile.burn)
        case .lose, .gain: return profile.calories(toReach: target, by: date)
        }
    }

    private var planMacros: MacroBalancer.Macros {
        // A split you chose for these exact calories is kept as is; otherwise it's scaled to fit.
        if let customMacros, abs(customMacros.calories - planCalories) < 10 { return customMacros }
        return MacroBalancer.setCalories(planCalories, in: customMacros ?? context.macros)
    }

    /// The plan as a goal context, for editing its macros before saving.
    private var planContext: GoalContext {
        var plan = context
        plan.calories = planCalories
        plan.macros = planMacros
        return plan
    }

    private var weeks: Double { max(Double(Calendar.current.dateComponents([.day], from: .now, to: date).day ?? 0) / 7, 1) }
    private var perWeek: Double { abs(target - context.current) / weeks }

    private var hasChanges: Bool {
        direction != context.direction || abs(target - context.target) > 0.05
            || (direction != .maintain && context.targetDate.map { !Calendar.current.isDate($0, inSameDayAs: date) } ?? true)
            || abs(planCalories - context.calories) >= 10
            || customMacros != nil
    }

    // MARK: Body

    var body: some View {
        ZStack(alignment: .bottom) {
            PageBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Edit goal").font(.title2.bold())
                            Text("Tap a word to change it").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        CloseButton { dismiss() }
                    }
                    sentence
                    eatCard
                    if direction != .maintain, profile.isComplete {
                        projectionCard
                        thoughtsCard
                    }
                    changesCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 120)
            }
            PrimaryButton(title: "Save plan", isEnabled: hasChanges, action: save)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
        .presentationDragIndicator(.visible)
        .sheet(item: $picker) { kind in
            switch kind {
            case .weight:
                WeightPickerSheet(kilograms: $target, current: context.current)
                    .presentationDetents([.height(320)])
            case .pace:
                PaceSheet(date: $date, direction: direction, profile: profile, target: target)
                    .presentationDetents([.height(340), .large])
            }
        }
        .sheet(item: $editingMacro) { kind in
            MacroGoalSheet(kind: kind, context: planContext) { customMacros = $0 }
        }
        .sheet(isPresented: $isEditingSplit) {
            MacroSplitSheet(calories: planCalories, macros: planMacros, weight: profile.weight, direction: direction) {
                customMacros = $0
            }
        }
    }

    // MARK: Sentence

    private var sentence: some View {
        let unit = WeightUnit.current
        return FlowLayout(spacing: 8) {
            word("I want to")
            Menu {
                ForEach(WeightDirection.allCases) { option in
                    Button(option.phrase) { setDirection(option) }
                }
            } label: { chip(direction.phrase, isActive: false) }
            if direction == .maintain {
                word("around")
                Button { picker = .weight } label: { chip(unit.format(context.current), isActive: picker == .weight) }
                    .disabled(true)
                word(".")
            } else {
                word("and")
                word("reach")
                Button { picker = .weight } label: { chip("\(unit.value(target).oneDecimal) \(unit == .kg ? "kg" : "lbs")", isActive: picker == .weight) }
                word("by")
                HStack(spacing: 4) {
                    Button { picker = .pace } label: { chip(date.formatted(.dateTime.day().month(.abbreviated)), isActive: picker == .pace) }
                    word(".")
                }
            }
        }
        .buttonStyle(.haptic(.plain))
        .scaledFont(25, weight: .bold)
    }

    private func word(_ text: LocalizedStringKey) -> some View {
        Text(text).frame(height: 42)
    }

    private func chip(_ text: String, isActive: Bool) -> some View {
        HStack(spacing: 3) {
            Text(text).scaledFont(23, weight: .semibold)
            Image(systemName: "chevron.down").font(.caption.weight(.bold)).opacity(0.55)
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .foregroundStyle(isActive ? Color(.systemBackground) : .primary)
        .background(isActive ? Color.primary : Color.primary.opacity(0.08), in: .capsule)
    }

    private func setDirection(_ option: WeightDirection) {
        withAnimation(.snappy) {
            direction = option
            switch option {
            case .maintain: target = context.current
            case .lose where target >= context.current: target = max(context.current - 5, 40)
            case .gain where target <= context.current: target = context.current + 3
            default: break
            }
            if option != .maintain, profile.isComplete {
                let rate = (option == .lose ? -1 : 1) * Pace.steady.kilogramsPerWeek(option)
                if let arrival = profile.arrival(at: target, eating: profile.calories(kgPerWeek: rate)) { date = arrival }
            }
        }
    }

    // MARK: Cards

    private var eatCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Eat about").font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                FlameIcon().font(.title2)
                Text(planCalories.rounded0)
                    .scaledFont(38, weight: .bold)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: planCalories))
                Text("calories a day").foregroundStyle(.secondary)
            }
            Text(comparison).font(.footnote).foregroundStyle(.secondary)
        }
        .goalCard(padding: 16)
    }

    private var comparison: String {
        let difference = planCalories - context.calories
        if !profile.isComplete { return String(localized: "Add your height and age to work this out") }
        if abs(difference) < 10 { return String(localized: "Same as your current calorie target") }
        return difference > 0
            ? String(localized: "\(difference.rounded0) more than your current target of \(context.calories.rounded0)")
            : String(localized: "\((-difference).rounded0) less than your current target of \(context.calories.rounded0)")
    }

    private var projectionCard: some View {
        let unit = WeightUnit.current
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Projected weight", systemImage: "chart.line.downtrend.xyaxis").font(.headline).labelStyle(TintedIconLabel(tint: .primary))
                    Spacer()
                    Text("Estimate").font(.footnote).foregroundStyle(.secondary)
                }
                ProjectionChart(history: context.weights.filter { $0.date >= Calendar.current.date(byAdding: .day, value: -30, to: .now)! },
                                current: context.current, target: target, arrival: date, height: 130)
                HStack {
                    stat(icon: "gauge.with.dots.needle.50percent", value: unit.format(perWeek), label: "a week")
                    Divider().frame(height: 34)
                    stat(icon: "flag", value: "\(Int(weeks.rounded())) weeks", label: "to \(unit.format(target))")
                }
            }
            .padding(16)
            Divider().padding(.horizontal, 16)
            Button { withAnimation(.snappy) { isShowingBreakdown.toggle() } } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "scalemass").font(.subheadline.weight(.semibold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(direction == .lose ? "Where the weight loss comes from" : "Where the weight gain comes from")
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(direction == .lose
                             ? "You eat \(max(profile.burn - planCalories, 0).rounded0) calories less than you burn"
                             : "You eat \(max(planCalories - profile.burn, 0).rounded0) calories more than you burn")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isShowingBreakdown ? 180 : 0))
                }
                .padding(16)
                .contentShape(.rect)
            }
            .buttonStyle(.haptic(.plain))
            if isShowingBreakdown {
                EnergyBreakdown(profile: profile, calories: planCalories, macros: planMacros, eatLabel: "You'd eat")
                    .padding([.horizontal, .bottom], 16)
                    .transition(.opacity)
            }
        }
        .background(Color(.secondarySystemGroupedBackground).opacity(0.94), in: .rect(cornerRadius: GoalStyle.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GoalStyle.radius, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
        .shadow(color: .black.opacity(0.03), radius: 8, y: 2)
    }

    private func stat(icon: String, value: String, label: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).font(.subheadline).foregroundStyle(Color.accentColor).padding(.top, 2)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.headline).monospacedDigit()
                Text(label).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Plain-language notes about the plan, worked out on the phone.
    private var thoughts: [(icon: String, lead: String, rest: String)] {
        let unit = WeightUnit.current
        var list: [(String, String, String)] = []
        let gap = abs(profile.burn - planCalories)
        let change = planCalories - context.calories
        if direction == .lose {
            if perWeek > 0.9 {
                list.append(("exclamationmark.triangle", String(localized: "This is a fast pace."),
                             String(localized: "Losing more than about 1% of your weight a week is hard to keep up. A later date makes it easier.")))
            } else {
                list.append(("flame", String(localized: "You'll eat \(gap.rounded0) less than you burn."),
                             change < -150
                             ? String(localized: "That's \((-change).rounded0) less than now, so expect to feel hungrier at first. Protein and vegetables make it much easier.")
                             : String(localized: "That's close to what you eat now, so it should feel manageable.")))
            }
        } else {
            list.append(("fork.knife", String(localized: "You'll eat \(gap.rounded0) more than you burn."),
                         String(localized: "Pair the extra food with strength training so more of the gain is muscle.")))
        }
        let proteinPerKg = context.macros.protein / max(context.current, 1)
        if proteinPerKg >= 1.4 {
            list.append(("fish", String(localized: "Your protein looks good."),
                         String(localized: "At \(context.macros.protein.rounded0) g a day, you'll keep your muscle while your weight changes.")))
        } else {
            list.append(("fish", String(localized: "Consider more protein."),
                         String(localized: "About \(profile.proteinChoices().pick.rounded0) g a day helps you keep muscle and feel full.")))
        }
        list.append(("flag", String(localized: "You'd reach \(unit.format(target)) in about \(Int(weeks.rounded())) weeks."),
                     direction == .lose
                     ? String(localized: "Don't be surprised if the first week drops fast. That's mostly water, and it evens out after.")
                     : String(localized: "Gains are slow and uneven at first. Look at the trend over a few weeks.")))
        list.append(("chart.line.uptrend.xyaxis", String(localized: "Don't worry about a single weigh-in."),
                     String(localized: "Your weight can move half a kilo to a kilo and a half from water and salt alone. The weekly trend is what counts.")))
        return list
    }

    private var thoughtsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image("AbstractSpark").resizable().scaledToFit().frame(width: 28, height: 28).accessibilityHidden(true)
                Text("Leo's thoughts").font(.headline)
            }
            ForEach(thoughts.indices, id: \.self) { index in
                let thought = thoughts[index]
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: thought.icon)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28, height: 28)
                        .background(Color.accentColor.opacity(0.1), in: .circle)
                    Text(highlighted(thought.lead, thought.rest))
                        .font(.callout)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .goalCard(padding: 16)
    }

    /// The lead phrase in bold with a yellow highlighter behind it.
    private func highlighted(_ lead: String, _ rest: String) -> AttributedString {
        var head = AttributedString(lead)
        head.font = .callout.weight(.semibold)
        head.backgroundColor = Color.yellow.opacity(0.35)
        var tail = AttributedString(" " + rest)
        tail.foregroundColor = Color.primary.opacity(0.8)
        return head + tail
    }

    private var changesCard: some View {
        let macros = planMacros
        return VStack(alignment: .leading, spacing: 14) {
            Label("What changes each day", systemImage: "arrow.triangle.2.circlepath").font(.headline)
            HStack {
                FlameIcon()
                    .frame(width: 40, height: 40)
                    .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 10, style: .continuous))
                Text("Calories").font(.subheadline.weight(.semibold))
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(planCalories.rounded0) cal").font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text(changeText(planCalories, context.calories, unit: "")).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack(spacing: 10) {
                ForEach(MacroKind.allCases) { kind in
                    let new = kind == .carbs ? macros.carbs : kind == .protein ? macros.protein : macros.fat
                    let old = kind == .carbs ? context.macros.carbs : kind == .protein ? context.macros.protein : context.macros.fat
                    VStack(alignment: .leading, spacing: 4) {
                        Label { Text(kind.title) } icon: { Image(systemName: kind.icon).font(.caption).foregroundStyle(kind.color) }
                            .font(.subheadline)
                            .labelStyle(TintedIconLabel(tint: kind.color))
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(new.rounded0).font(.title2.bold()).monospacedDigit()
                            Text("g").font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(changeText(new, old, unit: "g")).font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 16, style: .continuous))
                }
            }
            Text(customMacros == nil ? "Protein stays the same. Carbs and fat adjust to fit." : "Your own macros, scaled to the new calories.")
                .font(.footnote).foregroundStyle(.secondary)
            Button { isEditingSplit = true } label: {
                Label("Edit macros myself", systemImage: "pencil")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            Text("Nothing changes until you tap Save plan.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .goalCard(padding: 16)
    }

    private func changeText(_ new: Double, _ old: Double, unit: String) -> String {
        let difference = (new - old).rounded()
        if abs(difference) < 1 { return String(localized: "Unchanged") }
        return difference > 0 ? "+\(difference.rounded0)\(unit)" : "−\((-difference).rounded0)\(unit)"
    }

    private func save() {
        let macros = planMacros
        savedDirection = direction.rawValue
        savedTarget = direction == .maintain ? context.current : (target * 10).rounded() / 10
        savedDate = direction == .maintain ? 0 : date.timeIntervalSince1970
        savedCalories = planCalories
        savedProtein = macros.protein
        savedCarbs = macros.carbs
        savedFat = macros.fat
        dismiss()
    }
}

// MARK: - Goal weight

private struct WeightPickerSheet: View {
    @Binding var kilograms: Double
    let current: Double
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let unit = WeightUnit.current
        VStack(spacing: 10) {
            HStack {
                Text("Goal weight").font(.title3.bold())
                Spacer()
                Button { dismiss() } label: {
                    Text("Done")
                        .font(.headline)
                        .foregroundStyle(Color(.systemBackground))
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(Color.primary, in: .capsule)
                }
                .buttonStyle(.haptic(.plain))
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(unit.value(kilograms).oneDecimal)
                    .scaledFont(56, weight: .bold)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: kilograms))
                Text(unit == .kg ? "kg" : "lbs").scaledFont(20, weight: .semibold).foregroundStyle(.secondary)
            }
            .padding(.top, 8)
            Text("\(unit.format(abs(current - kilograms))) from \(unit.format(current)) now")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            WeightRuler(kilograms: $kilograms, unit: unit)
                .padding(.top, 6)
            Spacer(minLength: 0)
        }
        .padding(24)
        .presentationBackground { PageBackground() }
    }
}

// MARK: - Pace or date

private struct PaceSheet: View {
    @Binding var date: Date
    let direction: WeightDirection
    let profile: EnergyProfile
    let target: Double
    @Environment(\.dismiss) private var dismiss
    @State private var isPickingDate = false

    private func arrival(_ pace: Pace) -> Date? {
        let change = abs(target - profile.weight)
        guard change > 0.05 else { return nil }
        let days = change / pace.kilogramsPerWeek(direction) * 7
        return Calendar.current.date(byAdding: .day, value: Int(days.rounded()), to: .now)
    }

    var body: some View {
        let unit = WeightUnit.current
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Pick a pace, or a date").font(.title3.bold())
                Spacer()
                Button { dismiss() } label: {
                    Text("Done")
                        .font(.headline)
                        .foregroundStyle(Color(.systemBackground))
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(Color.primary, in: .capsule)
                }
                .buttonStyle(.haptic(.plain))
            }
            HStack(spacing: 10) {
                ForEach(Pace.allCases) { pace in
                    if let arrival = arrival(pace) {
                        let isSelected = Calendar.current.isDate(arrival, inSameDayAs: date)
                        Button { date = arrival } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pace.title).font(.headline)
                                Text("\(unit.format(pace.kilogramsPerWeek(direction))) a week").font(.footnote).foregroundStyle(.secondary)
                                Text(arrival, format: .dateTime.day().month(.abbreviated)).font(.headline).padding(.top, 6)
                                if pace == .steady {
                                    Text("Leo's pick")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(12)
                            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(isSelected ? Color.primary : Color.primary.opacity(0.1), lineWidth: isSelected ? 2 : 1))
                        }
                        .buttonStyle(.haptic(.plain))
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if isPickingDate {
                DatePicker("Reach it by", selection: $date, in: Calendar.current.date(byAdding: .day, value: 7, to: .now)!..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
            } else {
                Button { withAnimation(.snappy) { isPickingDate = true } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "calendar").foregroundStyle(.secondary)
                        Text("Choose a date myself")
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [6, 4])))
                }
                .buttonStyle(.haptic(.plain))
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .presentationBackground { PageBackground() }
    }
}
