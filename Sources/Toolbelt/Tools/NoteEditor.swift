import AppKit
import SwiftUI
import ToolbeltKit

// Quick Note's editor: an NSTextView, because it draws real lists that carry
// on with Return and end on an empty item. TextKit 2 draws the list markers,
// so the note's text holds only what was typed.

extension NSAttributedString.Key {
    /// The paragraph style from the Format menu (a NoteStyle raw value). Body when missing.
    static let noteStyle = NSAttributedString.Key("ToolbeltNoteStyle")
    /// A block quote paragraph, drawn with a bar on its left.
    static let noteQuote = NSAttributedString.Key("ToolbeltNoteQuote")
}

/// Something the Format menu or a shortcut does to the text.
enum NoteCommand: Equatable {
    case bold, italic, underline, strikethrough
    case style(NoteStyle)
    case list(NoteList)
    case quote
    case indent, outdent

    var shortcut: String {
        switch self {
        case .bold: "⌘B"
        case .italic: "⌘I"
        case .underline: "⌘U"
        case .strikethrough: "⇧⌘X"
        case .style(.title): "⇧⌘T"
        case .style(.heading): "⇧⌘H"
        case .style(.subheading): "⇧⌘J"
        case .style(.body): "⇧⌘B"
        case .style(.mono): "⇧⌘M"
        case .list(.bulleted): "⇧⌘7"
        case .list(.dashed): "⇧⌘8"
        case .list(.numbered): "⇧⌘9"
        case .quote: "⌘'"
        case .indent: "Tab"
        case .outdent: "⇧Tab"
        }
    }
}

/// What the text at the cursor has, so the Format menu can show it.
@Observable
final class NoteFormatState {
    static let shared = NoteFormatState()
    var bold = false
    var italic = false
    var underline = false
    var strikethrough = false
    var style = NoteStyle.body
    var list: NoteList?
    var quote = false
}

// MARK: Fonts and paragraphs

enum NoteFonts {
    static let listIndent: CGFloat = 24
    static let quoteIndent: CGFloat = 16
    /// The bar beside a block quote: thin, like Notes. A line, not a space.
    static let quoteBar: CGFloat = 3 // grid: ok a hairline mark, not spacing

    static func font(_ style: NoteStyle) -> NSFont {
        func size(_ textStyle: NSFont.TextStyle) -> CGFloat { NSFont.preferredFont(forTextStyle: textStyle).pointSize }
        switch style {
        case .title: return .systemFont(ofSize: size(.title1), weight: .bold)
        case .heading: return .systemFont(ofSize: size(.title2), weight: .bold)
        case .subheading: return .systemFont(ofSize: size(.title3), weight: .semibold)
        case .body: return .systemFont(ofSize: size(.body))
        case .mono: return .monospacedSystemFont(ofSize: size(.body), weight: .regular)
        }
    }

    /// The style's font, keeping italic, and bold where the style isn't bold already.
    static func font(_ style: NoteStyle, like old: NSFont?) -> NSFont {
        var font = Self.font(style)
        let traits = old.map { NSFontManager.shared.traits(of: $0) } ?? []
        if traits.contains(.italicFontMask) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        if traits.contains(.boldFontMask), style == .body || style == .mono {
            font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        }
        return font
    }

    static func markerFormat(_ list: NoteList) -> NSTextList.MarkerFormat {
        switch list {
        case .bulleted: .disc
        case .dashed: .hyphen
        case .numbered: NSTextList.MarkerFormat("{decimal}.")
        }
    }

    static func kind(of list: NSTextList) -> NoteList {
        switch list.markerFormat {
        case .hyphen: .dashed
        case .disc, .circle, .square: .bulleted
        default: .numbered
        }
    }

    static func paragraph(lists: [NSTextList], quote: Bool) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.textLists = lists
        let indent = CGFloat(lists.count) * listIndent + (quote ? quoteIndent : 0)
        paragraph.headIndent = indent
        paragraph.firstLineHeadIndent = lists.isEmpty ? indent : indent - listIndent
        return paragraph
    }

    /// What new text in an empty note gets.
    static var typing: [NSAttributedString.Key: Any] {
        [.font: font(.body), .foregroundColor: NSColor.textColor, .paragraphStyle: NSParagraphStyle.default]
    }
}

// MARK: Saving and copying

enum NoteArchive {
    private static let classes: [AnyClass] = [NSAttributedString.self, NSFont.self, NSColor.self, NSParagraphStyle.self,
                                              NSTextList.self, NSTextTab.self, NSDictionary.self, NSArray.self,
                                              NSString.self, NSNumber.self, NSURL.self]

    static func encode(_ text: NSAttributedString) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: NSAttributedString(attributedString: text), requiringSecureCoding: true)
    }

    static func decode(_ data: Data?) -> NSAttributedString? {
        guard let data else { return nil }
        return (try? NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: data)) as? NSAttributedString
    }

    /// A note's formatted text: the saved formatting, or its plain text in the body style.
    static func text(of note: QuickNote) -> NSAttributedString {
        decode(note.rich) ?? NSAttributedString(string: note.text, attributes: NoteFonts.typing)
    }

    /// Paragraphs with their list kind, for the plain-text copy.
    static func paragraphs(_ text: NSAttributedString) -> [(text: String, list: NoteList?)] {
        var result: [(text: String, list: NoteList?)] = []
        let string = text.string as NSString
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byParagraphs) { line, range, _, _ in
            let style = range.length > 0 || range.location < text.length
                ? text.attribute(.paragraphStyle, at: min(range.location, max(text.length - 1, 0)), effectiveRange: nil) as? NSParagraphStyle : nil
            result.append((line ?? "", style?.textLists.last.map(NoteFonts.kind)))
        }
        return result
    }

    static func plainText(_ text: NSAttributedString) -> String {
        NoteRules.plainText(paragraphs(text))
    }

    /// RTF for other apps: no colors, so it reads right in light and dark.
    static func rtf(_ text: NSAttributedString) -> Data? {
        let copy = NSMutableAttributedString(attributedString: text)
        let all = NSRange(location: 0, length: copy.length)
        for key in [NSAttributedString.Key.foregroundColor, .backgroundColor, .noteStyle, .noteQuote] {
            copy.removeAttribute(key, range: all)
        }
        return copy.rtf(from: all)
    }

    /// Pasted text keeps bold, italic, underline, strikethrough, links and
    /// lists, and takes the note's own fonts and colors.
    static func cleaned(_ pasted: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(string: pasted.string)
        let all = NSRange(location: 0, length: pasted.length)
        result.setAttributes(NoteFonts.typing, range: all)
        pasted.enumerateAttributes(in: all) { attributes, range, _ in
            var font = NoteFonts.font(.body)
            if let old = attributes[.font] as? NSFont {
                let traits = NSFontManager.shared.traits(of: old)
                if old.isFixedPitch { font = NoteFonts.font(.mono) }
                if traits.contains(.boldFontMask) { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
                if traits.contains(.italicFontMask) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            }
            result.addAttribute(.font, value: font, range: range)
            for key in [NSAttributedString.Key.underlineStyle, .strikethroughStyle, .link] {
                if let value = attributes[key] { result.addAttribute(key, value: value, range: range) }
            }
            if let lists = (attributes[.paragraphStyle] as? NSParagraphStyle)?.textLists, !lists.isEmpty {
                let kinds = lists.map(NoteFonts.kind).map { NSTextList(markerFormat: NoteFonts.markerFormat($0), options: 0) }
                result.addAttribute(.paragraphStyle, value: NoteFonts.paragraph(lists: kinds, quote: false), range: range)
            }
        }
        return result
    }
}

// MARK: The text view

final class NoteTextView: NSTextView {
    /// The note this editor writes to. nil until a new note gets its first character.
    var noteID: UUID?
    /// Typed or formatted since the last save.
    var isDirty = false
    weak var model: AppModel?
    /// Replaced by the editor for another note: it must never take the cursor again.
    var isRetired = false

    /// Puts the cursor here, unless this editor is on its way out.
    func takeFocus() {
        guard !isRetired, let window else { return }
        window.makeFirstResponder(self)
    }
    /// The note's updatedAt when this editor last matched it. An older value
    /// means the note was changed in the other editor (panel or popover).
    var syncedAt = Date.distantPast
    /// A list or quote chosen on an empty line. TextKit drops lists from the
    /// typing attributes, so this goes on the line with its first character.
    var pendingParagraph: NSParagraphStyle?

    static func make() -> NoteTextView {
        let view = NoteTextView(usingTextLayoutManager: true)
        view.isRichText = true
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticLinkDetectionEnabled = true
        view.usesFindBar = false
        view.textContainerInset = NSSize(width: Space.xs, height: Space.sm)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.typingAttributes = NoteFonts.typing
        view.setAccessibilityLabel("Note")
        return view
    }

    func load(_ text: NSAttributedString) {
        textStorage?.setAttributedString(text)
        typingAttributes = text.length > 0 ? text.attributes(at: text.length - 1, effectiveRange: nil) : NoteFonts.typing
        if text.length == 0 { typingAttributes = NoteFonts.typing }
        undoManager?.removeAllActions()
        setSelectedRange(NSRange(location: text.length, length: 0))
        isDirty = false
        NoteFormat.refreshState(self)
    }

    // A bar to the left of each block quote.
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let storage = textStorage, storage.length > 0, let layout = textLayoutManager,
              let content = layout.textContentManager else { return }
        NSColor.tertiaryLabelColor.setFill()
        storage.enumerateAttribute(.noteQuote, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value != nil,
                  let start = content.location(content.documentRange.location, offsetBy: range.location),
                  let end = content.location(start, offsetBy: range.length),
                  let textRange = NSTextRange(location: start, end: end) else { return }
            var box = NSRect.null
            layout.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
                box = box.union(frame)
                return true
            }
            guard !box.isNull else { return }
            let x = textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0)
            let bar = NoteFonts.quoteBar
            NSBezierPath(roundedRect: NSRect(x: x, y: box.minY + textContainerOrigin.y, width: bar, height: box.height),
                         xRadius: bar / 2, yRadius: bar / 2).fill()
        }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became, !isRetired { model?.noteTextView = self }
        return became
    }

    // The edit keys work without an Edit menu in front: the panel doesn't make Toolbelt the active app.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shift = flags == [.command, .shift]
        guard flags == .command || shift else { return super.performKeyEquivalent(with: event) }
        switch (event.charactersIgnoringModifiers?.lowercased(), shift) {
        case ("c", false): copy(nil)
        case ("v", false): paste(nil)
        case ("x", false): cut(nil)
        case ("a", false): selectAll(nil)
        case ("z", false): undoManager?.undo()
        case ("z", true): undoManager?.redo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    // Tab and Shift-Tab indent and outdent a list.
    override func insertTab(_ sender: Any?) {
        if NoteFormat.isInList(self) { NoteFormat.run(.indent, in: self) } else { super.insertTab(sender) }
    }

    override func insertBacktab(_ sender: Any?) {
        if NoteFormat.isInList(self) { NoteFormat.run(.outdent, in: self) } else { super.insertBacktab(sender) }
    }

    // Typing "* ", "- " or "1. " at the start of a line starts a list.
    override func insertText(_ string: Any, replacementRange: NSRange) {
        if (string as? String) == " ", replacementRange.location == NSNotFound || replacementRange.length == 0,
           NoteFormat.startListFromTyping(in: self) { return }
        super.insertText(string, replacementRange: replacementRange)
        if let paragraph = pendingParagraph, let storage = textStorage {
            pendingParagraph = nil
            let line = (self.string as NSString).paragraphRange(for: selectedRange())
            storage.addAttribute(.paragraphStyle, value: paragraph, range: line)
            typingAttributes[.paragraphStyle] = paragraph
            didChangeText()
        }
    }

    override func paste(_ sender: Any?) {
        let board = NSPasteboard.general
        guard board.availableType(from: [.rtf, .rtfd, .html]) != nil,
              let pasted = board.readObjects(forClasses: [NSAttributedString.self])?.first as? NSAttributedString else {
            super.paste(sender)
            return
        }
        let clean = NoteArchive.cleaned(pasted)
        let range = selectedRange()
        guard shouldChangeText(in: range, replacementString: clean.string) else { return }
        textStorage?.replaceCharacters(in: range, with: clean)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + clean.length, length: 0))
    }

    override func copy(_ sender: Any?) {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return super.copy(sender) }
        let part = storage.attributedSubstring(from: range)
        let board = NSPasteboard.general
        board.clearContents()
        if let rtf = NoteArchive.rtf(part) { board.setData(rtf, forType: .rtf) }
        board.setString(NoteArchive.plainText(part), forType: .string)
    }

    override func cut(_ sender: Any?) {
        guard selectedRange().length > 0 else { return }
        copy(sender)
        insertText("", replacementRange: selectedRange())
    }
}

// MARK: Formatting

@MainActor
enum NoteFormat {
    /// The paragraphs the selection touches.
    private static func paragraphs(_ view: NSTextView) -> NSRange {
        let string = view.string as NSString
        return string.paragraphRange(for: view.selectedRange())
    }

    private static func paragraphStyle(_ view: NSTextView, at location: Int) -> NSParagraphStyle {
        if let pending = (view as? NoteTextView)?.pendingParagraph, view.selectedRange().length == 0 { return pending }
        guard let storage = view.textStorage, storage.length > 0 else {
            return view.typingAttributes[.paragraphStyle] as? NSParagraphStyle ?? .default
        }
        // After a final line break the cursor sits on a new, empty line of its own.
        if location >= storage.length, (storage.string as NSString).character(at: storage.length - 1) == 10 {
            return view.typingAttributes[.paragraphStyle] as? NSParagraphStyle ?? .default
        }
        return storage.attribute(.paragraphStyle, at: min(location, storage.length - 1), effectiveRange: nil) as? NSParagraphStyle ?? .default
    }

    private static func attribute(_ view: NSTextView, _ key: NSAttributedString.Key, at location: Int) -> Any? {
        guard let storage = view.textStorage, storage.length > 0, location < storage.length else {
            return view.typingAttributes[key]
        }
        return storage.attribute(key, at: location, effectiveRange: nil)
    }

    static func isInList(_ view: NSTextView) -> Bool {
        !paragraphStyle(view, at: view.selectedRange().location).textLists.isEmpty
    }

    /// Changes the text so Undo can take it back, then tells the editor it changed.
    private static func edit(_ view: NSTextView, _ range: NSRange, _ change: (NSTextStorage) -> Void) {
        guard let storage = view.textStorage, view.shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        change(storage)
        storage.endEditing()
        view.didChangeText()
    }

    static func run(_ command: NoteCommand, in view: NSTextView) {
        switch command {
        case .bold: toggleTrait(.boldFontMask, in: view)
        case .italic: toggleTrait(.italicFontMask, in: view)
        case .underline: toggleLine(.underlineStyle, in: view)
        case .strikethrough: toggleLine(.strikethroughStyle, in: view)
        case .style(let style): apply(style, in: view)
        case .list(let list): toggle(list, in: view)
        case .quote: toggleQuote(in: view)
        case .indent: indent(by: 1, in: view)
        case .outdent: indent(by: -1, in: view)
        }
        refreshState(view)
    }

    // Bold and italic

    private static func toggleTrait(_ trait: NSFontTraitMask, in view: NSTextView) {
        let manager = NSFontManager.shared
        let range = view.selectedRange()
        guard range.length > 0, let storage = view.textStorage else {
            let font = view.typingAttributes[.font] as? NSFont ?? NoteFonts.font(.body)
            let on = manager.traits(of: font).contains(trait)
            view.typingAttributes[.font] = on ? manager.convert(font, toNotHaveTrait: trait) : manager.convert(font, toHaveTrait: trait)
            return
        }
        var allOn = true
        storage.enumerateAttribute(.font, in: range) { value, _, stop in
            if let font = value as? NSFont, !manager.traits(of: font).contains(trait) { allOn = false; stop.pointee = true }
        }
        edit(view, range) { storage in
            storage.enumerateAttribute(.font, in: range) { value, run, _ in
                let font = value as? NSFont ?? NoteFonts.font(.body)
                storage.addAttribute(.font, value: allOn ? manager.convert(font, toNotHaveTrait: trait) : manager.convert(font, toHaveTrait: trait), range: run)
            }
        }
    }

    // Underline and strikethrough

    private static func toggleLine(_ key: NSAttributedString.Key, in view: NSTextView) {
        let range = view.selectedRange()
        guard range.length > 0, let storage = view.textStorage else {
            let on = (view.typingAttributes[key] as? Int ?? 0) != 0
            view.typingAttributes[key] = on ? nil : NSUnderlineStyle.single.rawValue
            return
        }
        var allOn = true
        storage.enumerateAttribute(key, in: range) { value, _, stop in
            if (value as? Int ?? 0) == 0 { allOn = false; stop.pointee = true }
        }
        edit(view, range) { storage in
            if allOn { storage.removeAttribute(key, range: range) } else { storage.addAttribute(key, value: NSUnderlineStyle.single.rawValue, range: range) }
        }
    }

    // Title, Heading, Subheading, Body, Monostyled

    private static func apply(_ style: NoteStyle, in view: NSTextView) {
        let range = paragraphs(view)
        if range.length > 0 {
            edit(view, range) { storage in
                storage.enumerateAttribute(.font, in: range) { value, run, _ in
                    storage.addAttribute(.font, value: NoteFonts.font(style, like: value as? NSFont), range: run)
                }
                if style == .body { storage.removeAttribute(.noteStyle, range: range) }
                else { storage.addAttribute(.noteStyle, value: style.rawValue, range: range) }
            }
        }
        view.typingAttributes[.font] = NoteFonts.font(style, like: view.typingAttributes[.font] as? NSFont)
        view.typingAttributes[.noteStyle] = style == .body ? nil : style.rawValue
    }

    // Lists

    private static func setParagraphs(_ view: NSTextView, _ range: NSRange, _ make: (NSParagraphStyle, Bool) -> NSParagraphStyle) {
        let quoteNow = attribute(view, .noteQuote, at: range.location) != nil
        if range.length > 0 {
            var lines: [NSRange] = []
            (view.string as NSString).enumerateSubstrings(in: range, options: [.byParagraphs, .substringNotRequired]) { _, _, enclosing, _ in
                if enclosing.length > 0 { lines.append(enclosing) }
            }
            edit(view, range) { storage in
                for line in lines {
                    let old = storage.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as? NSParagraphStyle ?? .default
                    let quote = storage.attribute(.noteQuote, at: line.location, effectiveRange: nil) != nil
                    storage.addAttribute(.paragraphStyle, value: make(old, quote), range: line)
                }
            }
        }
        // The cursor at the very end, on an empty line, has no characters to change.
        if range.length == 0 || view.selectedRange().location == view.string.utf16.count {
            let old = paragraphStyle(view, at: view.selectedRange().location)
            let new = make(old, quoteNow)
            view.typingAttributes[.paragraphStyle] = new
            // An empty last line has no characters to hold it yet.
            let string = view.string as NSString
            let line = string.paragraphRange(for: view.selectedRange())
            if line.length == 0 || string.substring(with: line).allSatisfy(\.isNewline) {
                (view as? NoteTextView)?.pendingParagraph = new
            }
        }
    }

    private static func toggle(_ list: NoteList, in view: NSTextView) {
        let range = paragraphs(view)
        let current = paragraphStyle(view, at: range.location).textLists
        let turnOff = current.last.map(NoteFonts.kind) == list
        // Join the list just above, so numbering carries on.
        var shared = NSTextList(markerFormat: NoteFonts.markerFormat(list), options: 0)
        if !turnOff, range.location > 0,
           let above = (view.textStorage?.attribute(.paragraphStyle, at: range.location - 1, effectiveRange: nil) as? NSParagraphStyle)?.textLists.first,
           NoteFonts.kind(of: above) == list {
            shared = above
        }
        setParagraphs(view, range) { _, quote in
            NoteFonts.paragraph(lists: turnOff ? [] : [shared], quote: quote)
        }
    }

    private static func indent(by step: Int, in view: NSTextView) {
        setParagraphs(view, paragraphs(view)) { old, quote in
            var lists = old.textLists
            if step > 0, let last = lists.last, lists.count < 6 {
                lists.append(NSTextList(markerFormat: last.markerFormat == .disc ? .circle : last.markerFormat, options: 0))
            } else if step < 0 {
                lists = Array(lists.dropLast())
            }
            return NoteFonts.paragraph(lists: lists, quote: quote)
        }
    }

    // Block quote

    private static func toggleQuote(in view: NSTextView) {
        let range = paragraphs(view)
        let on = attribute(view, .noteQuote, at: range.location) != nil
        setParagraphs(view, range) { old, _ in NoteFonts.paragraph(lists: old.textLists, quote: !on) }
        if range.length > 0 {
            edit(view, range) { storage in
                if on { storage.removeAttribute(.noteQuote, range: range) } else { storage.addAttribute(.noteQuote, value: true, range: range) }
            }
        }
        view.typingAttributes[.noteQuote] = on ? nil : true
        view.needsDisplay = true
    }

    /// "* ", "- " or "1. " typed at the start of a plain line: the marker goes and the line becomes a list.
    static func startListFromTyping(in view: NSTextView) -> Bool {
        let cursor = view.selectedRange()
        guard cursor.length == 0 else { return false }
        let string = view.string as NSString
        let line = string.paragraphRange(for: NSRange(location: cursor.location, length: 0))
        let typed = string.substring(with: NSRange(location: line.location, length: cursor.location - line.location))
        guard let list = NoteRules.listTrigger(typed + " "), !isInList(view) else { return false }
        let marker = NSRange(location: line.location, length: typed.utf16.count)
        guard view.shouldChangeText(in: marker, replacementString: "") else { return false }
        view.textStorage?.replaceCharacters(in: marker, with: "")
        view.didChangeText()
        view.setSelectedRange(NSRange(location: line.location, length: 0))
        run(.list(list), in: view)
        return true
    }

    /// Reads the formatting at the cursor into NoteFormatState.
    static func refreshState(_ view: NSTextView) {
        let state = NoteFormatState.shared
        let location = view.selectedRange().location
        let selecting = view.selectedRange().length > 0
        func value(_ key: NSAttributedString.Key) -> Any? {
            selecting ? attribute(view, key, at: location) : (view.typingAttributes[key] ?? nil)
        }
        let font = value(.font) as? NSFont
        let traits = font.map { NSFontManager.shared.traits(of: $0) } ?? []
        let style = NoteStyle(rawValue: attribute(view, .noteStyle, at: selecting ? location : max(location - 1, 0)) as? String ?? "")
        state.bold = traits.contains(.boldFontMask) && (style ?? .body) != .title && style != .heading
        state.italic = traits.contains(.italicFontMask)
        state.underline = (value(.underlineStyle) as? Int ?? 0) != 0
        state.strikethrough = (value(.strikethroughStyle) as? Int ?? 0) != 0
        state.style = (view.typingAttributes[.noteStyle] as? String).flatMap(NoteStyle.init) ?? style ?? .body
        state.list = paragraphStyle(view, at: location).textLists.last.map(NoteFonts.kind)
        state.quote = attribute(view, .noteQuote, at: location) != nil || view.typingAttributes[.noteQuote] != nil
    }
}

// MARK: SwiftUI

/// The editor in Quick Note. A new one is made for each note (see noteEditorID).
struct NoteEditor: NSViewRepresentable {
    @Environment(AppModel.self) private var model
    /// Changes to put the cursor here.
    let focus: Int

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        let view = NoteTextView.make()
        view.delegate = context.coordinator
        view.model = model
        scroll.documentView = view
        let note = model.currentNote()
        view.noteID = note?.uuid
        view.load(note.map(NoteArchive.text) ?? NSAttributedString())
        view.syncedAt = note?.updatedAt ?? .distantPast
        model.noteTextView = view
        context.coordinator.focus = focus
        DispatchQueue.main.async { view.takeFocus() }
        return scroll
    }

    /// The editor is going away (another note, another tool, the popover closed): save what it holds.
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        guard let view = scroll.documentView as? NoteTextView else { return }
        view.isRetired = true
        // Leaving with the cursor would leave it nowhere: hand it to the editor that replaced this one.
        if let window = view.window, window.firstResponder === view,
           let next = coordinator.model.noteTextView, next !== view, !next.isRetired {
            window.makeFirstResponder(next)
        }
        if coordinator.model.unsavedNoteView === view { coordinator.model.saveNotes() }
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard context.coordinator.focus != focus, let view = scroll.documentView as? NoteTextView else { return }
        context.coordinator.focus = focus
        // Opened again: catch up with changes made in the other editor.
        if !view.isDirty, let id = view.noteID, let note = model.note(id: id), note.updatedAt > view.syncedAt {
            let selection = view.selectedRange()
            view.load(NoteArchive.text(of: note))
            view.syncedAt = note.updatedAt
            if NSMaxRange(selection) <= view.string.utf16.count { view.setSelectedRange(selection) }
        }
        DispatchQueue.main.async { view.takeFocus() }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: AppModel
        var focus = 0

        init(model: AppModel) { self.model = model }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NoteTextView else { return }
            view.isDirty = true
            model.noteEdited(view)
            NoteFormat.refreshState(view)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            NoteFormat.refreshState(view)
        }
    }
}

/// The Aa popover: text styles on top, then paragraph styles, lists and quote.
struct NoteFormatMenu: View {
    let run: (NoteCommand) -> Void
    private var state = NoteFormatState.shared

    init(run: @escaping (NoteCommand) -> Void) { self.run = run }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.xs) {
                trait(.bold, "bold", "Bold", on: state.bold)
                trait(.italic, "italic", "Italic", on: state.italic)
                trait(.underline, "underline", "Underline", on: state.underline)
                trait(.strikethrough, "strikethrough", "Strikethrough", on: state.strikethrough)
            }
            .padding(Space.sm)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(NoteStyle.allCases, id: \.self) { style in
                    row(.style(style), checked: state.style == style) {
                        Text(style.title).font(font(style))
                    }
                }
                ForEach(NoteList.allCases, id: \.self) { list in
                    row(.list(list), checked: state.list == list) {
                        Text("\(list.marker(1))  \(list.title)")
                    }
                }
            }
            .padding(.vertical, Space.xs)
            Divider()
            row(.quote, checked: state.quote) {
                HStack(spacing: Space.sm) {
                    Capsule().fill(.tertiary).frame(width: NoteFonts.quoteBar, height: Space.lg)
                    Text("Block Quote")
                }
            }
            .padding(.vertical, Space.xs)
        }
        .frame(width: Space.section * 7)
        .padding(.vertical, Space.xs)
    }

    private func font(_ style: NoteStyle) -> Font {
        switch style {
        case .title: .title.bold()
        case .heading: .title2.bold()
        case .subheading: .title3.weight(.semibold)
        case .body: .body
        case .mono: .body.monospaced()
        }
    }

    private func trait(_ command: NoteCommand, _ symbol: String, _ name: String, on: Bool) -> some View {
        Button {
            run(command)
        } label: {
            Label(name, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: Space.xxl + Space.xs)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(on ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.primary))
        .background {
            if on { RoundedRectangle(cornerRadius: Radius.row).fill(Palette.accent) }
        }
        .help("\(name) (\(command.shortcut))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func row(_ command: NoteCommand, checked: Bool, @ViewBuilder label: () -> some View) -> some View {
        Button {
            run(command)
        } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: "checkmark")
                    .font(.callout.weight(.semibold))
                    .opacity(checked ? 1 : 0)
                    .frame(width: Space.lg)
                    .accessibilityHidden(true)
                label()
                Spacer(minLength: Space.sm)
                Text(command.shortcut)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .contentShape(.rect)
        }
        .buttonStyle(NoteMenuRowStyle())
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

/// A menu row that highlights under the pointer, like a menu.
private struct NoteMenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .background {
                    if hovered || configuration.isPressed {
                        RoundedRectangle(cornerRadius: Radius.row).fill(.fill.tertiary)
                            .padding(.horizontal, Space.xs)
                    }
                }
                .onHover { hovered = $0 }
        }
    }
}
