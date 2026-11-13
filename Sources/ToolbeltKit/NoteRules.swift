import Foundation

/// The words Quick Note shows for a note, and how its list is ordered and searched.
public enum NoteRules {
    public static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    /// The first line with something on it, or "New Note".
    public static func title(_ text: String) -> String {
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return trimmed }
        }
        return "New Note"
    }

    /// "1 word", "12 words".
    public static func wordCount(_ text: String) -> String {
        let count = text.split(whereSeparator: \.isWhitespace).count
        return count == 1 ? "1 word" : "\(count) words"
    }

    // MARK: The list

    /// Pinned notes first, then the most recently changed.
    public static func order(_ notes: [NoteSummary]) -> [UUID] {
        notes.sorted { a, b in
            a.isPinned != b.isPinned ? a.isPinned : a.updatedAt > b.updatedAt
        }.map(\.id)
    }

    /// The notes in the order the list showed when it was last arranged, so a
    /// note doesn't jump to the top while it's being typed in. Notes the list
    /// hasn't seen yet (just made) go first.
    public static func arrange(_ ids: [UUID], frozen: [UUID]) -> [UUID] {
        let place = Dictionary(frozen.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let new = ids.filter { place[$0] == nil }
        return new + ids.filter { place[$0] != nil }.sorted { place[$0]! < place[$1]! }
    }

    /// A search finds a note by any of its words, ignoring case and accents,
    /// or by its title even with a typo.
    public static func matches(_ query: String, text: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let words = query.split(whereSeparator: \.isWhitespace)
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if words.allSatisfy({ text.range(of: $0, options: options) != nil }) { return true }
        return FuzzyMatch.match(query, in: title(text)) != nil
    }

    // MARK: Formatting

    /// What typing a marker and a space at the start of a line turns into:
    /// "* " a bulleted list, "- " a dashed one, "1. " a numbered one.
    public static func listTrigger(_ lineStart: String) -> NoteList? {
        switch lineStart {
        case "* ", "• ": .bulleted
        case "- ", "– ": .dashed
        case "1. ", "1) ": .numbered
        default: nil
        }
    }

    /// Item numbers for a run of paragraphs: each numbered list counts from 1,
    /// and any other paragraph ends it.
    public static func numbers(_ lists: [NoteList?]) -> [Int?] {
        var count = 0
        return lists.map { list in
            guard let list else { count = 0; return nil }
            guard list == .numbered else { count = 0; return 1 }
            count += 1
            return count
        }
    }

    /// The note as plain text with its list markers, for pasting into apps
    /// that don't take formatting.
    public static func plainText(_ paragraphs: [(text: String, list: NoteList?)]) -> String {
        let numbers = numbers(paragraphs.map(\.list))
        return zip(paragraphs, numbers).map { paragraph, number in
            guard let list = paragraph.list else { return paragraph.text }
            return list.marker(number ?? 1) + " " + paragraph.text
        }.joined(separator: "\n")
    }
}

/// A note as the list sees it.
public struct NoteSummary: Sendable, Equatable {
    public var id: UUID
    public var text: String
    public var isPinned: Bool
    public var updatedAt: Date

    public init(id: UUID, text: String, isPinned: Bool = false, updatedAt: Date) {
        self.id = id
        self.text = text
        self.isPinned = isPinned
        self.updatedAt = updatedAt
    }
}

/// The kinds of list in the Format menu.
public enum NoteList: String, CaseIterable, Sendable {
    case bulleted, dashed, numbered

    public var title: String {
        switch self {
        case .bulleted: "Bulleted List"
        case .dashed: "Dashed List"
        case .numbered: "Numbered List"
        }
    }

    /// The marker before an item, as plain text.
    public func marker(_ number: Int) -> String {
        switch self {
        case .bulleted: "•"
        case .dashed: "–"
        case .numbered: "\(number)."
        }
    }
}

/// The paragraph styles in the Format menu.
public enum NoteStyle: String, CaseIterable, Sendable {
    case title, heading, subheading, body, mono

    public var title: String {
        switch self {
        case .title: "Title"
        case .heading: "Heading"
        case .subheading: "Subheading"
        case .body: "Body"
        case .mono: "Monostyled"
        }
    }
}
