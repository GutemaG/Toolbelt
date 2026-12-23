import AppKit
import SwiftUI

/// Every tool in Toolbelt. Settings pages, menu bar icons, shortcuts and the
/// panel picker all read from this, so a new tool shows up everywhere at once.
enum Tool: String, CaseIterable, Identifiable {
    case launcher, clipboard, snippets, quickNote, screenshots, recording, colors, camera, windows, timer, pomodoro, breaks, calendar, ethiopianCalendar, worldClock, nowPlaying, sound, mixer, toggles, knock, system, info, networkSpeed, keepAwake

    var id: String { rawValue }

    var title: String {
        switch self {
        case .launcher: "Launcher"
        case .clipboard: "Clipboard"
        case .snippets: "Snippets"
        case .quickNote: "Quick Note"
        case .screenshots: "Screenshots"
        case .recording: "Recording"
        case .colors: "Colors"
        case .camera: "Camera"
        case .windows: "Windows"
        case .timer: "Timer"
        case .pomodoro: "Pomodoro"
        case .breaks: "Breaks"
        case .calendar: "Calendar"
        case .ethiopianCalendar: "Ethiopian Calendar"
        case .nowPlaying: "Now Playing"
        case .worldClock: "World Clock"
        case .sound: "Sound"
        case .mixer: "Volume Mixer"
        case .toggles: "Toggles"
        case .knock: "Knock"
        case .system: "System"
        case .info: "Info"
        case .networkSpeed: "Network Speed"
        case .keepAwake: "Keep Awake"
        }
    }

    var symbol: String {
        switch self {
        case .launcher: "square.grid.3x3.fill"
        case .clipboard: "doc.on.clipboard"
        case .snippets: "text.quote"
        case .quickNote: "note.text"
        case .screenshots: "camera.viewfinder"
        case .recording: "record.circle"
        case .colors: "eyedropper"
        case .camera: "web.camera"
        case .windows: "rectangle.split.2x1"
        case .timer: "timer"
        case .pomodoro: "hourglass"
        case .breaks: "eye"
        case .calendar: "calendar"
        case .ethiopianCalendar: "calendar.circle"
        case .nowPlaying: "music.note"
        case .worldClock: "globe"
        case .sound: "speaker.wave.2"
        case .mixer: "slider.horizontal.3"
        case .toggles: "switch.2"
        case .knock: "hand.tap"
        case .system: "gauge.with.dots.needle.50percent"
        case .info: "info.circle"
        case .networkSpeed: "arrow.up.arrow.down"
        case .keepAwake: "cup.and.saucer"
        }
    }

    /// One line under the title in Settings.
    var summary: String {
        switch self {
        case .launcher: "Find and open apps, with your pinned apps on top."
        case .clipboard: "Search everything you copied and paste it again."
        case .snippets: "Saved text you paste by keyword or search."
        case .quickNote: "Jot something down, saved as you type."
        case .screenshots: "Capture an area, a window or the whole screen."
        case .recording: "Record an area, a window or the screen to a movie."
        case .colors: "Pick any color on the screen and copy it."
        case .camera: "See yourself in a live camera preview, like a mirror."
        case .windows: "Snap the front window to halves, thirds or full size."
        case .timer: "Count down, with the time left in the menu bar."
        case .pomodoro: "Focus and take breaks in turn, with the time left in the menu bar."
        case .breaks: "Rest your eyes every so often, except in calls, videos and anything you choose."
        case .calendar: "The month and your events, with a join button for calls."
        case .ethiopianCalendar: "The Ethiopian month beside the Gregorian one, public holidays, and dates converted both ways."
        case .nowPlaying: "See and control the song in Music or Spotify."
        case .worldClock: "See the time in other cities, with one in the menu bar."
        case .sound: "Switch between speakers, headphones and AirPods."
        case .mixer: "Turn each app up, down or off on its own."
        case .toggles: "Dark Mode, desktop icons, hidden files, lock and more."
        case .knock: "Knock on the MacBook to play music, take a screenshot and more."
        case .system: "CPU, memory, temperature, fans, and the apps using the most energy."
        case .info: "Battery health, storage, hardware, network, and your developer tools."
        case .networkSpeed: "Live upload and download speed, and a speed test."
        case .keepAwake: "Stop the Mac from sleeping for a while."
        }
    }

    /// The color of the tool's icon tile in Settings.
    var tint: Color {
        switch self {
        case .launcher: .blue
        case .clipboard: .orange
        case .snippets: .mint
        case .quickNote: .brown
        case .screenshots: .purple
        case .recording: .red
        case .colors: .teal
        case .camera: .green
        case .windows: .indigo
        case .timer: .green
        case .pomodoro: .orange
        case .breaks: .mint
        case .calendar: .red
        case .ethiopianCalendar: .green
        case .nowPlaying: .pink
        case .worldClock: .teal
        case .sound: .cyan
        case .mixer: .orange
        case .toggles: .gray
        case .knock: .purple
        case .system: .pink
        case .info: .blue
        case .networkSpeed: .cyan
        case .keepAwake: .brown
        }
    }

    var help: String {
        switch self {
        case .launcher: "Find and open apps"
        case .clipboard: "Search clipboard history"
        case .snippets: "Paste a snippet"
        case .quickNote: "Write a quick note"
        case .screenshots: "Take a screenshot"
        case .recording: "Record the screen"
        case .colors: "Pick a color"
        case .camera: "Check how you look on camera"
        case .windows: "Snap windows"
        case .timer: "Start a timer"
        case .pomodoro: "Focus, then take a break"
        case .breaks: "Rest your eyes"
        case .calendar: "See the month and your events"
        case .ethiopianCalendar: "See the Ethiopian date and holidays"
        case .nowPlaying: "Control what's playing"
        case .worldClock: "See the time in other cities"
        case .sound: "Choose the sound output"
        case .mixer: "Set the volume of each app"
        case .toggles: "Flip a system switch"
        case .knock: "Run actions by knocking on the Mac"
        case .system: "See CPU and energy use"
        case .info: "See details about this Mac"
        case .networkSpeed: "See your network speed"
        case .keepAwake: "Keep the Mac awake"
        }
    }

    /// The tool's shortcuts as shown on screen.
    @MainActor var shortcutLabel: String {
        let labels = ShortcutID.all.filter { $0.tool == self }.compactMap { ShortcutStore.shared.combo(for: $0)?.label }
        return labels.isEmpty ? "None" : labels.prefix(3).joined(separator: ", ")
    }
}

/// Which tools are on, which have their own menu bar icon, and the order of
/// the panel. Saved in UserDefaults; test and snapshot runs keep it in memory.
@Observable
final class ToolPrefs {
    static let shared = ToolPrefs()

    var enabled: Set<Tool> { didSet { changed() } }
    var ownIcon: Set<Tool> { didSet { changed() } }
    var inPanel: Set<Tool> { didSet { changed() } }
    var panelOrder: [Tool] { didSet { changed() } }
    var showMainIcon: Bool { didSet { changed() } }
    var showInDock: Bool { didSet { changed() } }
    /// Resting the pointer on a Toolbelt menu bar icon opens its window, like Notchy's notch.
    var openOnHover: Bool { didSet { changed() } }
    var toolSwitcher: ToolSwitcherStyle { didSet { changed() } }
    var toolColors: ToolColorStyle { didSet { changed() } }

    /// Called after every change; AppDelegate applies it to the menu bar, shortcuts and Dock.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults?

    init() {
        defaults = Store.isOverridden ? nil : .standard
        func tools(_ key: String, _ fallback: [Tool]) -> [Tool] {
            guard let raw = UserDefaults.standard.stringArray(forKey: key), !Store.isOverridden else { return fallback }
            return raw.compactMap(Tool.init(rawValue:))
        }
        // A tool missing from the saved order came with a later version: it
        // starts on and in the panel, at the end, instead of staying hidden.
        let order = tools("tools.panelOrder", Tool.allCases)
        // "tools.known" lists every tool the last saved version had. Older
        // versions did not save it; their order is the best guess.
        let added = Self.newTools(savedOrder: tools("tools.known", order))
        enabled = Set(tools("tools.enabled", Tool.allCases) + added)
        ownIcon = Set(tools("tools.ownIcon", []))
        inPanel = Set(tools("tools.inPanel", Tool.allCases) + added)
        panelOrder = order + added.filter { !order.contains($0) }
        showMainIcon = Store.isOverridden ? true : (UserDefaults.standard.object(forKey: "tools.showMainIcon") as? Bool ?? true)
        showInDock = Store.isOverridden ? false : UserDefaults.standard.bool(forKey: "tools.showInDock")
        openOnHover = Store.isOverridden ? true : (UserDefaults.standard.object(forKey: "tools.openOnHover") as? Bool ?? true)
        toolSwitcher = (Store.isOverridden ? nil : UserDefaults.standard.string(forKey: "tools.switcher")).flatMap(ToolSwitcherStyle.init(rawValue:)) ?? .colorTiles
        toolColors = (Store.isOverridden ? nil : UserDefaults.standard.string(forKey: "tools.colors")).flatMap(ToolColorStyle.init(rawValue:)) ?? .quiet
    }

    /// Tools this version has that a saved order from an older version lacks.
    static func newTools(savedOrder: [Tool]) -> [Tool] {
        Tool.allCases.filter { !savedOrder.contains($0) }
    }

    /// The tools the Toolbelt panel shows, in order.
    var panelTools: [Tool] {
        panelOrder.filter { enabled.contains($0) && inPanel.contains($0) }
    }

    func move(_ tool: Tool, by offset: Int) {
        guard let from = panelOrder.firstIndex(of: tool) else { return }
        let to = min(max(from + offset, 0), panelOrder.count - 1)
        var order = panelOrder
        order.insert(order.remove(at: from), at: to)
        panelOrder = order
    }

    /// Binding for a switch that adds or removes a tool from one of the sets.
    func binding(_ keyPath: ReferenceWritableKeyPath<ToolPrefs, Set<Tool>>, _ tool: Tool) -> Binding<Bool> {
        Binding(get: { self[keyPath: keyPath].contains(tool) },
                set: { on in
                    if on { self[keyPath: keyPath].insert(tool) } else { self[keyPath: keyPath].remove(tool) }
                })
    }

    private func changed() {
        if let defaults {
            defaults.set(enabled.map(\.rawValue), forKey: "tools.enabled")
            defaults.set(ownIcon.map(\.rawValue), forKey: "tools.ownIcon")
            defaults.set(inPanel.map(\.rawValue), forKey: "tools.inPanel")
            defaults.set(panelOrder.map(\.rawValue), forKey: "tools.panelOrder")
            defaults.set(Tool.allCases.map(\.rawValue), forKey: "tools.known")
            defaults.set(showMainIcon, forKey: "tools.showMainIcon")
            defaults.set(showInDock, forKey: "tools.showInDock")
            defaults.set(openOnHover, forKey: "tools.openOnHover")
            defaults.set(toolSwitcher.rawValue, forKey: "tools.switcher")
            defaults.set(toolColors.rawValue, forKey: "tools.colors")
        }
        onChange?()
    }
}

/// A small rounded square in the tool's color with its symbol, like System
/// Settings. The symbol is white on purpose: the tile colors are fixed and
/// all dark enough, so it never sits on a user-chosen accent.
struct IconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 20
    /// White on the fixed tool colors; Palette.onAccent on the accent.
    var symbolColor: Color = .white

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(tint.gradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.55, weight: .semibold))
                    .foregroundStyle(symbolColor)
            }
            .accessibilityHidden(true)
    }
}
