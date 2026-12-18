import Foundation

/// The metrics of the path bar row and the Info panel (the lines are named per group).
public enum InfoMetrics {
    // The path bar row
    public static let pathRowPaddingInline = 10.0
    public static let pathRowGap = 8.0
    public static let statusMarginLeft = 12.0
    public static let segmentHeight = 20.0
    public static let segmentPaddingInline = 6.0
    public static let segmentMaxWidth = 220.0
    public static let activeSegmentMaxWidth = 320.0
    public static let separatorHeight = 22.0
    public static let separatorMinWidth = 16.0
    public static let itemGap = 2.0
    public static let widthSafetyMargin = 8.0
    public static let separatorSlotWidth = 20.0
    public static let segmentClickDelay = 0.25
    public static let collapseAfter = 4
    public static let folderMenuMinWidth = 200.0
    public static let folderMenuMaxWidth = 360.0
    public static let folderMenuLimit = 300
    public static let folderMenuLoadingDelay = 0.3
    public static let folderMenuGap = 6.0
    public static let suggestionDebounce = 0.35
    public static let suggestionLimit = 12
    public static let suggestionsMaxHeight = 360.0
    public static let suggestionsGap = 4.0

    // Folder sizes
    /// How long a measurement runs before its stop ring shows, so a quick one shows only its size.
    public static let calculatingDelay = 0.3

    // The Info panel
    public static let panelInset = 16.0
    public static let panelHeaderHeight = 32.0
    /// The title of the panel in a window of its own, past the window's three buttons.
    public static let popOutTitleX = 78.0
    /// The header's buttons, close and the window of its own: as large as a toolbar's small symbols read.
    public static let closeButton = 24.0
    public static let closeIcon = 13.0
    public static let heroIconBox = 104.0
    public static let heroIcon = 88.0
    public static let heroStackBox = 96.0
    public static let heroStackIcon = 72.0
    public static let heroGap = 6.0
    public static let openButtonHeight = 24.0
    public static let openChevronWidth = 26.0
    /// Above and below a row's text: the rows have no rules between them.
    public static let rowPaddingBlock = 4.0
    public static let rowGap = 12.0
    /// Above and below the rule between two sections.
    public static let sectionGap = 10.0
    public static let sectionTitleGap = 2.0
    /// Where's copy button, and its glyph.
    public static let copyButton = 16.0
    public static let copyIcon = 11.0
    public static let spinnerDelay = 0.3
    public static let fetchDelay = 0.08
    /// How long the panel and the row keep showing the item they showed while another one's answers come: within it
    /// they change once, whole; past it they show the new item with dashes where answers are still to come. Under the
    /// tenth of a second within which a change still reads as immediate.
    public static let holdGrace = 0.1
    /// Answers that come within one frame of each other are shown in one change (at 120 Hz).
    public static let frameInterval = 1.0 / 120
    public static let propertiesCacheLimit = 200
    public static let openWithPatience = 0.25
}

public struct PathbarSegment: Equatable, Sendable {
    public var label: String
    /// Nil for the segment that says no folder is selected, which goes nowhere.
    public var path: DiskPath?

    public init(label: String, path: DiskPath?) {
        self.label = label
        self.path = path
    }
}

public enum PathBarItem: Equatable, Sendable {
    case segment(PathbarSegment, isActive: Bool, maxWidth: Double?)
    case collapsed(hiddenCount: Int)
}

public enum PathBarModel {
    /// A folder's name as the tab and the toolbar say it: the startup disk's name for `/`, "Trash" for a Trash folder.
    public static func label(
        _ path: DiskPath, homePath: DiskPath? = nil, startupDiskName: String = VolumePaths.defaultStartupDiskName
    ) -> String {
        TabText.folderDisplayName(path, homePath: homePath ?? "", startupDiskName: startupDiskName)
    }

    /// The folder a segment is in ("/" for the folders at the top of the disk).
    public static func parentPath(_ path: DiskPath) -> DiskPath {
        // By bytes, as `segments` goes (below).
        let text = path.string
        guard let slash = text.utf8.lastIndex(of: UInt8(ascii: "/")), slash != text.startIndex else { return "/" }
        return DiskPath(String(text[..<slash]))
    }

    /// One per folder from the top of the disk, a path on another volume starting at that volume.
    /// The Trash is one place on every disk: its path starts at a segment called Trash, which goes to the Trash.
    public static func segments(
        _ path: DiskPath?, homePath: DiskPath? = nil, startupDiskName: String = VolumePaths.defaultStartupDiskName
    ) -> [PathbarSegment] {
        // Cut by the text's bytes (below); each segment's path is made from them.
        guard let path, !path.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return [PathbarSegment(label: "No folder selected", path: nil)]
        }
        if path.isRoot { return [PathbarSegment(label: startupDiskName, path: "/")] }
        // None for no home (or an empty one).
        let homeTrash = homePath.map { FavoriteLabel.trashPath(homePath: $0) }.flatMap { $0.string.isEmpty ? nil : $0 }
        if let homeTrash, path.isAtOrInside(homeTrash) {
            return inTrash(start: homeTrash, rest: folders(dropBytes(path, homeTrash)), trashPath: homeTrash)
        }
        let root = VolumePaths.volumeRootPath(path)
        let rest = root.isRoot ? path.string[...] : dropBytes(path, root)
        var result = [PathbarSegment(label: label(root, startupDiskName: startupDiskName), path: root)]
        var current = root.isRoot ? "" : root.string
        let parts = folders(rest)
        if !root.isRoot && parts.count > 1 && parts[0] == ".Trashes" {
            let own = DiskPath("\(root.string)/.Trashes/\(parts[1])")
            return inTrash(start: own, rest: parts.dropFirst(2), trashPath: homeTrash ?? own)
        }
        for part in parts {
            current += "/" + part
            result.append(PathbarSegment(label: String(part), path: DiskPath(current)))
        }
        return result
    }

    /// What is in a Trash folder at `start` (the names after it, `rest`), after the segment of the Trash.
    private static func inTrash(
        start: DiskPath, rest: some Sequence<Substring>, trashPath: DiskPath
    ) -> [PathbarSegment] {
        var result = [PathbarSegment(label: "Trash", path: trashPath)]
        var current = start.string
        for part in rest {
            current += "/" + part
            result.append(PathbarSegment(label: String(part), path: DiskPath(current)))
        }
        return result
    }

    // A path is compared, cut and split by its bytes, not its Characters: a name that starts with a combining mark
    // ("\u{301}x") joins the slash before it into one Character, which a comparison of Characters doesn't take for a
    // slash.

    /// What follows `folder` in `path`, which is at or inside it.
    private static func dropBytes(_ path: DiskPath, _ folder: DiskPath) -> Substring {
        path.string[path.string.utf8.index(path.string.utf8.startIndex, offsetBy: folder.string.utf8.count)...]
    }

    private static func folders(_ path: Substring) -> [Substring] {
        path.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: true).map { Substring($0) }
    }

    /// How wide a segment is: its measured text and its padding, capped unless `uncapped`.
    public typealias Measure = (_ label: String, _ isActive: Bool, _ collapsed: Bool, _ uncapped: Bool) -> Double

    static func width(of items: [PathBarItem], measure: Measure) -> Double {
        items.enumerated().reduce(0) { total, pair in
            let separator = pair.offset > 0 ? InfoMetrics.separatorSlotWidth : 0
            switch pair.element {
            case .collapsed: return total + separator + measure("…", false, true, false)
            case .segment(let segment, let isActive, _):
                return total + separator + measure(segment.label, isActive, false, false)
            }
        }
    }

    private static func collapsedItems(_ segments: [PathbarSegment], includeRoot: Bool, tailCount: Int) -> [PathBarItem]
    {
        var items: [PathBarItem] = []
        let hiddenStart = includeRoot ? 1 : 0
        let tailStart = max(hiddenStart, segments.count - tailCount)
        let hidden = max(0, tailStart - hiddenStart)
        if includeRoot {
            guard let root = segments.first else { return items }
            items.append(.segment(root, isActive: false, maxWidth: nil))
        }
        if hidden > 0 { items.append(.collapsed(hiddenCount: hidden)) }
        for index in tailStart..<segments.count {
            items.append(.segment(segments[index], isActive: index == segments.count - 1, maxWidth: nil))
        }
        return items
    }

    /// With more than four segments the middle ones collapse behind "…" when the bar is too
    /// narrow, keeping the tail.
    public static func visibleItems(
        _ segments: [PathbarSegment], availableWidth: Double, expanded: Bool, measure: Measure
    ) -> [PathBarItem] {
        let full = segments.enumerated().map {
            PathBarItem.segment($0.element, isActive: $0.offset == segments.count - 1, maxWidth: nil)
        }
        let effective = max(0, availableWidth - InfoMetrics.widthSafetyMargin)
        if expanded || segments.count <= InfoMetrics.collapseAfter { return full }
        if effective <= 0 { return collapsedItems(segments, includeRoot: false, tailCount: 1) }
        if width(of: full, measure: measure) <= effective { return full }
        for tail in stride(from: segments.count - 2, through: 1, by: -1) {
            let candidate = collapsedItems(segments, includeRoot: true, tailCount: tail)
            if width(of: candidate, measure: measure) <= effective { return candidate }
        }
        for tail in stride(from: segments.count - 1, through: 1, by: -1) {
            let candidate = collapsedItems(segments, includeRoot: false, tailCount: tail)
            if width(of: candidate, measure: measure) <= effective { return candidate }
        }
        return collapsedItems(segments, includeRoot: false, tailCount: 1)
    }

    /// A long name is cut at the usual width; the room left in the row goes back to those
    /// names, from the current folder backwards.
    public static func resolve(
        _ segments: [PathbarSegment], availableWidth: Double, expanded: Bool, measure: Measure
    ) -> [PathBarItem] {
        let items = visibleItems(segments, availableWidth: availableWidth, expanded: expanded, measure: measure)
        if expanded { return items }
        var room = availableWidth - InfoMetrics.widthSafetyMargin - width(of: items, measure: measure)
        guard room > 0 else { return items }
        var widened = items
        for index in stride(from: widened.count - 1, through: 0, by: -1) where room > 0 {
            guard case .segment(let segment, let isActive, _) = widened[index] else { continue }
            let capped = measure(segment.label, isActive, false, false)
            let natural = measure(segment.label, isActive, false, true)
            if natural <= capped { continue }
            let width = min(natural, capped + room)
            room -= width - capped
            widened[index] = .segment(segment, isActive: isActive, maxWidth: width)
        }
        return widened
    }

    /// "Show 2 More Folders".
    public static func showHiddenLabel(_ count: Int) -> String {
        "Show \(FormatLocale.count(count)) More \(count == 1 ? "Folder" : "Folders")"
    }

    /// The path bar's and the status text's widths in the row: the path bar takes what the status text leaves, but
    /// at least `pathKeeps` (what the bar's give-way kept for it, so a status text that was let stay whole fits), and
    /// the status text shrinks to fit.
    public static func rowLayout(contentWidth: Double, statusWidth: Double?, pathKeeps: Double) -> (
        path: Double, status: Double
    ) {
        guard let statusWidth, statusWidth > 0 else { return (contentWidth, 0) }
        let spacing = InfoMetrics.pathRowGap + InfoMetrics.statusMarginLeft
        let path = max(min(pathKeeps, contentWidth), contentWidth - spacing - statusWidth)
        let status = max(0, min(statusWidth, contentWidth - path - spacing))
        return (path, status)
    }
}

/// A subfolder of the path bar's folder menu.
public struct PathbarFolder: Equatable, Sendable {
    public var path: DiskPath
    public var name: String

    public init(path: DiskPath, name: String) {
        self.path = path
        self.name = name
    }
}

public enum PathbarFolderMenuModel {
    public struct Limited: Equatable, Sendable {
        public var shown: [PathbarFolder]
        public var hiddenBefore: Int
        public var hiddenAfter: Int

        public init(shown: [PathbarFolder], hiddenBefore: Int, hiddenAfter: Int) {
            self.shown = shown
            self.hiddenBefore = hiddenBefore
            self.hiddenAfter = hiddenAfter
        }
    }

    /// At most 300, centered on the ticked folder.
    public static func limit(_ folders: [PathbarFolder], activePath: DiskPath?) -> Limited {
        let max = InfoMetrics.folderMenuLimit
        if folders.count <= max { return Limited(shown: folders, hiddenBefore: 0, hiddenAfter: 0) }
        let active = Swift.max(0, folders.firstIndex { $0.path == activePath } ?? 0)
        let start = Swift.max(0, Swift.min(folders.count - max, active - max / 2))
        return Limited(
            shown: Array(folders[start..<(start + max)]), hiddenBefore: start, hiddenAfter: folders.count - start - max)
    }

    public static func hiddenLabel(_ count: Int) -> String {
        "\(FormatLocale.count(count)) more \(count == 1 ? "folder" : "folders")"
    }
}

/// The path editor's draft and suggestions.
public struct PathSuggestionState: Equatable, Sendable {
    public var draft: String
    public var preview: String?
    public var suggestions: [PathSuggestionRow] = []
    public var highlighted = -1

    public init(draft: String) { self.draft = draft }

    public var displayed: String { preview ?? draft }

    public mutating func setDraft(_ value: String) {
        preview = nil
        suggestions = []
        highlighted = -1
        draft = value
    }

    public mutating func receive(_ rows: [PathSuggestionRow]) {
        preview = nil
        highlighted = -1
        suggestions = rows
    }

    public mutating func clear() {
        preview = nil
        suggestions = []
        highlighted = -1
    }

    /// The field's text for a folder: its path with a slash after it.
    public static func slashed(_ path: DiskPath) -> String {
        path.string.utf8.last == UInt8(ascii: "/") ? path.string : path.string + "/"
    }

    /// What the editor opens on for a folder: its path with a slash after it; nothing for no folder.
    public static func opening(_ path: DiskPath?) -> String { path.map(slashed) ?? "" }

    /// The field's text after a key: as `setDraft`, except a "/" typed after a preview that already ends in one (a
    /// row under the pointer) isn't doubled. Returns the draft, for the field to show.
    public mutating func setTyped(_ value: String) -> String {
        var typed = value
        if let preview, preview.hasSuffix("/"), value == preview + "/" { typed = preview }
        setDraft(typed)
        return typed
    }

    public mutating func previewSuggestion(_ index: Int) {
        guard suggestions.indices.contains(index) else { return }
        highlighted = index
        preview = Self.slashed(suggestions[index].path)
    }

    public mutating func accept(_ row: PathSuggestionRow) {
        draft = Self.slashed(row.path)
        preview = nil
        suggestions = []
        highlighted = -1
    }

    /// ↓ and ↑ in the field: the next or previous suggestion, wrapping; from none ↓ starts at the first, ↑ at the last.
    public func nextIndex(down: Bool) -> Int? {
        guard !suggestions.isEmpty else { return nil }
        if highlighted < 0 { return down ? 0 : suggestions.count - 1 }
        return down ? (highlighted + 1) % suggestions.count : (highlighted - 1 + suggestions.count) % suggestions.count
    }

    /// The characters of the preview past what was typed, which are shown selected. Compares against the parsed path
    /// prefix so quoted or shell-escaped drafts keep their typed prefix unselected while retaining `draft` for Escape.
    public var previewSelection: NSRange? {
        guard let preview else { return nil }
        let shown = Array(preview.utf16)
        func sharedPrefix(_ candidate: String) -> Int {
            let typed = Array(candidate.utf16)
            var shared = 0
            while shared < min(typed.count, shown.count), typed[shared] == shown[shared] { shared += 1 }
            return shared
        }
        let parsed = PathText2.parseTypedPath(draft)
        var shared = max(sharedPrefix(draft), sharedPrefix(parsed.literal))
        if let fallback = parsed.unescapedFallback {
            shared = max(shared, sharedPrefix(fallback))
        }
        return NSRange(location: shared, length: shown.count - shared)
    }

    /// What Return submits from the path editor: either a highlighted suggestion row's exact path on disk, or typed
    /// text to be parsed.
    public var submittedTarget: PathBarSubmission? {
        if highlighted >= 0, suggestions.indices.contains(highlighted) {
            let path = suggestions[highlighted].path
            return path.string.isEmpty ? nil : .row(path)
        }
        let typed = PathText2.trimTypedPath(draft)
        return typed.isEmpty ? nil : .typed(typed)
    }

    /// Return: the highlighted suggestion's path, else the trimmed text; nil for an empty text. Text: what the field
    /// would hold.
    public var submission: String? {
        submittedTarget?.text
    }
}

public enum PathBarSubmission: Equatable, Sendable {
    /// A suggestion's folder, as its listing spells it.
    case row(DiskPath)
    /// Text typed, to be parsed.
    case typed(String)

    /// The submission as the field would hold it.
    public var text: String {
        switch self {
        case .row(let path): return path.string
        case .typed(let typed): return typed
        }
    }
}

public struct PathSuggestionRow: Equatable, Sendable {
    public var path: DiskPath
    public var name: String

    public init(path: DiskPath, name: String) {
        self.path = path
        self.name = name
    }
}

public enum PathText2 {
    /// Whether `path` starts with a path prefix ("/", "~", "." or "..") without trimming leading whitespace.
    public static func hasPathPrefix(_ path: String) -> Bool {
        let bytes = path.utf8
        guard let first = bytes.first else { return false }
        if first == UInt8(ascii: "/") || first == UInt8(ascii: "~") { return true }
        let head = bytes.prefix { $0 != UInt8(ascii: "/") }
        return head.elementsEqual(".".utf8) || head.elementsEqual("..".utf8)
    }

    /// Whether a quoted string starts with an explicit path prefix ("/", "~", "~/", ".", "./", ".." or "../").
    /// Rejects bare names like `'~draft'` that happen to start with a tilde.
    private static func hasQuotedPathPrefix(_ path: String) -> Bool {
        let bytes = Array(path.utf8)
        guard let first = bytes.first else { return false }
        if first == UInt8(ascii: "/") { return true }
        if first == UInt8(ascii: "~") { return bytes.count == 1 || bytes[1] == UInt8(ascii: "/") }
        let head = bytes.prefix { $0 != UInt8(ascii: "/") }
        return head.elementsEqual(".".utf8) || head.elementsEqual("..".utf8)
    }

    /// Trims leading and trailing whitespace (matching `JSString.isWhitespace`), except a trailing ASCII space escaped
    /// by an odd number of preceding backslashes (such as `/path/report\ `).
    public static func trimTypedPath(_ text: String) -> String {
        let units = Array(text.utf16)
        var lower = 0
        var upper = units.count
        while lower < upper, JSString.isWhitespace(units[lower]) { lower += 1 }
        while upper > lower, JSString.isWhitespace(units[upper - 1]) {
            if units[upper - 1] == 0x20 {
                var slashes = 0
                var k = upper - 2
                while k >= lower, units[k] == UInt16(UInt8(ascii: "\\")) {
                    slashes += 1
                    k -= 1
                }
                if slashes % 2 == 1 { break }
            }
            upper -= 1
        }
        return JSString.string(units[lower..<upper])
    }

    /// Unwraps a path enclosed in matching ASCII single or double quotes (`'...'` or `"..."`), handling standard shell
    /// escapes inside quotes (`'\''` and `'"'"'` in single quotes; `\"`, `\\`, `\$`, `` \` `` in double quotes).
    /// Returns the unwrapped string only when the inner text starts with a path prefix ("/", "~", "." or ".."),
    /// preserving any spaces inside the quotes and keeping all UTF-8 bytes (including accents) intact. Returns nil for
    /// unquoted text, bare names in quotes, unclosed quotes, or multiple separate quoted strings.
    public static func unwrapQuotedPath(_ text: String) -> String? {
        let trimmed = JSString.trimmed(text)
        let bytes = Array(trimmed.utf8)
        guard bytes.count >= 2 else { return nil }
        let quote = bytes[0]
        let single = UInt8(ascii: "'")
        let double = UInt8(ascii: "\"")
        let slash = UInt8(ascii: "\\")
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count - 2)
        if quote == single {
            var i = 1
            var closed = false
            while i < bytes.count {
                if bytes[i] == single {
                    if i + 1 == bytes.count {
                        closed = true
                        break
                    }
                    // Shell-escaped single quote inside single quotes: '\'' or '"'"'
                    if i + 2 < bytes.count && bytes[i + 1] == slash && bytes[i + 2] == single {
                        out.append(single)
                        if i + 3 == bytes.count {
                            closed = true
                            break
                        }
                        if bytes[i + 3] == single {
                            i += 4
                            continue
                        }
                        return nil
                    }
                    if i + 3 < bytes.count && bytes[i + 1] == double && bytes[i + 2] == single && bytes[i + 3] == double
                    {
                        out.append(single)
                        if i + 4 == bytes.count {
                            closed = true
                            break
                        }
                        if bytes[i + 4] == single {
                            i += 5
                            continue
                        }
                        return nil
                    }
                    return nil
                }
                out.append(bytes[i])
                i += 1
            }
            guard closed else { return nil }
        } else if quote == double {
            var i = 1
            var closed = false
            while i < bytes.count {
                let b = bytes[i]
                if b == slash, i + 1 < bytes.count {
                    let next = bytes[i + 1]
                    if next == double || next == slash || next == UInt8(ascii: "$") || next == UInt8(ascii: "`") {
                        out.append(next)
                        i += 2
                        continue
                    }
                    out.append(b)
                    i += 1
                    continue
                }
                if b == double {
                    guard i + 1 == bytes.count else { return nil }
                    closed = true
                    break
                }
                out.append(b)
                i += 1
            }
            guard closed else { return nil }
        } else {
            return nil
        }
        let unwrapped = String(decoding: out, as: UTF8.self)
        return hasQuotedPathPrefix(unwrapped) ? unwrapped : nil
    }

    /// Parses user-entered path text once: `literal` is either the unwrapped quoted path (with interior spaces intact)
    /// or the outer-trimmed unquoted path (preserving an escaped trailing space), and `unescapedFallback` is non-nil
    /// only when the input was unquoted and contains at least one backslash escape sequence.
    public static func parseTypedPath(_ text: String) -> (literal: String, unescapedFallback: String?) {
        if let unwrapped = unwrapQuotedPath(text) {
            return (literal: unwrapped, unescapedFallback: nil)
        }
        let trimmed = trimTypedPath(text)
        return (literal: trimmed, unescapedFallback: unescapeShellPath(trimmed))
    }

    /// The path text with matching surrounding path quotes unwrapped, or else outer whitespace trimmed.
    public static func unquotedPath(_ text: String) -> String {
        parseTypedPath(text).literal
    }

    /// Removes shell backslash escapes (`\x` → `x`) from an unquoted path string, preserving all UTF-8 bytes. Returns
    /// nil when the string contains no escape sequence that changes it.
    public static func unescapeShellPath(_ text: String) -> String? {
        let bytes = Array(text.utf8)
        let slash = UInt8(ascii: "\\")
        guard bytes.contains(slash) else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        var changed = false
        while i < bytes.count {
            if bytes[i] == slash, i + 1 < bytes.count {
                out.append(bytes[i + 1])
                i += 2
                changed = true
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return changed ? String(decoding: out, as: UTF8.self) : nil
    }

    public static func expandHome(_ path: String, homePath: String) -> String {
        if homePath.isEmpty { return path }
        if path == "~" { return homePath }
        // By bytes: a name that starts with a combining mark ("~/\u{301}x") joins the slash before it into one
        // Character, which `hasPrefix("~/")` wouldn't find.
        if path.utf8.starts(with: "~/".utf8) {
            return homePath + "/" + path[path.utf8.index(path.utf8.startIndex, offsetBy: 2)...]
        }
        return path
    }
}
