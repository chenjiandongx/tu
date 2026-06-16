import SwiftUI

/// Compact month-grid calendar. Unlike SwiftUI's `DatePicker(.graphical)`,
/// this exposes per-day styling so we can mark the From date while the user
/// is picking To (and vice versa).
struct CustomCalendar: View {
    @Binding var selection: Date
    let markedDate: Date?
    @State private var visibleMonth: Date

    private static let calendar = Calendar(identifier: .gregorian)

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let weekdayLabels = ["S", "M", "T", "W", "T", "F", "S"]

    init(selection: Binding<Date>, markedDate: Date?) {
        self._selection = selection
        self.markedDate = markedDate
        let cal = Self.calendar
        let comp = cal.dateComponents([.year, .month], from: selection.wrappedValue)
        self._visibleMonth = State(initialValue: cal.date(from: comp) ?? selection.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9))
                        .padding(4)
                }
                .buttonStyle(.plain)

                Spacer()

                Text(Self.monthFormatter.string(from: visibleMonth))
                    .font(.system(size: 11, weight: .semibold))

                Spacer()

                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9))
                        .padding(4)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 0) {
                ForEach(Self.weekdayLabels, id: \.self) { day in
                    Text(day)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7),
                spacing: 2
            ) {
                ForEach(buildCells(), id: \.self) { cellDate in
                    if let cellDate {
                        dayCell(cellDate)
                    } else {
                        Color.clear.frame(height: 22)
                    }
                }
            }
        }
        // Keep the visible month anchored to the selection's month when the
        // user switches From/To mode (which can move selection to a far date).
        .onChange(of: selection) { _, newSelection in
            let cal = Self.calendar
            if !cal.isDate(visibleMonth, equalTo: newSelection, toGranularity: .month) {
                let comp = cal.dateComponents([.year, .month], from: newSelection)
                visibleMonth = cal.date(from: comp) ?? newSelection
            }
        }
    }

    private func shiftMonth(_ delta: Int) {
        visibleMonth = Self.calendar.date(byAdding: .month, value: delta, to: visibleMonth) ?? visibleMonth
    }

    private func buildCells() -> [Date?] {
        let cal = Self.calendar
        guard let firstOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: visibleMonth)) else {
            return []
        }
        let weekday = cal.component(.weekday, from: firstOfMonth) // 1=Sunday
        let leadingBlanks = weekday - 1
        let daysInMonth = cal.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 0

        var result: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in 1...daysInMonth {
            if let date = cal.date(bySetting: .day, value: day, of: firstOfMonth) {
                result.append(date)
            }
        }
        while result.count % 7 != 0 { result.append(nil) }
        return result
    }

    @ViewBuilder
    private func dayCell(_ date: Date) -> some View {
        let cal = Self.calendar
        let isSelected = cal.isDate(date, inSameDayAs: selection)
        let isMarked = markedDate.map { cal.isDate(date, inSameDayAs: $0) } ?? false
        let isToday = cal.isDateInToday(date)

        Button {
            selection = cal.startOfDay(for: date)
        } label: {
            Text("\(cal.component(.day, from: date))")
                .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 4).fill(Color.accentColor)
                    } else if isMarked {
                        RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.25))
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(
                            isToday && !isSelected ? Color.secondary.opacity(0.4) : Color.clear,
                            lineWidth: 1
                        )
                }
        }
        .buttonStyle(.plain)
    }
}
