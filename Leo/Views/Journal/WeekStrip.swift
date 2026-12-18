import SwiftUI
import SwiftData

/// A row of seven days with dots on days that have entries.
struct WeekStrip: View {
    @Binding var selectedDay: Date
    @Environment(\.calendar) private var calendar

    private var weekStart: Date {
        calendar.dateInterval(of: .weekOfYear, for: selectedDay)?.start ?? calendar.startOfDay(for: selectedDay)
    }

    private var canGoForward: Bool {
        guard let next = calendar.date(byAdding: .day, value: 7, to: weekStart) else { return false }
        return next <= .now
    }

    var body: some View {
        HStack(spacing: 2) {
            Button("Previous week", systemImage: "chevron.left") { shift(by: -7) }
                .labelStyle(.iconOnly)
                .buttonStyle(.haptic(.borderless))
            WeekDays(weekStart: weekStart, selectedDay: $selectedDay)
            Button("Next week", systemImage: "chevron.right") { shift(by: 7) }
                .labelStyle(.iconOnly)
                .buttonStyle(.haptic(.borderless))
                .disabled(!canGoForward)
        }
        .font(.subheadline.weight(.semibold))
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                if value.translation.width > 0 { shift(by: -7) } else if canGoForward { shift(by: 7) }
            }
        )
    }

    private func shift(by days: Int) {
        guard let day = calendar.date(byAdding: .day, value: days, to: selectedDay) else { return }
        withAnimation(.snappy) {
            selectedDay = min(calendar.startOfDay(for: day), calendar.startOfDay(for: .now))
        }
    }
}

private struct WeekDays: View {
    @Environment(\.calendar) private var calendar
    @Binding var selectedDay: Date
    @Query private var meals: [Meal]
    let weekStart: Date

    init(weekStart: Date, selectedDay: Binding<Date>) {
        let start = weekStart
        let end = Calendar.current.date(byAdding: .day, value: 7, to: start) ?? start
        _meals = Query(filter: #Predicate<Meal> { $0.date >= start && $0.date < end })
        self.weekStart = weekStart
        _selectedDay = selectedDay
    }

    var body: some View {
        let loggedDays = Set(meals.map { calendar.startOfDay(for: $0.date) })
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: weekStart) ?? weekStart
                DayCell(
                    day: day,
                    isSelected: calendar.isDate(day, inSameDayAs: selectedDay),
                    isToday: calendar.isDateInToday(day),
                    hasEntries: loggedDays.contains(day),
                    isFuture: day > .now
                ) {
                    withAnimation(.snappy) { selectedDay = day }
                }
            }
        }
    }
}

private struct DayCell: View {
    let day: Date
    let isSelected: Bool
    let isToday: Bool
    let hasEntries: Bool
    let isFuture: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(day, format: .dateTime.weekday(.narrow))
                    .font(.caption)
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : .secondary)
                Text(day, format: .dateTime.day())
                    .font(.callout.weight(isToday ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.white : (isToday ? Color.accentColor : .primary))
                Circle()
                    .fill(isSelected ? Color.white : Color.accentColor)
                    .frame(width: 5, height: 5)
                    .opacity(hasEntries ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor : .clear)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.haptic(.plain))
        .disabled(isFuture)
        .opacity(isFuture ? 0.35 : 1)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(hasEntries ? Text("Has entries") : Text("No entries"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
