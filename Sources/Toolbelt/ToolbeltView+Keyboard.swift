import AppKit
import SwiftUI
import ToolbeltKit

/// Keyboard handling and the capture row, split from ToolbeltView to keep it readable.
extension ToolbeltView {
    /// A thin row of capture buttons under the search field in the Launcher,
    /// so screenshots and recording are one click from the menu bar.
    @ViewBuilder
    var quickActions: some View {
        let prefs = ToolPrefs.shared
        let shots = prefs.enabled.contains(.screenshots), record = prefs.enabled.contains(.recording)
        if tool == .launcher, !model.pickingApps, shots || record {
            HStack(spacing: Space.sm) {
                if shots {
                    ForEach(CaptureMode.allCases) { mode in
                        quickButton(mode.title, symbol: mode.symbol,
                                    help: mode == .screen ? "Screenshot of the whole screen (\(ShortcutID.shotScreen.label))"
                                        : "Screenshot of \(mode == .area ? "an area" : "a window") (\(ShortcutID.shotArea.label))") {
                            close()
                            CaptureController.shared.screenshot(mode)
                        }
                    }
                }
                if shots && record {
                    Divider().frame(height: Space.lg)
                }
                if record {
                    quickButton(isRecording ? "Stop" : "Record", symbol: isRecording ? "stop.circle.fill" : "record.circle",
                                help: isRecording ? "Stop recording (\(ShortcutID.record.label))" : "Record an area, a window or the screen (\(ShortcutID.record.label))") {
                        close()
                        isRecording ? Recorder.shared?.stop() : Recorder.shared?.start(.area)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            Divider()
        }
    }

    func quickButton(_ title: String, symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }
        .buttonStyle(QuickActionStyle())
        .help(help)
    }

    // MARK: Keyboard

    /// Arrow keys, Return, Escape, and Command shortcuts while the search
    /// field has focus. A local monitor sees them before the field editor.
    func installKeyMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let window, event.window === window else { return event }
            return handle(event) ? nil : event
        }
    }

    func removeKeyMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Key codes of 1 to 9 on the top row.
    static let digitKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    /// The open tool menu takes the arrow keys, Return and Escape.
    func handleToolMenu(_ keyCode: UInt16) -> Bool {
        let last = panelTools.count - 1
        switch keyCode {
        case 123: toolMenuIndex = max(toolMenuIndex - 1, 0) // Left
        case 124: toolMenuIndex = min(toolMenuIndex + 1, last) // Right
        case 125: toolMenuIndex = min(toolMenuIndex + toolMenuColumns, last) // Down
        case 126: toolMenuIndex = max(toolMenuIndex - toolMenuColumns, 0) // Up
        case 36, 76: // Return, Enter
            if panelTools.indices.contains(toolMenuIndex) { model.tool = panelTools[toolMenuIndex] }
            toolMenuOpen = false
        case 53: toolMenuOpen = false // Escape
        default: return false
        }
        return true
    }

    /// Quick Note's Format shortcuts, the same as Notes. Keyed by key code,
    /// or by -(key code + 1) with Shift.
    static let noteFormatKeys: [Int: NoteCommand] = [
        11: .bold, 34: .italic, 32: .underline, 39: .quote, // B, I, U, '
        -8: .strikethrough, // Shift-X
        -18: .style(.title), -5: .style(.heading), -39: .style(.subheading), // Shift-T, H, J
        -12: .style(.body), -47: .style(.mono), // Shift-B, M
        -27: .list(.bulleted), -29: .list(.dashed), -26: .list(.numbered), // Shift-7, 8, 9
    ]

    /// Quick Note's editor keeps its typing keys. nil lets the usual handling
    /// have the few shared keys: Escape, and Command with a tool number, T, comma or Q.
    func handleNoteKey(_ keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool? {
        let command = flags.contains(.command), shift = flags.contains(.shift)
        let writing = window?.firstResponder is NoteTextView
        if command, writing, let format = Self.noteFormatKeys[shift ? -Int(keyCode) - 1 : Int(keyCode)] {
            model.formatNote(format)
            return true
        }
        switch keyCode {
        case 53 where !model.noteSearch.isEmpty: // Escape clears the search first
            model.noteSearch = ""
            model.noteEditorFocus += 1
        case 53: return nil // Escape
        case 3 where command && !shift: model.noteSearchFocus += 1 // Command-F
        case 35 where command && shift: // Command-Shift-P
            if let note = model.currentNote() { model.togglePin(note) }
        case 45 where command && !shift: model.newNote() // Command-N
        case 33 where command && !shift: model.stepNote(by: -1) // Command-[
        case 30 where command && !shift: model.stepNote(by: 1) // Command-]
        case 8 where command && shift: // Command-Shift-C
            if let note = model.currentNote() { model.copyNote(note) }
        case 51 where command && shift: // Command-Shift-Delete
            if let note = model.currentNote() { model.deleteNote(note) }
        case 17, 43, 12: return command && !shift ? nil : false // Command-T, Command-comma, Command-Q
        default: return command && !shift && Self.digitKeys.contains(keyCode) ? nil : false
        }
        return true
    }

    func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if toolMenuOpen, usesTitleMenu, !flags.contains(.command), handleToolMenu(event.keyCode) { return true }
        if tool == .quickNote, let handled = handleNoteKey(event.keyCode, flags: flags) { return handled }
        // Writing a city's note: its field keeps the typing keys. ↩ keeps the note and esc
        // leaves it as it was, here, so the key can't also reach the row and toggle the menu bar.
        if tool == .worldClock, WorldClock.shared.editingNote != nil {
            switch event.keyCode {
            case 36, 76: WorldClock.shared.finishNote()
            case 53: WorldClock.shared.cancelNote()
            default: return false
            }
            return true
        }
        let entries = flatEntries
        let current = entries.indices.contains(selected) ? entries[selected] : nil
        if tool == .worldClock, event.keyCode == 14, flags == .command { // Command-E: the chosen city's note
            guard case .city(let city)? = current, WorldClock.shared.cities.contains(city) else { return false }
            WorldClock.shared.startNote(for: city)
            return true
        }
        switch (event.keyCode, flags.contains(.command)) {
        case (123, false) where tool == .info && query.isEmpty: MacInfo.shared.step(-1) // Left: previous Info tab
        case (124, false) where tool == .info && query.isEmpty: MacInfo.shared.step(1)  // Right: next Info tab
        case (15, true) where tool == .info: MacInfo.shared.refresh() // Command-R
        case (36, _) where tool == .pomodoro, (76, _) where tool == .pomodoro: // Return: a typed length, or start and pause
            if let length = TimerRules.parse(query) {
                PomodoroTool.shared.startFocus(length: length)
                query = ""
            } else {
                PomodoroTool.shared.toggle()
            }
        case (124, true) where tool == .pomodoro: PomodoroTool.shared.skip() // Command-Right
        case (15, true) where tool == .pomodoro: PomodoroTool.shared.reset() // Command-R
        case (36, _) where tool == .breaks, (76, _) where tool == .breaks: BreakTool.shared.takeBreakNow() // Return
        case (35, true) where tool == .breaks && BreakTool.shared.isOn: BreakTool.shared.togglePause() // Command-P
        case (36, _) where tool == .networkSpeed, (76, _) where tool == .networkSpeed: NetworkSpeed.shared.toggleTest() // Return
        case (36, _) where tool == .nowPlaying, (76, _) where tool == .nowPlaying: NowPlaying.shared.send(.playPause) // Return
        case (123, false) where tool == .nowPlaying && query.isEmpty: NowPlaying.shared.send(.previous) // Left
        case (124, false) where tool == .nowPlaying && query.isEmpty: NowPlaying.shared.send(.next) // Right
        case (123, true) where tool == .calendar: CalendarTool.shared.moveMonth(by: -1) // Command-Left
        case (124, true) where tool == .calendar: CalendarTool.shared.moveMonth(by: 1) // Command-Right
        case (123, false) where tool == .calendar && query.isEmpty: CalendarTool.shared.move(days: -1) // Left
        case (124, false) where tool == .calendar && query.isEmpty: CalendarTool.shared.move(days: 1) // Right
        case (125, false) where tool == .calendar && query.isEmpty: CalendarTool.shared.move(days: 7) // Down
        case (126, false) where tool == .calendar && query.isEmpty: CalendarTool.shared.move(days: -7) // Up
        case (36, _) where tool == .calendar, (76, _) where tool == .calendar: CalendarTool.shared.goToToday() // Return
        case (123, true) where tool == .ethiopianCalendar: EthiopianCalendarTool.shared.moveMonth(by: -1) // Command-Left
        case (124, true) where tool == .ethiopianCalendar: EthiopianCalendarTool.shared.moveMonth(by: 1) // Command-Right
        case (123, false) where tool == .ethiopianCalendar && query.isEmpty: EthiopianCalendarTool.shared.move(days: -1) // Left
        case (124, false) where tool == .ethiopianCalendar && query.isEmpty: EthiopianCalendarTool.shared.move(days: 1) // Right
        case (125, false) where tool == .ethiopianCalendar && query.isEmpty: EthiopianCalendarTool.shared.move(days: 7) // Down
        case (126, false) where tool == .ethiopianCalendar && query.isEmpty: EthiopianCalendarTool.shared.move(days: -7) // Up
        case (36, _) where tool == .ethiopianCalendar, (76, _) where tool == .ethiopianCalendar: // Return: the typed date, or today
            if let found = EthiopianCalendarTool.shared.parse(query) {
                EthiopianCalendarTool.shared.select(found.date)
                query = ""
            } else if query.isEmpty {
                EthiopianCalendarTool.shared.goToToday()
            }
        case (36, _) where tool == .info && MacInfo.shared.showsGrid && query.isEmpty, (76, _) where tool == .info && MacInfo.shared.showsGrid && query.isEmpty:
            MacInfo.shared.open(MacInfo.shared.tab) // Return opens the chosen card
        case (36, _) where tool == .camera, (76, _) where tool == .camera: model.photoCount += 1 // Return takes a photo
        case (46, false) where tool == .camera: Camera.toggleMirror() // M
        case (125, false) where tool == .mixer: VolumeMixer.shared.step(1, in: VolumeMixerView.shown(query))   // Down
        case (126, false) where tool == .mixer: VolumeMixer.shared.step(-1, in: VolumeMixerView.shown(query))  // Up
        case (123, false) where tool == .mixer && query.isEmpty: VolumeMixer.shared.nudge(-0.1, in: VolumeMixerView.shown(query)) // Left
        case (124, false) where tool == .mixer && query.isEmpty: VolumeMixer.shared.nudge(0.1, in: VolumeMixerView.shown(query))  // Right
        case (36, _) where tool == .mixer, (76, _) where tool == .mixer: VolumeMixer.shared.toggleSelected(in: VolumeMixerView.shown(query)) // Return mutes
        case (123, false) where tool == .worldClock && query.isEmpty: WorldClock.shared.nudge(-1) // Left: earlier
        case (124, false) where tool == .worldClock && query.isEmpty: WorldClock.shared.nudge(1)  // Right: later
        case (125, true) where tool == .worldClock, (126, true) where tool == .worldClock: // Command-Down, Command-Up
            guard case .city(let city)? = current else { return false }
            WorldClock.shared.move(city, by: event.keyCode == 125 ? 1 : -1)
        case (126, false) where tool == .worldClock && selected <= 0: // Up from the first city: Local Time
            selected = -1
        case (125, false): // Down: one row, or one grid row inside the pinned grid
            let step = selected < gridCount ? min(gridColumns, max(gridCount - selected, 1)) : 1
            selected = min(selected + step, max(entries.count - 1, 0))
        case (126, false): // Up
            if selected < gridCount { selected = max(selected - gridColumns, 0) }
            else if selected == gridCount { selected = max(gridCount - 1, 0) }
            else { selected = max(selected - 1, 0) }
        case (124, false) where selected < gridCount && query.isEmpty: // Right, inside the grid
            selected = min(selected + 1, gridCount - 1)
        case (123, false) where selected < gridCount && query.isEmpty: // Left, inside the grid
            selected = max(selected - 1, 0)
        case (36, _), (76, _): // Return, Enter
            if let current { activate(current, plainText: flags.contains(.option)) }
        case (53, _): // Escape
            if !query.isEmpty { query = "" }
            else if model.pickingApps { stopPicking() }
            else if tool == .worldClock, WorldClock.shared.travel != 0 { WorldClock.shared.travel = 0 }
            else if tool == .info, MacInfo.shared.closeDetail() { }
            else { close() }
        case (48, false) where showsPicker: // Tab switches tool
            let index = panelTools.firstIndex(of: model.tool) ?? 0
            model.tool = panelTools[(index + 1) % panelTools.count]
        case (let key, true) where showsPicker && Self.digitKeys.firstIndex(of: key).map({ $0 < panelTools.count }) == true:
            model.tool = panelTools[Self.digitKeys.firstIndex(of: key)!] // Command-1 to Command-9
        case (17, true) where usesTitleMenu: toggleToolMenu() // Command-T
        case (33, true) where showsBack: showAllTools() // Command-[ goes back to every tool
        case (43, true): openSettings()            // Command-,
        case (12, true): NSApp.terminate(nil)      // Command-Q
        case (35, true): // Command-P pins a clip or an app
            switch current {
            case .clip(let clip)?: model.togglePin(clip)
            case .app(let app)?: model.togglePin(appPath: app.path)
            default: return false
            }
        case (51, true): // Command-Delete
            switch current {
            case .clip(let clip)?: model.delete(clip)
            case .city(let city)? where WorldClock.shared.cities.contains(city): WorldClock.shared.remove(city)
            default: return false
            }
            selected = min(selected, max(entries.count - 2, 0))
        default:
            return false
        }
        if [123, 124, 125, 126].contains(event.keyCode) { keyboardMoves += 1 }
        return true
    }}

extension View {
    /// Saved cities in World Clock can be dragged to change their order.
    @ViewBuilder
    func reorderable(_ entry: ToolbeltView.Entry) -> some View {
        if case .city(let city) = entry, WorldClock.shared.cities.contains(city) {
            modifier(CityReordering(city: city))
        } else {
            self
        }
    }
}
