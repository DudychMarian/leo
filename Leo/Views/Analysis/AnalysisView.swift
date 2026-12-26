import SwiftUI
import SwiftData
import Charts

/// Settings → Analysis: one day, week, month or year of meals, goals and weight, Leo's
/// recommendations, and the whole period as JSON to paste into another AI.
struct AnalysisView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Query(sort: \Meal.date) private var meals: [Meal]
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]

    @AppStorage(GoalKeys.calories) private var calorieGoal = GoalKeys.defaultCalories
    @AppStorage(GoalKeys.protein) private var proteinGoal = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.carbs) private var carbsGoal = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.fat) private var fatGoal = GoalKeys.defaultFat
    @AppStorage(ProfileKeys.sex) private var sexRaw = Sex.unspecified.rawValue
    @AppStorage(ProfileKeys.birthYear) private var birthYear = 0
    @AppStorage(ProfileKeys.birthday) private var birthday = 0.0
    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0.0
    @AppStorage(ProfileKeys.activity) private var activityRaw = ActivityLevel.moderate.rawValue
    @AppStorage(ProfileKeys.targetWeight) private var targetWeight = 0.0
    @AppStorage(ProfileKeys.targetDate) private var targetDate = 0.0
    @AppStorage(ProfileKeys.notes) private var notesJSON = "[]"
    @AppStorage(ProfileKeys.weightUnit) private var unitRaw = WeightUnit.kg.rawValue
    @AppStorage(AIKeys.consent) private var aiConsent = false

    private var foodGroups = FoodGroups.shared
    @State private var period = AnalysisPeriod.week
    @State private var offset = 0
    @State private var didCopy = false
    /// Goals card: totals for the whole period, or the average day.
    @State private var showsTotals = true
    /// Calories chart: bars rise from zero on open, and one can be picked to read its value.
    @State private var barsGrown = false
    @State private var pickedBar: Date?
    /// Leo's answers, saved on the phone and reused while the period's data is unchanged.
    @State private var adviceStore = AdviceStore.shared
    @State private var loadingKey: String?
    @State private var adviceError: String?

    struct Advice: Codable {
        struct Tip: Codable, Identifiable {
            let kind: String
            let title: String
            let detail: String
            var id: String { title }
        }
        let headline: String
        let tips: [Tip]
    }

    private var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .kg }
    private var key: String { "\(period.rawValue):\(offset)" }
    /// Names the actual dates, so "this week" saved on Monday isn't shown for next week.
    private func adviceKey(_ s: AnalysisSummary) -> String {
        "\(period.rawValue):\(DateFormatter.analysisDay.string(from: s.range.start))"
    }
    /// Changes whenever something Leo would look at changes: meals, totals, weigh-ins or goals.
    private func adviceFingerprint(_ s: AnalysisSummary) -> String {
        let t = s.total
        let w = s.weights.map { "\($0.date.timeIntervalSince1970.rounded()):\(($0.kilograms * 10).rounded())" }.joined(separator: ",")
        return [s.mealCount, s.loggedDays, Int(t.calories.rounded()), Int(t.protein.rounded()), Int(t.carbs.rounded()), Int(t.fat.rounded()),
                Int(calorieGoal), Int(proteinGoal), Int(carbsGoal), Int(fatGoal)].map(String.init).joined(separator: "|") + "|" + w
    }
    private var label: String { period.label(offset: offset, calendar: calendar) }
    private var summary: AnalysisSummary {
        AnalysisSummary(period: period, offset: offset, meals: meals, weights: weights, calorieGoal: calorieGoal,
                        groups: aiConsent ? foodGroups.map : [:], calendar: calendar)
    }

    var body: some View {
        let summary = summary
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    periodPicker
                    if summary.loggedDays == 0 && summary.weights.isEmpty {
                        emptyCard
                    } else {
                        overviewCard(summary)
                        section("Goals") { goalsCard(summary) }
                        if summary.buckets.count > 1 {
                            section(period == .year ? "Calories per month" : "Calories per day") { caloriesChart(summary) }
                        }
                        section("Weight") { weightCard(summary) }
                        section("Leo's recommendations") { adviceCard(summary) }
                        if !summary.topFoods.isEmpty {
                            section("Most eaten") { topFoodsCard(summary) }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 110)
            }
            .background(PageBackground())

            copyButton(summary)
        }
        .navigationTitle("Analysis")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
                    .fontWeight(.medium)
                    .tint(.accentColor)
            }
        }
        .task(id: key) {
            if aiConsent { await foodGroups.resolve(summary.foodNames) }
        }
        .task(id: key + adviceFingerprint(summary)) {
            // A short pause, so flicking through periods doesn't ask Leo about each one.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await autoAdvice(summary)
        }
        .onChange(of: period) { offset = 0; adviceError = nil }
        .onChange(of: offset) { adviceError = nil }
    }

    // MARK: Period

    private var periodPicker: some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(AnalysisPeriod.allCases) { option in
                    Button(option.title) { withAnimation(.snappy) { period = option } }
                        .font(.subheadline.weight(period == option ? .semibold : .regular))
                        .foregroundStyle(period == option ? .white : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(period == option ? Color.accentColor : Color.clear, in: .capsule)
                        .contentShape(.capsule)
                        .buttonStyle(.haptic(.plain))
                }
            }
            .padding(4)
            .background(Color(.secondarySystemGroupedBackground), in: .capsule)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06)))

            HStack {
                stepButton("chevron.left", label: "Earlier") { offset -= 1 }
                Spacer()
                Text(label)
                    .font(.title3.weight(.semibold))
                    .contentTransition(.numericText())
                Spacer()
                stepButton("chevron.right", label: "Later") { offset += 1 }
                    .disabled(offset >= 0)
                    .opacity(offset >= 0 ? 0.3 : 1)
            }
        }
    }

    private func stepButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .leoGlass(in: .circle)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityLabel(Text(label))
    }

    // MARK: Cards

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image("AbstractSpark")
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
            Text("Nothing logged \(period == .day ? "on this day" : "in this period")")
                .font(.headline)
            Text("Meals and weigh-ins you log will show up here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .card()
    }

    private func overviewCard(_ s: AnalysisSummary) -> some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    FlameIcon().font(.title)
                    Text(s.average.calories.rounded0)
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                Text(period == .day ? "calories of \(calorieGoal.rounded0)" : "avg calories a day · goal \(calorieGoal.rounded0)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            MacroRow(nutrition: s.average)
            if period != .day {
                Divider()
                HStack {
                    stat("\(s.loggedDays)/\(s.dayCount)", "days logged")
                    stat("\(s.caloriesOnTarget)", "on target")
                    stat("\(s.mealCount)", "meals")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private func stat(_ value: String, _ caption: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func goalsCard(_ s: AnalysisSummary) -> some View {
        // A day has one total, so there is nothing to switch between.
        let totals = showsTotals || period == .day
        // Days with nothing logged are left out, so a forgotten day doesn't count as a day under goal.
        let days = Double(max(s.loggedDays, 1))
        let value = totals ? s.total : s.average
        let scale = totals ? days : 1
        return VStack(spacing: 16) {
            if period != .day {
                HStack(spacing: 6) {
                    goalsModeButton("Total", selected: showsTotals) { showsTotals = true }
                    goalsModeButton("Per day", selected: !showsTotals) { showsTotals = false }
                }
                .padding(3)
                .background(Color.primary.opacity(0.05), in: .capsule)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            goalLine("Calories", value: value.calories, goal: calorieGoal * scale, unit: "kcal", color: .orange)
            goalLine("Carbs", value: value.carbs, goal: carbsGoal * scale, unit: "g", color: .macroCarbs)
            goalLine("Protein", value: value.protein, goal: proteinGoal * scale, unit: "g", color: .macroProtein)
            goalLine("Fat", value: value.fat, goal: fatGoal * scale, unit: "g", color: .macroFat)
            if period != .day {
                Text(totals
                     ? (s.loggedDays < s.dayCount
                        ? "Goal for the \(s.loggedDays) logged \(s.loggedDays == 1 ? "day" : "days"); \(s.dayCount - s.loggedDays) empty \(s.dayCount - s.loggedDays == 1 ? "day isn't" : "days aren't") counted."
                        : "Eaten against your goal for \(s.loggedDays) \(s.loggedDays == 1 ? "day" : "days").")
                     : "Averages over the \(s.loggedDays) logged \(s.loggedDays == 1 ? "day" : "days").")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .card()
    }

    private func goalsModeButton(_ title: LocalizedStringKey, selected: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Text(title)
                .font(.footnote.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? .white : .secondary)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(selected ? Color.accentColor : Color.clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.haptic(.plain))
    }

    private func goalLine(_ title: LocalizedStringKey, value: Double, goal: Double, unit: String, color: Color) -> some View {
        let ratio = goal > 0 ? value / goal : 0
        let onTarget = ratio >= 0.9 && ratio <= 1.1
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.subheadline.weight(.medium))
                if onTarget {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.goalGreen)
                        .accessibilityLabel("On target")
                }
                Spacer()
                Text("\(value.rounded0) / \(goal.rounded0) \(unit)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.15))
                    Capsule().fill(ratio > 1.1 ? Color.pink : color)
                        .frame(width: proxy.size.width * min(ratio, 1))
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }

    private func caloriesChart(_ s: AnalysisSummary) -> some View {
        let unit: Calendar.Component = period == .year ? .month : .day
        let picked = s.buckets.first { b in pickedBar.map { calendar.isDate($0, equalTo: b.date, toGranularity: unit) } ?? false }
        let top = max(s.buckets.map(\.calories).max() ?? 0, calorieGoal) * 1.18
        return Chart {
            ForEach(s.buckets) { bucket in
                let over = bucket.calories > calorieGoal * 1.1
                BarMark(
                    x: .value("Date", bucket.date, unit: unit),
                    y: .value("Calories", barsGrown ? bucket.calories : 0),
                    width: .ratio(0.62)
                )
                .foregroundStyle(LeoChart.bar(over ? Color.pink : Color.accentColor))
                .cornerRadius(7, style: .continuous)
                .opacity(picked == nil || picked?.id == bucket.id ? 1 : 0.32)
            }
            RuleMark(y: .value("Goal", calorieGoal))
                .foregroundStyle(Color.goalGreen.opacity(0.9))
                .lineStyle(LeoChart.goalStroke)
                .annotation(position: .top, alignment: .trailing, spacing: 4) {
                    ChartGoalPill(text: "Goal \(Int(calorieGoal).formatted())")
                }
        }
        .chartYScale(domain: 0...max(top, 1))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: period == .week ? 7 : 5)) { _ in
                AxisValueLabel(format: period == .year ? .dateTime.month(.narrow) : (period == .week ? .dateTime.weekday(.narrow) : .dateTime.day()))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.secondary)
            }
        }
        .chartYAxis { LeoChart.yAxis() }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(.rect)
                    .onTapGesture { location in pickBar(at: location.x, proxy: proxy, geo: geo, unit: unit, toggle: true) }
                    // Hold, then slide across the bars; a plain swipe still scrolls the page.
                    .gesture(
                        LongPressGesture(minimumDuration: 0.25)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { value in
                                if case .second(true, let drag?) = value {
                                    pickBar(at: drag.location.x, proxy: proxy, geo: geo, unit: unit, toggle: false)
                                }
                            }
                    )
                if let picked, let frame = proxy.plotFrame.map({ geo[$0] }),
                   let middle = calendar.dateInterval(of: unit, for: picked.date).map({ $0.start.addingTimeInterval($0.duration / 2) }),
                   let px = proxy.position(forX: middle) {
                    ChartBubbleLayer(x: frame.minX + px, width: geo.size.width) {
                        ChartBubble {
                            Text(picked.date, format: period == .year ? .dateTime.month(.wide) : .dateTime.weekday(.wide).day().month(.abbreviated))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(Int(picked.calories).formatted()) kcal")
                                .font(.headline)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: pickedBar)
        .frame(height: 190)
        .card()
        .onAppear { growBars() }
        .onChange(of: key) { pickedBar = nil; barsGrown = false; growBars() }
    }

    private func growBars() {
        withAnimation(.spring(duration: 0.7, bounce: 0.25).delay(0.05)) { barsGrown = true }
    }

    private func pickBar(at x: CGFloat, proxy: ChartProxy, geo: GeometryProxy, unit: Calendar.Component, toggle: Bool) {
        guard let frame = proxy.plotFrame.map({ geo[$0] }),
              let date: Date = proxy.value(atX: x - frame.minX) else { return }
        let start = calendar.dateInterval(of: unit, for: date)?.start ?? date
        withAnimation(.snappy(duration: 0.2)) {
            if toggle, let pickedBar, calendar.isDate(pickedBar, equalTo: start, toGranularity: unit) {
                self.pickedBar = nil
            } else {
                pickedBar = start
            }
        }
    }

    @ViewBuilder
    private func weightCard(_ s: AnalysisSummary) -> some View {
        let all = (s.weightBefore.map { [$0] } ?? []) + s.weights
        VStack(alignment: .leading, spacing: 14) {
            if let latest = s.weights.last {
                HStack(alignment: .firstTextBaseline) {
                    Text(unit.format(latest.kilograms))
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                    if let change = s.weightChange {
                        Text(unit.format(change, signed: true))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(weightTint(change))
                    }
                    Spacer()
                    if targetWeight > 0 {
                        Text("Goal \(unit.format(targetWeight))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if all.count > 1 {
                    let values = all.map { unit.value($0.kilograms) }
                    let low = (values.min() ?? 0) - 0.6, high = (values.max() ?? 1) + 0.6
                    Chart {
                        ForEach(all) { entry in
                            AreaMark(x: .value("Date", entry.date),
                                     yStart: .value("Base", low),
                                     yEnd: .value("Weight", unit.value(entry.kilograms)))
                                .foregroundStyle(LeoChart.area())
                                .interpolationMethod(.catmullRom)
                            LineMark(x: .value("Date", entry.date), y: .value("Weight", unit.value(entry.kilograms)))
                                .foregroundStyle(LeoChart.line())
                                .lineStyle(LeoChart.lineStroke)
                                .interpolationMethod(.catmullRom)
                        }
                        if let last = all.last {
                            PointMark(x: .value("Date", last.date), y: .value("Weight", unit.value(last.kilograms)))
                                .symbol { ChartGlowDot() }
                        }
                    }
                    .chartYScale(domain: low...high)
                    .chartXAxis(.hidden)
                    .chartYAxis { LeoChart.yAxis() }
                    .chartReveal(key)
                    .frame(height: 120)
                }
                Text("\(s.weights.count) \(s.weights.count == 1 ? "weigh-in" : "weigh-ins") in this period")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text(s.weightBefore.map { "No weigh-ins in this period. Last: \(unit.format($0.kilograms)) on \($0.date.formatted(date: .abbreviated, time: .omitted))." }
                     ?? String(localized: "No weigh-ins yet. Log one in Weight Tracking."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Green when the change heads towards the goal (or down, with no goal), orange otherwise.
    private func weightTint(_ change: Double) -> Color {
        guard abs(change) >= 0.05 else { return .secondary }
        let current = weights.last?.kilograms ?? 0
        let wantsDown = targetWeight > 0 ? targetWeight < current + change : true
        return (change < 0) == wantsDown ? Color.goalGreen : .orange
    }

    /// Before: one row to ask Leo. After: Leo's one-line summary and the tips as cards you swipe through.
    @ViewBuilder
    private func adviceCard(_ s: AnalysisSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let saved = adviceStore.entry(adviceKey(s)) {
                let answer = saved.advice
                HStack(alignment: .firstTextBaseline) {
                    Text(answer.headline)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button { Task { await loadAdvice(s, force: true) } } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .symbolEffect(.rotate, isActive: loadingKey == key)
                            .frame(width: 32, height: 32)
                            .background(Color.accentColor.opacity(0.12), in: .circle)
                    }
                    .buttonStyle(.haptic(.plain))
                    .disabled(loadingKey != nil)
                    .accessibilityLabel("Ask Leo again")
                }
                .padding(.horizontal, 4)
                if loadingKey == key || saved.fingerprint != adviceFingerprint(s) {
                    Label(loadingKey == key ? String(localized: "Updating with your latest meals…") : String(localized: "From before your latest changes"), systemImage: "sparkles")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .symbolEffect(.variableColor.iterative.reversing, isActive: loadingKey == key)
                        .padding(.horizontal, 4)
                        .transition(.opacity)
                }
                TipCarousel(tips: answer.tips, icon: icon(for:), tint: tint(for:), kindTitle: kindTitle(for:))
                    .id(key + answer.headline)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            } else {
                askRow(s)
            }
            if let adviceError {
                Text(adviceError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 4)
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.2), value: adviceStore.entry(adviceKey(s))?.advice.headline)
        .animation(.easeInOut(duration: 0.2), value: loadingKey)
    }

    private var askTitle: String {
        switch period {
        case .day: String(localized: "Ask Leo about this day")
        case .week: String(localized: "Ask Leo about this week")
        case .month: String(localized: "Ask Leo about this month")
        case .year: String(localized: "Ask Leo about this year")
        }
    }

    @ViewBuilder
    private func askRow(_ s: AnalysisSummary) -> some View {
        let loading = loadingKey == key
        let note: String? = !aiConsent ? String(localized: "Turn on AI estimates in Settings first")
            : s.loggedDays == 0 ? String(localized: "Log some meals in this period first") : nil
        Button { Task { await loadAdvice(s, force: true) } } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .symbolEffect(.variableColor.iterative.reversing, isActive: loading)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.opacity(0.12), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(loading ? String(localized: "Leo is looking at your meals…") : askTitle)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .contentTransition(.opacity)
                    if let note {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if loading {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
            .contentShape(.rect)
        }
        .buttonStyle(.haptic(.plain))
        .disabled(note != nil || loadingKey != nil)
        .opacity(note != nil ? 0.6 : 1)
    }

    private func kindTitle(for kind: String) -> String {
        switch kind {
        case "good": String(localized: "Keep going")
        case "improve": String(localized: "Improve")
        default: String(localized: "Try this")
        }
    }

    private func icon(for kind: String) -> String {
        switch kind {
        case "good": "checkmark.circle.fill"
        case "improve": "arrow.up.right.circle.fill"
        default: "lightbulb.fill"
        }
    }

    private func tint(for kind: String) -> Color {
        switch kind {
        case "good": .goalGreen
        case "improve": .orange
        default: .accentColor
        }
    }

    private func topFoodsCard(_ s: AnalysisSummary) -> some View {
        let foods = Array(s.topFoods.prefix(5))
        let grouping = aiConsent && foodGroups.isAsking
        let merged = aiConsent && foods.contains { !$0.variants.isEmpty }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(foods.enumerated()), id: \.element.id) { index, food in
                VStack(spacing: 0) {
                    if index > 0 { Divider() }
                    TopFoodRow(food: food, rank: index)
                }
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.92, anchor: .top).combined(with: .opacity),
                    removal: .scale(scale: 0.92).combined(with: .opacity)
                ))
            }
            if grouping || merged {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .symbolEffect(.variableColor.iterative.reversing, isActive: grouping)
                        .foregroundStyle(Color.accentColor)
                    Text(grouping ? "Leo is grouping similar foods…" : "Similar foods grouped by Leo")
                        .contentTransition(.opacity)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
                .padding(.bottom, 10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.vertical, -10)
        .card()
        .overlay {
            if grouping {
                ShimmerSweep()
                    .clipShape(.rect(cornerRadius: 24, style: .continuous))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.spring(duration: 0.55, bounce: 0.22), value: foods.map(\.id))
        .animation(.spring(duration: 0.55, bounce: 0.22), value: foods.map(\.count))
        .animation(.easeInOut(duration: 0.3), value: grouping)
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    // MARK: Copy

    private func copyButton(_ s: AnalysisSummary) -> some View {
        Button {
            UIPasteboard.general.string = exportJSON(s)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.snappy) { didCopy = true }
            Task {
                try? await Task.sleep(for: .seconds(2))
                withAnimation(.snappy) { didCopy = false }
            }
        } label: {
            Label(didCopy ? "Copied" : "Copy \(period.title) as JSON", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                .font(.headline)
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(GoalStyle.violet, in: .capsule)
                .shadow(color: Color(red: 0.55, green: 0.25, blue: 0.95).opacity(0.35), radius: 14, y: 6)
        }
        .buttonStyle(SolidPressStyle())
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .accessibilityHint("Copies this period's meals, totals, goals and weigh-ins as JSON")
    }

    private var exportProfile: AnalysisExport.Profile {
        AnalysisExport.Profile(
            sex: Sex(rawValue: sexRaw) ?? .unspecified,
            age: ProfileKeys.age(birthYear: birthYear, birthday: birthday),
            heightCm: heightCm,
            activity: ActivityLevel(rawValue: activityRaw),
            targetWeightKg: targetWeight,
            targetDate: targetDate > 0 ? Date(timeIntervalSince1970: targetDate) : nil,
            notes: (try? JSONDecoder().decode([String].self, from: Data(notesJSON.utf8))) ?? []
        )
    }

    private var exportGoals: AnalysisExport.Goals {
        AnalysisExport.Goals(calories: calorieGoal, protein: proteinGoal, carbs: carbsGoal, fat: fatGoal)
    }

    private func exportJSON(_ s: AnalysisSummary) -> String {
        AnalysisExport.json(summary: s, label: label, profile: exportProfile, goals: exportGoals, currentWeight: weights.last?.kilograms)
    }

    // MARK: Leo

    private struct AnalyzeRequest: Encodable {
        let period: String
        let digest: String
    }

    /// When a period opens: reuse Leo's saved answer if the data is the same, otherwise ask once.
    private func autoAdvice(_ s: AnalysisSummary) async {
        guard aiConsent, s.loggedDays > 0, loadingKey == nil else { return }
        if adviceStore.entry(adviceKey(s))?.fingerprint == adviceFingerprint(s) { return }
        await loadAdvice(s, force: false)
    }

    private func loadAdvice(_ s: AnalysisSummary, force: Bool) async {
        let key = key
        let storeKey = adviceKey(s)
        let fingerprint = adviceFingerprint(s)
        if !force, adviceStore.entry(storeKey)?.fingerprint == fingerprint { return }
        loadingKey = key
        adviceError = nil
        defer { loadingKey = nil }
        let request = AnalyzeRequest(
            period: label,
            digest: AnalysisExport.digest(summary: s, label: label, profile: exportProfile, goals: exportGoals, currentWeight: weights.last?.kilograms)
        )
        do {
            let data = try await LeoAPI.send("analyze", method: "POST", json: request, timeout: 60)
            let answer = try JSONDecoder().decode(Advice.self, from: data)
            withAnimation(.snappy) { adviceStore.save(answer, key: storeKey, fingerprint: fingerprint) }
        } catch let failure as LeoAPI.Failure {
            adviceError = failure.message
        } catch {
            adviceError = String(localized: "Couldn't get recommendations. Try again.")
        }
    }
}

/// Leo's answers saved on the phone, one per period (for example "week:2026-12-14"),
/// with a fingerprint of the data they were based on. A matching fingerprint means no new AI call.
@MainActor @Observable
final class AdviceStore {
    static let shared = AdviceStore()

    struct Entry: Codable {
        var advice: AnalysisView.Advice
        var fingerprint: String
        var date: Date
    }

    private static let defaultsKey = "analysis.advice"
    private static let limit = 60
    private(set) var entries: [String: Entry]

    private init() {
        entries = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    func entry(_ key: String) -> Entry? { entries[key] }

    func save(_ advice: AnalysisView.Advice, key: String, fingerprint: String) {
        entries[key] = Entry(advice: advice, fingerprint: fingerprint, date: .now)
        if entries.count > Self.limit {
            for old in entries.sorted(by: { $0.value.date < $1.value.date }).prefix(entries.count - Self.limit) {
                entries[old.key] = nil
            }
        }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}

/// Leo's tips one at a time: swipe sideways for the next, with page dots underneath.
private struct TipCarousel: View {
    let tips: [AnalysisView.Advice.Tip]
    let icon: (String) -> String
    let tint: (String) -> Color
    let kindTitle: (String) -> String
    @State private var current: String?

    var body: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(tips) { tip in
                        card(tip)
                            .containerRelativeFrame(.horizontal) { width, _ in width * (tips.count > 1 ? 0.84 : 1) }
                            .scrollTransition(axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                    .opacity(phase.isIdentity ? 1 : 0.6)
                            }
                            .id(tip.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .sensoryFeedback(.selection, trigger: current)

            if tips.count > 1 {
                HStack(spacing: 5) {
                    ForEach(tips) { tip in
                        let selected = (current ?? tips.first?.id) == tip.id
                        Capsule()
                            .fill(selected ? Color.accentColor : Color.primary.opacity(0.18))
                            .frame(width: selected ? 16 : 6, height: 6)
                    }
                }
                .animation(.snappy, value: current)
                .accessibilityHidden(true)
            }
        }
    }

    private func card(_ tip: AnalysisView.Advice.Tip) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon(tip.kind))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint(tip.kind))
                Text(kindTitle(tip.kind))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint(tip.kind))
                    .textCase(.uppercase)
            }
            Text(tip.title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text(tip.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(tint(tip.kind).opacity(0.25)))
        .accessibilityElement(children: .combine)
    }
}

/// One row of Most eaten. A merged food gets a small "×N names" badge that pops in, and the
/// count rolls to its new value.
private struct TopFoodRow: View {
    let food: AnalysisSummary.FoodCount
    let rank: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(food.name).lineLimit(1)
                    if !food.variants.isEmpty {
                        Text("\(food.variants.count) names")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12), in: .capsule)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                if !food.variants.isEmpty {
                    Text(food.variants.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            Spacer()
            Text("\(food.count)×")
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(food.count)))
            Text("\(food.calories.rounded0) kcal")
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText(value: food.calories))
                .frame(minWidth: 80, alignment: .trailing)
        }
        .font(.subheadline)
        .padding(.vertical, 10)
        .animation(.spring(duration: 0.5, bounce: 0.3), value: food.variants)
    }
}

/// A soft band of brand colour that sweeps across a card while Leo works on it.
private struct ShimmerSweep: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { proxy in
            LinearGradient(
                colors: [.clear, Color.accentColor.opacity(0.10), Color.white.opacity(0.25), Color.accentColor.opacity(0.10), .clear],
                startPoint: .leading, endPoint: .trailing
            )
            .frame(width: proxy.size.width * 0.6)
            .offset(x: phase * proxy.size.width * 1.3)
            .blendMode(.plusLighter)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { phase = 1 }
        }
    }
}

/// Shrinks a little and darkens while held, instead of fading like the plain style, so a filled
/// button stays solid over the page behind it.
private struct SolidPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(Capsule().fill(.black.opacity(configuration.isPressed ? 0.12 : 0)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

#Preview {
    NavigationStack { AnalysisView() }
        .modelContainer(for: [Meal.self, WeightEntry.self], inMemory: true)
}
