import AppKit
import CoreAudio
import CoreMediaIO
import IOKit.pwr_mgt
import SwiftUI
import ToolbeltKit

/// Breaks: after a stretch of screen time, the screen asks you to look away
/// for a few seconds, with a longer break every few. Time only counts while
/// you use the Mac, and it waits during calls, videos and anything else you
/// choose. Reminders start off; people turn them on in the tool.
@Observable
final class BreakTool {
    static let shared = BreakTool()

    var isOn: Bool { didSet { save(); isOn ? begin() : end() } }
    var plan: BreakPlan { didSet { save() } }
    var pausesFor: Set<BreakPause> { didSet { save() } }
    /// Bundle IDs that pause breaks while in front.
    var chosenApps: [String] { didSet { save() } }
    var locksMac: Bool { didSet { save() } }
    var playsSound: Bool { didSet { save() } }
    var showsInMenuBar: Bool { didSet { save(); refresh() } }

    /// Screen time counted toward the next break.
    private(set) var worked: TimeInterval = 0
    /// Paused by hand, until then.
    private(set) var pausedUntil: Date?
    /// Paused by itself, and why.
    private(set) var autoPause: BreakPause?
    private(set) var withinHours = true
    private(set) var breakStart: Date?
    private(set) var breakEnd: Date?
    private(set) var isLongBreak = false
    /// Breaks since reminders were turned on, for every nth long one.
    private(set) var breakNumber = 0
    private(set) var isWarning = false
    /// Bumped every second, so views redraw.
    private(set) var tick = 0

    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var lastSignals = Date.distantPast
    @ObservationIgnored private let defaults: UserDefaults? = Store.isOverridden ? nil : .standard
    /// Test runs set this instead of reading the keyboard and mouse.
    @ObservationIgnored var idleOverride: TimeInterval?

    private init() {
        let saved = Store.isOverridden ? nil : UserDefaults.standard
        var plan = BreakPlan()
        if let saved {
            func value<T>(_ key: String, _ fallback: T) -> T { saved.object(forKey: "breaks." + key) as? T ?? fallback }
            plan.every = value("every", plan.every)
            plan.length = value("length", plan.length)
            plan.longEvery = value("longEvery", plan.longEvery)
            plan.longLength = value("longLength", plan.longLength)
            plan.warning = value("warning", plan.warning)
            plan.strictness = BreakStrictness(rawValue: value("strictness", plan.strictness.rawValue)) ?? .balanced
            plan.snoozesPerDay = value("snoozes", plan.snoozesPerDay)
            plan.limitHours = value("limitHours", plan.limitHours)
            plan.startMinute = value("start", plan.startMinute)
            plan.endMinute = value("end", plan.endMinute)
            plan.weekdaysOnly = value("weekdays", plan.weekdaysOnly)
        }
        self.plan = plan
        isOn = saved?.bool(forKey: "breaks.on") ?? false
        let pauses = saved?.stringArray(forKey: "breaks.pauses").map { Set($0.compactMap(BreakPause.init(rawValue:))) }
        pausesFor = pauses ?? Set(BreakPause.allCases)
        chosenApps = saved?.stringArray(forKey: "breaks.apps") ?? []
        locksMac = saved?.bool(forKey: "breaks.lock") ?? false
        playsSound = saved?.object(forKey: "breaks.sound") as? Bool ?? true
        showsInMenuBar = saved?.bool(forKey: "breaks.menuBar") ?? false
    }

    private func save() {
        guard let defaults else { return }
        let values: [String: Any] = [
            "every": plan.every, "length": plan.length, "longEvery": plan.longEvery, "longLength": plan.longLength,
            "warning": plan.warning, "strictness": plan.strictness.rawValue, "snoozes": plan.snoozesPerDay,
            "limitHours": plan.limitHours, "start": plan.startMinute, "end": plan.endMinute, "weekdays": plan.weekdaysOnly,
            "on": isOn, "pauses": pausesFor.map(\.rawValue), "apps": chosenApps, "lock": locksMac,
            "sound": playsSound, "menuBar": showsInMenuBar,
        ]
        for (key, value) in values { defaults.set(value, forKey: "breaks." + key) }
    }

    /// Starts counting at launch when reminders were on. Test runs start by hand.
    func startIfOn() {
        if isOn, !Store.isOverridden { begin() }
    }

    // MARK: State

    var isOnBreak: Bool { breakEnd != nil }
    var isPausedByHand: Bool { pausedUntil != nil }
    var untilNext: TimeInterval { max(plan.every - worked, 0) }
    var nextIsLong: Bool { BreakRules.isLong(breakNumber: breakNumber + 1, longEvery: plan.longEvery) }
    var breakLength: TimeInterval { isLongBreak ? plan.longLength : plan.length }
    var breakLeft: TimeInterval { max(breakEnd?.timeIntervalSinceNow ?? 0, 0) }
    var breakElapsed: TimeInterval { breakStart.map { -$0.timeIntervalSinceNow } ?? 0 }
    var canSkip: Bool { BreakRules.canSkip(plan.strictness, elapsed: breakElapsed) }
    var snoozesLeft: Int { BreakRules.snoozesLeft(used: snoozesUsed, allowed: plan.snoozesPerDay) }

    /// Why the count is holding, in a few words, or nil while it counts.
    var holdReason: String? {
        if let pausedUntil {
            return pausedUntil == .distantFuture ? "Paused" : "Paused until \(pausedUntil.formatted(date: .omitted, time: .shortened))"
        }
        if let autoPause { return autoPause.status }
        if !withinHours { return "Outside your hours" }
        return nil
    }

    // MARK: Counts for today, kept across restarts

    private(set) var takenToday: Int {
        get { daily("taken") }
        set { setDaily("taken", newValue) }
    }
    private(set) var skippedToday: Int {
        get { daily("skipped") }
        set { setDaily("skipped", newValue) }
    }
    private var snoozesUsed: Int {
        get { daily("snoozed") }
        set { setDaily("snoozed", newValue) }
    }
    @ObservationIgnored private var inMemory: [String: Int] = [:]
    /// Read so views that show the counts redraw when one changes.
    private var countsVersion = 0

    private static var today: String { Date.now.formatted(.iso8601.year().month().day()) }

    private func daily(_ key: String) -> Int {
        _ = countsVersion
        guard let defaults else { return inMemory[key] ?? 0 }
        return defaults.string(forKey: "breaks.day") == Self.today ? defaults.integer(forKey: "breaks." + key) : 0
    }

    private func setDaily(_ key: String, _ value: Int) {
        countsVersion += 1
        guard let defaults else { inMemory[key] = value; return }
        if defaults.string(forKey: "breaks.day") != Self.today {
            for old in ["taken", "skipped", "snoozed"] { defaults.removeObject(forKey: "breaks." + old) }
            defaults.set(Self.today, forKey: "breaks.day")
        }
        defaults.set(value, forKey: "breaks." + key)
    }

    // MARK: Actions

    func takeBreakNow() {
        if !isOn { isOn = true }
        startBreak()
    }

    /// Pause for a while, or nil until resumed.
    func pause(for length: TimeInterval?) {
        pausedUntil = length.map { Date.now.addingTimeInterval($0) } ?? .distantFuture
        hideWarning()
        refresh()
    }

    func pauseUntilTomorrow() {
        pausedUntil = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
        hideWarning()
        refresh()
    }

    func resume() {
        pausedUntil = nil
        refresh()
    }

    func togglePause() {
        isPausedByHand ? resume() : pause(for: 3600)
    }

    /// Pushes the next break back, from the heads-up or the break screen.
    func snooze(minutes: Int) {
        guard snoozesLeft > 0 else { return }
        snoozesUsed += 1
        if isOnBreak {
            BreakScreen.hide()
            breakStart = nil
            breakEnd = nil
            breakNumber -= 1
        }
        worked = max(plan.every - TimeInterval(minutes * 60), 0)
        hideWarning()
        refresh()
    }

    func skip() {
        guard isOnBreak, canSkip else { return }
        skippedToday += 1
        endBreak()
    }

    /// The break ran its full length. Internal so the self-test needn't wait.
    func finishBreak() {
        guard isOnBreak else { return }
        takenToday += 1
        if playsSound, !Store.isOverridden { NSSound(named: "Glass")?.play() }
        endBreak()
    }

    /// Starts a break now. Internal for the self-test and snapshots.
    func startBreak() {
        guard !isOnBreak else { return }
        hideWarning()
        breakNumber += 1
        isLongBreak = BreakRules.isLong(breakNumber: breakNumber, longEvery: plan.longEvery)
        breakStart = .now
        breakEnd = .now.addingTimeInterval(breakLength)
        BreakScreen.show()
        if locksMac, !Store.isOverridden { QuickToggles.lockScreen() }
        startTicking()
        refresh()
    }

    private func endBreak() {
        BreakScreen.hide()
        breakStart = nil
        breakEnd = nil
        worked = 0
        if !isOn { stopTicking() }
        refresh()
    }

    // MARK: Counting

    private func begin() {
        worked = 0
        breakNumber = 0
        startTicking()
        refresh()
    }

    private func end() {
        hideWarning()
        if isOnBreak { endBreak() }
        pausedUntil = nil
        stopTicking()
        refresh()
    }

    private func startTicking() {
        guard ticking == nil else { return }
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Counting screen time for breaks")
        }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.step()
            }
        }
    }

    private func stopTicking() {
        ticking?.cancel()
        ticking = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// One second. Internal so the self-test can step without waiting.
    func step(now: Date = .now) {
        if isOnBreak {
            if breakLeft <= 0 { finishBreak() } else { refresh() }
            return
        }
        guard isOn else { return }
        if let pausedUntil, pausedUntil <= now { self.pausedUntil = nil }
        // The signals cost a little, so they're read every few seconds.
        if now.timeIntervalSince(lastSignals) >= 5 {
            lastSignals = now
            autoPause = BreakRules.pause(happening: BreakSignals.happening(chosenApps: Set(chosenApps)), enabled: pausesFor)
            withinHours = BreakRules.isWithinHours(plan, at: now)
        }
        let idle = idleOverride ?? BreakSignals.idleSeconds
        switch BreakRules.step(idle: idle, paused: isPausedByHand || autoPause != nil, withinHours: withinHours) {
        case .reset:
            worked = 0
            hideWarning()
        case .hold:
            hideWarning()
        case .count:
            worked += 1
            if worked >= plan.every {
                startBreak()
                return
            }
            if plan.warning > 0, untilNext <= plan.warning, !isWarning {
                isWarning = true
                BreakWarning.show()
            }
        }
        refresh()
    }

    /// Re-reads the signals at once, for the self-test.
    func readSignalsNow() {
        lastSignals = .distantPast
    }

    private func hideWarning() {
        guard isWarning else { return }
        isWarning = false
        BreakWarning.hide()
    }

    private func refresh() {
        tick &+= 1
        StatusItems.shared?.refreshIcons()
    }

    /// "Break in 12m" for the menu bar, when that's on.
    var menuBarText: String? {
        guard showsInMenuBar, isOn else { return nil }
        if isOnBreak { return "Break " + CaptureRules.elapsed(Int(breakLeft.rounded(.up))) }
        if holdReason != nil { return "Breaks paused" }
        let left = Int(untilNext.rounded(.up))
        return left < 60 ? "Break in \(left)s" : "Break in \(left / 60)m"
    }

    /// What to do on a break, a different one each time.
    var breakMessage: String {
        let short = ["Look at something about 20 feet (6 meters) away.", "Let your eyes rest on something far away.",
                     "Blink slowly a few times, then look out of a window.", "Relax your shoulders and look into the distance."]
        let long = ["Stand up, stretch, and walk around for a few minutes.", "Get a glass of water and rest your eyes.",
                    "Step away from the screen and move a little."]
        let list = isLongBreak ? long : short
        return list[max(breakNumber - 1, 0) % list.count]
    }
}

// MARK: What pauses breaks

/// Reads what's happening on the Mac, without asking for any permission.
enum BreakSignals {
    static func happening(chosenApps: Set<String>) -> Set<BreakPause> {
        var found = Set<BreakPause>()
        if microphoneInUse || cameraInUse { found.insert(.meeting) }
        if displayHeldAwake { found.insert(.video) }
        if Recorder.shared?.isRecording == true { found.insert(.recording) }
        if frontAppFillsScreen { found.insert(.fullScreen) }
        if let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, chosenApps.contains(id) { found.insert(.chosenApp) }
        return found
    }

    /// Seconds since the last key press, click or mouse move.
    static var idleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// A real microphone is recording, as in a call. Aggregate devices are
    /// left out: Volume Mixer runs one while it turns an app down.
    static var microphoneInUse: Bool {
        audioDevices().contains { id in
            guard hasInput(id), transport(id) != kAudioDeviceTransportTypeAggregate else { return false }
            var running: UInt32 = 0
            return audioProperty(id, kAudioDevicePropertyDeviceIsRunningSomewhere, into: &running) && running != 0
        }
    }

    static var cameraInUse: Bool {
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == 0, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &devices) == 0 else { return false }
        return devices.contains { device in
            var running = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                                    mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                    mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            var value: UInt32 = 0
            var got: UInt32 = 0
            return CMIOObjectGetPropertyData(device, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &value) == 0 && value != 0
        }
    }

    /// Another app keeps the display awake, as video players do. Toolbelt's
    /// own Keep Awake doesn't count.
    static var displayHeldAwake: Bool {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess, let byProcess = result?.takeRetainedValue() as NSDictionary? else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        let types: Set<String> = [kIOPMAssertionTypePreventUserIdleDisplaySleep, "NoDisplaySleepAssertion"]
        for (pid, list) in byProcess {
            guard (pid as? NSNumber)?.int32Value != me, let assertions = list as? [[String: Any]] else { continue }
            if assertions.contains(where: { types.contains($0["AssertType"] as? String ?? "") }) { return true }
        }
        return false
    }

    /// The app in front has a window the size of a whole screen.
    static var frontAppFillsScreen: Bool {
        guard let front = NSWorkspace.shared.frontmostApplication, front != .current,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let screens = Set(NSScreen.screens.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" })
        return windows.contains { window in
            guard (window[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == front.processIdentifier,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return screens.contains("\(Int(rect.width))x\(Int(rect.height))")
        }
    }

    private static func audioDevices() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func hasInput(_ id: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func transport(_ id: AudioObjectID) -> UInt32 {
        var value: UInt32 = 0
        _ = audioProperty(id, kAudioDevicePropertyTransportType, into: &value)
        return value
    }

    private static func audioProperty(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, into value: inout UInt32) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr
    }
}

// MARK: The break screen

/// Covers every screen with a blur of what's behind it while a break runs.
@MainActor
enum BreakScreen {
    private(set) static var windows: [NSPanel] = []

    static func show() {
        hide()
        for screen in NSScreen.screens {
            let window = BreakWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let blur = NSVisualEffectView(frame: CGRect(origin: .zero, size: screen.frame.size))
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active
            let host = NSHostingView(rootView: BreakScreenView().themed())
            host.frame = blur.bounds
            host.autoresizingMask = [.width, .height]
            blur.addSubview(host)
            window.contentView = blur
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            windows.append(window)
        }
        // Key without activating Toolbelt, so Esc reaches it even when macOS
        // keeps the app you were typing in active.
        (windows.first { $0.screen == NSScreen.screenWithMouse } ?? windows.first)?.makeKey()
    }

    static func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }
}

private final class BreakWindow: NSPanel {
    private var lastEscape = Date.distantPast

    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        // Above the menu bar and the Dock, which draw over the screen saver level.
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        // Not isFloatingPanel: it would drop the level back to floating.
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }

    /// macOS moves windows down out of the menu bar; a break covers it too.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Esc twice in a row skips, when skipping is allowed.
    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 53 else { return }
        if Date.now.timeIntervalSince(lastEscape) < 1 {
            BreakTool.shared.skip()
        } else {
            lastEscape = .now
        }
    }
}

struct BreakScreenView: View {
    private var breaks: BreakTool { .shared }

    var body: some View {
        let _ = breaks.tick
        VStack(spacing: Space.xl) {
            Image(systemName: breaks.isLongBreak ? "figure.walk" : "eye")
                .font(.system(.largeTitle))
                .imageScale(.large)
                .foregroundStyle(Tool.breaks.tint)
            VStack(spacing: Space.sm) {
                Text(breaks.isLongBreak ? "Time for a Longer Break" : "Rest Your Eyes")
                    .font(.largeTitle.bold())
                Text(breaks.breakMessage)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Text(CaptureRules.elapsed(Int(breaks.breakLeft.rounded(.up))))
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .monospacedDigit()
            ProgressView(value: PomodoroRules.progress(remaining: breaks.breakLeft, length: breaks.breakLength))
                .frame(width: Space.section * 8)
            buttons
        }
        .padding(Space.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var buttons: some View {
        if breaks.canSkip {
            VStack(spacing: Space.sm) {
                // Toolbelt usually isn't the active app here, which would fade system buttons.
                HStack(spacing: Space.sm) {
                    if breaks.snoozesLeft > 0 {
                        Button("Snooze 5 Minutes", systemImage: "clock.arrow.circlepath") { breaks.snooze(minutes: 5) }
                            .buttonStyle(QuickActionStyle())
                    }
                    Button("Skip Break", systemImage: "forward.end") { breaks.skip() }
                        .buttonStyle(TintedActionStyle(tint: Tool.breaks.tint))
                }
                Text("Or press Esc twice")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if breaks.plan.strictness == .balanced {
            Text("You can skip in a few seconds.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: The heads-up

/// A banner before a break, with Start Now and snoozes. It leaves the
/// keyboard with the app in front, like Timer's.
@MainActor
enum BreakWarning {
    private(set) static var panel: NSPanel?

    static func show() {
        hide()
        panel = TimerAlert.present(BreakWarningView().themed(), below: PomodoroAlert.panel ?? TimerAlert.panel)
    }

    static func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

struct BreakWarningView: View {
    private var breaks: BreakTool { .shared }

    var body: some View {
        let _ = breaks.tick
        HStack(spacing: Space.md) {
            Image(systemName: breaks.nextIsLong ? "figure.walk" : "eye")
                .font(.title2)
                .foregroundStyle(Tool.breaks.tint)
                .frame(width: Space.xxl)
            VStack(alignment: .leading, spacing: 2) {
                Text("Break in \(CaptureRules.elapsed(Int(breaks.untilNext.rounded(.up))))")
                    .font(.headline)
                    .monospacedDigit()
                Text(breaks.snoozesLeft > 0 ? "Get ready to look away from the screen." : "No snoozes left today.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.md)
            if breaks.snoozesLeft > 0 {
                ForEach([1, 5], id: \.self) { minutes in
                    Button("+\(minutes) Min") { breaks.snooze(minutes: minutes) }
                        .buttonStyle(QuickActionStyle())
                        .help("Move this break back by \(minutes) minute\(minutes == 1 ? "" : "s")")
                }
            }
            Button("Start Now") { breaks.startBreak() }
                .buttonStyle(TintedActionStyle(tint: Tool.breaks.tint))
                .help("Take this break now")
        }
        .fixedSize()
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Break coming up")
    }
}

// MARK: The tool

struct BreaksView: View {
    private var breaks: BreakTool { .shared }

    var body: some View {
        let _ = breaks.tick
        if breaks.isOn {
            VStack(spacing: Space.lg) {
                ring
                    .frame(width: Space.section * 5, height: Space.section * 5)
                buttons
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(Space.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("Breaks Are Off", systemImage: Tool.breaks.symbol)
            } description: {
                Text("Turn them on to rest your eyes for \(BreakRules.lengthTitle(breaks.plan.length)) every \(Int(breaks.plan.every / 60)) minutes of screen time.")
            } actions: {
                Button("Turn On Breaks") { breaks.isOn = true }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var ring: some View {
        let tint = Tool.breaks.tint
        let hold = breaks.holdReason
        return ZStack {
            Circle().stroke(.quaternary, lineWidth: Space.md)
            Circle()
                .trim(from: 0, to: min(max(breaks.worked / max(breaks.plan.every, 1), 0), 1))
                .stroke(hold == nil ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary), style: StrokeStyle(lineWidth: Space.md, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: Space.xs) {
                Text(CaptureRules.elapsed(Int((breaks.isOnBreak ? breaks.breakLeft : breaks.untilNext).rounded(.up))))
                    .font(.system(.largeTitle, weight: .bold))
                    .monospacedDigit()
                Text(breaks.isOnBreak ? "On a break" : hold ?? (breaks.nextIsLong ? "Until a long break" : "Until a break"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Space.section * 4)
            }
        }
        .padding(Space.sm)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hold ?? "Next break")
        .accessibilityValue(CaptureRules.elapsed(Int(breaks.untilNext.rounded(.up))) + " left")
    }

    private var buttons: some View {
        HStack(spacing: Space.sm) {
            Button(breaks.isPausedByHand ? "Resume" : "Pause 1 Hour", systemImage: breaks.isPausedByHand ? "play.fill" : "pause.fill") {
                breaks.togglePause()
            }
            .buttonStyle(QuickActionStyle())
            .help(breaks.isPausedByHand ? "Count screen time again (⌘P)" : "No breaks for an hour (⌘P)")
            Button("Break Now", systemImage: Tool.breaks.symbol) { breaks.takeBreakNow() }
                .buttonStyle(TintedActionStyle(tint: Tool.breaks.tint))
                .help("Take a break now (↩)")
        }
    }

    private var summary: String {
        let taken = breaks.takenToday == 1 ? "1 break today" : "\(breaks.takenToday) breaks today"
        let skipped = breaks.skippedToday > 0 ? ", \(breaks.skippedToday) skipped" : ""
        return taken + skipped
    }
}

// MARK: Settings > Breaks

struct BreakOptions: View {
    @Bindable private var breaks = BreakTool.shared

    var body: some View {
        Section {
            Toggle(isOn: $breaks.isOn) {
                Text("Remind me to take breaks")
                Text("Counts only the time you use the Mac.")
            }
            Stepper(value: minutes(\.every), in: 1...120) {
                LabeledContent("Break every", value: "\(Int(breaks.plan.every / 60)) min of screen time")
            }
            Picker("Break length", selection: $breaks.plan.length) {
                ForEach([10, 20, 30, 45, 60, 90, 120, 180, 300] as [TimeInterval], id: \.self) { Text(BreakRules.lengthTitle($0)).tag($0) }
            }
            Picker("Heads-up before a break", selection: $breaks.plan.warning) {
                Text("None").tag(TimeInterval(0))
                ForEach([5, 10, 30, 60] as [TimeInterval], id: \.self) { Text(BreakRules.lengthTitle($0)).tag($0) }
            }
        } header: {
            Text("Schedule")
        }

        Section {
            Toggle("Make some breaks longer", isOn: Binding(get: { breaks.plan.longEvery > 0 },
                                                            set: { breaks.plan.longEvery = $0 ? 3 : 0 }))
            Stepper(value: $breaks.plan.longEvery, in: 2...10) {
                LabeledContent("Long break", value: "Every \(max(breaks.plan.longEvery, 2)) breaks")
            }
            .disabled(breaks.plan.longEvery == 0)
            Stepper(value: minutes(\.longLength), in: 1...30) {
                LabeledContent("Long break length", value: "\(Int(breaks.plan.longLength / 60)) min")
            }
            .disabled(breaks.plan.longEvery == 0)
        } header: {
            Text("Long Breaks")
        }

        Section {
            Picker("Skipping a break", selection: $breaks.plan.strictness) {
                ForEach(BreakStrictness.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Stepper(value: $breaks.plan.snoozesPerDay, in: 0...10) {
                LabeledContent("Snoozes a day", value: breaks.plan.snoozesPerDay == 0 ? "None" : "\(breaks.plan.snoozesPerDay)")
            }
        } header: {
            Text("Skipping")
        } footer: {
            Text(breaks.plan.strictness.detail + " Snoozes move a break back by 1 or 5 minutes.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section {
            ForEach(BreakPause.allCases, id: \.self) { reason in
                Toggle(isOn: Binding(get: { breaks.pausesFor.contains(reason) },
                                     set: { if $0 { breaks.pausesFor.insert(reason) } else { breaks.pausesFor.remove(reason) } })) {
                    Text(reason.title)
                    Text(Self.detail(reason))
                }
            }
            if breaks.pausesFor.contains(.chosenApp) {
                ForEach(breaks.chosenApps, id: \.self) { id in
                    ChosenAppRow(bundleID: id) { breaks.chosenApps.removeAll { $0 == id } }
                }
                Button("Add App…") { addApp() }
            }
        } header: {
            Text("Wait While I’m…")
        } footer: {
            Text("Breaks wait and the count holds while any of these is happening. A minute without the keyboard or mouse holds it too, and \(Int(BreakRules.awayResets / 60)) minutes away counts as a break.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section {
            Toggle("Only remind me during these hours", isOn: $breaks.plan.limitHours)
            DatePicker("From", selection: time(\.startMinute), displayedComponents: .hourAndMinute)
                .disabled(!breaks.plan.limitHours)
            DatePicker("To", selection: time(\.endMinute), displayedComponents: .hourAndMinute)
                .disabled(!breaks.plan.limitHours)
            Picker("Days", selection: $breaks.plan.weekdaysOnly) {
                Text("Every Day").tag(false)
                Text("Weekdays").tag(true)
            }
            .disabled(!breaks.plan.limitHours)
        } header: {
            Text("Hours")
        }

        Section {
            Toggle(isOn: $breaks.locksMac) {
                Text("Lock the Mac when a break starts")
                Text("Needs Accessibility.")
            }
            Toggle("Play a sound when a break ends", isOn: $breaks.playsSound)
            Toggle("Show the time to the next break in the menu bar", isOn: $breaks.showsInMenuBar)
        } header: {
            Text("More")
        }
    }

    private static func detail(_ reason: BreakPause) -> String {
        switch reason {
        case .meeting: "When the microphone or camera is in use."
        case .video: "When an app keeps the display awake, as video players do."
        case .recording: "While Toolbelt records the screen."
        case .fullScreen: "When the app in front fills the screen, like a game or a slideshow."
        case .chosenApp: "When one of the apps below is in front."
        }
    }

    private func minutes(_ path: WritableKeyPath<BreakPlan, TimeInterval>) -> Binding<Int> {
        Binding(get: { Int(breaks.plan[keyPath: path] / 60) }, set: { breaks.plan[keyPath: path] = TimeInterval($0) * 60 })
    }

    /// A minute of the day as a Date for DatePicker, today.
    private func time(_ path: WritableKeyPath<BreakPlan, Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(TimeInterval(breaks.plan[keyPath: path] * 60)) },
                set: {
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                    breaks.plan[keyPath: path] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                })
    }

    private func addApp() {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.application]
        open.allowsMultipleSelection = true
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.prompt = "Add"
        guard open.runModal() == .OK else { return }
        for url in open.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !breaks.chosenApps.contains(id) { breaks.chosenApps.append(id) }
        }
    }
}

private struct ChosenAppRow: View {
    let bundleID: String
    let remove: () -> Void

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        LabeledContent {
            Button("Remove", systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Stop waiting for this app")
        } label: {
            Label {
                Text(url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID)
            } icon: {
                if let url {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: Space.xl, height: Space.xl)
                } else {
                    Image(systemName: "app.dashed")
                }
            }
        }
    }
}
