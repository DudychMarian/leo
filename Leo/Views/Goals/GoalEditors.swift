import SwiftUI

// MARK: - Protein, carbs, fat

/// Change one macro; the calorie goal stays and the others adjust to fit.
struct MacroGoalSheet: View {
    let kind: MacroKind
    let context: GoalContext
    /// Set when editing a plan that isn't saved yet; otherwise the goals are saved directly.
    var onSave: ((MacroBalancer.Macros) -> Void)? = nil
    @AppStorage(GoalKeys.protein) private var protein = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.carbs) private var carbs = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.fat) private var fat = GoalKeys.defaultFat
    @AppStorage(GoalKeys.calories) private var calorieGoal = GoalKeys.defaultCalories
    @AppStorage(ProfileKeys.targetDate) private var savedTargetDate = 0.0
    @State private var value: Double
    /// Off: the other macros shift so calories stay the same. On: only this macro changes and the calorie goal follows.
    @State private var changesCalories = false

    init(kind: MacroKind, context: GoalContext, onSave: ((MacroBalancer.Macros) -> Void)? = nil) {
        self.kind = kind
        self.context = context
        self.onSave = onSave
        _value = State(initialValue: kind == .protein ? context.macros.protein : kind == .carbs ? context.macros.carbs : context.macros.fat)
    }

    private var original: Double { kind == .protein ? context.macros.protein : kind == .carbs ? context.macros.carbs : context.macros.fat }

    /// Changing calories isn't offered while editing an unsaved plan, whose calories come from the plan.
    private var canChangeCalories: Bool { onSave == nil }
    private var isChangingCalories: Bool { changesCalories && canChangeCalories }
    private var hasChange: Bool { value != original }

    private var result: MacroBalancer.Macros {
        if isChangingCalories {
            var m = context.macros
            switch kind {
            case .protein: m.protein = value
            case .carbs: m.carbs = value
            case .fat: m.fat = value
            }
            return m
        }
        return switch kind {
        case .protein: MacroBalancer.setProtein(value, in: context.macros, calories: context.calories)
        case .carbs: MacroBalancer.setCarbs(value, in: context.macros, calories: context.calories)
        case .fat: MacroBalancer.setFat(value, in: context.macros, calories: context.calories)
        }
    }

    private var newCalories: Double { isChangingCalories ? result.calories.rounded() : context.calories }

    var body: some View {
        GoalSheet(
            icon: kind.icon,
            tint: kind.color,
            title: kind.title,
            subtitle: kind == .protein ? String(localized: "At least this much, every day") : String(localized: "About this much, every day"),
            buttonTitle: isChangingCalories ? "Save new calorie goal" : "Save targets",
            isButtonEnabled: hasChange,
            onSave: save
        ) {
            if hasChange {
                changeNote
            } else {
                LockNote(calories: context.calories, detail: lockDetail)
            }
            BigValueStepper(value: $value, unit: "g", step: 1, range: 0...600)
                .padding(.vertical, 6)
            if kind == .protein, context.profile.weight > 0 {
                let choices = context.profile.proteinChoices()
                HStack(spacing: 10) {
                    ChoiceTile(value: "\(choices.easier.rounded0) g", caption: String(localized: "Easier to hit"), isSelected: value == choices.easier) { value = choices.easier }
                    ChoiceTile(value: "\(choices.pick.rounded0) g", isPick: true, isSelected: value == choices.pick) { value = choices.pick }
                    ChoiceTile(value: "\(choices.muscle.rounded0) g", caption: String(localized: "Building muscle"), isSelected: value == choices.muscle) { value = choices.muscle }
                }
            }
            rangeCard
            if hasChange {
                afterSaving
                modeSwitch
            }
        }
        .animation(.snappy, value: changesCalories)
        .animation(.snappy, value: hasChange)
    }

    // MARK: After saving

    private func amount(_ k: MacroKind, in m: MacroBalancer.Macros) -> Double {
        switch k {
        case .protein: m.protein
        case .carbs: m.carbs
        case .fat: m.fat
        }
    }

    /// The macros that move to keep calories the same.
    private var adjusted: [MacroKind] {
        MacroKind.allCases.filter { $0 != kind && amount($0, in: result) != amount($0, in: context.macros) }
    }

    private func names(_ kinds: [MacroKind]) -> String {
        kinds.map(\.name).formatted(.list(type: .and))
    }

    /// "Carbs up 5 g adds 22 calories, so your goal goes to 2,222." or "Carbs up 5 g, so fat comes down 2 g…"
    private var changeNote: some View {
        let delta = value - original
        let lead = "\(kind.name) \(delta > 0 ? String(localized: "up") : String(localized: "down")) \(abs(delta).rounded0) g"
        let others = MacroKind.allCases.filter { $0 != kind }
        let text: AttributedString
        if isChangingCalories {
            let kcal = newCalories - context.calories
            text = Self.highlighted(
                String(localized: "\(lead) \(kcal >= 0 ? String(localized: "adds") : String(localized: "takes off")) \(abs(kcal).rounded0) calories,"),
                String(localized: " so your goal goes to \(newCalories.rounded0). \(names(others)) stay the same."))
        } else {
            let moves = adjusted.map { k -> String in
                let d = amount(k, in: result) - amount(k, in: context.macros)
                return String(localized: "\(k.name.lowercased()) \(d > 0 ? String(localized: "goes up") : String(localized: "comes down")) \(abs(d).rounded0) g")
            }
            let rest = moves.isEmpty
                ? String(localized: " Your calories stay at \(context.calories.rounded0).")
                : String(localized: ", so \(moves.formatted(.list(type: .and))) to keep you at \(context.calories.rounded0) calories.")
            text = Self.highlighted(lead, rest)
        }
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: isChangingCalories ? "flame.fill" : "lock.fill")
                .font(.footnote)
                .foregroundStyle(isChangingCalories ? Color.orange : .secondary)
                .frame(width: 32, height: 32)
                .background(Color.primary.opacity(0.06), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(isChangingCalories ? "New calorie goal" : "Your calorie goal stays at \(context.calories.rounded0)")
                    .font(.subheadline.weight(.semibold))
                Text(text).font(.subheadline)
            }
        }
        .goalCard(padding: 12)
    }

    static func highlighted(_ lead: String, _ rest: String) -> AttributedString {
        var a = AttributedString(lead)
        a.font = .subheadline.weight(.semibold)
        a.backgroundColor = Color.yellow.opacity(0.35)
        var b = AttributedString(rest)
        b.foregroundColor = .primary
        return a + b
    }

    private var afterSaving: some View {
        VStack(alignment: .leading, spacing: 10) {
            GoalStyle.section("After saving")
            VStack(spacing: 0) {
                if let line = dateLine {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "calendar").font(.callout).frame(width: 24)
                        Text(line).font(.subheadline.weight(.medium))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    RowDivider()
                }
                ForEach(MacroKind.allCases) { k in
                    macroRow(k)
                    RowDivider()
                }
                calorieRow
            }
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: GoalStyle.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GoalStyle.radius, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
        }
    }

    /// The plan date now, and where it lands with the new calories (shifted by the change in arrival).
    private var planDates: (before: Date, after: Date)? {
        guard context.direction != .maintain, context.target > 0, context.profile.isComplete,
              let arrivalNow = context.profile.arrival(at: context.target, eating: context.calories) else { return nil }
        let before = context.targetDate ?? arrivalNow
        guard isChangingCalories, let arrivalNew = context.profile.arrival(at: context.target, eating: newCalories) else {
            return (before, before)
        }
        return (before, before.addingTimeInterval(arrivalNew.timeIntervalSince(arrivalNow)))
    }

    private var dateLine: String? {
        guard let dates = planDates else { return nil }
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
        if Calendar.current.isDate(dates.after, inSameDayAs: dates.before) {
            return String(localized: "Your plan date stays \(dates.before.formatted(format)).")
        }
        return String(localized: "Your plan date moves from \(dates.before.formatted(format)) to about \(dates.after.formatted(format)).")
    }

    private func macroRow(_ k: MacroKind) -> some View {
        let old = amount(k, in: context.macros), new = amount(k, in: result)
        let isMine = k == kind
        let status: String = isMine ? String(localized: "Your change")
            : old == new ? String(localized: "Unchanged") : String(localized: "Adjusted to fit")
        let kcal = isChangingCalories ? " · \((new * k.kcalPerGram).rounded0) cal" : ""
        return HStack(spacing: 12) {
            Image(systemName: k.icon).font(.callout).foregroundStyle(k.color).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(k.title)
                Text(status + kcal).font(.footnote).foregroundStyle(isMine ? Color.accentColor : .secondary)
            }
            Spacer()
            change(old: "\(old.rounded0)", new: "\(new.rounded0) g", isMine: isMine, font: .body.weight(.semibold))
        }
        .settingsRow()
    }

    private var calorieRow: some View {
        HStack(spacing: 12) {
            FlameIcon().font(.callout).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text("Calorie target").fontWeight(.semibold)
                Text(isChangingCalories ? String(localized: "Carbs + protein + fat") : String(localized: "Unchanged"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            change(old: context.calories.formatted(.number.precision(.fractionLength(0))),
                   new: newCalories.formatted(.number.precision(.fractionLength(0))),
                   isMine: false, font: .title3.bold())
        }
        .settingsRow()
    }

    @ViewBuilder
    private func change(old: String, new: String, isMine: Bool, font: Font) -> some View {
        if old == new.replacingOccurrences(of: " g", with: "") {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(.tertiary)
                Text(new).font(font)
            }
            .monospacedDigit()
        } else {
            HStack(spacing: 6) {
                Text(old).strikethrough().foregroundStyle(.secondary)
                Image(systemName: "arrow.right").font(.footnote).foregroundStyle(.tertiary)
                Text(new).font(font).foregroundStyle(isMine ? Color.accentColor : .primary)
            }
            .monospacedDigit()
        }
    }

    @ViewBuilder
    private var modeSwitch: some View {
        if canChangeCalories {
            VStack(alignment: .leading, spacing: 10) {
                Text(isChangingCalories
                     ? String(localized: "Rather keep your \(context.calories.rounded0)-calorie goal?")
                     : String(localized: "Rather keep \(names(MacroKind.allCases.filter { $0 != kind }).lowercased()) the same?"))
                    .font(.footnote).foregroundStyle(.secondary)
                Button {
                    changesCalories.toggle()
                } label: {
                    Label(isChangingCalories
                          ? String(localized: "Adjust \(names(keepCaloriesAdjusted).lowercased()) instead")
                          : String(localized: "Change calories instead"),
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.body.weight(.semibold))
                }
                .buttonStyle(.haptic(.plain))
                .foregroundStyle(Color.accentColor)
                if !isChangingCalories {
                    let total = MacroBalancer.Macros(
                        protein: kind == .protein ? value : context.macros.protein,
                        carbs: kind == .carbs ? value : context.macros.carbs,
                        fat: kind == .fat ? value : context.macros.fat).calories.rounded()
                    Text("Your calorie goal would be \(total.rounded0) per day.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    /// Which macros move when calories stay the same.
    private var keepCaloriesAdjusted: [MacroKind] {
        switch kind {
        case .protein: [.carbs, .fat]
        case .carbs: [.fat]
        case .fat: [.carbs]
        }
    }

    private var lockDetail: LocalizedStringKey {
        switch kind {
        case .protein: "We'll adjust carbs and fat to fit that."
        case .carbs: "We'll adjust fat to fit that."
        case .fat: "We'll adjust carbs to fit that."
        }
    }

    @ViewBuilder
    private var rangeCard: some View {
        switch kind {
        case .protein:
            if context.profile.weight > 0 {
                let range = context.profile.proteinRange()
                RangeCard(header: "What most people eat", tint: kind.color,
                          headline: String(localized: "At \(WeightUnit.current.format(context.profile.weight)), most people eat \(range.lowerBound.rounded0)–\(range.upperBound.rounded0) g of protein a day."),
                          value: value, range: range, unit: "g",
                          why: String(localized: "Protein helps you keep muscle and stay full."))
            }
        case .carbs:
            let range = EnergyProfile.carbsRange(calories: context.calories)
            RangeCard(header: "What most people eat", tint: kind.color,
                      headline: String(localized: "With \(context.calories.rounded0) calories a day, most people eat \(range.lowerBound.rounded0)–\(range.upperBound.rounded0) g of carbs."),
                      value: value, range: range, unit: "g",
                      why: String(localized: "Carbs are your body's main fuel, most of all for exercise."))
        case .fat:
            let range = EnergyProfile.fatRange(calories: context.calories)
            RangeCard(header: "What most people eat", tint: kind.color,
                      headline: String(localized: "With \(context.calories.rounded0) calories a day, most people eat \(range.lowerBound.rounded0)–\(range.upperBound.rounded0) g of fat."),
                      value: value, range: range, unit: "g",
                      why: String(localized: "Fat helps you absorb vitamins and keeps hormones working."))
        }
    }

    private func save() {
        let r = result
        if let onSave { onSave(r); return }
        if isChangingCalories {
            calorieGoal = newCalories
            if let dates = planDates, savedTargetDate != 0 { savedTargetDate = dates.after.timeIntervalSince1970 }
        }
        protein = r.protein
        carbs = r.carbs
        fat = r.fat
    }
}

// MARK: - Calories

/// Leo's pick, your current goal, or another amount.
struct CalorieGoalSheet: View {
    let context: GoalContext
    @AppStorage(GoalKeys.calories) private var calories = GoalKeys.defaultCalories
    @AppStorage(GoalKeys.protein) private var protein = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.carbs) private var carbs = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.fat) private var fat = GoalKeys.defaultFat

    enum Choice { case pick, current, other }
    @State private var choice = Choice.current
    @State private var other: Double

    init(context: GoalContext) {
        self.context = context
        _other = State(initialValue: context.calories)
    }

    private var pick: Double { context.profile.suggestedCalories(direction: context.direction) }

    private var chosen: Double {
        switch choice {
        case .pick: pick
        case .current: context.calories
        case .other: other
        }
    }

    var body: some View {
        GoalSheet(
            icon: "flame.fill",
            tint: .orange,
            title: "Calories",
            subtitle: context.profile.isComplete ? String(localized: "You burn about \(context.profile.burn.rounded0) a day") : nil,
            buttonTitle: "Save calorie goal",
            isButtonEnabled: chosen != context.calories && chosen >= 800,
            onSave: save
        ) {
            if context.profile.isComplete {
                option(.pick, icon: "sparkles", label: "Leo's pick", value: pick) {
                    Text(pickLine).font(.subheadline)
                    if let arrival = arrival(for: pick) {
                        Text("You'd reach \(WeightUnit.current.format(context.target)) around \(arrival.formatted(.dateTime.day().month(.abbreviated))).")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Label("Worked out from your height, weight, age, sex and activity level, and your goal to \(context.direction.phrase) by your goal date.", systemImage: "person.text.rectangle")
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            }
            option(.current, icon: "target", label: "Your current goal", value: context.calories) {
                Text(outcome(for: context.calories)).font(.subheadline)
                if context.profile.isComplete, abs(context.calories - pick) >= 10 {
                    Text(context.calories < pick ? "\((pick - context.calories).rounded0) fewer than Leo's pick." : "\((context.calories - pick).rounded0) more than Leo's pick.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if choice == .other {
                otherCard
            } else {
                Button { withAnimation(.snappy) { choice = .other } } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "slider.horizontal.3").font(.subheadline).foregroundStyle(.secondary)
                        Text("Choose another amount")
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 48)
                    .contentShape(.rect)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                }
                .buttonStyle(.haptic(.plain))
            }
        }
    }

    private func option<Detail: View>(_ value: Choice, icon: String, label: LocalizedStringKey, value calories: Double, @ViewBuilder detail: () -> Detail) -> some View {
        let isSelected = choice == value
        let isPick = value == .pick
        let tint: Color = isPick ? .accentColor : .orange
        return Button { withAnimation(.snappy) { choice = value } } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.14), in: .circle)
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(isPick ? Color.accentColor : .secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(calories.rounded0).scaledFont(28, weight: .bold).monospacedDigit()
                        Text("calories a day").font(.subheadline).foregroundStyle(.secondary)
                    }
                    detail()
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.45))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isPick ? Color.accentColor.opacity(0.07) : Color(.secondarySystemGroupedBackground).opacity(0.94),
                        in: .rect(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : (isPick ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06)),
                              lineWidth: isSelected ? 1.5 : 1))
        }
        .buttonStyle(.haptic(.plain))
    }

    private var pickLine: String {
        let gap = (context.profile.burn - pick).rounded()
        let perWeek = WeightUnit.current.format(abs(context.profile.kgPerWeek(eating: pick)))
        if gap >= 50 { return String(localized: "\(gap.rounded0) under the \(context.profile.burn.rounded0) you burn, to lose about \(perWeek) a week.") }
        if gap <= -50 { return String(localized: "\((-gap).rounded0) over the \(context.profile.burn.rounded0) you burn, to gain about \(perWeek) a week.") }
        return String(localized: "About the \(context.profile.burn.rounded0) you burn, to keep your weight steady.")
    }

    private var otherCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Another amount", systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .labelStyle(TintedIconLabel(tint: .accentColor))
            BigValueStepper(value: $other, unit: "", step: 50, range: 800...6000, caption: "calories a day", isEditable: true, size: 44)
            Text(outcome(for: other)).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            if context.profile.isComplete, context.direction != .maintain {
                let faster = context.profile.calories(kgPerWeek: (context.direction == .lose ? -1 : 1) * Pace.fast.kilogramsPerWeek(context.direction))
                let easier = context.profile.calories(kgPerWeek: (context.direction == .lose ? -1 : 1) * Pace.gentle.kilogramsPerWeek(context.direction))
                HStack(spacing: 10) {
                    ChoiceTile(value: faster.rounded0, caption: String(localized: "Faster"), isSelected: other == faster) { other = faster }
                    ChoiceTile(value: easier.rounded0, caption: String(localized: "Easier"), isSelected: other == easier) { other = easier }
                }
            }
        }
        .goalCard(padding: 16)
    }

    private func outcome(for calories: Double) -> String {
        guard context.profile.isComplete else { return String(localized: "Add your height, age and weight to see what this means.") }
        let perWeek = context.profile.kgPerWeek(eating: calories)
        let unit = WeightUnit.current
        if abs(perWeek) < 0.05 { return String(localized: "About what you burn, so your weight stays steady.") }
        var text = perWeek < 0
            ? String(localized: "Lose about \(unit.format(-perWeek)) a week")
            : String(localized: "Gain about \(unit.format(perWeek)) a week")
        if let arrival = arrival(for: calories) {
            text += String(localized: ", there by \(arrival.formatted(.dateTime.day().month(.abbreviated))).")
        } else {
            text += "."
        }
        return text
    }

    private func arrival(for calories: Double) -> Date? {
        guard context.target > 0, context.direction != .maintain else { return nil }
        return context.profile.arrival(at: context.target, eating: calories)
    }

    private func save() {
        let macros = MacroBalancer.setCalories(chosen, in: context.macros)
        calories = chosen
        protein = macros.protein
        carbs = macros.carbs
        fat = macros.fat
    }
}

// MARK: - Water, fibre, sugar, sodium

struct ExtraGoalSheet: View {
    let goal: ExtraGoal
    let calories: Double
    let weight: Double
    @State private var value: Double
    @State private var saved: Double
    @Environment(\.dismiss) private var dismiss

    init(goal: ExtraGoal, calories: Double, weight: Double) {
        self.goal = goal
        self.calories = calories
        self.weight = weight
        let stored = UserDefaults.standard.double(forKey: goal.key)
        _saved = State(initialValue: stored)
        _value = State(initialValue: stored > 0 ? stored : goal.choices(calories: calories, weight: weight)[1])
    }

    var body: some View {
        GoalSheet(
            icon: goal.icon,
            tint: .goalGreen,
            title: LocalizedStringKey(goal.title),
            subtitle: saved > 0 ? String(localized: "Your goal") : String(localized: "New goal"),
            buttonTitle: saved > 0 ? "Save goal" : "Add goal",
            isButtonEnabled: value > 0 && value != saved,
            onSave: { UserDefaults.standard.set(value, forKey: goal.key) }
        ) {
            BigValueStepper(value: $value, unit: goal.unit, step: goal.step, range: goal.step...20_000,
                            caption: goal.isLimit ? "a day, at most" : "a day, at least")
                .padding(.vertical, 6)
            let choices = goal.choices(calories: calories, weight: weight)
            HStack(spacing: 10) {
                ForEach(choices.indices, id: \.self) { index in
                    ChoiceTile(value: goal.format(choices[index]), isPick: index == 1, isSelected: value == choices[index]) { value = choices[index] }
                }
            }
            let range = goal.range(calories: calories, weight: weight)
            RangeCard(header: "What's recommended", tint: .goalGreen, headline: headline(range), value: value, range: range,
                      unit: goal.unit, why: why, isLimit: goal.isLimit)
            if saved > 0 {
                Button("Remove this goal", role: .destructive) {
                    UserDefaults.standard.set(0.0, forKey: goal.key)
                    dismiss()
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
            }
        }
    }

    private func headline(_ range: ClosedRange<Double>) -> String {
        let low = goal.format(range.lowerBound), high = goal.format(range.upperBound)
        switch goal {
        case .water: return String(localized: "Most adults need about \(low)–\(high) of water a day, more when it's hot or you exercise.")
        case .fiber: return String(localized: "For \(calories.rounded0) calories a day, aim for \(low)–\(high) of fibre.")
        case .sugar: return String(localized: "For \(calories.rounded0) calories a day, keep added sugar to \(low)–\(high).")
        case .sodium: return String(localized: "Health guidelines suggest \(low)–\(high) of sodium a day at most.")
        }
    }

    private var why: String {
        switch goal {
        case .water: String(localized: "Water from food and other drinks counts too.")
        case .fiber: value < goal.range(calories: calories, weight: weight).lowerBound
            ? String(localized: "A fine start if you eat little fibre now.")
            : String(localized: "Fibre keeps you full and your gut happy.")
        case .sugar: String(localized: "Sugar in fruit and milk doesn't count towards this.")
        case .sodium: String(localized: "About \((value * 2.5 / 1000).oneDecimal) g of salt.")
        }
    }
}
