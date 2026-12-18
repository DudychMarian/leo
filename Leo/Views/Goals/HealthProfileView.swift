import SwiftUI
import SwiftData

/// Health Profile: birthday, gender, height, weight and activity, with what you burn a day.
/// Changes are kept as a draft until Save.
struct ProfileEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ProfileKeys.sex) private var sexRaw = Sex.unspecified.rawValue
    @AppStorage(ProfileKeys.birthYear) private var birthYear = 0
    @AppStorage(ProfileKeys.birthday) private var birthday = 0.0
    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0.0
    @AppStorage(ProfileKeys.activity) private var activityRaw = ActivityLevel.moderate.rawValue
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]

    @State private var draftBirthday: Date?
    @State private var draftSex = Sex.unspecified
    @State private var draftHeight = 0.0
    @State private var draftActivity = ActivityLevel.moderate
    @State private var hasLoaded = false
    @State private var sheet: Sheet?

    enum Sheet: String, Identifiable { case birthday, gender, height, weight, activity; var id: String { rawValue } }

    private var age: Int {
        guard let draftBirthday else { return 0 }
        return Calendar.current.dateComponents([.year], from: draftBirthday, to: .now).year ?? 0
    }

    private var profile: EnergyProfile {
        EnergyProfile(weight: weights.last?.kilograms ?? 0, heightCm: draftHeight, age: age, sex: draftSex, activity: draftActivity)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Image("AbstractHealth")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 70)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)

                GoalStyle.section("Basic Information")
                VStack(spacing: 0) {
                    row("Birthday", value: draftBirthday.map { "\($0.formatted(.dateTime.day().month(.abbreviated).year())) (age: \(age))" }) { sheet = .birthday }
                    divider
                    row("Gender", value: draftSex == .unspecified ? nil : draftSex.title) { sheet = .gender }
                    divider
                    row("Height", value: draftHeight > 0 ? "\(draftHeight.rounded0) cm" : nil) { sheet = .height }
                    divider
                    row("Current Weight", value: weights.last.map { WeightUnit.current.format($0.kilograms) }) { sheet = .weight }
                }
                .goalCard(padding: 0)

                GoalStyle.section("Activity")
                row("Activity Level", value: draftActivity.title) { sheet = .activity }
                    .goalCard(padding: 0)

                GoalStyle.section("Estimated Daily Burn")
                burnCard
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background(PageBackground())
        .navigationTitle("Health Profile")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).fontWeight(.semibold) }
        }
        .onAppear(perform: load)
        .sheet(item: $sheet) { kind in
            switch kind {
            case .birthday:
                BirthdaySheet(date: $draftBirthday)
            case .gender:
                OptionSheet(title: "Gender", options: [Sex.male, .female, .other, .unspecified], selection: $draftSex,
                            label: { $0.title }, detail: { _ in nil }, icon: { $0.icon }, showsCancel: true)
            case .height:
                HeightSheet(heightCm: $draftHeight)
            case .weight:
                WeightEntryEditor(entry: nil)
            case .activity:
                OptionSheet(title: "Activity Level", options: ActivityLevel.allCases, selection: $draftActivity,
                            label: { $0.title }, detail: { $0.detail }, icon: { $0.icon })
            }
        }
    }

    // MARK: Pieces

    private var divider: some View { Divider().padding(.leading, 18) }

    private func row(_ title: LocalizedStringKey, value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(value ?? String(localized: "Add"))
                    .foregroundStyle(value == nil ? Color.accentColor : .secondary)
                    .monospacedDigit()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
            .settingsRow()
        }
        .buttonStyle(.haptic(.plain))
    }

    private var burnCard: some View {
        let p = profile
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your TDEE").font(.subheadline).foregroundStyle(.secondary)
                    Text(p.isComplete ? "\(p.burn.rounded0) cal/day" : String(localized: "Add your details"))
                        .font(.title2.bold())
                        .monospacedDigit()
                        .contentTransition(.numericText(value: p.burn))
                }
                Spacer()
                FlameIcon().scaledFont(30)
            }
            Divider()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Basal Metabolic Rate").font(.footnote).foregroundStyle(.secondary)
                    Text(p.isComplete ? "\(p.resting.rounded0) cal" : "—").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                Spacer()
                Text("What you burn at rest").font(.footnote).foregroundStyle(.tertiary)
            }
        }
        .goalCard(padding: 18)
        .animation(.snappy, value: p.burn)
    }

    // MARK: Draft

    private func load() {
        guard !hasLoaded else { return }
        hasLoaded = true
        if birthday != 0 {
            draftBirthday = Date(timeIntervalSince1970: birthday)
        } else if birthYear > 0 {
            draftBirthday = Calendar.current.date(from: DateComponents(year: birthYear, month: 7, day: 1))
        }
        draftSex = Sex(rawValue: sexRaw) ?? .unspecified
        draftHeight = heightCm
        draftActivity = ActivityLevel(rawValue: activityRaw) ?? .moderate
    }

    private func save() {
        if let draftBirthday {
            birthday = draftBirthday.timeIntervalSince1970
            birthYear = Calendar.current.component(.year, from: draftBirthday)
        }
        sexRaw = draftSex.rawValue
        heightCm = draftHeight
        activityRaw = draftActivity.rawValue
        dismiss()
    }
}

// MARK: - Small sheets

/// A centred title, with an optional Cancel on the left. Swipe down also closes without saving.
private struct SheetHeader: View {
    let title: LocalizedStringKey
    var showsCancel = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if showsCancel {
                HStack {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .leoGlass(in: .capsule)
                        .buttonStyle(.haptic(.plain))
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Sizes a small sheet to its content, so there is no empty space under it.
private struct FittedSheet: ViewModifier {
    @State private var height: CGFloat = 300

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
            .presentationBackground { PageBackground() }
    }
}

private extension View {
    func fittedSheet() -> some View { modifier(FittedSheet()) }
}

/// A list of cards; tapping one picks it and closes the sheet.
private struct OptionSheet<Option: Hashable>: View {
    let title: LocalizedStringKey
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    let detail: (Option) -> String?
    let icon: (Option) -> String?
    var showsCancel = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            SheetHeader(title: title, showsCancel: showsCancel).padding(.bottom, 6)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(options, id: \.self) { option in
                        let isSelected = option == selection
                        Button {
                            selection = option
                            dismiss()
                        } label: {
                            HStack(spacing: 16) {
                                if let icon = icon(option) {
                                    Image(systemName: icon)
                                        .font(.body)
                                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                        .frame(width: 24)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(label(option))
                                        .font(.body.weight(isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? Color.accentColor : .primary)
                                    if let detail = detail(option) {
                                        Text(detail).font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 18)
                            .frame(minHeight: 64)
                            .contentShape(.rect)
                            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.05), lineWidth: isSelected ? 2 : 1))
                        }
                        .buttonStyle(.haptic(.plain))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .fittedSheet()
    }
}

private struct BirthdaySheet: View {
    @Binding var date: Date?
    @State private var value: Date
    @Environment(\.dismiss) private var dismiss

    init(date: Binding<Date?>) {
        _date = date
        _value = State(initialValue: date.wrappedValue ?? Calendar.current.date(byAdding: .year, value: -30, to: .now)!)
    }

    private var range: ClosedRange<Date> {
        Calendar.current.date(byAdding: .year, value: -110, to: .now)!...Calendar.current.date(byAdding: .year, value: -13, to: .now)!
    }

    var body: some View {
        VStack(spacing: 8) {
            SheetHeader(title: "Birthday")
            DatePicker("Birthday", selection: $value, in: range, displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
            PrimaryButton(title: "Done") { date = value; dismiss() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .fittedSheet()
    }
}

private struct HeightSheet: View {
    @Binding var heightCm: Double
    @State private var value: Int
    @Environment(\.dismiss) private var dismiss

    init(heightCm: Binding<Double>) {
        _heightCm = heightCm
        _value = State(initialValue: heightCm.wrappedValue > 0 ? Int(heightCm.wrappedValue.rounded()) : 170)
    }

    var body: some View {
        VStack(spacing: 8) {
            SheetHeader(title: "Height")
            Picker("Height", selection: $value) {
                ForEach(120...230, id: \.self) { Text("\($0) cm").tag($0) }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            PrimaryButton(title: "Done") { heightCm = Double(value); dismiss() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .fittedSheet()
    }
}
