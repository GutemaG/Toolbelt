import AppKit
import SwiftData
import ToolbeltKit

/// One thing the user copied: text, a link, or an image.
@Model
final class ClipItem {
    var kindRaw: String = ClipKind.text.rawValue
    var text: String = ""
    @Attribute(.externalStorage) var imageData: Data?
    /// Text itself, or a hash of the image, so a repeat copy moves the old clip up.
    var fingerprint: String = ""
    var sourceBundleID: String?
    var copiedAt: Date = Date.now
    var isPinned: Bool = false
    var uuid: UUID = UUID()

    var kind: ClipKind { ClipKind(rawValue: kindRaw) ?? .text }

    init(kind: ClipKind, text: String = "", imageData: Data? = nil, fingerprint: String, sourceBundleID: String?) {
        self.kindRaw = kind.rawValue
        self.text = text
        self.imageData = imageData
        self.fingerprint = fingerprint
        self.sourceBundleID = sourceBundleID
    }
}

enum ClipKind: String {
    case text, link, image
}

/// How often an app was opened from the launcher. Ranks results.
@Model
final class AppLaunch {
    var path: String = ""
    var count: Int = 0
    var lastLaunched: Date?
    /// Pinned apps show as a grid at the top of the Launcher, in pinOrder.
    var isPinned: Bool = false
    var pinOrder: Int = 0

    init(path: String) {
        self.path = path
    }
}

/// App-wide state that the popover, the panel, and Settings share.
@Observable
final class AppModel {
    let container: ModelContainer
    let apps = AppIndex()
    @ObservationIgnored lazy var clipboard = ClipboardMonitor(model: self)
    /// The last used tool; the popover opens on it.
    var tool: Tool = Tool(rawValue: UserDefaults.standard.string(forKey: "tool") ?? "") ?? .launcher {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(tool.rawValue, forKey: "tool") } }
    }
    /// Settings reopens on the last page. Test and snapshot runs leave it alone.
    var settingsPage: SettingsPage = SettingsPage(rawValue: UserDefaults.standard.string(forKey: "settings.page") ?? "") ?? .settings {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsPage.rawValue, forKey: "settings.page") } }
    }
    /// The panel was opened by one tool's own shortcut: it shows that tool
    /// alone, without the tool switcher.
    var panelSolo = false
    /// Bumped each time a surface opens, so views reset their search and selection.
    var openCount = 0
    /// Bumped by Return in Camera, so the open preview takes a photo and flashes.
    var photoCount = 0
    /// After Add…: the Launcher lists every app with a pin button, until Done.
    var pickingApps = false
    /// Set by Recorder, so every view's Record/Stop button follows it.
    var isRecording = false
    /// Keep Awake: when it ends (.distantFuture until turned off), nil when off.
    var awakeUntil: Date?
    /// The length last started, so its tile shows as on.
    var awakeLength: TimeInterval?
    /// Timer: when it ends, the seconds left while paused, its full length,
    /// the length that finished until it's dismissed, and a counter bumped
    /// every second so views redraw.
    var timerEnd: Date?
    var timerPausedLeft: TimeInterval?
    var timerLength: TimeInterval = 0
    var timerDone: TimeInterval?
    var timerTick = 0
    /// Bumped after switching sound output or mute, so the tiles redraw.
    var soundTick = 0
    /// The snippet open in Settings > Snippets.
    var editingSnippet: UUID?
    /// The note in Quick Note's editor; nil means the newest.
    var currentNoteID: UUID?
    /// Quick Note shows a new note, not saved until something is typed.
    var writingNewNote = false
    /// Changes when the editor moves to another note.
    var noteEditorID = UUID()
    /// The last note deleted, for Undo.
    var deletedNote: DeletedNote?
    /// The order Quick Note's list shows, fixed while a note is typed in.
    var noteOrder: [UUID] = []
    /// What Quick Note's search field holds.
    var noteSearch = ""
    /// Bumped to put the cursor in Quick Note's editor, or in its search field.
    var noteEditorFocus = 0
    var noteSearchFocus = 0
    /// The editor last used: Format commands go to it. The panel and the
    /// menu bar popover each have their own.
    @ObservationIgnored weak var noteTextView: NoteTextView?
    /// The editor typed in since the last save. Held on to, so its formatting
    /// is saved even if it closes first.
    @ObservationIgnored var unsavedNoteView: NoteTextView?
    @ObservationIgnored var noteSaveTask: Task<Void, Never>?
    @ObservationIgnored var cachedNote: QuickNote?
    /// What Copy last put on the clipboard, for the self-test.
    @ObservationIgnored var lastCopiedNote: String?
    /// Colors picked, newest first, as "#RRGGBB".
    var recentColors: [String] = []

    init(container: ModelContainer) {
        self.container = container
    }

    var context: ModelContext { container.mainContext }

    // MARK: Launcher

    func launchCandidates() -> [LaunchCandidate] {
        let launches = (try? context.fetch(FetchDescriptor<AppLaunch>())) ?? []
        let byPath = Dictionary(launches.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        return apps.apps.map { app in
            let launch = byPath[app.path]
            return LaunchCandidate(name: app.name, path: app.path,
                                   launchCount: launch?.count ?? 0, lastLaunched: launch?.lastLaunched)
        }
    }

    /// Records the launch, then opens the app or brings it to the front.
    func open(_ app: LaunchCandidate) {
        recordLaunch(path: app.path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: config)
    }

    func recordLaunch(path: String) {
        let launch = launchRecord(path: path)
        launch.count += 1
        launch.lastLaunched = .now
        try? context.save()
    }

    private func launchRecord(path: String) -> AppLaunch {
        var descriptor = FetchDescriptor<AppLaunch>(predicate: #Predicate { $0.path == path })
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first { return existing }
        let new = AppLaunch(path: path)
        context.insert(new)
        return new
    }

    // MARK: Pinned apps

    /// Pinned apps in grid order. Apps that were moved or deleted are left out.
    func pinnedApps() -> [LaunchCandidate] {
        let descriptor = FetchDescriptor<AppLaunch>(predicate: #Predicate { $0.isPinned },
                                                    sortBy: [SortDescriptor(\.pinOrder)])
        return ((try? context.fetch(descriptor)) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .map { LaunchCandidate(name: AppIndex.name(atPath: $0.path), path: $0.path,
                                   launchCount: $0.count, lastLaunched: $0.lastLaunched) }
    }

    /// Pins an app at the end of the grid, or unpins it.
    func togglePin(appPath path: String) {
        let launch = launchRecord(path: path)
        if launch.isPinned {
            launch.isPinned = false
        } else {
            pin(launch)
        }
        try? context.save()
    }

    /// Pins apps chosen with Add…, keeping any that are already pinned.
    func pinApps(paths: [String]) {
        for path in paths {
            let launch = launchRecord(path: path)
            if !launch.isPinned { pin(launch) }
        }
        try? context.save()
    }

    /// Pins after the last pinned app. Unpinning leaves gaps, so counting would collide.
    private func pin(_ launch: AppLaunch) {
        let pinned = (try? context.fetch(FetchDescriptor<AppLaunch>(predicate: #Predicate { $0.isPinned }))) ?? []
        launch.pinOrder = (pinned.map(\.pinOrder).max() ?? -1) + 1
        launch.isPinned = true
    }

    /// Moves a pinned app left (-1) or right (+1) in the grid.
    func movePinned(path: String, by offset: Int) {
        var paths = pinnedApps().map(\.path)
        guard let from = paths.firstIndex(of: path) else { return }
        let to = min(max(from + offset, 0), paths.count - 1)
        paths.insert(paths.remove(at: from), at: to)
        for (order, path) in paths.enumerated() { launchRecord(path: path).pinOrder = order }
        try? context.save()
    }

    // MARK: Clipboard

    /// Saves a copy, or moves the clip with the same contents to the top.
    @discardableResult
    func record(kind: ClipKind, text: String = "", imageData: Data? = nil, fingerprint: String, source: String?) -> ClipItem {
        var descriptor = FetchDescriptor<ClipItem>(predicate: #Predicate { $0.fingerprint == fingerprint })
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first {
            existing.copiedAt = .now
            existing.sourceBundleID = source ?? existing.sourceBundleID
            try? context.save()
            return existing
        }
        let clip = ClipItem(kind: kind, text: text, imageData: imageData, fingerprint: fingerprint, sourceBundleID: source)
        context.insert(clip)
        prune()
        try? context.save()
        return clip
    }

    /// Puts a clip back on the clipboard and moves it to the top.
    func copy(_ clip: ClipItem, plainText: Bool = false) {
        clipboard.write(clip, plainText: plainText)
        clip.copiedAt = .now
        try? context.save()
    }

    func togglePin(_ clip: ClipItem) {
        clip.isPinned.toggle()
        prune()
        try? context.save()
    }

    func delete(_ clip: ClipItem) {
        context.delete(clip)
        try? context.save()
    }

    /// Deletes every unpinned clip.
    func clearHistory() {
        let clips = (try? context.fetch(FetchDescriptor<ClipItem>(predicate: #Predicate { !$0.isPinned }))) ?? []
        for clip in clips { context.delete(clip) }
        try? context.save()
    }

    func unpinnedClipCount() -> Int {
        (try? context.fetchCount(FetchDescriptor<ClipItem>(predicate: #Predicate { !$0.isPinned }))) ?? 0
    }

    /// Keeps at most ClipRules.historyLimit unpinned clips.
    func prune() {
        let descriptor = FetchDescriptor<ClipItem>(sortBy: [SortDescriptor(\.copiedAt, order: .reverse)])
        let clips = (try? context.fetch(descriptor)) ?? []
        let doomed = Set(ClipRules.pruned(clips.map { (id: $0.persistentModelID, isPinned: $0.isPinned) }))
        for clip in clips where doomed.contains(clip.persistentModelID) { context.delete(clip) }
    }
}
