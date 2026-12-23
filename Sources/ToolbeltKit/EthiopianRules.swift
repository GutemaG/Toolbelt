import Foundation

/// One of Ethiopia's public holidays, the days offices close.
public struct EthiopianHoliday: Equatable, Sendable, Identifiable {
    public let name: String
    public let amharic: String
    /// The start of the day, in the calendars' time zone.
    public let date: Date
    /// Eid and Mawlid follow the moon. The date is worked out ahead and the
    /// day announced can differ by one.
    public let isExpected: Bool

    public var id: String { "\(name)-\(date.timeIntervalSince1970)" }
}

/// The Ethiopian calendar for the Ethiopian Calendar tool: its calendars,
/// the public holidays, and reading a typed date in either calendar.
/// Foundation does the conversions; this adds what it lacks.
public enum EthiopianRules {
    /// The Ethiopian calendar (Amete Mihret), in a time zone, with the week
    /// starting where the person's own calendar starts it.
    public static func ethiopian(timeZone: TimeZone = .current, firstWeekday: Int = Calendar.current.firstWeekday) -> Calendar {
        var calendar = Calendar(identifier: .ethiopicAmeteMihret)
        calendar.timeZone = timeZone
        calendar.firstWeekday = firstWeekday
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    /// The Gregorian calendar in the same time zone, whatever calendar the Mac uses.
    public static func gregorian(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// Ethiopian month names, as spoken in English, Meskerem to Pagume.
    public static let monthNames = ["Meskerem", "Tikimt", "Hidar", "Tahsas", "Tir", "Yekatit", "Megabit",
                                    "Miyazya", "Ginbot", "Sene", "Hamle", "Nehase", "Pagume"]
    /// The same months in Amharic.
    public static let amharicMonthNames = ["መስከረም", "ጥቅምት", "ኅዳር", "ታኅሣሥ", "ጥር", "የካቲት", "መጋቢት",
                                           "ሚያዝያ", "ግንቦት", "ሰኔ", "ሐምሌ", "ነሐሴ", "ጳጉሜን"]
    /// Other spellings people type, each for its month number.
    static let monthSpellings: [String: Int] = {
        var spellings: [String: Int] = [:]
        for (index, name) in (monthNames + amharicMonthNames).enumerated() { spellings[name.lowercased()] = index % 13 + 1 }
        let others: [(String, Int)] = [
            ("meskeram", 1), ("tikemt", 2), ("tekemt", 2), ("tiqimt", 2), ("hedar", 3), ("hidaar", 3), ("tahisas", 4), ("tahesas", 4),
            ("ter", 5), ("tirr", 5), ("yakatit", 6), ("magabit", 7), ("miyazia", 8), ("miazia", 8), ("miyaziya", 8),
            ("genbot", 9), ("ginbbot", 9), ("senie", 10), ("hamile", 11), ("nehasse", 12), ("nehassie", 12),
            ("pagumen", 13), ("pagumie", 13), ("puagme", 13),
        ]
        for (name, month) in others { spellings[name] = month }
        return spellings
    }()

    /// "Tahsas 14, 2019".
    public static func format(_ date: Date, in ethiopian: Calendar) -> String {
        let parts = ethiopian.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day, (1...13).contains(month) else { return "" }
        return "\(monthNames[month - 1]) \(day), \(year)"
    }

    /// "ታኅሣሥ 14 2019".
    public static func formatAmharic(_ date: Date, in ethiopian: Calendar) -> String {
        let parts = ethiopian.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day, (1...13).contains(month) else { return "" }
        return "\(amharicMonthNames[month - 1]) \(day) \(year)"
    }

    /// Orthodox Easter (Fasika) in a Gregorian year, as a Gregorian month and
    /// day. The Julian date of Easter, moved 13 days on, which holds from 1900 to 2099.
    public static func fasika(gregorianYear year: Int) -> (month: Int, day: Int) {
        let d = (19 * (year % 19) + 15) % 30
        let e = (2 * (year % 4) + 4 * (year % 7) - d + 34) % 7
        let julianMonth = (d + e + 114) / 31
        let julianDay = (d + e + 114) % 31 + 1
        // March has 31 days, April 30: add 13 and carry into the next month.
        let length = julianMonth == 3 ? 31 : 30
        let day = julianDay + 13
        return day > length ? (julianMonth + 1, day - length) : (julianMonth, day)
    }

    /// Every public holiday in an Ethiopian year, Meskerem 1 to the last day of
    /// Pagume, in date order.
    public static func holidays(inEthiopianYear year: Int, ethiopian: Calendar, gregorian: Calendar) -> [EthiopianHoliday] {
        func eth(_ month: Int, _ day: Int) -> Date? { ethiopian.date(from: DateComponents(year: year, month: month, day: day)) }
        // Meskerem 1 falls in September of Gregorian year + 7; Tir to Pagume in + 8.
        func greg(_ month: Int, _ day: Int) -> Date? { gregorian.date(from: DateComponents(year: year + 8, month: month, day: day)) }
        let easter = fasika(gregorianYear: year + 8)
        let fasikaDay = greg(easter.month, easter.day)
        let fixed: [(String, String, Date?)] = [
            ("Enkutatash", "እንቁጣጣሽ", eth(1, 1)),
            ("Meskel", "መስቀል", eth(1, 17)),
            // Genna is Tahsas 29, or Tahsas 28 after a Pagume 6: always January 7.
            ("Genna", "ገና", greg(1, 7)),
            ("Timket", "ጥምቀት", eth(5, 11)),
            ("Adwa Victory Day", "የዓድዋ ድል በዓል", eth(6, 23)),
            ("Siklet", "ስቅለት", fasikaDay.flatMap { gregorian.date(byAdding: .day, value: -2, to: $0) }),
            ("Fasika", "ፋሲካ", fasikaDay),
            ("Labour Day", "የሠራተኞች ቀን", greg(5, 1)),
            ("Patriots' Victory Day", "የአርበኞች ቀን", eth(8, 27)),
            ("Derg Downfall Day", "ደርግ የወደቀበት ቀን", eth(9, 20)),
        ]
        var found = fixed.compactMap { name, amharic, date in
            date.map { EthiopianHoliday(name: name, amharic: amharic, date: $0, isExpected: false) }
        }
        found += lunarHolidays(inEthiopianYear: year, ethiopian: ethiopian, gregorian: gregorian)
        return found.sorted { $0.date < $1.date }
    }

    /// Eid al-Fitr, Eid al-Adha and Mawlid that fall in the Ethiopian year,
    /// from the Umm al-Qura calendar. Mawlid can come twice in one year.
    static func lunarHolidays(inEthiopianYear year: Int, ethiopian: Calendar, gregorian: Calendar) -> [EthiopianHoliday] {
        guard let start = ethiopian.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = ethiopian.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else { return [] }
        var hijri = Calendar(identifier: .islamicUmmAlQura)
        hijri.timeZone = ethiopian.timeZone
        let first = hijri.component(.year, from: start)
        let last = hijri.component(.year, from: end)
        let feasts = [("Eid al-Fitr", "ኢድ አል ፈጥር", 10, 1), ("Eid al-Adha", "ኢድ አል አድሐ", 12, 10), ("Mawlid", "መውሊድ", 3, 12)]
        var found: [EthiopianHoliday] = []
        for hijriYear in first...last {
            for (name, amharic, month, day) in feasts {
                guard let date = hijri.date(from: DateComponents(year: hijriYear, month: month, day: day)) else { continue }
                let startOfDay = gregorian.startOfDay(for: date)
                if startOfDay >= start, startOfDay < end {
                    found.append(EthiopianHoliday(name: name, amharic: amharic, date: startOfDay, isExpected: true))
                }
            }
        }
        return found
    }

    /// The holidays on one day.
    public static func holidays(on day: Date, ethiopian: Calendar, gregorian: Calendar) -> [EthiopianHoliday] {
        let year = ethiopian.component(.year, from: day)
        return holidays(inEthiopianYear: year, ethiopian: ethiopian, gregorian: gregorian)
            .filter { gregorian.isDate($0.date, inSameDayAs: day) }
    }

    /// The next holidays from a day on, that day included.
    public static func upcoming(from day: Date, count: Int, ethiopian: Calendar, gregorian: Calendar) -> [EthiopianHoliday] {
        let start = gregorian.startOfDay(for: day)
        let year = ethiopian.component(.year, from: day)
        let all = holidays(inEthiopianYear: year, ethiopian: ethiopian, gregorian: gregorian)
            + holidays(inEthiopianYear: year + 1, ethiopian: ethiopian, gregorian: gregorian)
        return Array(all.filter { $0.date >= start }.prefix(count))
    }

    /// "Today", "Tomorrow", "In 12 days".
    public static func daysAway(from now: Date, to day: Date, gregorian: Calendar) -> String {
        let days = gregorian.dateComponents([.day], from: gregorian.startOfDay(for: now), to: gregorian.startOfDay(for: day)).day ?? 0
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case ..<0: return days == -1 ? "Yesterday" : "\(-days) days ago"
        default: return "In \(days) days"
        }
    }

    /// Which calendar a typed date was read in.
    public enum Typed: Equatable, Sendable { case ethiopian, gregorian }

    /// A typed date, Ethiopian or Gregorian: "Meskerem 17", "17 Tir 2019",
    /// "ጥር 11", "Jan 7 2027", "7 January", "2027-01-07". Without a year it
    /// means the year of `now` in that calendar. nil when it isn't a real day.
    public static func parse(_ text: String, now: Date, ethiopian: Calendar, gregorian: Calendar) -> (date: Date, typed: Typed)? {
        let words = text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        guard !words.isEmpty, words.count <= 3 else { return nil }
        let numbers = words.compactMap { Int($0) }
        let names = words.filter { Int($0) == nil }

        // 2027-01-07: always Gregorian.
        if names.isEmpty, numbers.count == 3, numbers[0] > 31 {
            return day(year: numbers[0], month: numbers[1], day: numbers[2], in: gregorian).map { ($0, .gregorian) }
        }
        guard names.count == 1, (1...2).contains(numbers.count), let dayNumber = numbers.first else { return nil }
        let name = names[0]
        if let month = monthSpellings[name] {
            let year = numbers.count == 2 ? numbers[1] : ethiopian.component(.year, from: now)
            return day(year: year, month: month, day: dayNumber, in: ethiopian).map { ($0, .ethiopian) }
        }
        if let month = gregorianMonth(name) {
            let year = numbers.count == 2 ? numbers[1] : gregorian.component(.year, from: now)
            return day(year: year, month: month, day: dayNumber, in: gregorian).map { ($0, .gregorian) }
        }
        return nil
    }

    /// January to December, full or short ("Sep", "Sept"), in English.
    static func gregorianMonth(_ word: String) -> Int? {
        guard word.count >= 3 else { return nil }
        let names = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        return names.firstIndex { $0.hasPrefix(word) }.map { $0 + 1 }
    }

    /// The day, only when it exists: no Pagume 7, no February 30.
    static func day(year: Int, month: Int, day: Int, in calendar: Calendar) -> Date? {
        guard (1...9999).contains(year), let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        return back.year == year && back.month == month && back.day == day ? date : nil
    }
}
