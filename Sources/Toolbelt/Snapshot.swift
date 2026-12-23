import AppKit
import IOKit.pwr_mgt
import SwiftUI
import ToolbeltKit

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/Toolbelt.app/Contents/MacOS/Toolbelt
/// writes panel-<tool>-light.png and panel-<tool>-dark.png for each tool, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=launcher,clipboard limits the pages. Add "settings" to include Settings.
/// Add APP_ACCENT=<id> to see the pages in another accent.
enum Snapshot {
    static var requested: Bool { !(ProcessInfo.processInfo.environment["APP_SNAPSHOT"] ?? "").isEmpty }

    static func runIfRequested(model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            model.apps.refresh()
            try? await Task.sleep(for: .seconds(1.5))
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                for tool in Tool.allCases where only?.contains(tool.rawValue) ?? true {
                    PanelController.shared.show(tool)
                    // System needs two readings before its energy list fills.
                    try? await Task.sleep(for: .seconds(tool == .system ? 2.5 : 0.8))
                    capture(to: "\(dir)/panel-\(tool.rawValue)-\(mode).png", window: PanelController.shared.panel)
                }
            }
            // The tool tiles in each color style.
            if only == nil || only?.contains("colors") == true {
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for style in ToolColorStyle.allCases {
                        ToolPrefs.shared.toolColors = style
                        PanelController.shared.show(.clipboard)
                        try? await Task.sleep(for: .seconds(0.6))
                        capture(to: "\(dir)/panel-colors-\(style.rawValue)-\(mode).png", window: PanelController.shared.panel)
                    }
                }
                ToolPrefs.shared.toolColors = .quiet
            }
            // Clipboard from its own shortcut: the list alone, no tool switcher.
            if only == nil || only?.contains("solo") == true {
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    PanelController.shared.show(.clipboard, solo: true)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-solo-clipboard-\(mode).png", window: PanelController.shared.panel)
                }
            }
            // The Launcher after Add…: every app with a pin button.
            if only == nil || only?.contains("pick") == true {
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    PanelController.shared.show(.launcher)
                    // Opening resets the view; switch to the pick list after that.
                    try? await Task.sleep(for: .seconds(0.3))
                    model.pickingApps = true
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-pick-\(mode).png", window: PanelController.shared.panel)
                }
                model.pickingApps = false
            }
            // Info: each layout, once every tab has been read.
            if only == nil || only?.contains("info") == true {
                @MainActor func settled() async {
                    for _ in 0..<40 where !MacInfo.shared.loading.isEmpty {
                        try? await Task.sleep(for: .seconds(0.25))
                    }
                    try? await Task.sleep(for: .seconds(0.5))
                }
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    PanelController.shared.show(.info)
                    await settled()
                    capture(to: "\(dir)/panel-info-overview-\(mode).png", window: PanelController.shared.panel)
                    for tab in InfoTab.allCases {
                        MacInfo.shared.open(tab)
                        await settled()
                        capture(to: "\(dir)/panel-info-\(tab.rawValue)-\(mode).png", window: PanelController.shared.panel)
                    }
                    for layout in [InfoLayout.gauges, .glance, .list] {
                        MacInfo.shared.layout = layout
                        for tab in InfoTab.allCases {
                            MacInfo.shared.tab = tab
                            await settled()
                            capture(to: "\(dir)/panel-info-\(layout.rawValue)-\(tab.rawValue)-\(mode).png", window: PanelController.shared.panel)
                        }
                    }
                    MacInfo.shared.layout = .overview
                    PanelController.shared.hide()
                }
            }
            PanelController.shared.hide()
            // The scrolling capture bar, as it first shows.
            if only == nil || only?.contains("scrollbar") == true {
                let host = NSHostingView(rootView: ScrollCaptureBar(capture: .shared).themed())
                let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: 200, y: 400), size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
                window.isOpaque = false
                window.backgroundColor = .clear
                window.contentView = host
                window.orderFrontRegardless()
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.6))
                    capture(to: "\(dir)/scrollbar-\(mode).png", window: window)
                }
                window.orderOut(nil)
            }
            // The city's time beside the Toolbelt icon.
            if only == nil || only?.contains("worldClock") == true {
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    PanelController.shared.show(.worldClock)
                    // Opening resets the slider; move it after that.
                    try? await Task.sleep(for: .seconds(0.3))
                    WorldClock.shared.travel = 11.25 * 3600 // a long label, beside Reset
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-worldClock-travel-\(mode).png", window: PanelController.shared.panel)
                    // The real arrow key: Up from the first city chooses Local Time.
                    WorldClock.shared.travel = 0
                    if let up = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: PanelController.shared.panel.windowNumber, context: nil,
                                                 characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 126) {
                        NSApp.postEvent(up, atStart: false)
                    }
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-worldClock-local-\(mode).png", window: PanelController.shared.panel)
                    // Writing a note in the London row.
                    if let london = WorldClock.shared.cities.first(where: { $0.name == "London" }) {
                        WorldClock.shared.startNote(for: london)
                        WorldClock.shared.noteDraft = "Abel and Hana, call on Sundays"
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/panel-worldClock-note-\(mode).png", window: PanelController.shared.panel)
                        WorldClock.shared.cancelNote()
                        // An empty note on the chosen (accent) row: the cursor has to show there.
                        if let first = WorldClock.shared.cities.first {
                            // Down from Local Time chooses the first city, as ⌘E would find it.
                            if let down = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                           windowNumber: PanelController.shared.panel.windowNumber, context: nil,
                                                           characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 125) {
                                NSApp.postEvent(down, atStart: false)
                            }
                            try? await Task.sleep(for: .seconds(0.4))
                            WorldClock.shared.startNote(for: first)
                            WorldClock.shared.noteDraft = ""
                            for shot in 1...3 {
                                try? await Task.sleep(for: .seconds(0.35))
                                capture(to: "\(dir)/panel-worldClock-note-empty\(shot)-\(mode).png", window: PanelController.shared.panel)
                            }
                            WorldClock.shared.cancelNote()
                        }
                    }
                }
                WorldClock.shared.travel = 0
                PanelController.shared.hide()
                for style in WorldClockMenuStyle.allCases {
                    WorldClock.shared.menuBarStyle = style
                    try? await Task.sleep(for: .seconds(0.3))
                    captureScreen(to: "\(dir)/menubar-worldClock-\(style.rawValue).png", around: StatusItems.shared?.mainWindow)
                }
                WorldClock.shared.menuBarStyle = .flagAndTime
            }
            // The title menu open, by its real shortcut, and the side rail.
            if only == nil || only?.contains("switcher") == true {
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    ToolPrefs.shared.toolSwitcher = .titleMenu
                    PanelController.shared.show(.worldClock)
                    try? await Task.sleep(for: .seconds(0.3))
                    if let open = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                   windowNumber: PanelController.shared.panel.windowNumber, context: nil,
                                                   characters: "t", charactersIgnoringModifiers: "t", isARepeat: false, keyCode: 17) {
                        NSApp.postEvent(open, atStart: false)
                    }
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-switcher-open-\(mode).png", window: PanelController.shared.panel)
                    PanelController.shared.hide()
                    ToolPrefs.shared.toolSwitcher = .sideRail
                    PanelController.shared.show(.worldClock)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-switcher-rail-\(mode).png", window: PanelController.shared.panel)
                    PanelController.shared.hide()
                    ToolPrefs.shared.toolSwitcher = .colorTiles
                }
            }
            // A tile's name while hovered: the first, the last, and one between.
            if only == nil || only?.contains("switcher") == true {
                for (surface, name, width) in [(Surface.popover, "popover", CGFloat(440)), (.panel, "panel", PanelController.size.width)] {
                    let rows = ToolPrefs.shared.panelTools
                    for (place, tool) in [("first", rows.first), ("middle", rows[rows.count / 2]), ("last", rows.last)] {
                        guard let tool else { continue }
                        let host = NSHostingView(rootView: ToolTiles(tools: rows, current: .worldClock, surface: surface, hovered: .constant(tool)) { _ in }
                            .padding(.horizontal, Space.lg)
                            .padding(.bottom, Space.section)
                            .frame(width: width)
                            .background(.background)
                            .themed())
                        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: 200, y: 400), size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
                        window.contentView = host
                        window.orderFrontRegardless()
                        NSApp.appearance = NSAppearance(named: .darkAqua)
                        try? await Task.sleep(for: .seconds(0.5))
                        capture(to: "\(dir)/tile-label-\(name)-\(place).png", window: window)
                        window.orderOut(nil)
                    }
                }
            }
            // The banner and the tiles when time is up, without the chime.
            if only == nil || only?.contains("timer") == true {
                model.timerDone = 300
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    PanelController.shared.show(.timer)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-timer-ringing-\(mode).png", window: PanelController.shared.panel)
                    PanelController.shared.hide()
                    TimerAlert.show(length: 300)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/timer-alert-\(mode).png", window: TimerAlert.panel)
                    TimerAlert.hide()
                }
                model.timerDone = nil
            }
            // Pomodoro running and asking; Calendar before access; Now Playing with nothing on.
            if only == nil || only?.contains("newtools") == true {
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    PomodoroTool.shared.start()
                    PanelController.shared.show(.pomodoro)
                    try? await Task.sleep(for: .seconds(1.8))
                    capture(to: "\(dir)/panel-pomodoro-running-\(mode).png", window: PanelController.shared.panel)
                    PanelController.shared.hide()
                    PomodoroTool.shared.reset()
                    PomodoroAlert.show(ended: .focus, next: .shortBreak, length: 300)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/pomodoro-alert-\(mode).png", window: PomodoroAlert.panel)
                    PomodoroAlert.hide()
                    let breaks = BreakTool.shared
                    PanelController.shared.show(.breaks)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-breaks-off-\(mode).png", window: PanelController.shared.panel)
                    breaks.idleOverride = 0
                    breaks.pausesFor = []
                    breaks.isOn = true
                    for _ in 0..<300 { breaks.step() }
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-breaks-on-\(mode).png", window: PanelController.shared.panel)
                    breaks.pausesFor = [.chosenApp]
                    breaks.chosenApps = [NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""]
                    breaks.readSignalsNow()
                    breaks.step()
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-breaks-waiting-\(mode).png", window: PanelController.shared.panel)
                    PanelController.shared.hide()
                    BreakWarning.show()
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/breaks-warning-\(mode).png", window: BreakWarning.panel)
                    BreakWarning.hide()
                    breaks.startBreak()
                    try? await Task.sleep(for: .seconds(1.2))
                    if let screen = BreakScreen.windows.first { capture(to: "\(dir)/breaks-screen-\(mode).png", window: screen) }
                    breaks.plan.strictness = .relaxed
                    breaks.finishBreak()
                    breaks.startBreak()
                    breaks.startBreak()
                    try? await Task.sleep(for: .seconds(1.2))
                    if let screen = BreakScreen.windows.first { capture(to: "\(dir)/breaks-screen-skip-\(mode).png", window: screen) }
                    breaks.plan.strictness = .balanced
                    breaks.isOn = false
                    breaks.idleOverride = nil
                    CalendarTool.shared.usesSamples = false
                    CalendarTool.shared.access = .notAsked
                    PanelController.shared.show(.calendar)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-calendar-access-\(mode).png", window: PanelController.shared.panel)
                    CalendarTool.shared.usesSamples = true
                    CalendarTool.shared.access = .allowed
                    PanelController.shared.hide()
                    NowPlaying.shared.usesSample = false
                    PanelController.shared.show(.nowPlaying)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-nowPlaying-empty-\(mode).png", window: PanelController.shared.panel)
                    NowPlaying.shared.usesSample = true
                    PanelController.shared.hide()
                    NetworkSpeed.shared.speedTest = .running(since: .now.addingTimeInterval(-12))
                    PanelController.shared.show(.networkSpeed)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-networkSpeed-testing-\(mode).png", window: PanelController.shared.panel)
                    NetworkSpeed.shared.speedTest = .finished(NetworkSpeed.sampleResult, at: .now.addingTimeInterval(-120))
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-networkSpeed-result-\(mode).png", window: PanelController.shared.panel)
                    NetworkSpeed.shared.speedTest = .failed
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-networkSpeed-failed-\(mode).png", window: PanelController.shared.panel)
                    NetworkSpeed.shared.speedTest = .idle
                    PanelController.shared.hide()
                    model.newNote()
                    PanelController.shared.show(.quickNote)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/panel-quickNote-new-\(mode).png", window: PanelController.shared.panel)
                    model.writingNewNote = false
                    if let note = model.currentNote() {
                        model.deleteNote(note)
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/panel-quickNote-undo-\(mode).png", window: PanelController.shared.panel)
                        model.undoDeleteNote()
                    }
                    PanelController.shared.hide()
                    // The formatted sample note, with its cursor in the bulleted list, and the Aa menu.
                    model.arrangeNotes()
                    if let rich = model.allNotes().first(where: { $0.rich != nil }) { model.selectNote(rich) }
                    PanelController.shared.show(.quickNote)
                    try? await Task.sleep(for: .seconds(0.8))
                    if let view = model.noteTextView { view.setSelectedRange(NSRange(location: 12, length: 0)) }
                    try? await Task.sleep(for: .seconds(0.3))
                    capture(to: "\(dir)/panel-quickNote-formatted-\(mode).png", window: PanelController.shared.panel)
                    model.noteSearch = "wifi"
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/panel-quickNote-search-\(mode).png", window: PanelController.shared.panel)
                    model.noteSearch = "zzzz"
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/panel-quickNote-noresults-\(mode).png", window: PanelController.shared.panel)
                    model.noteSearch = ""
                    let menu = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 240, height: 420), styleMask: [.titled], backing: .buffered, defer: false)
                    menu.contentView = NSHostingView(rootView: NoteFormatMenu { _ in }.themed())
                    menu.setContentSize(menu.contentView?.fittingSize ?? menu.frame.size)
                    menu.orderFrontRegardless()
                    try? await Task.sleep(for: .seconds(0.5))
                    capture(to: "\(dir)/quickNote-format-\(mode).png", window: menu)
                    menu.orderOut(nil)
                    PanelController.shared.hide()
                }
            }
            // The menu bar popover's width, where the tool picker wraps onto two rows.
            if only == nil || only?.contains("popover") == true {
                let host = NSHostingView(rootView: ToolbeltView(surface: .popover)
                    .environment(model)
                    .modelContainer(model.container)
                    .themed())
                let window = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 440, height: 480), styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = host
                window.orderFrontRegardless()
                for (tool, mode) in [(Tool.knock, "light"), (.launcher, "dark"), (.worldClock, "light"), (.worldClock, "dark"), (.timer, "light"), (.timer, "dark"), (.pomodoro, "light"), (.pomodoro, "dark"), (.breaks, "light"), (.breaks, "dark"), (.calendar, "light"), (.calendar, "dark"), (.ethiopianCalendar, "light"), (.ethiopianCalendar, "dark"), (.nowPlaying, "light"), (.nowPlaying, "dark"), (.quickNote, "light"), (.quickNote, "dark"), (.networkSpeed, "light"), (.networkSpeed, "dark")] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    model.tool = tool
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/popover-\(tool.rawValue)-\(mode).png", window: window)
                }
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    model.tool = .info
                    for layout in InfoLayout.allCases {
                        MacInfo.shared.layout = layout
                        for tab in [InfoTab.battery, .network] {
                            if layout != .overview { MacInfo.shared.tab = tab }
                            try? await Task.sleep(for: .seconds(1.5))
                            capture(to: "\(dir)/popover-info-\(layout.rawValue)-\(tab.rawValue)-\(mode).png", window: window)
                        }
                    }
                    MacInfo.shared.layout = .overview
                    MacInfo.shared.open(.battery)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/popover-info-detail-\(mode).png", window: window)
                    _ = MacInfo.shared.closeDetail()
                    // Searching from the grid looks through every area.
                    let search = NSHostingView(rootView: InfoView(surface: .popover, query: "serial").environment(model).themed())
                    let results = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 440, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
                    results.contentView = search
                    results.orderFrontRegardless()
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/popover-info-search-\(mode).png", window: results)
                    results.orderOut(nil)
                }
                ToolPrefs.shared.toolSwitcher = .sideRail
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    model.tool = .worldClock
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/popover-rail-\(mode).png", window: window)
                }
                ToolPrefs.shared.toolSwitcher = .titleMenu
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/popover-titlemenu-\(mode).png", window: window)
                }
                ToolPrefs.shared.toolSwitcher = .colorTiles
                window.orderOut(nil)
            }
            // The Markup window, on a drawn sample image that is deleted afterwards.
            if only == nil || only?.contains("markup") == true {
                let url = CapturePrefs.folder.appendingPathComponent("markup-sample.png")
                let sample = NSImage(size: NSSize(width: 1200, height: 700), flipped: false) { rect in
                    NSColor.white.setFill(); rect.fill()
                    ("Quarterly numbers" as NSString).draw(at: NSPoint(x: 80, y: 520), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 64)])
                    ("Revenue up 12%, costs flat, account 4417-2210" as NSString).draw(at: NSPoint(x: 80, y: 400), withAttributes: [.font: NSFont.systemFont(ofSize: 40)])
                    return true
                }
                if let tiff = sample.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: url)
                    MarkupWindow.open(Capture(kind: .screenshot, url: url, width: 1200, height: 700), model: model)
                    try? await Task.sleep(for: .seconds(1))
                    for mode in ["light", "dark"] {
                        NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                        try? await Task.sleep(for: .seconds(0.6))
                        capture(to: "\(dir)/markup-\(mode).png", window: NSApp.keyWindow ?? NSApp.windows.first { $0.title.hasPrefix("Markup") })
                    }
                    NSApp.windows.filter { $0.title.hasPrefix("Markup") }.forEach { $0.close() }
                    try? FileManager.default.removeItem(at: url)
                }
            }
            if only == nil || only?.contains("settings") == true {
                SettingsWindow.shared.show(model: model)
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsPage.allCases {
                        model.settingsPage = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: SettingsWindow.shared.window)
                    }
                    // Breaks is longer than the window: its middle and bottom too.
                    model.settingsPage = .breaks
                    try? await Task.sleep(for: .seconds(0.8))
                    if let scroll = Self.scrollViews(in: SettingsWindow.shared.window?.contentView)
                        .max(by: { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }) {
                        for (part, fraction) in [("middle", 0.5), ("bottom", 1.0)] {
                            let room = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
                            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(room, 0) * fraction))
                            scroll.reflectScrolledClipView(scroll.contentView)
                            try? await Task.sleep(for: .seconds(0.6))
                            capture(to: "\(dir)/settings-breaks-\(part)-\(mode).png", window: SettingsWindow.shared.window)
                        }
                    }
                }
            }
            print("SNAPSHOT done \(dir)")
            NSApp.terminate(nil)
        }
    }

    /// Captures the part of the screen a menu bar icon sits on. Asking for its
    /// window by number gives nothing, so this takes the area instead.
    private static func captureScreen(to path: String, around window: NSWindow?) {
        guard let frame = window?.frame, let height = NSScreen.screens.first?.frame.height else { return }
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // screencapture counts from the top of the screen.
        shot.arguments = ["-x", "-R", "\(Int(frame.minX)),\(Int(height - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))", path]
        try? shot.run()
        shot.waitUntilExit()
        print("SNAPSHOT \(path)")
    }

    /// Captures the real window with screencapture, so glass and materials
    /// look exactly as on screen. That needs Screen Recording permission for
    /// the app that started this one (your terminal, or Claude). Without it,
    /// falls back to drawing the view hierarchy, which leaves glass blank.
    private static func scrollViews(in view: NSView?) -> [NSScrollView] {
        guard let view else { return [] }
        return (view as? NSScrollView).map { [$0] } ?? [] + view.subviews.flatMap { scrollViews(in: $0) }
    }

    private static func capture(to path: String, window: NSWindow?) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window else {
            print("SNAPSHOT no window")
            return
        }
        // Active, like a window someone is using: real accent colors and focus rings.
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKey()
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        // Draw the current state first; a cached layer can still hold the last page.
        view.appearance = NSApp.appearance
        view.layoutSubtreeIfNeeded()
        view.display()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, glass is blank)")
        }
    }
}
