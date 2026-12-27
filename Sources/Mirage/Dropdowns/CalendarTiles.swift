import SwiftUI

/// Today and this month.
struct CalendarTiles: View {
    @Environment(Clock.self) private var clock
    @Environment(Theme.self) private var theme

    var body: some View {
        let month = Month(of: clock.now, calendar: .current)
        Tiles {
            Tile {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(clock.now.formatted(.dateTime.weekday(.wide))).fontWeight(.semibold)
                        Text(clock.now.formatted(date: .long, time: .omitted))
                            .font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
                    }
                    Spacer()
                    Text("Week \(Calendar(identifier: .iso8601).component(.weekOfYear, from: clock.now))")
                        .font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
                }
                .padding(.horizontal, 10).frame(height: 42)
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(month.weekdays.enumerated()), id: \.offset) { _, name in
                            Text(name).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.palette.textMuted)
                                .frame(maxWidth: .infinity).frame(height: 22)
                        }
                    }
                    ForEach(Array(month.weeks.enumerated()), id: \.offset) { _, week in
                        GridRow {
                            ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                                let isToday = day == month.today
                                Text(day.map(String.init) ?? "")
                                    .font(.system(size: 12, weight: isToday ? .semibold : .medium).monospacedDigit())
                                    .foregroundStyle(isToday ? theme.palette.onAccent : theme.palette.text)
                                    .frame(width: 26, height: 26)
                                    .background(isToday ? theme.palette.accent : .clear, in: .circle)
                                    .frame(maxWidth: .infinity).frame(height: 30)
                            }
                        }
                    }
                }
            }
            AppPill(symbol: "calendar", app: "Calendar")
        }
    }
}

/// The month around a date as rows of seven days. Days outside the month are nil.
nonisolated struct Month: Equatable {
    let weekdays: [String]
    let weeks: [[Int?]]
    let today: Int

    init(of date: Date, calendar: Calendar) {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        weekdays = Array(symbols[first...] + symbols[..<first])
        today = calendar.component(.day, from: date)
        let start = calendar.dateInterval(of: .month, for: date)?.start ?? date
        let blanks = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let days = calendar.range(of: .day, in: .month, for: date) ?? 1..<2
        var cells: [Int?] = Array(repeating: nil, count: blanks) + days.map(Optional.some)
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
}
