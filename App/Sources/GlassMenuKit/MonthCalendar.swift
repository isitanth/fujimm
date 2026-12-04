import SwiftUI

/// A year and month, the unit `MonthCalendar` pages through.
public struct YearMonth: Hashable, Sendable, Comparable {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    /// From an ISO day key, "2026-08-04" → 2026-08.
    public init?(dayKey: String) {
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        self.init(year: parts[0], month: parts[1])
    }

    public static func < (a: YearMonth, b: YearMonth) -> Bool {
        (a.year, a.month) < (b.year, b.month)
    }

    /// Every month from `first` to `last` inclusive, so a gap month still
    /// gets a page instead of being skipped by a swipe.
    public static func range(_ first: YearMonth, _ last: YearMonth) -> [YearMonth] {
        var months: [YearMonth] = []
        var m = first
        while m <= last && months.count < 120 {
            months.append(m)
            m = m.month == 12 ? YearMonth(year: m.year + 1, month: 1) : YearMonth(year: m.year, month: m.month + 1)
        }
        return months
    }
}

/// How one day is marked in the calendar.
public struct CalendarMark: Hashable, Sendable {
    public enum Style: Hashable, Sendable {
        /// Solid disc behind the number.
        case filled
        /// Thin ring around the number.
        case ring
        /// Dashed ring: "something here, not done yet".
        case dashed
    }

    public var tint: Color
    public var style: Style

    public init(tint: Color, style: Style = .filled) {
        self.tint = tint
        self.style = style
    }
}

/// A month grid that swipes to the previous or next month, with a title row
/// and chevrons. Days are keyed "yyyy-MM-dd"; marked days are selectable.
/// Always six rows tall, so the panel does not jump between months.
public struct MonthCalendar: View {
    @Environment(\.glassMenuTheme) private var theme
    @Binding private var selection: String?
    @Binding private var monthIndex: Int
    private let months: [YearMonth]
    private let marks: [String: CalendarMark]
    private let calendar: Calendar

    private let cellHeight: CGFloat = 28
    private let rowSpacing: CGFloat = 2

    public init(
        months: [YearMonth],
        marks: [String: CalendarMark],
        selection: Binding<String?>,
        monthIndex: Binding<Int>,
        calendar: Calendar = .current
    ) {
        self.months = months
        self.marks = marks
        self._selection = selection
        self._monthIndex = monthIndex
        self.calendar = calendar
    }

    private var current: Int { min(max(monthIndex, 0), max(months.count - 1, 0)) }

    public var body: some View {
        if !months.isEmpty {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text(title(months[current]))
                        .font(theme.fonts.title)
                    Spacer()
                    PagerChevron(symbol: "chevron.left", enabled: current > 0) { go(current - 1) }
                    PagerChevron(symbol: "chevron.right", enabled: current < months.count - 1) { go(current + 1) }
                }

                HStack(spacing: 0) {
                    ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(symbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }

                SwipePager(count: months.count, index: $monthIndex, controls: .none) { i in
                    grid(months[i])
                }
                .frame(height: 6 * cellHeight + 5 * rowSpacing)
            }
            .padding(.horizontal, theme.horizontalPadding)
            .padding(.vertical, 2)
        }
    }

    // MARK: Grid

    private func grid(_ month: YearMonth) -> some View {
        let cells = cells(for: month)
        return VStack(spacing: rowSpacing) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        cell(cells[row * 7 + column])
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: cellHeight)
            }
        }
    }

    @ViewBuilder
    private func cell(_ day: (number: Int, key: String)?) -> some View {
        if let day {
            let mark = marks[day.key]
            let isSelected = selection == day.key
            Button {
                if mark != nil { selection = day.key }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(isSelected ? 0.18 : 0))
                        .frame(width: 34, height: cellHeight)
                    if let mark { markShape(mark) }
                    Text("\(day.number)")
                        .font(.system(size: 12, weight: mark == nil ? .regular : .semibold))
                        .monospacedDigit()
                        .foregroundStyle(foreground(for: mark))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(mark == nil)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func markShape(_ mark: CalendarMark) -> some View {
        switch mark.style {
        case .filled:
            Circle().fill(mark.tint).frame(width: 23, height: 23)
        case .ring:
            Circle().strokeBorder(mark.tint, lineWidth: 1.5).frame(width: 23, height: 23)
        case .dashed:
            Circle()
                .strokeBorder(mark.tint, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5]))
                .frame(width: 23, height: 23)
        }
    }

    private func foreground(for mark: CalendarMark?) -> Color {
        guard let mark else { return Color.secondary }
        return mark.style == .filled ? Color.black.opacity(0.8) : Color.primary
    }

    // MARK: Dates

    /// 42 slots, Monday- or Sunday-first per the user's locale.
    private func cells(for month: YearMonth) -> [(number: Int, key: String)?] {
        var slots = [(number: Int, key: String)?](repeating: nil, count: 42)
        guard let first = calendar.date(from: DateComponents(year: month.year, month: month.month, day: 1)),
              let days = calendar.range(of: .day, in: .month, for: first)?.count
        else { return slots }
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        for d in 1...days where offset + d - 1 < 42 {
            slots[offset + d - 1] = (d, String(format: "%04d-%02d-%02d", month.year, month.month, d))
        }
        return slots
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    private func title(_ month: YearMonth) -> String {
        guard let date = calendar.date(from: DateComponents(year: month.year, month: month.month, day: 1)) else {
            return "\(month.year)-\(month.month)"
        }
        return date.formatted(.dateTime.month(.wide).year())
    }

    private func go(_ i: Int) {
        withAnimation(.snappy(duration: 0.3)) {
            monthIndex = min(max(i, 0), months.count - 1)
        }
    }
}
