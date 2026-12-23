import AppKit
import SwiftUI
import ToolbeltKit

/// Ethiopian Calendar: the Ethiopian month with the Gregorian day under each
/// date, Ethiopia's public holidays, and a typed date in either calendar
/// converted to the other. Needs no permission and reads nothing.
@Observable
final class EthiopianCalendarTool {
    static let shared = EthiopianCalendarTool()

    private(set) var month = Date.now
    private(set) var selected = Calendar.current.startOfDay(for: .now)

    /// Holidays by Ethiopian year, worked out once each.
    @ObservationIgnored private var cache: [Int: [EthiopianHoliday]] = [:]

    var ethiopian: Calendar { EthiopianRules.ethiopian() }
    var gregorian: Calendar { EthiopianRules.gregorian() }
    var days: [Date] { CalendarRules.monthDays(containing: month, calendar: ethiopian) }

    /// Every time it opens it starts on today.
    func opened() { goToToday() }

    func select(_ day: Date) {
        selected = ethiopian.startOfDay(for: day)
        if !ethiopian.isDate(day, equalTo: month, toGranularity: .month) { month = day }
    }

    func move(days count: Int) {
        if let day = ethiopian.date(byAdding: .day, value: count, to: selected) { select(day) }
    }

    /// The same day of the next or previous month, or its last day (Pagume is short).
    func moveMonth(by count: Int) {
        guard let day = ethiopian.date(byAdding: .month, value: count, to: selected) else { return }
        selected = ethiopian.startOfDay(for: day)
        month = day
    }

    func goToToday() {
        month = .now
        selected = ethiopian.startOfDay(for: .now)
    }

    func holidays(inYear year: Int) -> [EthiopianHoliday] {
        if let known = cache[year] { return known }
        let found = EthiopianRules.holidays(inEthiopianYear: year, ethiopian: ethiopian, gregorian: gregorian)
        cache[year] = found
        return found
    }

    func holidays(on day: Date) -> [EthiopianHoliday] {
        holidays(inYear: ethiopian.component(.year, from: day)).filter { gregorian.isDate($0.date, inSameDayAs: day) }
    }

    /// The next holidays from today on.
    func upcoming(_ count: Int, from now: Date = .now) -> [EthiopianHoliday] {
        let year = ethiopian.component(.year, from: now)
        let start = gregorian.startOfDay(for: now)
        return Array((holidays(inYear: year) + holidays(inYear: year + 1)).filter { $0.date >= start }.prefix(count))
    }

    /// A date typed in the search field, in either calendar.
    func parse(_ query: String) -> (date: Date, typed: EthiopianRules.Typed)? {
        EthiopianRules.parse(query, now: .now, ethiopian: ethiopian, gregorian: gregorian)
    }

    /// "Tahsas 14, 2019".
    func ethiopianText(_ day: Date) -> String { EthiopianRules.format(day, in: ethiopian) }
    /// "ታኅሣሥ 14 2019".
    func amharicText(_ day: Date) -> String { EthiopianRules.formatAmharic(day, in: ethiopian) }
    /// "December 23, 2026", always Gregorian whatever calendar the Mac uses.
    func gregorianText(_ day: Date) -> String {
        var style = Date.FormatStyle(date: .long, time: .omitted)
        style.calendar = gregorian
        style.timeZone = gregorian.timeZone
        return day.formatted(style)
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        Toast.show("Copied \(text)", symbol: "doc.on.doc")
    }
}

// MARK: The tool

struct EthiopianCalendarView: View {
    let surface: Surface
    @Binding var query: String
    @Environment(AppModel.self) private var model
    private var tool: EthiopianCalendarTool { .shared }

    var body: some View {
        Group {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                converter
            } else if surface == .popover {
                VStack(spacing: 0) {
                    EthiopianMonth(compact: true)
                    Divider()
                    details
                }
            } else {
                HStack(spacing: 0) {
                    EthiopianMonth(compact: false)
                        .frame(width: Space.section * 9)
                        .frame(maxHeight: .infinity, alignment: .top)
                    Divider()
                    details
                }
            }
        }
        .frame(maxHeight: .infinity)
        .onAppear { tool.opened() }
        .onChange(of: model.openCount) { tool.opened() }
    }

    /// The chosen day in both calendars, its holiday, and the holidays coming up.
    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                EthiopianDayCard(day: tool.selected)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Public Holidays")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(tool.upcoming(surface == .popover ? 4 : 6)) { EthiopianHolidayRow(holiday: $0) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.md)
        }
        .defaultScrollAnchor(.top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A typed date and the same day in the other calendar.
    @ViewBuilder
    private var converter: some View {
        if let found = tool.parse(query) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text(found.typed == .ethiopian ? "From the Ethiopian Calendar" : "From the Gregorian Calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    EthiopianDayCard(day: found.date)
                    Button("Show in Month") { tool.select(found.date); query = "" }
                        .controlSize(.small)
                        .help("Show this day in the month (↩)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.md)
            }
            .defaultScrollAnchor(.top)
        } else {
            ContentUnavailableView("Not a Date", systemImage: "calendar.badge.exclamationmark",
                                   description: Text("Type a day like Meskerem 17, Tir 11 2019, Jan 7 or 2027-01-07."))
        }
    }
}

/// A day in Ethiopian, Amharic and Gregorian, each one copied with a click,
/// and the holidays on it.
private struct EthiopianDayCard: View {
    let day: Date
    private var tool: EthiopianCalendarTool { .shared }

    var body: some View {
        let ethiopian = tool.ethiopianText(day)
        let gregorian = tool.gregorianText(day)
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(day.formatted(.dateTime.weekday(.wide)))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            copyable(ethiopian, font: .title3.weight(.semibold), style: .primary, help: "Copy the Ethiopian date")
            copyable(tool.amharicText(day), font: .callout, style: .secondary, help: "Copy the date in Amharic")
            copyable(gregorian, font: .callout, style: .secondary, help: "Copy the Gregorian date")
            ForEach(tool.holidays(on: day)) { holiday in
                Label(holiday.isExpected ? "\(holiday.name), expected" : holiday.name, systemImage: "flag.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Tool.ethiopianCalendar.tint)
                    .padding(.top, Space.xs)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func copyable(_ text: String, font: Font, style: HierarchicalShapeStyle, help: String) -> some View {
        Button { tool.copy(text) } label: {
            Text(text)
                .font(font)
                .foregroundStyle(style)
                .textSelection(.disabled)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// A coming holiday: its name, both dates and how far off it is. Clicking
/// it shows the day in the month.
private struct EthiopianHolidayRow: View {
    let holiday: EthiopianHoliday
    @State private var hovering = false
    private var tool: EthiopianCalendarTool { .shared }

    var body: some View {
        Button { tool.select(holiday.date) } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: "flag.fill")
                    .font(.caption)
                    .foregroundStyle(Tool.ethiopianCalendar.tint)
                VStack(alignment: .leading, spacing: 0) {
                    Text(holiday.name)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Text("\(tool.ethiopianText(holiday.date)) · \(tool.gregorianText(holiday.date))\(holiday.isExpected ? " · Expected" : "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(EthiopianRules.daysAway(from: .now, to: holiday.date, gregorian: tool.gregorian))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(hovering ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(holiday.isExpected ? "Follows the moon: the day announced can differ by one" : "Show this day in the month")
    }
}

/// The Ethiopian month: its name with the Gregorian months it spans, and the
/// days, each with its Gregorian day underneath.
private struct EthiopianMonth: View {
    let compact: Bool
    private var tool: EthiopianCalendarTool { .shared }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let calendar = tool.ethiopian
        VStack(spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(monthTitle)
                        .font(.callout.weight(.semibold))
                    Text(gregorianSpan)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Today") { tool.goToToday() }
                    .buttonStyle(QuickActionStyle())
                    .controlSize(.small)
                    .help("Go to today (↩)")
                arrow("chevron.left", label: "Previous Month") { tool.moveMonth(by: -1) }
                arrow("chevron.right", label: "Next Month") { tool.moveMonth(by: 1) }
            }
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(CalendarRules.weekdayLetters(calendar: .current).enumerated()), id: \.offset) { _, letter in
                    Text(letter)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(height: Space.lg)
                }
                ForEach(compact ? CalendarRules.trimmed(tool.days, toMonthOf: tool.month, calendar: calendar) : tool.days, id: \.self) { day in
                    EthiopianDayCell(day: day, height: compact ? Space.section : Space.section + Space.xs)
                }
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
    }

    /// "Tahsas 2019 · ታኅሣሥ".
    private var monthTitle: String {
        let parts = tool.ethiopian.dateComponents([.year, .month], from: tool.month)
        guard let month = parts.month, let year = parts.year, (1...13).contains(month) else { return "" }
        return "\(EthiopianRules.monthNames[month - 1]) \(year) · \(EthiopianRules.amharicMonthNames[month - 1])"
    }

    /// "Dec 2026 – Jan 2027", the Gregorian months the Ethiopian one covers.
    private var gregorianSpan: String {
        guard let interval = tool.ethiopian.dateInterval(of: .month, for: tool.month) else { return "" }
        let last = interval.end.addingTimeInterval(-1)
        var style = Date.FormatStyle().month(.abbreviated).year()
        style.calendar = tool.gregorian
        let first = interval.start.formatted(style)
        let end = last.formatted(style)
        return first == end ? first : "\(first) – \(end)"
    }

    private func arrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .frame(width: Space.xxl, height: Space.xxl)
                .background(.fill.tertiary, in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("\(label) (⌘\(symbol == "chevron.left" ? "←" : "→"))")
        .accessibilityLabel(label)
    }
}

private struct EthiopianDayCell: View {
    let day: Date
    let height: CGFloat
    @State private var hovering = false
    private var tool: EthiopianCalendarTool { .shared }

    var body: some View {
        let calendar = tool.ethiopian
        let gregorian = tool.gregorian
        let isToday = calendar.isDateInToday(day)
        let isSelected = calendar.isDate(day, inSameDayAs: tool.selected)
        let inMonth = calendar.isDate(day, equalTo: tool.month, toGranularity: .month)
        let holidays = tool.holidays(on: day)
        let gregorianDay = gregorian.component(.day, from: day)
        let tint = Tool.ethiopianCalendar.tint
        Button {
            tool.select(day)
        } label: {
            VStack(spacing: 0) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.caption.weight(isToday || isSelected ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isToday || !holidays.isEmpty ? AnyShapeStyle(tint) : inMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                // The first of a Gregorian month carries its name, so the switch is easy to see.
                Text(gregorianDay == 1 ? day.formatted(Date.FormatStyle(calendar: gregorian).month(.abbreviated)) : "\(gregorianDay)")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(inMonth ? AnyShapeStyle(.secondary) : AnyShapeStyle(.quaternary))
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay(alignment: .topTrailing) {
                if !holidays.isEmpty {
                    Circle().fill(tint).frame(width: Space.xs, height: Space.xs).padding(Space.xs)
                }
            }
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).fill(tint.opacity(isToday ? 0.25 : 0.14))
                } else if hovering {
                    RoundedRectangle(cornerRadius: 8).fill(.fill.tertiary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(tool.ethiopianText(day)), \(tool.gregorianText(day))")
        .accessibilityValue(holidays.map(\.name).joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}
