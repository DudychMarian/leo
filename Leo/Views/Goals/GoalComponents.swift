import SwiftUI
import SwiftData
import Charts

// MARK: - Shared state

/// Everything the goal screens read, in one place.
struct GoalContext {
    var calories: Double
    var macros: MacroBalancer.Macros
    var profile: EnergyProfile
    var direction: WeightDirection
    var target: Double
    var targetDate: Date?
    var weights: [WeightEntry]

    var current: Double { profile.weight }

    /// "795 under what you burn, for 0.7 kg a week"
    var deficitLine: String {
        guard profile.isComplete else { return String(localized: "Add your height, age and weight to see what you burn") }
        let difference = (profile.burn - calories).rounded()
        let perWeek = abs(profile.kgPerWeek(eating: calories))
        if abs(difference) < 50 { return String(localized: "About what you burn, to keep your weight steady") }
        if difference > 0 {
            return String(localized: "\(difference.rounded0) under what you burn, for \(WeightUnit.current.format(perWeek)) a week")
        }
        return String(localized: "\((-difference).rounded0) over what you burn, for +\(WeightUnit.current.format(perWeek)) a week")
    }
}

extension Double {
    var oneDecimal: String { formatted(.number.precision(.fractionLength(0...1))) }
}

// MARK: - Sheet scaffold

/// A goal sheet: icon, title and close button at the top, a save button pinned at the bottom.
struct GoalSheet<Content: View>: View {
    let icon: String
    let tint: Color
    let title: LocalizedStringKey
    var subtitle: String? = nil
    let buttonTitle: LocalizedStringKey
    var isButtonEnabled = true
    let onSave: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .bottom) {
            PageBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: icon)
                            .scaledFont(17)
                            .foregroundStyle(tint)
                            .frame(width: 44, height: 44)
                            .background(tint.opacity(0.18), in: .circle)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title).font(.title2.bold())
                            if let subtitle {
                                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        CloseButton { dismiss() }
                    }
                    content
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 120)
            }
            .scrollDismissesKeyboard(.interactively)

            PrimaryButton(title: buttonTitle, isEnabled: isButtonEnabled) {
                onSave()
                dismiss()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .presentationDragIndicator(.visible)
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .leoGlass(in: .circle)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityLabel("Close")
    }
}

/// The wide accent button at the bottom of a sheet.
struct PrimaryButton: View {
    let title: LocalizedStringKey
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(isEnabled ? Color.accentColor : Color.accentColor.mix(with: .white, by: 0.68), in: .capsule)
                .shadow(color: Color.accentColor.opacity(isEnabled ? 0.3 : 0), radius: 12, y: 6)
        }
        .buttonStyle(.haptic(.plain))
        .disabled(!isEnabled)
    }
}

/// White rounded panel used on goal screens.
extension View {
    func goalCard(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: GoalStyle.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: GoalStyle.radius, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

enum GoalStyle {
    static let radius: CGFloat = 24
    /// Grey section titles such as "Every day", styled like Settings sections.
    static func section(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.body.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 18)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }
    /// The purple used by Log Weight and the weight icon.
    static let violet = LinearGradient(colors: [Color(red: 0.47, green: 0.22, blue: 0.98), Color(red: 0.66, green: 0.30, blue: 0.93)],
                                       startPoint: .leading, endPoint: .trailing)
}

// MARK: - Big number with − and +

struct BigValueStepper: View {
    @Binding var value: Double
    let unit: String
    let step: Double
    var range: ClosedRange<Double> = 0...10_000
    var caption: LocalizedStringKey = "Your goal now"
    var isEditable = false
    var size: CGFloat = 58

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                roundButton("minus") { value = max(range.lowerBound, value - step) }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if isEditable {
                        TextField("", value: $value, format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.center)
                            .fixedSize()
                    } else {
                        Text(value.formatted(.number.precision(.fractionLength(0...2))))
                            .contentTransition(.numericText(value: value))
                    }
                    if !unit.isEmpty {
                        Text(unit).scaledFont(20, weight: .semibold).foregroundStyle(.secondary)
                    }
                }
                .scaledFont(size, weight: .bold, relativeTo: .largeTitle)
                .monospacedDigit()
                Spacer()
                roundButton("plus") { value = min(range.upperBound, value + step) }
            }
            Text(caption).font(.subheadline).foregroundStyle(.secondary)
                .padding(.top, -4)
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    private func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .scaledFont(20, weight: .medium)
                .foregroundStyle(.primary)
                .frame(width: 52, height: 52)
                .background(Color.primary.opacity(0.07), in: .circle)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityLabel(symbol == "minus" ? "Less" : "More")
    }
}

// MARK: - Choice tiles

struct ChoiceTile: View {
    let value: String
    var caption: String? = nil
    var isPick = false
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(value).font(.headline).monospacedDigit()
                if isPick {
                    Text("Leo's pick")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                } else if let caption {
                    Text(caption).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? Color.primary : Color.primary.opacity(0.1), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - "What most people eat"

struct RangeCard: View {
    let header: LocalizedStringKey
    let tint: Color
    let headline: String
    let value: Double
    let range: ClosedRange<Double>
    let unit: String
    let why: String
    var isLimit = false

    private var scale: ClosedRange<Double> {
        let span = range.upperBound - range.lowerBound
        return max(0, range.lowerBound - span * 0.8)...(range.upperBound + span * 0.8)
    }

    private var verdict: (String, Color) {
        let amount = "\(value.formatted(.number.precision(.fractionLength(0...2)))) \(unit)"
        if value < range.lowerBound {
            return isLimit ? (String(localized: "\(amount) is under that."), .green) : (String(localized: "\(amount) is below that."), .orange)
        }
        if value > range.upperBound {
            return (String(localized: "\(amount) is above that."), .orange)
        }
        return (String(localized: "\(amount) is right in that range."), .primary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(header, systemImage: "person.2.fill")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .labelStyle(TintedIconLabel(tint: tint))
            Text(headline).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            GeometryReader { proxy in
                let width = proxy.size.width
                let span = scale.upperBound - scale.lowerBound
                let x = { (v: Double) in CGFloat((min(max(v, scale.lowerBound), scale.upperBound) - scale.lowerBound) / span) * width }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08)).frame(height: 7)
                    Capsule().fill(tint.opacity(0.55))
                        .frame(width: x(range.upperBound) - x(range.lowerBound), height: 7)
                        .offset(x: x(range.lowerBound))
                    Circle().fill(tint)
                        .frame(width: 17, height: 17)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                        .offset(x: x(value) - 8.5)
                        .animation(.snappy, value: value)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 18)
            (Text(verdict.0).fontWeight(.semibold).foregroundStyle(verdict.1) + Text(" ") + Text(why).foregroundStyle(.secondary))
                .font(.subheadline)
        }
        .goalCard(padding: 16)
    }
}

struct TintedIconLabel: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}

/// "Your calorie goal stays at 2,200" note.
struct LockNote: View {
    let calories: Double
    let detail: LocalizedStringKey

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(Color.primary.opacity(0.06), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your calorie goal stays at \(calories.rounded0)").font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .goalCard(padding: 12)
    }
}

// MARK: - Macro look

enum MacroKind: String, Identifiable, CaseIterable {
    case carbs, protein, fat
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .carbs: "Carbs"
        case .protein: "Protein"
        case .fat: "Fat"
        }
    }

    var color: Color {
        switch self {
        case .carbs: .macroCarbs
        case .protein: .macroProtein
        case .fat: .macroFat
        }
    }

    var icon: String {
        switch self {
        case .carbs: "carrot.fill"
        case .protein: "fish.fill"
        case .fat: "drop.fill"
        }
    }

    var kcalPerGram: Double { self == .fat ? 9 : 4 }

    /// Plain-text name, for building sentences.
    var name: String {
        switch self {
        case .carbs: String(localized: "Carbs")
        case .protein: String(localized: "Protein")
        case .fat: String(localized: "Fat")
        }
    }
}

/// One bar split by macro calories, with an optional hatched gap for a deficit.
struct MacroSplitBar: View {
    let macros: MacroBalancer.Macros
    /// Calories to leave as a hatched deficit at the end.
    var deficit: Double = 0
    var height: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            let total = macros.calories + max(deficit, 0)
            let spacing: CGFloat = 4
            let parts = MacroKind.allCases.map { kind -> (Color, Double) in
                let grams = kind == .carbs ? macros.carbs : kind == .protein ? macros.protein : macros.fat
                return (kind.color, grams * kind.kcalPerGram)
            }
            let count = CGFloat(parts.count + (deficit > 0 ? 1 : 0))
            let usable = max(0, proxy.size.width - spacing * (count - 1))
            HStack(spacing: spacing) {
                ForEach(parts.indices, id: \.self) { index in
                    Capsule().fill(parts[index].0)
                        .frame(width: total > 0 ? usable * parts[index].1 / total : 0)
                }
                if deficit > 0 {
                    Hatched(color: .accentColor)
                        .frame(width: total > 0 ? usable * deficit / total : 0)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Diagonal stripes in a capsule, for calories you don't eat.
struct Hatched: View {
    let color: Color
    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 5
            }
            context.stroke(path, with: .color(color.opacity(0.55)), lineWidth: 1.5)
        }
        .background(color.opacity(0.12))
        .clipShape(.capsule)
        .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 1))
    }
}

/// "You burn about … / You eat …" with the calorie deficit drawn in.
struct EnergyBreakdown: View {
    let profile: EnergyProfile
    let calories: Double
    let macros: MacroBalancer.Macros
    var eatLabel: LocalizedStringKey = "You eat"

    private var difference: Double { (profile.burn - calories).rounded() }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("You burn about", profile.burn.rounded0)
            GeometryReader { proxy in
                let spacing: CGFloat = 4
                let usable = proxy.size.width - spacing
                let restingShare = profile.burn > 0 ? profile.resting / profile.burn : 0.6
                HStack(spacing: spacing) {
                    Capsule().fill(Color.accentColor.opacity(0.35)).frame(width: usable * restingShare)
                    Capsule().fill(Color.accentColor.opacity(0.75))
                }
            }
            .frame(height: 14)
            HStack(spacing: 14) {
                legend(Color.accentColor.opacity(0.35), "Resting", profile.resting.rounded0)
                legend(Color.accentColor.opacity(0.75), "Daily life and workouts", profile.active.rounded0)
            }

            row(eatLabel, calories.rounded0).padding(.top, 8)
            MacroSplitBar(macros: scaled, deficit: max(difference, 0), height: 14)
            if abs(difference) >= 50 {
                HStack(spacing: 6) {
                    Spacer()
                    Hatched(color: .accentColor).frame(width: 14, height: 10)
                    Text(difference > 0 ? "\(difference.rounded0) calorie deficit" : "\((-difference).rounded0) calorie surplus")
                    Image(systemName: difference > 0 ? "arrow.turn.right.up" : "arrow.turn.right.down")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.top, -6)
            }
            HStack(spacing: 14) {
                ForEach(MacroKind.allCases) { kind in
                    HStack(spacing: 5) {
                        Circle().fill(kind.color).frame(width: 7, height: 7)
                        Text(kind.title).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }

            explanation
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }

    /// Macros scaled to the calorie goal, so the bar matches the number above it.
    private var scaled: MacroBalancer.Macros {
        let factor = macros.calories > 0 ? calories / macros.calories : 1
        return MacroBalancer.Macros(protein: macros.protein * factor, carbs: macros.carbs * factor, fat: macros.fat * factor)
    }

    private var explanation: Text {
        let perWeek = WeightUnit.current.format(abs(profile.kgPerWeek(eating: calories)))
        if difference >= 50 {
            return Text("Eating less than you burn is called a ") + Text("calorie deficit").bold()
                + Text(". With a deficit of ") + Text("\(difference.rounded0) a day").bold()
                + Text(", you'll lose about ") + Text("\(perWeek) a week").bold() + Text(".")
        }
        if difference <= -50 {
            return Text("Eating more than you burn is called a ") + Text("calorie surplus").bold()
                + Text(". With \(Text("\((-difference).rounded0) extra a day").bold()), you'll gain about ")
                + Text("\(perWeek) a week").bold() + Text(".")
        }
        return Text("You eat about what you burn, so your weight should stay ") + Text("steady").bold() + Text(".")
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title).font(.body)
            Spacer()
            Text(value).font(.body.bold()).monospacedDigit()
        }
    }

    private func legend(_ color: Color, _ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.footnote).foregroundStyle(.secondary)
            Text(value).font(.footnote.weight(.semibold)).monospacedDigit()
        }
    }
}

// MARK: - Projected weight chart

struct ProjectionChart: View {
    /// Recent weigh-ins, oldest first.
    let history: [WeightEntry]
    let current: Double
    let target: Double
    let arrival: Date?
    var height: CGFloat = 120

    var body: some View {
        let unit = WeightUnit.current
        let recent = Array(history.suffix(3))
        let start = recent.first?.date ?? .now
        let end = arrival ?? Calendar.current.date(byAdding: .month, value: 3, to: .now)!
        let values = recent.map { unit.value($0.kilograms) } + [unit.value(current), unit.value(target)]
        let low = (values.min() ?? 0) - 1.5, high = (values.max() ?? 1) + 2.5

        Chart {
            ForEach(recent) { entry in
                AreaMark(x: .value("Date", entry.date),
                         yStart: .value("Base", low),
                         yEnd: .value("Weight", unit.value(entry.kilograms)),
                         series: .value("Line", "planArea"))
                    .foregroundStyle(LeoChart.area(Color.accentColor.opacity(0.45)))
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("Date", entry.date), y: .value("Weight", unit.value(entry.kilograms)), series: .value("Line", "past"))
                    .foregroundStyle(LeoChart.line())
                    .lineStyle(LeoChart.lineStroke)
                    .interpolationMethod(.catmullRom)
            }
            if let last = recent.last {
                PointMark(x: .value("Date", last.date), y: .value("Weight", unit.value(last.kilograms)))
                    .symbol { ChartGlowDot(size: 12) }
                    .annotation(position: .top, spacing: 6) {
                        Text(unit.value(last.kilograms).oneDecimal).font(.footnote.bold())
                    }
                if arrival != nil {
                    // The planned path gets a fainter fill, so past and future read as one shape.
                    AreaMark(x: .value("Date", end), yStart: .value("Base", low), yEnd: .value("Weight", unit.value(target)), series: .value("Line", "planArea"))
                        .foregroundStyle(LeoChart.area(Color.accentColor.opacity(0.45)))
                    LineMark(x: .value("Date", last.date), y: .value("Weight", unit.value(last.kilograms)), series: .value("Line", "plan"))
                        .foregroundStyle(Color.accentColor.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [2, 5]))
                    LineMark(x: .value("Date", end), y: .value("Weight", unit.value(target)), series: .value("Line", "plan"))
                        .foregroundStyle(Color.accentColor.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [2, 5]))
                    PointMark(x: .value("Date", end), y: .value("Weight", unit.value(target)))
                        .symbol {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.goalGreen, in: .circle)
                            .overlay(Circle().strokeBorder(Color.leoCard, lineWidth: 2))
                            .shadow(color: Color.goalGreen.opacity(0.35), radius: 4, y: 1)
                    }
                        .annotation(position: .trailing, spacing: 2) {
                            Text(unit.value(target).oneDecimal).font(.caption).foregroundStyle(.secondary)
                        }
                }
            }
        }
        .chartYScale(domain: low...high)
        .chartYAxis {
            AxisMarks(values: [high - 0.6, low]) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 4])).foregroundStyle(LeoChart.grid)
            }
        }
        .chartXAxis {
            AxisMarks(values: [start, end]) { value in
                AxisValueLabel(anchor: value.index == 0 ? .topLeading : .topTrailing) {
                    if let date = value.as(Date.self) {
                        Text(date, format: .dateTime.day().month(.abbreviated))
                    }
                }
            }
        }
        .chartPlotStyle { $0.padding(.trailing, 14) }
        .chartReveal(target)
        .frame(height: height)
        .accessibilityLabel("Projected weight")
    }
}

// MARK: - Weight ruler

/// A horizontal ruler you scroll to pick a weight, in tenths.
struct WeightRuler: View {
    @Binding var kilograms: Double
    var unit: WeightUnit = .kg
    var range: ClosedRange<Double> = 30...250

    @State private var position: Int?

    private var lower: Int { Int((unit.value(range.lowerBound) * 10).rounded()) }
    private var upper: Int { Int((unit.value(range.upperBound) * 10).rounded()) }
    private let spacing: CGFloat = 9

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(lower...upper, id: \.self) { tick in
                        VStack(spacing: 6) {
                            Rectangle()
                                .fill(Color.primary.opacity(tick % 10 == 0 ? 0.55 : tick % 5 == 0 ? 0.3 : 0.18))
                                .frame(width: tick % 10 == 0 ? 2 : 1, height: tick % 10 == 0 ? 40 : tick % 5 == 0 ? 28 : 20)
                            if tick % 10 == 0 {
                                Text("\(tick / 10)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                        .frame(width: spacing, height: 64, alignment: .top)
                        .id(tick)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, proxy.size.width / 2 - spacing / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $position, anchor: .center)
            .overlay(alignment: .top) {
                Capsule().fill(Color.accentColor).frame(width: 4, height: 48).offset(y: -4)
            }
            .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .leading, endPoint: .trailing))
        }
        .frame(height: 64)
        .onAppear { position = Int((unit.value(kilograms) * 10).rounded()) }
        .onChange(of: position) { _, tick in
            guard let tick else { return }
            let kg = unit.kilograms(Double(tick) / 10)
            if abs(kg - kilograms) > 0.01 { kilograms = kg }
        }
        .onChange(of: unit) { _, unit in position = Int((unit.value(kilograms) * 10).rounded()) }
        .sensoryFeedback(.selection, trigger: position)
        .accessibilityElement()
        .accessibilityLabel("Weight")
        .accessibilityValue(unit.format(kilograms))
        .accessibilityAdjustableAction { direction in
            kilograms += direction == .increment ? 0.1 : -0.1
            position = Int((unit.value(kilograms) * 10).rounded())
        }
    }
}
