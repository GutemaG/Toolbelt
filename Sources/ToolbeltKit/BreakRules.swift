import Foundation

/// How firmly a break holds you.
public enum BreakStrictness: String, Sendable, CaseIterable {
    case relaxed, balanced, strict

    public var title: String {
        switch self {
        case .relaxed: "Relaxed"
        case .balanced: "Balanced"
        case .strict: "Strict"
        }
    }

    public var detail: String {
        switch self {
        case .relaxed: "Skip a break at any time."
        case .balanced: "Skip after the first \(Int(BreakRules.balancedWait)) seconds."
        case .strict: "No skipping. Snoozes before a break still work."
        }
    }
}

/// Why breaks are waiting instead of counting your screen time.
public enum BreakPause: String, Sendable, CaseIterable {
    case meeting, video, recording, fullScreen, chosenApp

    /// The Settings switch.
    public var title: String {
        switch self {
        case .meeting: "In a meeting or call"
        case .video: "Watching a video"
        case .recording: "Recording the screen"
        case .fullScreen: "Using an app in full screen"
        case .chosenApp: "Using one of my apps"
        }
    }

    /// How it reads in the tool: "Paused while you're in a call".
    public var status: String {
        switch self {
        case .meeting: "Paused while you’re in a call"
        case .video: "Paused while a video plays"
        case .recording: "Paused while you record the screen"
        case .fullScreen: "Paused while an app is in full screen"
        case .chosenApp: "Paused while you use one of your apps"
        }
    }

    public var symbol: String {
        switch self {
        case .meeting: "video.fill"
        case .video: "play.rectangle.fill"
        case .recording: "record.circle"
        case .fullScreen: "arrow.up.left.and.arrow.down.right"
        case .chosenApp: "app.badge.checkmark"
        }
    }
}

/// The schedule people choose in Settings.
public struct BreakPlan: Sendable, Equatable {
    /// Screen time between breaks.
    public var every: TimeInterval = 20 * 60
    public var length: TimeInterval = 20
    /// Every nth break is long; 0 never.
    public var longEvery = 3
    public var longLength: TimeInterval = 5 * 60
    /// A heads-up this long before a break; 0 none.
    public var warning: TimeInterval = 10
    public var strictness: BreakStrictness = .balanced
    public var snoozesPerDay = 3
    /// Only count time between these minutes of the day, on these days.
    public var limitHours = false
    public var startMinute = 9 * 60
    public var endMinute = 18 * 60
    public var weekdaysOnly = false

    public init() {}
}

public enum BreakRules {
    /// Balanced breaks offer Skip after this long.
    public static let balancedWait: TimeInterval = 5
    /// No keyboard or mouse for this long stops the count: you may be away.
    public static let idleStops: TimeInterval = 60
    /// Away this long counts as a break, so the count starts over.
    public static let awayResets: TimeInterval = 3 * 60

    /// Whether the nth break (1 for the first) is a long one.
    public static func isLong(breakNumber: Int, longEvery: Int) -> Bool {
        longEvery > 0 && breakNumber > 0 && breakNumber % longEvery == 0
    }

    /// Whether `date` is inside the chosen hours. Hours that end before they
    /// start run past midnight; the same start and end means all day.
    public static func isWithinHours(_ plan: BreakPlan, at date: Date, calendar: Calendar = .current) -> Bool {
        guard plan.limitHours else { return true }
        if plan.weekdaysOnly, calendar.isDateInWeekend(date) { return false }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let start = plan.startMinute, end = plan.endMinute
        if start == end { return true }
        return start < end ? (minute >= start && minute < end) : (minute >= start || minute < end)
    }

    /// The first reason, in Settings order, that is both on and happening.
    public static func pause(happening: Set<BreakPause>, enabled: Set<BreakPause>) -> BreakPause? {
        BreakPause.allCases.first { happening.contains($0) && enabled.contains($0) }
    }

    /// What one second of screen time does to the count.
    public enum Step: Equatable, Sendable {
        /// Away long enough to count as a break: start over.
        case reset
        /// Idle, paused, or outside your hours: hold the count.
        case hold
        case count
    }

    public static func step(idle: TimeInterval, paused: Bool, withinHours: Bool) -> Step {
        if idle >= awayResets { return .reset }
        if paused || !withinHours || idle >= idleStops { return .hold }
        return .count
    }

    /// Whether Skip shows `elapsed` seconds into a break.
    public static func canSkip(_ strictness: BreakStrictness, elapsed: TimeInterval) -> Bool {
        switch strictness {
        case .relaxed: true
        case .balanced: elapsed >= balancedWait
        case .strict: false
        }
    }

    public static func snoozesLeft(used: Int, allowed: Int) -> Int {
        max(allowed - used, 0)
    }

    /// "20 sec", "1 min 30 sec", "5 min".
    public static func lengthTitle(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let minutes = total / 60, rest = total % 60
        if minutes == 0 { return "\(rest) sec" }
        return rest == 0 ? "\(minutes) min" : "\(minutes) min \(rest) sec"
    }

    /// "9:00 AM" style text for a minute of the day, in this Mac's format.
    public static func timeTitle(minute: Int, locale: Locale = .autoupdatingCurrent) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: minute / 60, minute: minute % 60))!
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
