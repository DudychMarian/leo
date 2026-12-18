import SwiftUI

/// A month at a glance: days you logged are filled in, the chosen day is ringed.
struct MonthCalendarSheet: View {
    @Binding var selectedDay: Date
    let loggedDays: Set<Date>
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @State private var month: Date = .now
    @Namespace private var ring
    /// The day you've tapped but not confirmed yet.
    @State private var pickedDay: Date = .now

    private var today: Date { calendar.startOfDay(for: .now) }

    private var monthStart: Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month
    }

    /// Leading blanks then each day of the month.
    private var cells: [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: monthStart) else { return [] }
        let weekday = calendar.component(.weekday, from: monthStart)
        let blanks = (weekday - calendar.firstWeekday + 7) % 7
        let days = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: monthStart) }
        return Array(repeating: nil, count: blanks) + days
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var canGoForward: Bool {
        guard let next = calendar.date(byAdding: .month, value: 1, to: monthStart) else { return false }
        return next <= today
    }

    /// Always room for six weeks, so the sheet keeps one height as you swipe through months.
    private let sheetHeight: CGFloat = 20 + 44 + 18 + 18 + 8 + 6 * 48 - 8 + 20

    /// Which way the month slides, so a swipe feels like turning a page.
    @State private var direction = 1
    @State private var dragOffset: CGFloat = 0
    @State private var bumped = 0

    var body: some View {
        VStack(spacing: 18) {
            header
            VStack(spacing: 8) {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(weekdaySymbols.indices, id: \.self) { index in
                        Text(weekdaySymbols[index])
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(height: 18)
                    }
                }
                ZStack(alignment: .top) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(cells.indices, id: \.self) { index in
                            if let day = cells[index] {
                                dayCell(day)
                            } else {
                                Color.clear.frame(height: 40)
                            }
                        }
                    }
                    .id(monthStart)
                    .transition(.asymmetric(
                        insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: direction > 0 ? .leading : .trailing).combined(with: .opacity)
                    ))
                }
                // Room for the ring, which sits a few points outside the top and bottom rows.
                .padding(.vertical, 8)
                .offset(x: dragOffset)
                .clipped()
                .padding(.vertical, -8)
            }
            .contentShape(.rect)
            .gesture(swipe)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(sheetHeight)])
        .presentationDragIndicator(.hidden)
        .sensoryFeedback(.selection, trigger: monthStart)
        .sensoryFeedback(.impact(weight: .light), trigger: bumped)
        .onAppear {
            month = selectedDay
            pickedDay = selectedDay
        }
    }

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 4), count: 7) }

    private var header: some View {
        HStack {
            Button("Today") {
                pick(today)
            }
            .font(.body.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .leoGlass(in: .capsule)
            .buttonStyle(.haptic(.plain))

            Spacer()

            Text(monthStart.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .contentTransition(.numericText(countsDown: direction < 0))
                .animation(.snappy, value: monthStart)

            Spacer()

            Button("Done") { dismiss() }
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .leoGlass(in: .capsule, tint: .accentColor)
                .buttonStyle(.haptic(.plain))
        }
    }

    /// Swipe left for the next month, right for the previous one. The current month is the last.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let resist = value.translation.width < 0 && !canGoForward
                dragOffset = resist ? value.translation.width / 5 : value.translation.width / 2.5
            }
            .onEnded { value in
                let width = value.predictedEndTranslation.width
                let horizontal = abs(value.translation.width) > abs(value.translation.height)
                withAnimation(.snappy) { dragOffset = 0 }
                guard horizontal, abs(width) > 60 else { return }
                if width < 0 {
                    if canGoForward { shiftMonth(1) } else { bumped += 1 }
                } else {
                    shiftMonth(-1)
                }
            }
    }

    private func dayCell(_ day: Date) -> some View {
        let isLogged = loggedDays.contains(day)
        let isSelected = calendar.isDate(day, inSameDayAs: pickedDay)
        let isFuture = day > today
        return Button {
            pick(day)
        } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.body.weight(calendar.isDateInToday(day) || isLogged ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isLogged ? Color.white : isFuture ? Color.secondary.opacity(0.5) : Color.primary)
                .frame(width: 40, height: 40)
                .background {
                    if isLogged { Circle().fill(Color.loggedGreen) }
                }
                .overlay {
                    if isSelected {
                        Circle().strokeBorder(Color.accentColor, lineWidth: 2.5)
                            .padding(isLogged ? -5 : -3)
                            .matchedGeometryEffect(id: "ring", in: ring)
                    }
                }
        }
        .buttonStyle(.haptic(.plain))
        .disabled(isFuture)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(isLogged ? "Has entries" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Rings the tapped day; the journal only moves to it when you tap Done.
    private func pick(_ day: Date) {
        withAnimation(.snappy(duration: 0.25)) {
            if !calendar.isDate(day, equalTo: monthStart, toGranularity: .month) {
                direction = day > monthStart ? 1 : -1
                month = day
            }
            pickedDay = day
        }
        // The page behind changes straight away; the calendar stays open until Done.
        selectedDay = day
    }

    private func shiftMonth(_ step: Int) {
        guard let next = calendar.date(byAdding: .month, value: step, to: monthStart) else { return }
        direction = step
        withAnimation(.snappy(duration: 0.32)) { month = next }
    }
}

extension Color {
    /// Fills days that have entries in the calendar.
    static let loggedGreen = Color(red: 0.20, green: 0.72, blue: 0.40)
}
