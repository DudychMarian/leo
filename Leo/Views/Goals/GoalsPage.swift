import SwiftUI
import SwiftData

/// Your plan, daily targets, extra goals and the details Leo uses to pick them.
struct GoalsPage: View {
    @AppStorage(GoalKeys.calories) private var calories = GoalKeys.defaultCalories
    @AppStorage(GoalKeys.protein) private var protein = GoalKeys.defaultProtein
    @AppStorage(GoalKeys.carbs) private var carbs = GoalKeys.defaultCarbs
    @AppStorage(GoalKeys.fat) private var fat = GoalKeys.defaultFat
    @AppStorage(GoalKeys.water) private var water = 0.0
    @AppStorage(GoalKeys.fiber) private var fiber = 0.0
    @AppStorage(GoalKeys.sugar) private var sugar = 0.0
    @AppStorage(GoalKeys.sodium) private var sodium = 0.0
    @AppStorage(ProfileKeys.targetWeight) private var targetWeight = 0.0
    @AppStorage(ProfileKeys.targetDate) private var targetDate = 0.0
    @AppStorage(ProfileKeys.direction) private var directionRaw = ""
    @AppStorage(ProfileKeys.sex) private var sexRaw = Sex.unspecified.rawValue
    @AppStorage(ProfileKeys.birthYear) private var birthYear = 0
    @AppStorage(ProfileKeys.birthday) private var birthday = 0.0
    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0.0
    @AppStorage(ProfileKeys.activity) private var activityRaw = ActivityLevel.moderate.rawValue
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]

    @State private var isShowingBreakdown = false
    @State private var editingMacro: MacroKind?
    @State private var editingExtra: ExtraGoal?
    @State private var isEditingCalories = false
    @State private var isEditingPlan = false
    @State private var isEditingProfile = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                planCard
                sectionTitle("Every day")
                everyDayCard
                sectionTitle("More goals").padding(.top, 4)
                moreGoals
                VStack(alignment: .leading, spacing: 2) {
                    sectionTitle("About you")
                    Text("Leo uses these when it picks your goals")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .padding(.top, 4)
                aboutYou
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .background(PageBackground())
        .navigationTitle("Goals")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingMacro) { kind in
            MacroGoalSheet(kind: kind, context: context)
        }
        .sheet(item: $editingExtra) { goal in
            ExtraGoalSheet(goal: goal, calories: calories, weight: context.current)
        }
        .sheet(isPresented: $isEditingCalories) {
            CalorieGoalSheet(context: context)
        }
        .sheet(isPresented: $isEditingPlan) {
            PlanEditor(context: context)
        }
        .sheet(isPresented: $isEditingProfile) {
            NavigationStack { ProfileEditor() }
        }
    }

    // MARK: Data

    private var context: GoalContext {
        let current = weights.last?.kilograms ?? 0
        let age = ProfileKeys.age(birthYear: birthYear, birthday: birthday)
        let direction = WeightDirection(rawValue: directionRaw)
            ?? (targetWeight > 0 && current > 0 ? (targetWeight < current - 0.1 ? .lose : targetWeight > current + 0.1 ? .gain : .maintain) : .lose)
        return GoalContext(
            calories: calories,
            macros: .init(protein: protein, carbs: carbs, fat: fat),
            profile: EnergyProfile(weight: current, heightCm: heightCm, age: age, sex: Sex(rawValue: sexRaw) ?? .unspecified,
                                   activity: ActivityLevel(rawValue: activityRaw) ?? .moderate),
            direction: direction,
            target: targetWeight,
            targetDate: targetDate > 0 ? Date(timeIntervalSince1970: targetDate) : nil,
            weights: weights
        )
    }

    // MARK: Plan

    @ViewBuilder
    private var planCard: some View {
        let c = context
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topLeading) {
                Text("Your plan")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Image("AbstractGoals")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 130, height: 84)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .offset(x: 6, y: -6)
                    .accessibilityHidden(true)
            }
            .frame(height: 84, alignment: .top)
            .padding(.bottom, -6)

            if c.current > 0, c.target > 0 || c.direction == .maintain {
                Text(planSentence(c))
                    .scaledFont(22, weight: .bold)
                    .fixedSize(horizontal: false, vertical: true)
                Text(planDetail(c))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, -4)
                if c.direction != .maintain {
                    ProjectionChart(history: recentHistory, current: c.current, target: c.target,
                                    arrival: c.targetDate ?? c.profile.arrival(at: c.target, eating: c.calories), height: 120)
                }
            } else {
                Text(c.current > 0 ? "Set a weight goal" : "Add your weight to plan a goal")
                    .scaledFont(22, weight: .bold)
                Text("Pick a weight and a date. Leo works out the calories a day to get you there.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Button {
                if c.current > 0 { isEditingPlan = true } else { isEditingProfile = true }
            } label: {
                Label(c.current > 0 ? "Edit goal" : "Add your weight", systemImage: "pencil")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Color.accentColor.opacity(0.12), in: .capsule)
            }
            .buttonStyle(.haptic(.plain))
        }
        .goalCard(padding: 18)
        .padding(.top, 8)
    }

    private var recentHistory: [WeightEntry] {
        let since = Calendar.current.date(byAdding: .day, value: -30, to: .now)!
        let recent = weights.filter { $0.date >= since }
        return recent.isEmpty ? Array(weights.suffix(1)) : recent
    }

    private func planSentence(_ c: GoalContext) -> String {
        let unit = WeightUnit.current
        switch c.direction {
        case .maintain:
            return String(localized: "I want to maintain my weight around \(unit.format(c.current)).")
        case .lose, .gain:
            if let date = c.targetDate {
                return String(localized: "I want to \(c.direction.phrase) and reach \(unit.format(c.target)) by \(date.formatted(.dateTime.day().month(.abbreviated))).")
            }
            return String(localized: "I want to \(c.direction.phrase) and reach \(unit.format(c.target)).")
        }
    }

    private func planDetail(_ c: GoalContext) -> String {
        let unit = WeightUnit.current
        if c.direction == .maintain { return String(localized: "Eat about what you burn to stay steady.") }
        let toGo = abs(c.target - c.current)
        guard let date = c.targetDate else { return String(localized: "\(unit.format(toGo)) to go.") }
        let weeks = max(Double(Calendar.current.dateComponents([.day], from: .now, to: date).day ?? 0) / 7, 0.1)
        return String(localized: "About \(unit.format(toGo / weeks)) a week. \(unit.format(toGo)) to go.")
    }

    // MARK: Every day

    private var everyDayCard: some View {
        let c = context
        let total = max(c.macros.calories, 1)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            FlameIcon().font(.title2)
                            Text(calories.rounded0)
                                .scaledFont(44, weight: .bold)
                                .monospacedDigit()
                                .contentTransition(.numericText(value: calories))
                            Text("calories").scaledFont(18).foregroundStyle(.secondary)
                        }
                        Text(c.deficitLine)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer()
                    editCircle { isEditingCalories = true }
                        .accessibilityLabel("Change calorie goal")
                }
                MacroSplitBar(macros: c.macros, height: 9)
                HStack(alignment: .top, spacing: 10) {
                    ForEach(MacroKind.allCases) { kind in
                        let grams = kind == .carbs ? carbs : kind == .protein ? protein : fat
                        VStack(alignment: .leading, spacing: 8) {
                            Label { Text(kind.title) } icon: { Image(systemName: kind.icon).font(.footnote).foregroundStyle(kind.color) }
                                .font(.callout)
                                .labelStyle(TintedIconLabel(tint: kind.color))
                            Button { editingMacro = kind } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 2) {
                                    Text(grams.rounded0).font(.headline).monospacedDigit()
                                    Text("g").font(.footnote).foregroundStyle(.secondary)
                                    Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary).padding(.leading, 4)
                                }
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 14)
                                .frame(height: 40)
                                .background(Color.primary.opacity(0.06), in: .capsule)
                            }
                            .buttonStyle(.haptic(.plain))
                            .accessibilityLabel(Text("Change \(Text(kind.title)) goal, \(grams.rounded0) grams"))
                            Text("\((grams * kind.kcalPerGram / total * 100).rounded0)%")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                                .padding(.leading, 2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(18)

            Divider()

            Button {
                withAnimation(.snappy) { isShowingBreakdown.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "chart.bar").font(.subheadline).foregroundStyle(.secondary)
                    Text("How \(calories.rounded0) adds up")
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isShowingBreakdown ? 180 : 0))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .contentShape(.rect)
            }
            .buttonStyle(.haptic(.plain))

            if isShowingBreakdown {
                VStack(alignment: .leading, spacing: 16) {
                    if c.profile.isComplete {
                        EnergyBreakdown(profile: c.profile, calories: calories, macros: c.macros)
                    } else {
                        Text("Add your height, birth year and weight to see what you burn.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Button { isEditingProfile = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "figure.stand")
                            Text("Update height, age or activity")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .frame(height: 48)
                        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.haptic(.plain))
                }
                .padding([.horizontal, .bottom], 18)
                .transition(.opacity)
            }
        }
        .background(Color(.secondarySystemGroupedBackground).opacity(0.94), in: .rect(cornerRadius: GoalStyle.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GoalStyle.radius, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
        .shadow(color: .black.opacity(0.03), radius: 8, y: 2)
    }

    private func editCircle(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 34)
                .background(Color.primary.opacity(0.06), in: .circle)
        }
        .buttonStyle(.haptic(.plain))
    }

    // MARK: More goals

    private var extras: [(ExtraGoal, Double)] {
        [(.water, water), (.fiber, fiber), (.sugar, sugar), (.sodium, sodium)].filter { $0.1 > 0 }
    }

    private var moreGoals: some View {
        VStack(spacing: 10) {
            ForEach(extras, id: \.0) { goal, value in
                Button { editingExtra = goal } label: {
                    HStack(spacing: 14) {
                        Image(systemName: goal.icon)
                            .foregroundStyle(Color.goalGreen)
                            .frame(width: 36, height: 36)
                            .background(Color.goalGreen.opacity(0.15), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(goal.title).font(.body.weight(.medium))
                            Text(goal.isLimit ? "At most \(goal.format(value)) a day" : "At least \(goal.format(value)) a day")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .goalCard(padding: 16)
                }
                .buttonStyle(.haptic(.plain))
            }
            let missing = ExtraGoal.allCases.filter { goal in !extras.contains { $0.0 == goal } }
            if !missing.isEmpty {
                Menu {
                    Section("Add a goal") {
                        ForEach(missing) { goal in
                            Button(goal.title) { editingExtra = goal }
                        }
                    }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "plus").font(.body).foregroundStyle(.secondary)
                        Text("Add a goal").font(.body).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 56)
                    .goalCard(padding: 0)
                }
                .tint(.primary)
            }
        }
    }

    // MARK: About you

    @AppStorage(ProfileKeys.notes) private var notesJSON = "[]"
    @State private var isAddingNote = false
    @State private var editingNote: Int?
    @State private var noteText = ""

    private var notes: [String] {
        (try? JSONDecoder().decode([String].self, from: Data(notesJSON.utf8))) ?? []
    }

    private func setNotes(_ list: [String]) {
        notesJSON = String(decoding: (try? JSONEncoder().encode(list)) ?? Data("[]".utf8), as: UTF8.self)
    }

    private var aboutYou: some View {
        VStack(spacing: 0) {
            ForEach(notes.indices, id: \.self) { index in
                Button {
                    noteText = notes[index]
                    editingNote = index
                } label: {
                    HStack(spacing: 12) {
                        Text(notes[index]).multilineTextAlignment(.leading).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 15)
                    .contentShape(.rect)
                }
                .buttonStyle(.haptic(.plain))
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        var list = notes
                        list.remove(at: index)
                        setNotes(list)
                    }
                }
                Divider().padding(.leading, 18)
            }
            Button {
                noteText = ""
                isAddingNote = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "plus").font(.body.weight(.semibold))
                    Text("Add something about you").font(.body.weight(.semibold))
                    Spacer()
                }
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 18)
                .frame(height: 56)
                .contentShape(.rect)
            }
            .buttonStyle(.haptic(.plain))
        }
        .goalCard(padding: 0)
        .alert("Add something about you", isPresented: $isAddingNote) {
            TextField("e.g. I'm vegetarian", text: $noteText)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let text = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { setNotes(notes + [text]) }
            }
        } message: {
            Text("Things like foods you avoid, how you train, or what you're working towards.")
        }
        .alert("Edit note", isPresented: Binding(get: { editingNote != nil }, set: { if !$0 { editingNote = nil } })) {
            TextField("Note", text: $noteText)
            Button("Delete", role: .destructive) {
                if let index = editingNote, notes.indices.contains(index) {
                    var list = notes
                    list.remove(at: index)
                    setNotes(list)
                }
            }
            Button("Save") {
                let text = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
                if let index = editingNote, notes.indices.contains(index), !text.isEmpty {
                    var list = notes
                    list[index] = text
                    setNotes(list)
                }
            }
        }
    }

    private func sectionTitle(_ text: LocalizedStringKey) -> some View {
        GoalStyle.section(text)
    }
}
