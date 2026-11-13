import AppKit
import SwiftData
import SwiftUI
import ToolbeltKit

/// A note written in Quick Note. Saved as it's typed.
@Model
final class QuickNote {
    /// The words alone, for the title, the word count and search.
    var text: String = ""
    /// The formatted text (an archived NSAttributedString). nil for notes
    /// from before formatting, which open as plain body text.
    var rich: Data?
    var isPinned: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var uuid: UUID = UUID()

    init(text: String) {
        self.text = text
    }

    var summary: NoteSummary {
        NoteSummary(id: uuid, text: text, isPinned: isPinned, updatedAt: updatedAt)
    }
}

/// A deleted note, kept until the next one so Undo can bring it back.
struct DeletedNote {
    let text: String
    let rich: Data?
    let isPinned: Bool
    let createdAt: Date
    let updatedAt: Date
}

extension AppModel {
    /// Newest first.
    func allNotes() -> [QuickNote] {
        (try? context.fetch(FetchDescriptor<QuickNote>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))) ?? []
    }

    func note(id: UUID) -> QuickNote? {
        if let cachedNote, cachedNote.uuid == id, !cachedNote.isDeleted, cachedNote.modelContext != nil { return cachedNote }
        var descriptor = FetchDescriptor<QuickNote>(predicate: #Predicate { $0.uuid == id })
        descriptor.fetchLimit = 1
        cachedNote = try? context.fetch(descriptor).first
        return cachedNote
    }

    /// The note in the editor. nil means a new one, saved at its first character.
    func currentNote() -> QuickNote? {
        guard !writingNewNote else { return nil }
        if let id = currentNoteID, let note = note(id: id) { return note }
        return visibleNotes().first
    }

    /// The notes as the list shows them: pinned first, newest next, held still
    /// while typing, and only the ones the search finds.
    func visibleNotes(_ notes: [QuickNote]? = nil) -> [QuickNote] {
        let notes = notes ?? allNotes()
        let byID = Dictionary(notes.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        return NoteRules.arrange(notes.map(\.uuid), frozen: noteOrder)
            .compactMap { byID[$0] }
            .filter { NoteRules.matches(noteSearch, text: $0.text) }
    }

    /// Sorts the list again: when the window opens, and after a note is left, pinned or deleted.
    func arrangeNotes() {
        noteOrder = NoteRules.order(allNotes().map(\.summary))
    }

    /// The editor changed. The words go to the note now; the formatting, and
    /// the save to disk, a moment after typing stops.
    func noteEdited(_ view: NoteTextView) {
        noteTextView = view
        if let other = unsavedNoteView, other !== view { saveNotes() }
        unsavedNoteView = view
        let text = view.string
        if let id = view.noteID, let note = note(id: id) {
            note.text = text
            note.updatedAt = .now
            view.syncedAt = note.updatedAt
        } else {
            guard !text.isEmpty else { return }
            let note = QuickNote(text: text)
            context.insert(note)
            view.noteID = note.uuid
            view.syncedAt = note.updatedAt
            currentNoteID = note.uuid
            writingNewNote = false
        }
        noteSaveTask?.cancel()
        noteSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveNotes()
        }
    }

    /// Writes the editor's formatting to its note and saves. Runs after a
    /// pause in typing, before the editor moves to another note, and at quit.
    func saveNotes() {
        noteSaveTask?.cancel()
        noteSaveTask = nil
        if let view = unsavedNoteView, view.isDirty, let id = view.noteID, let note = note(id: id), let storage = view.textStorage {
            note.rich = NoteArchive.encode(storage)
            view.isDirty = false
        }
        unsavedNoteView = nil
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            Toast.show("Couldn’t Save the Note", symbol: "exclamationmark.triangle")
        }
    }

    /// Plain text for the note, replacing its formatting. Used by the self-test.
    func setNoteText(_ text: String) {
        saveNotes()
        if let note = currentNote() {
            guard note.text != text else { return }
            note.text = text
            note.rich = nil
            note.updatedAt = .now
        } else {
            guard !text.isEmpty else { return }
            let note = QuickNote(text: text)
            context.insert(note)
            currentNoteID = note.uuid
            writingNewNote = false
        }
        saveNotes()
        noteEditorID = UUID()
    }

    func newNote() {
        saveNotes()
        writingNewNote = true
        currentNoteID = nil
        noteSearch = ""
        dropBlankNotes()
        arrangeNotes()
        noteEditorID = UUID()
    }

    func selectNote(_ note: QuickNote) {
        guard note.uuid != currentNote()?.uuid else { return }
        saveNotes()
        let id = note.uuid
        writingNewNote = false
        currentNoteID = id
        dropBlankNotes()
        arrangeNotes()
        noteEditorID = UUID()
    }

    /// One note along in the list, for ⌘[ and ⌘].
    func stepNote(by offset: Int) {
        let notes = visibleNotes()
        guard !notes.isEmpty else { return }
        guard let current = currentNote(), let index = notes.firstIndex(of: current) else {
            if offset > 0 { selectNote(notes[0]) }
            return
        }
        let next = index + offset
        if notes.indices.contains(next) { selectNote(notes[next]) }
    }

    func deleteNote(_ note: QuickNote) {
        saveNotes()
        if !NoteRules.isBlank(note.text) {
            deletedNote = DeletedNote(text: note.text, rich: note.rich, isPinned: note.isPinned,
                                      createdAt: note.createdAt, updatedAt: note.updatedAt)
        }
        let wasCurrent = note.uuid == currentNote()?.uuid
        context.delete(note)
        saveNotes()
        arrangeNotes()
        if wasCurrent {
            currentNoteID = nil
            noteEditorID = UUID()
        }
    }

    func undoDeleteNote() {
        guard let deleted = deletedNote else { return }
        saveNotes()
        let note = QuickNote(text: deleted.text)
        note.rich = deleted.rich
        note.isPinned = deleted.isPinned
        note.createdAt = deleted.createdAt
        note.updatedAt = deleted.updatedAt
        context.insert(note)
        saveNotes()
        deletedNote = nil
        writingNewNote = false
        currentNoteID = note.uuid
        arrangeNotes()
        noteEditorID = UUID()
    }

    func togglePin(_ note: QuickNote) {
        saveNotes()
        note.isPinned.toggle()
        saveNotes()
        arrangeNotes()
        Toast.show(note.isPinned ? "Pinned" : "Unpinned", symbol: note.isPinned ? "pin" : "pin.slash")
    }

    func copyNote(_ note: QuickNote) {
        saveNotes()
        let text = NoteArchive.text(of: note)
        let plain = NoteArchive.plainText(text)
        lastCopiedNote = plain
        // Test runs never touch the real clipboard.
        if !Store.isOverridden { clipboard.write(text: plain, rtf: NoteArchive.rtf(text)) }
        Toast.show("Copied Note", symbol: "doc.on.doc")
    }

    /// Notes left empty aren't worth a row. The one you're on stays until you leave it.
    func dropBlankNotes(keepingCurrent: Bool = true) {
        let kept = keepingCurrent && !writingNewNote ? currentNoteID : nil
        let blank = allNotes().filter { NoteRules.isBlank($0.text) && $0.uuid != kept }
        guard !blank.isEmpty else { return }
        blank.forEach { context.delete($0) }
        saveNotes()
    }

    /// The window opened again: tidy up, sort the list, and forget a deletion
    /// and a search from last time.
    func quickNoteOpened() {
        saveNotes()
        dropBlankNotes(keepingCurrent: false)
        deletedNote = nil
        noteSearch = ""
        arrangeNotes()
        noteEditorFocus += 1
    }

    /// Runs a Format command on the editor, for the Aa menu and the shortcuts.
    func formatNote(_ command: NoteCommand) {
        guard let view = NSApp.keyWindow?.firstResponder as? NoteTextView ?? noteTextView else { return }
        NoteFormat.run(command, in: view)
        view.window?.makeFirstResponder(view)
    }
}

// MARK: The tool

/// Quick Note: the notes on the left, the one you're writing on the right. It
/// opens ready to type.
struct QuickNoteView: View {
    let surface: Surface
    @Environment(AppModel.self) private var model
    @Query(sort: \QuickNote.updatedAt, order: .reverse) private var notes: [QuickNote]
    @FocusState private var searching: Bool
    @State private var formatShown = false

    private var listWidth: CGFloat { surface == .panel ? Space.section * 6 : Space.section * 4 + Space.lg }

    var body: some View {
        @Bindable var model = model
        let current = model.currentNote()
        HStack(spacing: 0) {
            list(current: current, search: $model.noteSearch)
                .frame(width: listWidth)
            Divider()
            editor(current: current)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { model.quickNoteOpened() }
        .onChange(of: model.openCount) { model.quickNoteOpened() }
        .onChange(of: model.noteSearchFocus) { searching = true }
    }

    private func list(current: QuickNote?, search: Binding<String>) -> some View {
        let shown = model.visibleNotes(notes)
        let pinned = shown.filter(\.isPinned), others = shown.filter { !$0.isPinned }
        return VStack(spacing: 0) {
            Button {
                model.newNote()
            } label: {
                Label("New Note", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(QuickActionStyle())
            .help("Start a new note (⌘N)")
            .padding([.horizontal, .top], Space.sm)
            HStack(spacing: Space.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search", text: search)
                    .textFieldStyle(.plain)
                    .focused($searching)
                    .accessibilityLabel("Search notes")
                    .onSubmit {
                        if let first = model.visibleNotes().first { model.selectNote(first) }
                        model.noteEditorFocus += 1
                    }
                if !search.wrappedValue.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { search.wrappedValue = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Clear the search")
                }
            }
            .font(.callout)
            .padding(.horizontal, Space.sm)
            .frame(height: Space.xxl + Space.xs)
            .background(.fill.tertiary, in: .rect(cornerRadius: Radius.row))
            .help("Search notes (⌘F)")
            .padding(Space.sm)
            Divider()
            if shown.isEmpty, !model.noteSearch.isEmpty {
                ContentUnavailableView.search(text: model.noteSearch)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Space.xs) {
                        if current == nil, model.noteSearch.isEmpty {
                            NoteRow(title: "New Note", date: nil, pinned: false, selected: true)
                        }
                        if !pinned.isEmpty {
                            sectionTitle("Pinned")
                            rows(pinned, current: current)
                            if !others.isEmpty { sectionTitle("Notes") }
                        }
                        rows(others, current: current)
                    }
                    .padding(Space.sm)
                }
            }
            if model.deletedNote != nil {
                Divider()
                HStack(spacing: Space.sm) {
                    Text("Deleted")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Undo") { model.undoDeleteNote() }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.accentText)
                        .help("Bring the note back")
                }
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, Space.sm)
            .padding(.top, Space.xs)
    }

    private func rows(_ notes: [QuickNote], current: QuickNote?) -> some View {
        ForEach(notes) { note in
            NoteRow(title: NoteRules.title(note.text), date: note.updatedAt, pinned: note.isPinned, selected: note.uuid == current?.uuid)
                .contentShape(.rect)
                .onTapGesture { model.selectNote(note) }
                .contextMenu {
                    Button(note.isPinned ? "Unpin" : "Pin", systemImage: note.isPinned ? "pin.slash" : "pin") { model.togglePin(note) }
                    Button("Copy", systemImage: "doc.on.doc") { model.copyNote(note) }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive) { model.deleteNote(note) }
                }
        }
    }

    private func editor(current: QuickNote?) -> some View {
        let empty = (current?.text ?? "").isEmpty
        return VStack(spacing: 0) {
            NoteEditor(focus: model.noteEditorFocus)
                // A fresh editor per note, so ⌘Z can't undo into a different one.
                .id(model.noteEditorID)
                .padding(Space.xs)
                .overlay(alignment: .topLeading) {
                    if empty {
                        Text("Write something…")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Space.md + 1) // grid: ok lines up with the editor's own text inset
                            .padding(.vertical, Space.md)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            Divider()
            HStack(spacing: Space.md) {
                Button {
                    formatShown.toggle()
                } label: {
                    Label("Format", systemImage: "textformat")
                }
                .help("Format text: styles, lists and quotes")
                .popover(isPresented: $formatShown, arrowEdge: .bottom) {
                    NoteFormatMenu { model.formatNote($0) }
                }
                Text(NoteRules.wordCount(current?.text ?? ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Group {
                    Button(current?.isPinned == true ? "Unpin" : "Pin", systemImage: current?.isPinned == true ? "pin.fill" : "pin") {
                        if let current { model.togglePin(current) }
                    }
                    .help(current?.isPinned == true ? "Unpin this note (⇧⌘P)" : "Pin this note to the top (⇧⌘P)")
                    Button("Copy", systemImage: "doc.on.doc") {
                        if let current { model.copyNote(current) }
                    }
                    .help("Copy this note (⇧⌘C)")
                    Button("Delete", systemImage: "trash") {
                        if let current { model.deleteNote(current) }
                    }
                    .help("Delete this note (⇧⌘⌫)")
                }
                .disabled(current == nil)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
        }
    }
}

private struct NoteRow: View {
    let title: String
    let date: Date?
    let pinned: Bool
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs / 2) { // grid: ok a title over its date
            Text(title)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
            Group {
                if let date {
                    Text(date, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                } else {
                    Text("Not saved until you type")
                }
            }
            .font(.caption)
            .lineLimit(1)
            .foregroundStyle(selected ? AnyShapeStyle(Palette.onAccent.opacity(0.8)) : AnyShapeStyle(.secondary))
        }
        .foregroundStyle(selected ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.primary))
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if selected { RoundedRectangle(cornerRadius: Radius.row).fill(Palette.accent) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(pinned ? "Pinned, \(title)" : title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// Settings > Quick Note.
struct QuickNoteOptions: View {
    var body: some View {
        Section {
        } footer: {
            Text("Notes save as you type, in Toolbelt’s database on this Mac. A note you leave empty is removed. Format text with the Aa button or the same shortcuts as Notes: ⌘B bold, ⌘I italic, ⇧⌘7 a bulleted list, ⇧⌘9 a numbered one.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
