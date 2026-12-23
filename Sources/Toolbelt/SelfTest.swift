import AppKit
import SwiftUI
import AVFoundation
import IOKit.ps
import CoreImage
import ScreenCaptureKit
import SwiftData
import ToolbeltKit

/// Self-test for agents: runs the app's real functions on a test store,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   APP_STORE=/tmp/Toolbelt-self.store ~/Applications/Toolbelt.app/Contents/MacOS/Toolbelt --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
/// It never touches the real clipboard.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            let context = model.container.mainContext
            func clips() -> [ClipItem] {
                (try? context.fetch(FetchDescriptor<ClipItem>(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]))) ?? []
            }

            // S-002 record copies
            let before = clips().count
            model.record(kind: .text, text: "hello", fingerprint: "t:hello", source: "com.apple.Notes")
            try? await Task.sleep(for: .milliseconds(10))
            model.record(kind: .link, text: "https://apple.com", fingerprint: "t:https://apple.com", source: nil)
            check("copies are saved", clips().count == before + 2)
            check("newest clip is first", clips().first?.text == "https://apple.com")
            try? await Task.sleep(for: .milliseconds(10))
            model.record(kind: .text, text: "hello", fingerprint: "t:hello", source: "com.apple.Notes")
            check("a repeat copy moves the clip up instead of adding one", clips().count == before + 2 && clips().first?.text == "hello")
            check("the source app is stored", clips().first?.sourceBundleID == "com.apple.Notes")

            // S-013 pin, S-018 history limit
            if let first = clips().first { model.togglePin(first) }
            for i in 0..<(ClipRules.historyLimit + 5) {
                model.record(kind: .text, text: "clip \(i)", fingerprint: "t:clip \(i)", source: nil)
            }
            let all = clips()
            check("history keeps \(ClipRules.historyLimit) unpinned clips", all.filter { !$0.isPinned }.count == ClipRules.historyLimit,
                  "\(all.filter { !$0.isPinned }.count)")
            check("pinned clips survive pruning", all.contains { $0.text == "hello" && $0.isPinned })

            // S-014 delete
            if let victim = clips().first(where: { !$0.isPinned }) {
                let id = victim.uuid
                model.delete(victim)
                check("deleting a clip removes it", !clips().contains { $0.uuid == id })
            }

            // S-006, S-007, S-008 launcher
            let scanned = AppIndex.scan()
            check("the app index finds Safari", scanned.contains { $0.name == "Safari" }, "\(scanned.count) apps")
            model.recordLaunch(path: "/Applications/Safari.app")
            model.recordLaunch(path: "/Applications/Safari.app")
            let launch = try? context.fetch(FetchDescriptor<AppLaunch>()).first { $0.path == "/Applications/Safari.app" }
            check("opening an app counts the launch", launch?.count == 2)
            let ranked = LauncherRanking.rank(scanned.map { LaunchCandidate(name: $0.name, path: $0.path,
                                                                             launchCount: $0.name == "Safari" ? 2 : 0) }, query: "")
            check("Frequent lists opened apps", ranked.first?.name == "Safari")
            // S-095 typos
            let typo = LauncherRanking.rank(scanned.map { LaunchCandidate(name: $0.name, path: $0.path) }, query: "safsri")
            check("a typo still finds Safari", typo.first?.name == "Safari", typo.prefix(3).map(\.name).joined(separator: ", "))

            // S-027 pinned apps
            let finder = "/System/Library/CoreServices/Finder.app", notes = "/System/Applications/Notes.app"
            model.pinApps(paths: [finder, notes])
            check("Add… pins apps in order", model.pinnedApps().map(\.path) == [finder, notes])
            model.movePinned(path: notes, by: -1)
            check("Move Left reorders pinned apps", model.pinnedApps().map(\.path) == [notes, finder])
            model.togglePin(appPath: notes)
            check("Unpin removes the app from the grid", model.pinnedApps().map(\.path) == [finder])
            model.togglePin(appPath: notes)
            check("pinning again adds it at the end", model.pinnedApps().map(\.path) == [finder, notes])

            // S-032, S-034 tool switches and panel order
            let prefs = ToolPrefs.shared
            check("the tool switcher starts as color tiles", prefs.toolSwitcher == .colorTiles)
            check("every tool starts on and in the panel", prefs.panelTools == Tool.allCases)
            prefs.move(.clipboard, by: -1)
            check("Move Up reorders the panel", prefs.panelTools.first == .clipboard)
            prefs.enabled.remove(.clipboard)
            check("a tool that is off leaves the panel", !prefs.panelTools.contains(.clipboard))
            prefs.enabled.insert(.clipboard)
            prefs.ownIcon.insert(.launcher)
            StatusItems.shared?.apply(prefs)
            check("Show in the menu bar adds the tool's own icon", StatusItems.shared?.tools[.launcher] != nil)
            prefs.ownIcon.remove(.launcher)
            StatusItems.shared?.apply(prefs)
            check("turning it off removes the icon", StatusItems.shared?.tools[.launcher] == nil)
            prefs.move(.clipboard, by: 1)

            check("tools from a newer version start on",
                  ToolPrefs.newTools(savedOrder: [.launcher, .clipboard]) == Array(Tool.allCases.dropFirst(2)))

            // S-015 clear history
            model.clearHistory()
            check("Clear History keeps only pinned clips", clips().allSatisfy(\.isPinned) && !clips().isEmpty)

            // S-040, S-050 capture, only when this run may record the screen
            if CGPreflightScreenCaptureAccess(), let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
               let display = content.displays.first {
                let shot = await SelectionOverlay.captureDisplay(display, content: content)
                check("a screen capture is at Retina size", shot.map { $0.image.width == Int(CGFloat(display.width) * $0.scale) } ?? false,
                      shot.map { "\($0.image.width) px for \(display.width) pt" } ?? "no image")
                if let shot {
                    let area = shot.image.cropping(to: CGRect(x: 0, y: 0, width: 200, height: 100))
                    if let area { CaptureController.shared.save(area) }
                    let saved = (try? context.fetch(FetchDescriptor<Capture>()))?.first { $0.kind == .screenshot }
                    check("a screenshot is saved as a file", saved?.exists == true && saved?.pixelWidth == 200, saved?.path ?? "none")
                    CapturePreview.shared.hide()
                }
                await Recorder.shared.begin(.screen(display))
                check("recording starts", Recorder.shared.isRecording && model.isRecording)
                try? await Task.sleep(for: .seconds(2))
                Recorder.shared.stop()
                check("Record/Stop follows the recorder", !model.isRecording)
                for _ in 0..<20 where ((try? context.fetch(FetchDescriptor<Capture>()))?.contains { $0.kind == .recording } ?? false) == false {
                    try? await Task.sleep(for: .milliseconds(250))
                }
                let movie = (try? context.fetch(FetchDescriptor<Capture>()))?.first { $0.kind == .recording }
                var seconds: Double?
                if let movie { seconds = try? await AVURLAsset(url: movie.url).load(.duration).seconds }
                check("a recording is saved as a playable movie", (seconds ?? 0) > 1, movie.map { "\($0.path) \(seconds ?? 0) s" } ?? "none")
                CapturePreview.shared.hide()
                // The captures show whatever was on screen; never leave them on disk.
                try? FileManager.default.removeItem(at: CapturePrefs.folder)
            } else {
                print("SKIP capture checks: this run may not record the screen")
            }

            // S-019 shortcuts
            let store = ShortcutStore.shared
            check("shortcuts start at their defaults", store.combo(for: .shotArea)?.label == "⌃⇧4")
            store.set(KeyCombo(keyCode: 49, modifiers: KeyCombo.option), for: .clipboard)
            check("a changed shortcut is used", store.combo(for: .clipboard)?.label == "⌥Space")
            check("two tools on one shortcut are flagged", store.conflict(for: .clipboard) == .launcher)
            store.set(nil, for: .clipboard)
            check("Delete clears a shortcut", store.combo(for: .clipboard) == nil)
            store.reset(.clipboard)
            check("Reset brings the default back", store.combo(for: .clipboard)?.label == "⇧⌘V")

            // S-073 snippets
            let address = model.addSnippet(title: "Home address", text: "1 Main St", keyword: ";addr")
            model.addSnippet(title: "Reply", text: "Thanks, I'll check the address", keyword: "")
            let saved = (try? context.fetch(FetchDescriptor<Snippet>())) ?? []
            check("a keyword finds its snippet first", model.searchSnippets(saved, query: ";addr").first?.uuid == address.uuid)
            check("search also looks in the text", model.searchSnippets(saved, query: "check the").count == 1)
            model.deleteSnippet(address)
            check("deleting a snippet removes it", ((try? context.fetch(FetchDescriptor<Snippet>())) ?? []).count == saved.count - 1)

            // S-074 markup: marks land in the saved pixels, at full size
            let blank = Self.render(text: " ")
            let marked = MarkPainter.render(blank, marks: [.redact(CGRect(x: 10, y: 10, width: 50, height: 50))]) // grid: ok test pixels, not layout
            check("markup keeps the image's pixel size", marked?.width == blank.width && marked?.height == blank.height,
                  "\(marked?.width ?? 0)×\(marked?.height ?? 0) for \(blank.width)×\(blank.height)")
            if let marked, let data = marked.dataProvider?.data, let bytes = CFDataGetBytePtr(data) {
                let offset = 30 * marked.bytesPerRow + 30 * (marked.bitsPerPixel / 8)
                check("a redaction turns its pixels black", bytes[offset] < 20 && bytes[offset + 1] < 20 && bytes[offset + 2] < 20)
            }

            // S-083 world clock: the real menu bar icon follows the chosen city
            let clock = WorldClock.shared
            let newYork = WorldClockRules.city(named: "New York")!, tokyo = WorldClockRules.city(named: "Tokyo")!
            clock.add(newYork)
            check("the first city goes in the menu bar", clock.menuBarCity == newYork)
            check("the menu bar shows its flag and time", StatusItems.shared?.mainTitle.contains("🇺🇸") == true && StatusItems.shared?.mainTitle.contains(":") == true,
                  StatusItems.shared?.mainTitle ?? "no icon")
            for style in WorldClockMenuStyle.allCases {
                clock.menuBarStyle = style
                check("the menu bar follows the style \(style.title)", StatusItems.shared?.mainTitle.contains(style.text(newYork, at: .now)) == true,
                      StatusItems.shared?.mainTitle ?? "no icon")
            }
            clock.menuBarStyle = .cityAndTime
            clock.add(tokyo)
            check("another city leaves the menu bar alone", clock.menuBarCity == newYork && clock.cities.count == 2)
            clock.toggleMenuBar(tokyo)
            check("choosing a city switches the menu bar", StatusItems.shared?.mainTitle.contains("Tokyo") == true)
            clock.move(tokyo, onto: newYork)
            check("dragging a city puts it in that place", clock.cities == [tokyo, newYork])
            clock.move(tokyo, by: 1)
            check("Move Down moves a city", clock.cities == [newYork, tokyo])
            check("Move Down stops at the end", !clock.move(tokyo, by: 1))
            let menuBefore = StatusItems.shared?.mainTitle
            clock.nudge(4)
            check("the arrow keys move the slider an hour in four steps", clock.travel == 3600)
            StatusItems.shared?.refreshIcons()
            check("the slider leaves the menu bar at the real time", StatusItems.shared?.mainTitle == menuBefore)
            clock.nudge(1000)
            check("the slider stops at a day from now", clock.travel == WorldClockRules.travelReach)
            clock.travel = 0
            clock.menuBarStyle = .flagAndTime
            // The knob points at the same place on the band as the time it means.
            let bandCell = DayBandSliderCell()
            let bandSlider = NSSlider(frame: CGRect(x: 0, y: 0, width: 600, height: 24)) // grid: ok test frame, not layout
            bandSlider.cell = bandCell
            bandSlider.minValue = -WorldClockRules.travelReach
            bandSlider.maxValue = WorldClockRules.travelReach
            for (name, value, expected) in [("start", bandSlider.minValue, bandCell.knobTravel.lowerBound),
                                            ("middle", 0, (bandCell.knobTravel.lowerBound + bandCell.knobTravel.upperBound) / 2),
                                            ("end", bandSlider.maxValue, bandCell.knobTravel.upperBound)] {
                bandSlider.doubleValue = value
                let center = bandCell.knobRect(flipped: false).midX
                check("the knob lines up with the band at the \(name)", abs(center - expected) < 1, "knob \(center), band \(expected)")
            }
            ToolPrefs.shared.enabled.remove(.worldClock)
            StatusItems.shared?.apply(ToolPrefs.shared)
            check("turning World Clock off clears the menu bar", StatusItems.shared?.mainTitle == "")
            ToolPrefs.shared.enabled.insert(.worldClock)
            clock.remove(tokyo)
            check("removing the city clears the menu bar", clock.menuBarCity == nil && StatusItems.shared?.mainTitle == "")

            // S-099 a note on each city, and the zone's common name
            for city in clock.cities { clock.remove(city) }
            clock.add(newYork)
            clock.add(tokyo)
            PanelController.shared.show(.worldClock)
            try? await Task.sleep(for: .seconds(0.5))
            @MainActor func key(_ text: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) async {
                if !PanelController.shared.panel.isKeyWindow {
                    PanelController.shared.show(.worldClock)
                    try? await Task.sleep(for: .seconds(0.3))
                }
                guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: PanelController.shared.panel.windowNumber, context: nil,
                                                   characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { return }
                NSApp.postEvent(event, atStart: false)
                try? await Task.sleep(for: .milliseconds(150))
            }
            await key("e", 14, .command)
            check("⌘E opens the note field on the chosen city", clock.editingNote == newYork)
            try? await Task.sleep(for: .seconds(0.3))
            for character in "Sara" { await key(String(character), 0) }
            await key("\r", 36)
            check("↩ keeps the note", clock.note(for: newYork) == "Sara" && clock.editingNote == nil, clock.note(for: newYork) ?? "none")
            check("the note doesn't add a city or change the menu bar", clock.cities == [newYork, tokyo] && clock.menuBarCity == newYork,
                  "\(clock.cities.map(\.name)) menu bar: \(clock.menuBarCity?.name ?? "none")")
            await key("e", 14, .command)
            try? await Task.sleep(for: .seconds(0.3))
            for character in "xyz" { await key(String(character), 0) }
            await key("\u{1B}", 53)
            check("esc leaves the note as it was and keeps the panel open", clock.note(for: newYork) == "Sara" && clock.editingNote == nil
                  && PanelController.shared.isVisible)
            // Add Note… from the right-click menu: the field opens without a key press first.
            clock.startNote(for: tokyo)
            try? await Task.sleep(for: .seconds(0.5))
            let noteEditor = PanelController.shared.panel.firstResponder as? NSTextView
            check("Add Note… puts the cursor in the note field", noteEditor != nil && clock.editingNote == tokyo,
                  String(describing: PanelController.shared.panel.firstResponder))
            await key("k", 0)
            check("typing after Add Note… goes into the note", clock.noteDraft == "k", "draft: \(clock.noteDraft)")
            clock.cancelNote()

            // Real mouse clicks, as after right-click > Add Note…: the field must take a click.
            @MainActor func textFields(in view: NSView) -> [NSTextField] {
                (view as? NSTextField).map { [$0] } ?? [] + view.subviews.flatMap { textFields(in: $0) }
            }
            @MainActor func click(at point: NSPoint, in window: NSWindow) async {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                    NSApp.postEvent(event, atStart: false)
                    try? await Task.sleep(for: .milliseconds(60))
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            let panel = PanelController.shared.panel!
            clock.startNote(for: tokyo)
            try? await Task.sleep(for: .seconds(0.4))
            panel.makeFirstResponder(nil) // the cursor went elsewhere, as when the menu closes
            let fields = panel.contentView.map(textFields) ?? []
            let noteField = fields.first { $0.placeholderString?.hasPrefix("Note for Tokyo") == true }
            if let noteField {
                let frame = noteField.convert(noteField.bounds, to: nil)
                await click(at: NSPoint(x: frame.minX + 20, y: frame.midY), in: panel)
                check("a click in the note field puts the cursor there", clock.editingNote == tokyo
                      && panel.firstResponder is NSTextView,
                      "editing \(clock.editingNote?.name ?? "nil"), responder \(String(describing: panel.firstResponder))")
                await key("q", 0)
                check("typing after the click goes into the note", clock.noteDraft == "q", "draft: \(clock.noteDraft)")
            } else {
                check("a click in the note field puts the cursor there", false,
                      "no note field: \(fields.map { $0.placeholderString ?? "-" })")
            }
            clock.cancelNote()
            clock.setNote("Kenji", for: tokyo)

            // Settings > World Clock lists the cities, each with its note to edit in place.
            model.settingsPage = .worldClock
            SettingsWindow.shared.show(model: model)
            try? await Task.sleep(for: .seconds(0.8))
            if let settings = SettingsWindow.shared.window {
                let settingsFields = settings.contentView.map(textFields) ?? []
                let tokyoField = settingsFields.first { $0.stringValue == "Kenji" }
                check("Settings lists each city with its note", tokyoField != nil,
                      "\(settingsFields.map { $0.stringValue.isEmpty ? ($0.placeholderString ?? "-") : $0.stringValue })")
                if let tokyoField {
                    let frame = tokyoField.convert(tokyoField.bounds, to: nil)
                    settings.makeKeyAndOrderFront(nil)
                    await click(at: NSPoint(x: frame.maxX - 6, y: frame.midY), in: settings)
                    check("a click in Settings puts the cursor in the note", settings.firstResponder is NSTextView,
                          String(describing: settings.firstResponder))
                    for character in " Sato" {
                        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: settings.windowNumber, context: nil, characters: String(character),
                                                           charactersIgnoringModifiers: String(character), isARepeat: false, keyCode: character == " " ? 49 : 0) else { continue }
                        NSApp.postEvent(event, atStart: false)
                        try? await Task.sleep(for: .milliseconds(80))
                    }
                    if let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: settings.windowNumber, context: nil, characters: "\r",
                                                    charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
                        NSApp.postEvent(enter, atStart: false)
                    }
                    try? await Task.sleep(for: .seconds(0.3))
                    check("a note edited in Settings is saved", clock.note(for: tokyo) == "Kenji Sato", clock.note(for: tokyo) ?? "none")
                }
                settings.close()
            }
            model.settingsPage = .settings
            PanelController.shared.show(.worldClock)
            try? await Task.sleep(for: .seconds(0.3))
            let found = WorldClock.shared.cities.filter { WorldClockRules.matches("kenji", city: $0, note: clock.note(for: $0)) }
            check("search finds a city by its note", found == [tokyo])
            clock.setNote("   ", for: tokyo)
            check("an empty note is removed", clock.note(for: tokyo) == nil)
            check("New York shows EST or EDT", ["EST", "EDT"].contains(WorldClockRules.abbreviation(newYork.timeZone, at: .now) ?? ""))
            check("Addis Ababa shows EAT", WorldClockRules.zoneTag(TimeZone(identifier: "Africa/Addis_Ababa")!, at: .now) == "EAT · UTC+3")
            clock.remove(newYork)
            clock.add(newYork)
            check("removing a city removes its note", clock.note(for: newYork) == nil)
            clock.remove(newYork)
            clock.remove(tokyo)
            PanelController.shared.hide()
            clock.remove(newYork)

            // S-100 a tool's shortcut opens it alone, and the back arrow leads to every tool
            check("tool icons start quiet", ToolPrefs.shared.toolColors == .quiet)
            PanelController.shared.toggle(.clipboard)
            try? await Task.sleep(for: .seconds(0.4))
            check("the Clipboard shortcut opens Clipboard alone", model.tool == .clipboard && model.panelSolo)
            await key("[", 33, .command)
            try? await Task.sleep(for: .seconds(0.3))
            check("⌘[ goes back to every tool, on the Launcher", model.tool == .launcher && !model.panelSolo)
            PanelController.shared.hide()
            PanelController.shared.toggle(.launcher)
            check("the Launcher shortcut keeps the tool switcher", model.tool == .launcher && !model.panelSolo)
            PanelController.shared.toggle(.launcher)
            check("the same shortcut again closes the panel", !PanelController.shared.isVisible)

            // S-061 Keep Awake
            KeepAwake.shared.start(for: 60)
            check("Keep Awake holds a power assertion", KeepAwake.shared.isOn && model.awakeUntil != nil)
            KeepAwake.shared.stop()
            check("Turn Off releases it", !KeepAwake.shared.isOn && model.awakeUntil == nil)

            // S-070 timer
            TimerTool.shared.start(2)
            check("a timer counts down", TimerTool.shared.isRunning && TimerTool.shared.remaining > 1)
            TimerTool.shared.pause()
            let paused = TimerTool.shared.remaining
            try? await Task.sleep(for: .seconds(1.2))
            check("a paused timer holds its time", TimerTool.shared.remaining == paused)
            TimerTool.shared.add(60)
            check("+1 min adds a minute", TimerTool.shared.remaining == paused + 60)
            TimerTool.shared.stop()
            TimerTool.shared.start(1)
            try? await Task.sleep(for: .seconds(2.5))
            check("a timer ends by itself", !TimerTool.shared.isRunning)
            check("time up chimes and shows a banner", TimerTool.shared.isRinging && TimerTool.shared.isChiming && TimerAlert.panel?.isVisible == true)
            check("the menu bar says time is up", TimerTool.shared.menuBarText == "Time’s up")
            TimerTool.shared.add(60)
            check("+1 min after time up counts down again", !TimerTool.shared.isRinging && TimerTool.shared.isRunning && TimerTool.shared.remaining > 55)
            check("counting down again closes the banner", TimerAlert.panel == nil && !TimerTool.shared.isChiming)
            TimerTool.shared.start(1)
            try? await Task.sleep(for: .seconds(2.5))
            // On a busy Mac the timer can end late. Click once the banner has settled, as a person would.
            for _ in 0..<40 where TimerAlert.panel == nil { try? await Task.sleep(for: .seconds(0.1)) }
            try? await Task.sleep(for: .seconds(0.5))
            check("the banner leaves the keyboard with the other app", TimerAlert.panel?.isKeyWindow == false)
            // A real click on Done, sent to the window while it doesn't have focus.
            if let panel = TimerAlert.panel {
                let spot = NSPoint(x: panel.frame.width - 36, y: panel.frame.height / 2)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let click = NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        panel.sendEvent(click)
                    }
                    try? await Task.sleep(for: .seconds(0.2))
                }
            }
            for _ in 0..<20 where TimerTool.shared.isRinging { try? await Task.sleep(for: .seconds(0.1)) }
            check("Done works on the first click", !TimerTool.shared.isRinging)
            TimerTool.shared.dismiss()
            check("Done stops the chime and the banner", !TimerTool.shared.isRinging && !TimerTool.shared.isChiming && TimerAlert.panel == nil)
            check("nothing shows in the menu bar afterwards", TimerTool.shared.menuBarText == nil)

            // S-071 sound output, read only: never switches this Mac's sound
            let outputs = AudioOutput.devices()
            check("sound output devices are listed", !outputs.isEmpty, "\(outputs.map(\.name))")
            check("the current output is one of them", outputs.contains { $0.id == AudioOutput.current })

            // S-077 scrolling capture: frames of a drawn page join back into the page
            let page = Self.noisePage(width: 300, height: 1200)
            let frameHeight = 500
            let scroll = ScrollSession(frameHeight: frameHeight)
            var steps: [ScrollStitcher.Step] = []
            for y in [0, 0, 180, 400, 400, 700] {
                if let frame = page.cropping(to: CGRect(x: 0, y: y, width: 300, height: frameHeight)) { steps.append(await scroll.add(frame).step) }
            }
            check("scrolling frames are matched by how far they moved",
                  steps == [.first, .same, .moved(by: 180, keep: 320..<500), .moved(by: 220, keep: 280..<500), .same, .moved(by: 300, keep: 200..<500)],
                  "\(steps)")
            let joined = await scroll.compose()
            let expected = page.cropping(to: CGRect(x: 0, y: 0, width: 300, height: 1200))!
            let difference = joined.map { image in
                zip(ScrollSession.signature(image), ScrollSession.signature(expected)).map { ScrollStitcher.difference($0, $1) }.max() ?? 999
            } ?? 999
            check("the joined image is the whole page, top first", joined?.height == 1200 && difference < 300,
                  "\(joined?.width ?? 0)×\(joined?.height ?? 0), worst row \(difference)")

            // S-079 camera: listing cameras is safe; test runs never turn one on
            let camera = Camera.shared
            camera.refreshDevices()
            let viewer = UUID()
            camera.show(viewer, true)
            check("test runs never turn the camera on", camera.isSimulated && camera.state == .off)
            camera.show(viewer, false)
            check("the picked camera is one of those found", camera.deviceID == nil || camera.devices.contains { $0.id == camera.deviceID },
                  camera.devices.map(\.name).joined(separator: ", "))
            let wide = CGContext(data: nil, width: 4, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
            wide.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            wide.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            let flipped = wide.makeImage().flatMap(Camera.flipped)
            check("a mirrored photo is flipped left to right", flipped.map { Self.isRed($0, x: 3) && !Self.isRed($0, x: 0) } ?? false)

            // S-080 volume mixer: reads apps and the output; test runs never change any sound
            let mixer = VolumeMixer.shared
            mixer.refresh()
            check("the output volume reads between 0 and 1", mixer.outputVolume.map { (0...1).contains($0) } ?? true,
                  "\(mixer.outputName) \(mixer.outputVolume.map(MixerRules.percent) ?? "no volume")")
            check("apps playing sound are real apps, Toolbelt left out", mixer.apps.allSatisfy { $0.path?.hasSuffix(".app") == true && $0.id != Bundle.main.bundleIdentifier },
                  mixer.apps.map { "\($0.name)\($0.isPlaying ? " playing" : "")" }.joined(separator: ", "))
            let fake = VolumeMixer.App(id: "com.example.loud", name: "Loud", path: nil, processes: [], isPlaying: true)
            mixer.setLevel(0.3, for: fake)
            mixer.toggleMute(fake)
            check("test runs never reroute an app's sound", mixer.isSimulated && mixer.tapCount == 0 && mixer.isMuted(fake))
            mixer.reset(fake)
            check("Reset brings an app back to full volume", mixer.level(fake) == 1 && !mixer.isMuted(fake))

            // S-081 knock: the motion sensor opens and reads at full speed (motion only, nothing is run)
            if KnockSensor.isPresent {
                let sensor = KnockSensor(sensitivity: 0.6) { _ in }
                let opened = sensor.begin()
                try? await Task.sleep(for: .seconds(1.5))
                let reading = sensor.take()
                sensor.end()
                check("the motion sensor opens", opened)
                check("the motion sensor reads about 800 times a second", reading.rate > 400, "\(Int(reading.rate)) Hz, movement \(String(format: "%.4f", reading.level)) g")
            } else {
                print("SKIP knock: this Mac has no motion sensor")
            }
            check("test runs never listen for knocks", Knock.shared.isSimulated && Knock.shared.state == .off)
            check("this Mac's Knock status matches its sensor", Tool.knock.support.isUnavailable == !KnockSensor.isPresent)
            check("every tool says what it needs", Tool.allCases.allSatisfy { !CompatibilityRules.requirement(forTool: $0.rawValue).isEmpty })
            let version = AppUpdater.shared.versionText
            check("the version reads from the app", version.hasPrefix("0.") && !version.contains("?"))
            check("the update feed and key are in the app", Bundle.main.infoDictionary?["SUPublicEDKey"] != nil
                  && (Bundle.main.infoDictionary?["SUFeedURL"] as? String)?.hasPrefix("https://") == true)
            let knownActions = Set(KnockAction.allCases.map(\.rawValue))
            check("every preset and suggested rule uses real actions",
                  KnockPreset.all.allSatisfy { ($0.left + $0.right).allSatisfy(knownActions.contains) }
                      && KnockAppRule.suggested.allSatisfy { $0.rule.slots.values.allSatisfy(knownActions.contains) })
            let knock = Knock.shared
            knock.layout = .sides
            knock.apply(KnockPreset.all[1])
            let cursor = KnockAppRule.suggested[0].rule
            knock.addRule(cursor)
            let leftOne = KnockSlot(count: 1, side: .left), rightOne = KnockSlot(count: 1, side: .right)
            check("an app rule wins over the everywhere knock, only where it sets one",
                  knock.action(for: leftOne, rule: cursor) == .accept && knock.action(for: rightOne, rule: cursor) == .copy && knock.currentPreset?.id == "coding")
            knock.removeRule(cursor)
            knock.layout = .anywhere

            // S-078 Info: every tab reads, offline (no public IP lookup)
            let offline = InfoReader.Options(locationAllowed: false, lookUpPublicIP: false)
            func rows(_ tab: InfoTab) async -> [InfoRow] { await InfoReader.read(tab, options: offline).flatMap(\.rows) }
            let battery = await rows(.battery)
            let hasBattery = IOPSCopyPowerSourcesList(IOPSCopyPowerSourcesInfo().takeRetainedValue()).takeRetainedValue() as? [Any] ?? []
            check("Battery shows charge, cycles and condition",
                  hasBattery.isEmpty || (battery.contains { $0.label == "Cycle count" } && battery.contains { $0.label == "Condition" } && battery.contains { $0.label == "Charge" }),
                  battery.prefix(4).map { "\($0.label)=\($0.value)" }.joined(separator: ", "))
            let hardware = await rows(.hardware)
            check("Hardware names the chip and macOS build", hardware.contains { $0.label == "Chip" && $0.value == InfoReader.sysctlString("machdep.cpu.brand_string") }
                  && hardware.contains { $0.label == "Build" && $0.value == InfoReader.sysctlString("kern.osversion") })
            check("serial numbers are hidden until shown", hardware.filter { $0.label == "Serial number" }.allSatisfy(\.secret))
            let storage = await InfoReader.read(.storage, options: offline)
            check("Storage lists the startup volume and its disk", storage.contains { $0.rows.contains { $0.label == "FileVault" } }
                  && storage.contains { $0.rows.contains { $0.label == "Health" } }, storage.map(\.title).joined(separator: ", "))
            let network = await rows(.network)
            check("Network shows DNS and the public IP only when asked", network.contains { $0.label == "DNS servers" } && !network.contains { $0.label == "Public IP" })
            let started = Date.now
            let developer = await rows(.developer)
            check("Developer finds installed tools with versions", developer.contains { $0.label == "Git" && $0.value.first?.isNumber == true },
                  "\(developer.count) in \(String(format: "%.1f", Date.now.timeIntervalSince(started))) s: " + developer.prefix(6).map { "\($0.label) \($0.value)" }.joined(separator: ", "))

            // S-087 Info layouts: Overview Grid first, and no public IP lookup for the cards
            let info = MacInfo.shared
            info.mayLookUpPublicIP = false
            check("Info starts as the Overview Grid", info.layout == .overview && info.showsGrid)
            info.tab = .network
            check("the grid never asks for the public IP, even on the Network card", !info.wantsPublicIP)
            info.open(.network)
            check("opening the Network card asks for the public IP", info.wantsPublicIP && !info.showsGrid)
            check("Escape goes back to the grid, then has nothing left to close", info.closeDetail() && info.showsGrid && !info.closeDetail())
            info.open(.storage)
            info.opened()
            check("opening Info again starts on the grid and Battery", info.showsGrid && info.tab == .battery)
            info.layout = .gauges
            info.tab = .network
            check("Gauge Cards ask for the public IP when Network is the tab", info.wantsPublicIP)
            info.tab = .battery
            info.layout = .overview
            let sampleBattery = [InfoSection(title: "Now", rows: [InfoRow(label: "Charge", value: "80%", fraction: 0.8), InfoRow(label: "Status", value: "Not charging (on power)"), InfoRow(label: "Low Power Mode", value: "Off")]),
                                 InfoSection(title: "Health", rows: [InfoRow(label: "Condition", value: "Normal"), InfoRow(label: "Cycle count", value: "6")])]
            let batteryCard = InfoSummary.make(.battery, sections: sampleBattery)
            check("the Battery card reads charge and status", batteryCard?.stat == "80%" && batteryCard?.caption == "Not charging" && batteryCard?.subtitle == "On power · Low Power Mode off",
                  batteryCard?.subtitle ?? "none")
            let storageCard = InfoSummary.make(.storage, sections: [InfoSection(title: "Macintosh HD", rows: [InfoRow(label: "Used", value: "578 GB of 1 TB", fraction: 0.58), InfoRow(label: "Available", value: "422 GB")])])
            check("the Storage card reads what's free", storageCard?.stat == "422 GB" && storageCard?.caption == "free of 1 TB" && storageCard?.fraction == 0.58)
            let largeDisk = InfoSummary.make(.storage, sections: [InfoSection(title: "Macintosh HD", rows: [InfoRow(label: "Used", value: "339 GB of 994.61 GB"), InfoRow(label: "Available", value: "655.69 GB")])])
            check("cards round long sizes to fit", largeDisk?.stat == "656 GB" && largeDisk?.caption == "free of 995 GB")
            let offlineCard = InfoSummary.make(.network, sections: [InfoSection(title: "Internet", rows: [InfoRow(label: "Status", value: "Not connected")])])
            check("the Network card says when it's offline", offlineCard?.stat == "Offline" && offlineCard?.headline == "Not connected")
            check("a tab with no rows has no card values", InfoSummary.make(.battery, sections: []) == nil)
            let hardwareCard = InfoSummary.make(.hardware, sections: await InfoReader.read(.hardware, options: offline))
            check("the real Hardware card names the chip and four values", hardwareCard?.stat.isEmpty == false && hardwareCard?.highlights.count == 4, hardwareCard?.stat ?? "none")
            let networkCard = InfoSummary.make(.network, sections: await InfoReader.read(.network, options: offline))
            check("secret rows stay secret on cards", networkCard?.highlights.filter { $0.label == "Public IP" }.allSatisfy(\.secret) == true)
            let devSections = await InfoReader.read(.developer, options: offline)
            let toolRows = devSections.filter { DevTool.Group(rawValue: $0.title) != nil }.flatMap(\.rows).map(\.label)
            check("each developer tool shows once, in its own group", Set(toolRows).count == toolRows.count, toolRows.joined(separator: ", "))
            let devCard = InfoSummary.make(.developer, sections: devSections)
            check("the Developer card counts only its tools", devCard?.stat == "\(toolRows.count) tool\(toolRows.count == 1 ? "" : "s")", devCard?.stat ?? "none")
            let unnamed = InfoSummary.make(.hardware, sections: [InfoSection(title: "macOS", rows: [InfoRow(label: "Name", value: "macOS 27"), InfoRow(label: "Version", value: "27.0.1")])])
            check("a macOS without a name doesn't repeat its version", unnamed?.subtitle == "Mac · macOS 27.0.1", unnamed?.subtitle ?? "none")

            // S-088 Pomodoro: focus, breaks, a long break after the last round
            let pomodoro = PomodoroTool.shared
            check("Pomodoro starts on 25 minutes of focus", pomodoro.phase == .focus && pomodoro.remaining == 25 * 60 && !pomodoro.isRunning)
            pomodoro.toggle()
            check("Pomodoro starts and counts down", pomodoro.isRunning && pomodoro.remaining <= 25 * 60 && pomodoro.menuBarText?.hasPrefix("Focus ") == true)
            pomodoro.toggle()
            let held = pomodoro.remaining
            check("Pomodoro pauses and holds its time", pomodoro.isPaused && !pomodoro.isRunning && pomodoro.menuBarText?.hasPrefix("⏸ Focus") == true)
            pomodoro.toggle()
            check("Pomodoro resumes from there", pomodoro.isRunning && pomodoro.remaining <= held && pomodoro.remaining > held - 2)
            pomodoro.finish()
            check("the end of focus counts it, chimes and asks with a banner", pomodoro.completed == 1 && pomodoro.finishedToday == 1 && pomodoro.phase == .shortBreak
                  && pomodoro.isRinging && pomodoro.isChiming && PomodoroAlert.panel?.isVisible == true)
            pomodoro.later()
            check("Later stops the chime and banner and waits", !pomodoro.isRinging && !pomodoro.isChiming && PomodoroAlert.panel == nil && !pomodoro.isRunning && pomodoro.phase == .shortBreak)
            pomodoro.start()
            check("a break runs its own length", pomodoro.isRunning && pomodoro.remaining <= 5 * 60 && pomodoro.menuBarText?.hasPrefix("Break ") == true)
            pomodoro.finish()
            check("a finished break isn't counted, and focus follows", pomodoro.completed == 1 && pomodoro.phase == .focus)
            for _ in 0..<3 {
                pomodoro.start(); pomodoro.finish()
                if pomodoro.phase == .shortBreak { pomodoro.start(); pomodoro.finish() }
            }
            check("the last round earns the long break", pomodoro.completed == 4 && pomodoro.phase == .longBreak && pomodoro.length == 15 * 60)
            pomodoro.skip()
            check("Skip moves on without counting", pomodoro.phase == .focus && pomodoro.completed == 4 && !pomodoro.isRinging)
            pomodoro.startFocus(length: 90)
            check("a typed length starts focus at that length", pomodoro.isRunning && pomodoro.phase == .focus && pomodoro.plan.focus == 90)
            pomodoro.reset()
            check("Reset goes back to the first round", pomodoro.completed == 0 && pomodoro.phase == .focus && !pomodoro.isActive && pomodoro.menuBarText == nil)
            pomodoro.plan.focus = 25 * 60
            pomodoro.startsNextByItself = true
            pomodoro.start(); pomodoro.finish()
            check("with auto start, the break begins without a banner", pomodoro.isRunning && pomodoro.phase == .shortBreak && !pomodoro.isRinging && PomodoroAlert.panel == nil)
            pomodoro.reset()
            pomodoro.startsNextByItself = false

            // S-089 Calendar: the month, days and sample events, never the real calendars
            let cal = CalendarTool.shared
            cal.opened()
            check("Calendar opens on today with sample events", Calendar.current.isDateInToday(cal.selected) && cal.access == .allowed && !cal.events.isEmpty)
            check("the month grid holds today", cal.days.count == 42 && cal.days.contains { Calendar.current.isDateInToday($0) })
            cal.move(days: 1)
            check("an arrow moves a day", Calendar.current.isDateInTomorrow(cal.selected) && cal.events(on: cal.selected).contains { $0.title == "Lunch with Sam" })
            cal.moveMonth(by: 1)
            check("the month moves with it", Calendar.current.isDate(cal.month, equalTo: cal.selected, toGranularity: .month) && !Calendar.current.isDate(cal.month, equalTo: .now, toGranularity: .month))
            cal.goToToday()
            check("Today comes back", Calendar.current.isDateInToday(cal.selected) && Calendar.current.isDate(cal.month, equalTo: .now, toGranularity: .month))
            check("the next event skips all-day ones and has its call link", cal.nextEvent(at: .now)?.isAllDay == false && cal.upcoming.contains { $0.link != nil })
            check("search finds events by title and place", cal.search("dentist").count == 1 && cal.search("corner").count == 1 && cal.search("zzz").isEmpty)

            // S-101 Ethiopian Calendar: the Ethiopian month, both dates, holidays, typed dates
            let ethTool = EthiopianCalendarTool.shared
            ethTool.opened()
            let ethCal = ethTool.ethiopian
            check("Ethiopian Calendar opens on today", ethCal.isDateInToday(ethTool.selected) && ethCal.isDate(ethTool.month, equalTo: .now, toGranularity: .month))
            check("the grid is the Ethiopian month", ethTool.days.count == 42 && ethTool.days.contains { ethCal.isDateInToday($0) })
            check("each day reads in both calendars", !ethTool.ethiopianText(.now).isEmpty && !ethTool.amharicText(.now).isEmpty && !ethTool.gregorianText(.now).isEmpty)
            ethTool.move(days: 1)
            check("an arrow moves a day", Calendar.current.isDateInTomorrow(ethTool.selected))
            ethTool.goToToday()
            for _ in 0..<13 { ethTool.moveMonth(by: 1) }
            check("13 months make a year, Pagume included", ethCal.component(.year, from: ethTool.month) == ethCal.component(.year, from: .now) + 1
                  && ethCal.component(.month, from: ethTool.month) == ethCal.component(.month, from: .now))
            ethTool.goToToday()
            let comingHolidays = ethTool.upcoming(6)
            check("the next public holidays come in order", comingHolidays.count == 6 && comingHolidays == comingHolidays.sorted { $0.date < $1.date })
            if let genna = ethTool.parse("Jan 7")?.date {
                check("Genna is on January 7", ethTool.holidays(on: genna).map(\.name) == ["Genna"])
            } else { check("Jan 7 is read as a date", false) }
            check("a typed Ethiopian date converts", ethTool.parse("Meskerem 17 2019").map { ethTool.gregorianText($0.date) } == ethTool.gregorianText(ethTool.gregorian.date(from: DateComponents(year: 2026, month: 9, day: 27))!))
            check("a date that doesn't exist is refused", ethTool.parse("Pagume 7") == nil && ethTool.parse("hello") == nil)

            // S-090 Now Playing: a sample song, and the scripts compile without touching a player
            let playing = NowPlaying.shared
            playing.start()
            check("Now Playing shows the song", playing.track?.title == "Sample Song" && playing.track?.isPlaying == true)
            playing.send(.playPause)
            let pausedAt = playing.elapsed(at: .now)
            check("Pause holds the time", playing.track?.isPlaying == false && playing.elapsed(at: .now.addingTimeInterval(30)) == pausedAt)
            playing.send(.playPause)
            check("Play moves the time on, and stops at the end", playing.elapsed(at: .now.addingTimeInterval(30)) > pausedAt && playing.elapsed(at: .now.addingTimeInterval(9999)) == playing.track?.duration)
            playing.send(.seek(10))
            check("dragging moves through the song", abs(playing.elapsed(at: .now) - 10) < 1)
            for player in playing.installedPlayers {
                var failure: NSDictionary?
                check("\(player.title)'s scripts compile",
                      NSAppleScript(source: NowPlayingRules.readScript(player))?.compileAndReturnError(&failure) == true
                      && NSAppleScript(source: NowPlayingRules.commandScript(player, .next))?.compileAndReturnError(&failure) == true
                      && (player != .music || NSAppleScript(source: NowPlayingRules.artworkScript(path: "/tmp/x"))?.compileAndReturnError(&failure) == true),
                      "\(failure ?? [:])")
            }
            playing.stop()

            // S-090 Now Playing stops by itself once its panel is hidden, where onDisappear never comes.
            let hiddenWindow = NSWindow()
            var hiddenShown = ShownWindows()
            hiddenShown.watch(hiddenWindow)
            check("a tool's window counts as shown just after opening, even before it's visible", hiddenShown.isShown)
            hiddenWindow.makeKeyAndOrderFront(nil)
            check("a visible window counts as shown", hiddenWindow.isVisible && hiddenShown.isShown)
            hiddenWindow.orderOut(nil)
            try? await Task.sleep(for: .seconds(1.7))
            check("a hidden window stops counting as shown", !hiddenShown.isShown)

            // S-096 Breaks: counting, the break screen, skipping, snoozes and waiting
            let breaks = BreakTool.shared
            check("breaks start off", !breaks.isOn)
            breaks.plan.every = 3
            breaks.plan.warning = 0
            breaks.plan.strictness = .balanced
            breaks.pausesFor = []
            breaks.idleOverride = 0
            breaks.isOn = true
            for _ in 0..<6 where !breaks.isOnBreak { breaks.step() }
            check("screen time brings a break", breaks.isOnBreak)
            check("the break covers every screen", BreakScreen.windows.count == NSScreen.screens.count,
                  "\(BreakScreen.windows.count) of \(NSScreen.screens.count)")
            check("the break covers each whole screen, menu bar included", BreakScreen.windows.allSatisfy { window in
                NSScreen.screens.contains { $0.frame == window.frame } && window.level.rawValue > NSWindow.Level.mainMenu.rawValue
            }, BreakScreen.windows.map { "\($0.frame) level \($0.level.rawValue)" }.joined(separator: ", "))
            breaks.skip()
            check("a balanced break can't be skipped at once", breaks.isOnBreak)
            breaks.plan.strictness = .relaxed
            breaks.skip()
            check("a relaxed break can be skipped", !breaks.isOnBreak && BreakScreen.windows.isEmpty && breaks.skippedToday == 1)
            let snoozes = breaks.snoozesLeft
            breaks.startBreak()
            breaks.snooze(minutes: 5)
            check("a snooze ends the break and uses one up", !breaks.isOnBreak && breaks.snoozesLeft == snoozes - 1)
            breaks.startBreak()
            breaks.finishBreak()
            check("a finished break counts", breaks.takenToday == 1 && breaks.worked == 0)
            breaks.plan.every = 600
            breaks.step()
            let counted = breaks.worked
            breaks.idleOverride = BreakRules.idleStops + 1
            breaks.step()
            check("a minute without input holds the count", breaks.worked == counted)
            breaks.idleOverride = BreakRules.awayResets + 1
            breaks.step()
            check("time away counts as a break", breaks.worked == 0)
            breaks.idleOverride = 0
            breaks.pause(for: 3600)
            breaks.step()
            check("a pause holds the count", breaks.worked == 0 && breaks.holdReason?.hasPrefix("Paused until") == true)
            breaks.resume()
            let happening = BreakSignals.happening(chosenApps: [])
            check("reading what's happening needs no permission", true, happening.map(\.rawValue).sorted().joined(separator: ", "))
            if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
                breaks.chosenApps = [front]
                breaks.pausesFor = [.chosenApp]
                breaks.readSignalsNow()
                breaks.step()
                check("a chosen app in front makes breaks wait", breaks.autoPause == .chosenApp && breaks.worked == 0, front)
            }
            breaks.isOn = false
            check("turning breaks off clears everything", !breaks.isOnBreak && BreakScreen.windows.isEmpty && breaks.menuBarText == nil)
            breaks.idleOverride = nil

            // S-092 Network Speed: speeds from counters, samples only, and no test goes online
            let net = NetworkSpeed.shared
            let realCounters = NetworkCounters.read()
            check("this Mac's byte counters can be read", realCounters.received > 0 || realCounters.sent > 0, "\(realCounters)")
            // The same as macOS's own count, give or take what moved between the two readings.
            // netstat sees the full totals; apps may get them wrapped at 4 GB.
            if let listing = await Shell.run("/usr/sbin/netstat", ["-ibn"]) {
                var received: UInt64 = 0, sent: UInt64 = 0
                for line in listing.output.split(separator: "\n") where line.contains("<Link#") {
                    let columns = line.split(whereSeparator: \.isWhitespace)
                    guard columns.count >= 7, NetworkRules.countsTraffic(interface: String(columns[0])) else { continue }
                    received += (UInt64(columns[columns.count - 5]) ?? 0) % (1 << 32)
                    sent += (UInt64(columns[columns.count - 2]) ?? 0) % (1 << 32)
                }
                let counted = NetworkCounters.read()
                let slack: Int64 = 50_000_000
                func close(_ count: UInt64, _ other: UInt64) -> Bool {
                    abs(Int64(count % (1 << 32)) - Int64(other)) < slack
                }
                check("the counters match netstat", close(counted.received, received) && close(counted.sent, sent),
                      "counters \(counted.received)/\(counted.sent), netstat \(received)/\(sent)")
            }
            // The real loop: reads this Mac while a window shows, and stops once it's hidden.
            let liveWindow = NSWindow()
            liveWindow.makeKeyAndOrderFront(nil)
            net.usesSamples = false
            net.watch(liveWindow)
            try? await Task.sleep(for: .seconds(2.2))
            check("the live loop reads while the tool shows", net.isReading && !net.history.isEmpty && net.down != nil, "\(net.history.count) readings")
            check("the connection is known", net.connection != .unknown)
            liveWindow.orderOut(nil)
            try? await Task.sleep(for: .seconds(2.5))
            check("the live loop stops once its window is hidden", !net.isReading)
            net.usesSamples = true
            let netStart = Date.now
            net.record(NetworkCounters(received: 1_000, sent: 500), at: netStart)
            net.record(NetworkCounters(received: 3_001_000, sent: 1_000_500), at: netStart.addingTimeInterval(1))
            check("speed is the bytes since the last reading", net.down == 3_000_000 && net.up == 1_000_000)
            net.record(NetworkCounters(received: 5, sent: 5), at: netStart.addingTimeInterval(2))
            check("a counter that went back holds the last speed, with no dip or spike", net.down == 3_000_000 && net.up == 1_000_000)
            for second in 3..<70 { net.record(NetworkCounters(), at: netStart.addingTimeInterval(Double(second))) }
            check("the chart keeps one minute", net.history.count == NetworkSpeed.historyLength)
            check("without the setting the menu bar shows no speed", net.menuBarText == nil)
            net.menuBar = true
            StatusItems.shared?.refreshIcons()
            check("the menu bar shows both directions", net.menuBarText?.contains("↑") == true && net.menuBarText?.contains("↓") == true
                  && StatusItems.shared?.mainTitle.contains("↓") == true, StatusItems.shared?.mainTitle ?? "")
            net.unit = .bits
            check("the unit setting reaches the menu bar", net.menuBarText?.contains("Kbps") == true, net.menuBarText ?? "")
            net.unit = .bytes
            net.menuBar = false
            StatusItems.shared?.refreshIcons()
            check("turning the setting off clears the menu bar", StatusItems.shared?.mainTitle.contains("↓") == false)
            net.toggleTest()
            if case .finished(let result, _) = net.speedTest {
                check("a test run shows the sample result and doesn't go online", result == NetworkSpeed.sampleResult)
            } else {
                check("a test run shows the sample result and doesn't go online", false)
            }
            net.speedTest = .idle
            let stopper = ShellHandle()
            let stoppedAt = Date.now
            async let slept = Shell.run("/bin/sleep", ["30"], timeout: 60, handle: stopper)
            try? await Task.sleep(for: .milliseconds(300))
            stopper.stop()
            let stoppedResult = await slept
            check("Stop ends a running command at once", stoppedResult?.status != 0 && Date.now.timeIntervalSince(stoppedAt) < 5)

            // S-091 Quick Note: real typing through the panel's key handling
            for note in model.allNotes() { model.context.delete(note) }
            try? model.context.save()
            model.currentNoteID = nil
            model.writingNewNote = false
            PanelController.shared.show(.quickNote)
            try? await Task.sleep(for: .seconds(0.6))
            check("Quick Note opens ready to type", PanelController.shared.panel.firstResponder is NSTextView,
                  "\(String(describing: PanelController.shared.panel.firstResponder))")
            @MainActor func press(_ text: String, keyCode: UInt16, _ flags: NSEvent.ModifierFlags = []) async {
                // The panel closes when another app takes focus, which someone using this Mac can cause mid-run.
                if !PanelController.shared.panel.isKeyWindow {
                    PanelController.shared.show(.quickNote)
                    try? await Task.sleep(for: .seconds(0.3))
                }
                guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: PanelController.shared.panel.windowNumber, context: nil,
                                                   characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: keyCode) else { return }
                NSApp.postEvent(event, atStart: false)
                try? await Task.sleep(for: .milliseconds(150))
            }
            check("nothing is saved until you type", model.allNotes().isEmpty)
            await press("h", keyCode: 4)
            await press("i", keyCode: 34)
            check("typing saves a note", model.allNotes().first?.text == "hi", model.allNotes().first?.text ?? "none")
            await press("\r", keyCode: 36)
            await press("x", keyCode: 7)
            check("Return makes a new line, not an action", model.allNotes().first?.text == "hi\nx", model.allNotes().first?.text ?? "none")
            await press("\u{F702}", keyCode: 123)
            await press("y", keyCode: 16)
            check("arrow keys move the cursor in the text", model.allNotes().first?.text == "hi\nyx", model.allNotes().first?.text ?? "none")
            await press("\t", keyCode: 48)
            check("Tab stays in the note and doesn't switch tools", model.tool == .quickNote)
            let firstNote = model.allNotes().first
            await press("n", keyCode: 45, .command)
            check("⌘N starts a new note, unsaved", model.currentNote() == nil && model.allNotes().count == 1)
            try? await Task.sleep(for: .seconds(0.3))
            check("the new note is ready to type", PanelController.shared.panel.firstResponder is NSTextView)
            await press("z", keyCode: 6)
            check("typing there saves a second note", model.allNotes().count == 2 && model.currentNote()?.text == "z", model.currentNote()?.text ?? "none")
            let secondNote = model.currentNote()
            await press("]", keyCode: 30, .command)
            check("⌘] moves down the list", model.currentNote() == firstNote && firstNote != nil)
            await press("]", keyCode: 30, .command)
            check("⌘] stops at the end", model.currentNote() == firstNote)
            await press("[", keyCode: 33, .command)
            check("⌘[ moves back up", model.currentNote() == secondNote)
            await press("]", keyCode: 30, .command)
            await press("c", keyCode: 8, [.command, .shift])
            check("⌘⇧C copies the note", model.lastCopiedNote == firstNote?.text && firstNote != nil)
            let deletedText = model.currentNote()?.text
            await press("\u{7F}", keyCode: 51, [.command, .shift])
            check("⌘⇧⌫ deletes the note and offers Undo", model.allNotes().count == 1 && model.deletedNote?.text == deletedText)
            model.undoDeleteNote()
            check("Undo brings it back", model.allNotes().count == 2 && model.currentNote()?.text == deletedText && model.deletedNote == nil)
            if let note = model.currentNote() { model.setNoteText("   ") ; check("a note can be emptied while you're on it", note.text == "   ") }
            model.newNote()
            check("a note left empty is removed", model.allNotes().count == 1)
            await press("\u{1B}", keyCode: 53)
            check("esc closes the panel, and the note stays", !PanelController.shared.isVisible && model.allNotes().count == 1)
            PanelController.shared.hide()

            // S-097 Format a note: real key presses in the panel
            @MainActor func type(_ text: String) async {
                for character in text {
                    let code: UInt16 = character == " " ? 49 : character == "-" ? 27 : character == "\r" ? 36 : 0
                    await press(String(character), keyCode: code)
                }
            }
            @MainActor func paragraphs() -> [(text: String, list: NoteList?)] {
                model.noteTextView?.textStorage.map(NoteArchive.paragraphs) ?? []
            }
            @MainActor func attribute(_ key: NSAttributedString.Key, at location: Int = 0) -> Any? {
                guard let storage = model.noteTextView?.textStorage, location < storage.length else { return nil }
                return storage.attribute(key, at: location, effectiveRange: nil)
            }
            @MainActor func isBold(at location: Int = 0) -> Bool {
                (attribute(.font, at: location) as? NSFont).map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false
            }
            PanelController.shared.show(.quickNote)
            await press("n", keyCode: 45, .command)
            await type("bold words")
            model.noteTextView?.setSelectedRange(NSRange(location: 0, length: 4))
            await press("b", keyCode: 11, .command)
            check("⌘B makes the selection bold, and only it", isBold(at: 0) && !isBold(at: 6))
            let boldNote = model.currentNote()
            await press("]", keyCode: 30, .command)
            await press("[", keyCode: 33, .command)
            try? await Task.sleep(for: .seconds(0.3))
            check("bold is saved and comes back with the note", model.currentNote() == boldNote && boldNote?.rich != nil && isBold(at: 0),
                  model.noteTextView?.string ?? "no editor")
            model.noteTextView?.setSelectedRange(NSRange(location: 0, length: 4))
            await press("b", keyCode: 11, .command)
            await press("z", keyCode: 6, .command)
            check("⌘Z undoes formatting", isBold(at: 0))
            // Leave Quick Note at once, before the pause that saves, then come back.
            model.noteTextView?.setSelectedRange(NSRange(location: 5, length: 5))
            await press("b", keyCode: 11, .command)
            model.tool = .launcher
            try? await Task.sleep(for: .seconds(0.8))
            model.tool = .quickNote
            PanelController.shared.show(.quickNote)
            try? await Task.sleep(for: .seconds(0.5))
            check("formatting is kept after leaving Quick Note straight away", isBold(at: 0) && isBold(at: 6),
                  "\(isBold(at: 0)) \(isBold(at: 6))")
            PanelController.shared.hide()
            PanelController.shared.show(.quickNote)
            try? await Task.sleep(for: .seconds(0.5))
            check("formatting is kept after closing and reopening the panel", isBold(at: 0) && isBold(at: 6))
            model.noteTextView?.setSelectedRange(NSRange(location: 0, length: 4))
            await press("i", keyCode: 34, .command)
            check("⌘I makes it italic", (attribute(.font) as? NSFont).map { NSFontManager.shared.traits(of: $0).contains(.italicFontMask) } ?? false)
            await press("x", keyCode: 7, [.command, .shift])
            check("⇧⌘X strikes it through", (attribute(.strikethroughStyle) as? Int ?? 0) != 0)
            await press("t", keyCode: 17, [.command, .shift])
            check("⇧⌘T makes the line a title", attribute(.noteStyle) as? String == NoteStyle.title.rawValue
                  && ((attribute(.font) as? NSFont)?.pointSize ?? 0) > NSFont.preferredFont(forTextStyle: .body).pointSize)
            await press("b", keyCode: 11, [.command, .shift])
            check("⇧⌘B turns it back into body text", attribute(.noteStyle) == nil)
            await press("'", keyCode: 39, .command)
            check("⌘' makes a block quote", attribute(.noteQuote) != nil)
            await press("'", keyCode: 39, .command)
            check("⌘' again ends the quote", attribute(.noteQuote) == nil)

            // Quick Note also lives in the menu bar popover: formatting typed in the panel
            // must reach the saved note even when the popover's editor was made last.
            PanelController.shared.hide()
            let popover = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 440, height: 480), styleMask: [.titled], backing: .buffered, defer: false)
            popover.contentView = NSHostingView(rootView: ToolbeltView(surface: .popover, fixedTool: .quickNote)
                .environment(model).modelContainer(model.container).themed())
            popover.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(0.6))
            popover.orderOut(nil)
            PanelController.shared.show(.quickNote)
            try? await Task.sleep(for: .seconds(0.4))
            await press("n", keyCode: 45, .command)
            await type("both editors")
            model.noteTextView?.setSelectedRange(NSRange(location: 0, length: 4))
            await press("b", keyCode: 11, .command)
            let savedNote = model.currentNote()
            try? await Task.sleep(for: .seconds(0.8))
            let savedRich = NoteArchive.decode(savedNote?.rich)
            check("formatting in the panel is saved while the popover has an editor too",
                  savedRich.map { ($0.attribute(.font, at: 0, effectiveRange: nil) as? NSFont).map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false } ?? false,
                  savedRich == nil ? "nothing saved" : "saved without bold")
            popover.contentView = nil

            await press("n", keyCode: 45, .command)
            await press("7", keyCode: 26, [.command, .shift])
            await type("eggs\rmilk")
            check("⇧⌘7 starts a bulleted list, and Return carries it on",
                  paragraphs().prefix(2).map(\.list) == [.bulleted, .bulleted], "\(paragraphs())")
            await press("\t", keyCode: 48)
            check("Tab indents a list item", ((attribute(.paragraphStyle, at: 5) as? NSParagraphStyle)?.textLists.count ?? 0) == 2)
            await press("\u{19}", keyCode: 48, .shift)
            check("⇧Tab outdents it", ((attribute(.paragraphStyle, at: 5) as? NSParagraphStyle)?.textLists.count ?? 0) == 1)
            await type("\r\rdone")
            check("Return on an empty item ends the list", paragraphs().first { $0.text == "done" }?.list == nil, "\(paragraphs())")

            await press("n", keyCode: 45, .command)
            await type("- aside")
            check("typing \"- \" starts a dashed list", paragraphs().first?.list == .dashed && model.noteTextView?.string.hasPrefix("aside") == true,
                  model.noteTextView?.string ?? "")
            await press("n", keyCode: 45, .command)
            await press("9", keyCode: 25, [.command, .shift])
            await type("one\rtwo")
            await press("c", keyCode: 8, [.command, .shift])
            check("a numbered list copies as plain text with its numbers", model.lastCopiedNote?.hasPrefix("1. one\n2. two") == true,
                  model.lastCopiedNote ?? "none")

            // S-098 Find and pin notes
            let older = QuickNote(text: "Wi-Fi password is on the fridge")
            older.updatedAt = .now.addingTimeInterval(-86_400)
            model.context.insert(older)
            model.saveNotes()
            model.quickNoteOpened()
            model.selectNote(older)
            try? await Task.sleep(for: .seconds(0.3))
            check("a note from before formatting opens as its plain text", model.noteTextView?.string == older.text)
            let orderBefore = model.visibleNotes().map(\.uuid)
            await type(" ok")
            check("the list holds still while you type", model.visibleNotes().map(\.uuid) == orderBefore && older.text.hasSuffix(" ok"),
                  "\(model.visibleNotes().map { NoteRules.title($0.text) }) was \(orderBefore.count) notes; text: \(older.text)")
            await press("f", keyCode: 3, .command)
            try? await Task.sleep(for: .seconds(0.3))
            check("⌘F puts the cursor in the search field", !(PanelController.shared.panel.firstResponder is NoteTextView)
                  && PanelController.shared.panel.firstResponder is NSTextView)
            model.noteSearch = "fridge"
            check("search finds a note by a word in it", model.visibleNotes().map(\.uuid) == [older.uuid])
            model.noteSearch = "wifi pasword"
            check("search finds a title even with a typo", model.visibleNotes().map(\.uuid) == [older.uuid])
            await press("\u{1B}", keyCode: 53)
            check("esc clears the search and keeps the panel open", model.noteSearch.isEmpty && PanelController.shared.isVisible)
            model.selectNote(older)
            await press("p", keyCode: 35, [.command, .shift])
            check("⇧⌘P pins the note to the top of the list", older.isPinned && model.visibleNotes().first == older)
            model.deleteNote(older)
            model.undoDeleteNote()
            check("Undo brings back a pinned note still pinned", model.currentNote()?.isPinned == true)
            if let note = model.currentNote() { model.togglePin(note) }
            check("⇧⌘P again unpins it", model.currentNote()?.isPinned == false)
            await press("\u{1B}", keyCode: 53)
            PanelController.shared.hide()

            // S-076 System: read only, nothing is quit
            let sensors = SystemSensors()
            _ = await sensors.read(processes: true)
            try? await Task.sleep(for: .seconds(1))
            let reading = await sensors.read(processes: true)
            check("CPU load is between 0 and 100%", reading.cpu.map { (0...1).contains($0) } ?? false, "\(reading.cpu ?? -1)")
            check("memory in use is below the total", reading.memoryUsed > 0 && reading.memoryUsed <= reading.memoryTotal)
            check("the chip temperature is believable", reading.temperature.map { (10...120).contains($0) } ?? true, "\(reading.temperature ?? -1)")
            let apps = reading.apps ?? []
            check("apps using energy are listed, helpers grouped", !apps.isEmpty && !apps.contains { $0.path.contains(".app/") },
                  apps.prefix(3).map { "\($0.path.split(separator: "/").last ?? "") \(SystemRules.powerText($0.watts))" }.joined(separator: ", "))

            // S-072 toggles: the scripts compile; nothing on this Mac is switched
            for script in [QuickToggles.darkModeScript, QuickToggles.emptyTrashScript] {
                var error: NSDictionary?
                check("a toggle's script compiles", NSAppleScript(source: script)?.compileAndReturnError(&error) == true, "\(error ?? [:])")
            }

            // S-060 colors
            ColorPicker.shared.remember(RGB(r: 255, g: 128, b: 0))
            ColorPicker.shared.remember(RGB(r: 0, g: 0, b: 0))
            ColorPicker.shared.remember(RGB(r: 255, g: 128, b: 0))
            check("recent colors are newest first without repeats", model.recentColors == ["#FF8000", "#000000"])
            Toast.show("Self-test", symbol: "checkmark")

            // S-063 text and QR codes, on drawn images so the screen is never read
            let words = await TextGrabber.read(Self.render(text: "Toolbelt reads text"))
            check("text in an image is read", words.text?.contains("Toolbelt reads text") == true && !words.isCode, words.text ?? "nothing")
            if let qr = Self.renderQR("https://notchy.dev") {
                let code = await TextGrabber.read(qr)
                check("a QR code is read before text", code.isCode && code.text == "https://notchy.dev", code.text ?? "nothing")
            }

            // S-002 secrets
            check("password manager copies are skipped",
                  ClipRules.shouldSkip(types: ["org.nspasteboard.ConcealedType"], sourceApp: nil))

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// Black text on white, at Retina size.
    /// A page of random colored blocks, different on every row band, for the scrolling capture check.
    private static func isRed(_ image: CGImage, x: Int) -> Bool {
        let rep = NSBitmapImageRep(cgImage: image)
        return (rep.colorAt(x: x, y: 0)?.redComponent ?? 0) > 0.9
    }

    private static func noisePage(width: Int, height: Int) -> CGImage {
        var seed: UInt64 = 7
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in stride(from: 0, to: height, by: 2) {
            for x in stride(from: 0, to: width, by: 8) {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let (r, g, b) = (UInt8(truncatingIfNeeded: seed >> 24), UInt8(truncatingIfNeeded: seed >> 32), UInt8(truncatingIfNeeded: seed >> 40))
                for row in y..<min(y + 2, height) {
                    for column in x..<min(x + 8, width) {
                        let index = (row * width + column) * 4
                        pixels[index] = r; pixels[index + 1] = g; pixels[index + 2] = b
                    }
                }
            }
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    private static func render(text: String) -> CGImage {
        let image = NSImage(size: NSSize(width: 600, height: 120), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            (text as NSString).draw(at: NSPoint(x: 20, y: 40), withAttributes: [.font: NSFont.systemFont(ofSize: 36)])
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    }

    private static func renderQR(_ text: String) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
