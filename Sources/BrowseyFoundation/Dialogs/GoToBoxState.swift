import Foundation

/// One row of the Go To list: a folder (or a file, in Go To's path mode) to go to, however it was found (`GoToRow`).
public struct GoToRow: Equatable, Sendable {
    public var path: DiskPath
    public var name: String
    /// Where it is, beside the name: a place's folder, a completion's whole path.
    public var detail: String
    /// UTF-16 ranges of the name the typed letters matched.
    public var nameRanges: [Range<Int>]
    public var isFavorite: Bool
    /// Whether ⌘⌫ can take it out of the list of opened folders.
    public var canForget: Bool
    /// False for a file or package suggested in Go To's path mode: no "/" is added after its path.
    public var isDirectory: Bool

    public init(
        path: DiskPath, name: String, detail: String, nameRanges: [Range<Int>], isFavorite: Bool, canForget: Bool,
        isDirectory: Bool = true
    ) {
        self.path = path
        self.name = name
        self.detail = detail
        self.nameRanges = nameRanges
        self.isFavorite = isFavorite
        self.canForget = canForget
        self.isDirectory = isDirectory
    }
}

/// An item the disk offers to complete a typed path with: a folder, or a file in Go To.
public struct GoToCompletion: Equatable, Sendable {
    public var path: DiskPath
    public var name: String
    public var isDirectory: Bool

    public init(path: DiskPath, name: String, isDirectory: Bool = true) {
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
    }
}

/// What the box submits: a row picked from the list (with its exact path on disk and whether it is a folder) or
/// free-form text typed in the field.
public enum GoToSubmission: Equatable, Sendable {
    case typed(String)
    case row(path: DiskPath, isDirectory: Bool)

    public var path: String {
        switch self {
        case .typed(let path): return path
        case .row(let path, _): return path.string
        }
    }
}

/// What the box asks of its owner after a key or a click.
public enum GoToEffect: Equatable, Sendable {
    case none
    /// The field holds new text, and completions are asked for it.
    case requestCompletions(String)
    /// The folder or file to go to (or folder to move into).
    case submit(GoToSubmission)
    /// The opened folder to forget.
    case forget(DiskPath)
}

/// What a Go To box is for.
public enum GoToPurpose: Equatable, Sendable {
    /// Go To (⌘K, ⇧⌘G): going to a folder is quick and Back undoes it, so the best place is selected before anything
    /// is typed and a click goes at once.
    case goTo
    /// Move To and Extract To: a folder for items to go into. Nothing is chosen for the user, and a click only puts a
    /// folder in the field; a double click, or Return, sends the items there.
    case chooseFolder
}

/// The Go To box (⌘K, ⇧⌘G), the Move To box and the Extract To box: what is typed, what is listed and selected, and
/// what the keys do. A few letters find a folder that has been opened before, or a favorite, and then a folder in the
/// folder on screen; text starting with "/", "~", "./" or "../" is a path and is completed folder by folder. ↑ and ↓ show the selected folder's path in the
/// field, and typing goes on from it.
public struct GoToBoxState: Equatable, Sendable {
    /// The opened folders and favorites to find by name, as the box opened.
    public private(set) var places: [Place]
    /// The folders in the folder on screen, as its list has them: found by name after the places, not listed before
    /// something is typed.
    public let subfolders: [GoToCompletion]
    public let purpose: GoToPurpose
    public let canForgetPlaces: Bool
    /// The home folder, written "~" in a path the field takes from a row; nil leaves every path whole.
    public let homePath: DiskPath?
    public private(set) var text = ""
    /// What the list was made for: what was typed. It differs from `text` while a row is shown in the field.
    public private(set) var listText = ""
    /// Whether the field shows the selected row's path, put there by ↑ or ↓ (or a click, when choosing a folder),
    /// rather than what was typed. The list stays as it was until something is typed.
    public private(set) var isShowingRow = false
    public private(set) var completions: [GoToCompletion] = []
    public private(set) var rows: [GoToRow] = []
    /// The selected row; -1 for none.
    public private(set) var selectedIndex = -1
    public var submitting = false
    public var error: String?
    /// The folder that doesn't exist yet and is made before the items go into it, once asked (`offerToCreate`):
    /// the text it was asked for, the exact resolved destination path to create, and what is said under the field.
    public private(set) var folderToCreate: (text: String, path: DiskPath, notice: String)?
    /// The pointer's last place over the list: a row is selected only once it really moved.
    public var lastPointer: CGPoint?
    /// A completion or picker path put into the field: kept while the field still holds that exact byte spelling so
    /// Return submits the exact path on disk without trimming a literal trailing space.
    private var completedRow: (text: String, path: DiskPath, isDirectory: Bool)?
    /// Incremented whenever `text` changes so delayed async create offers from an earlier edit are discarded.
    public private(set) var editRevision = 0
    /// What the empty list says in place of "No folders match this path" when the folder typed can be made, and how:
    /// set once the disk says so (`showMakeHint`), gone as the text changes.
    public private(set) var makeHint: String?

    public init(
        places: [Place], subfolders: [GoToCompletion] = [], purpose: GoToPurpose = .goTo, canForgetPlaces: Bool = true,
        homePath: DiskPath? = nil, text: String = ""
    ) {
        self.places = places
        self.subfolders = subfolders
        self.purpose = purpose
        self.canForgetPlaces = canForgetPlaces
        self.homePath = homePath
        self.text = text
        listText = text
        rebuild(reselect: true)
    }

    public static func == (lhs: GoToBoxState, rhs: GoToBoxState) -> Bool {
        lhs.places == rhs.places && lhs.subfolders == rhs.subfolders && lhs.purpose == rhs.purpose
            && lhs.canForgetPlaces == rhs.canForgetPlaces
            && lhs.homePath == rhs.homePath && lhs.text == rhs.text && lhs.listText == rhs.listText
            && lhs.isShowingRow == rhs.isShowingRow && lhs.completions == rhs.completions && lhs.rows == rhs.rows
            && lhs.selectedIndex == rhs.selectedIndex && lhs.submitting == rhs.submitting && lhs.error == rhs.error
            && lhs.folderToCreate?.text == rhs.folderToCreate?.text
            && lhs.folderToCreate?.path == rhs.folderToCreate?.path
            && lhs.folderToCreate?.notice == rhs.folderToCreate?.notice && lhs.lastPointer == rhs.lastPointer
            && lhs.makeHint == rhs.makeHint
            && lhs.completedRow?.text == rhs.completedRow?.text
            && lhs.completedRow?.path == rhs.completedRow?.path
            && lhs.completedRow?.isDirectory == rhs.completedRow?.isDirectory
    }

    /// Whether the list holds a path's completions rather than places found by name.
    public var isPathMode: Bool { Places.isPathQuery(listText) }
    public var trimmedText: String { JSString.trimmed(text) }
    /// The text without white space at either end, as the box submits it.
    public static func trim(_ text: String) -> String { JSString.trimmed(text) }
    public var hasQuery: Bool { !JSString.trimmed(listText).isEmpty }
    /// Exact disk path held from Choose… or a folder completion row while the field still holds that exact spelling.
    public var exactPickedFolderPath: DiskPath? {
        guard let completed = completedRow, completed.isDirectory, ExactBytes.equal(completed.text, text) else {
            return nil
        }
        return completed.path
    }
    public var selectedRow: GoToRow? { rows.indices.contains(selectedIndex) ? rows[selectedIndex] : nil }

    /// What Open (or Move, or Extract) submits: the chosen row with its exact disk path and folder intent, an unedited
    /// file completion put in the field by Tab, or the typed path trimmed.
    public var submission: GoToSubmission? {
        guard !submitting else { return nil }
        if isShowingRow {
            if let row = selectedRow { return .row(path: row.path, isDirectory: row.isDirectory) }
            return .typed(PathText2.trimTypedPath(text))
        }
        if let row = selectedRow { return .row(path: row.path, isDirectory: row.isDirectory) }
        if let completed = completedRow, DiskPath(completed.text) == DiskPath(text) {
            return .row(path: completed.path, isDirectory: completed.isDirectory)
        }
        return isPathMode && hasQuery ? .typed(PathText2.trimTypedPath(text)) : nil
    }

    /// What Open (or Move, or Extract) goes to: the folder shown in the field, the selected place, or the typed path.
    public var submitValue: String? { submission?.path }

    /// A name needs a folder picked from the list; a path can be opened as typed.
    public var canSubmit: Bool { submitValue != nil }

    public var label: String {
        guard isPathMode || hasQuery else { return "Recent and favorite folders" }
        return "\(FormatLocale.count(rows.count)) match\(rows.count == 1 ? "" : "es")"
    }

    /// The keys easy to miss: Tab completes, ⌘⌫ forgets a folder, and in Go To ⌘↩ opens a new tab, last, so it stays
    /// where it is as the others come and go.
    public var hint: String? {
        var keys: [String] = []
        if isPathMode {
            keys.append("⇥ Complete")
        } else if canForgetPlaces && selectedRow?.canForget == true {
            keys.append("⌘⌫ Remove from List")
        }
        if purpose == .goTo { keys.append(Self.newTabHint) }
        return keys.isEmpty ? nil : keys.joined(separator: Self.hintSeparator)
    }

    /// Go To's hint for ⌘↩.
    private static let newTabHint = "⌘↩ New Tab"
    /// Between two keys of the hint.
    private static let hintSeparator = "   "

    /// What shows instead of the list when it is empty.
    public var emptyText: String {
        if isPathMode {
            let endsWithSlash = PathText2.unquotedPath(listText).hasSuffix("/")
            if purpose == .goTo {
                return endsWithSlash ? "No items in this folder" : "No items match this path"
            }
            if !endsWithSlash, let makeHint { return makeHint }
            return endsWithSlash ? "No folders in this folder" : "No folders match this path"
        }
        return hasQuery
            ? "Nothing recent, favorite or in this folder has that name. Start with /, ~ or ./ to type a path."
            : "Folders you open and your favorites are listed here. Start with /, ~ or ./ to type a path."
    }

    public var showsClear: Bool { !text.isEmpty }

    /// The path a row puts in the field, ending in "/" for a folder so what is typed next goes inside it, and without
    /// a "/" for a file: from the home folder as "~", unless a path from "/" was typed.
    public func fieldPath(for row: GoToRow) -> String {
        let fromRoot = isPathMode && PathText2.unquotedPath(listText).utf8.first == UInt8(ascii: "/")
        let path = fromRoot ? row.path.string : Places.abbreviate(row.path, homePath: homePath)
        guard row.isDirectory else { return path }
        return path.hasSuffix("/") ? path : path + "/"
    }

    // MARK: Changes

    /// What is typed changed (`setValue`): the completions go at once, and so does an error about the text before; a
    /// path asks for new ones.
    public mutating func setText(_ value: String) -> GoToEffect {
        editRevision += 1
        text = value
        listText = value
        isShowingRow = false
        completedRow = nil
        folderToCreate = nil
        makeHint = nil
        error = nil
        completions = []
        rebuild(reselect: true)
        return Places.isPathQuery(value) ? .requestCompletions(value) : .none
    }

    /// Sets a folder returned by the system folder picker, keeping its exact disk spelling (including any trailing
    /// space) until the field is edited.
    public mutating func setPickedFolder(_ path: DiskPath) -> GoToEffect {
        let effect = setText(path.string)
        completedRow = (text: path.string, path: path, isDirectory: true)
        return effect
    }

    /// The ✕: the field empties and the completions go, and nothing is asked.
    public mutating func clear() {
        editRevision += 1
        text = ""
        listText = ""
        isShowingRow = false
        completedRow = nil
        folderToCreate = nil
        makeHint = nil
        completions = []
        rebuild(reselect: true)
    }

    /// The disk answered for the text in the field.
    public mutating func setCompletions(_ completions: [GoToCompletion]) {
        self.completions = completions
        rebuild(reselect: false)
    }

    /// A folder was forgotten: it leaves the list at once, and the row that takes its place is the one selected (the
    /// last row when it was the last), so that ⌘⌫ again forgets the next folder down rather than the one at the top.
    public mutating func forgetPlace(_ path: DiskPath) {
        let at = selectedIndex
        places.removeAll { $0.path == path }
        letGoOfRow()
        rebuild(reselect: false)
        if at >= 0, !rows.isEmpty { selectedIndex = min(at, rows.count - 1) }
    }

    /// The places read again (a folder forgotten from the store): the list follows at once.
    /// A row shown in the field stays the one selected while it is still listed; once it is gone (it was the folder
    /// forgotten) the field gives back what was typed, so Return never goes to a place the field doesn't show.
    public mutating func setPlaces(_ places: [Place]) {
        let shown = isShowingRow ? selectedRow?.path : nil
        self.places = places
        rebuild(reselect: false)
        guard let shown else { return }
        if let index = rows.firstIndex(where: { $0.path == shown }) {
            selectedIndex = index
        } else {
            letGoOfRow()
        }
    }

    /// The folder typed as `submitted` doesn't exist: the next submit of the same exact byte spelling makes it first,
    /// and `notice` says so. The disk may answer after the field has changed: an offer from an earlier `revision` or
    /// for different bytes is ignored.
    public mutating func offerToCreate(
        notice: String, for submitted: String, path: DiskPath, revision: Int? = nil
    ) {
        if let revision, revision != editRevision { return }
        guard DiskPath(submitted) == DiskPath(text) else { return }
        folderToCreate = (submitted, path, notice)
        error = nil
    }

    /// The folder typed can be made, as the first submit would offer: the empty list says `hint`. A hint from an
    /// earlier `revision` is ignored, as the disk may answer after the field has changed.
    public mutating func showMakeHint(_ hint: String, revision: Int) {
        guard revision == editRevision else { return }
        makeHint = hint
    }

    /// Whether the next submit makes the typed folder first, matched byte for byte against the offered text.
    public var createsFolder: Bool {
        guard let offer = folderToCreate else { return false }
        return DiskPath(offer.text) == DiskPath(text)
    }

    private mutating func rebuild(reselect: Bool) {
        let before = rows.count
        if isPathMode {
            rows = completions.map {
                GoToRow(
                    path: $0.path, name: $0.name, detail: $0.path.string, nameRanges: [], isFavorite: false,
                    canForget: false,
                    isDirectory: $0.isDirectory)
            }
        } else {
            rows = Places.rank(places, query: listText).map { match in
                let location = Places.describeLocation(
                    name: match.place.name, displayPath: match.place.displayPath)
                return GoToRow(
                    path: match.place.path, name: match.place.name,
                    detail: match.place.isOtherPane ? "Other pane \u{00B7} \(location)" : location,
                    nameRanges: match.nameRanges, isFavorite: match.place.isFavorite,
                    canForget: match.place.canForget)
            }
            rows += subfolderRows(skipping: Set(rows.map(\.path)))
        }
        // What is typed decides what is selected: the best place while a name is typed (and before, for Go To),
        // nothing while a path is typed until ↓ picks a completion. Re-evaluated when the text, the mode or the
        // number of rows changes, not on every selection move.
        guard reselect || rows.count != before else { return }
        selectedIndex = defaultSelection
    }

    /// The folders in the folder on screen whose names match what is typed, after the places and none of them again:
    /// by name alone, as the folder they are in would match them all.
    private func subfolderRows(skipping listed: Set<DiskPath>) -> [GoToRow] {
        guard hasQuery, !subfolders.isEmpty else { return [] }
        let candidates = subfolders.filter { !listed.contains($0.path) }.map {
            Place(path: $0.path, name: $0.name, displayPath: $0.name, isFavorite: false, isVisited: false, score: 0)
        }
        return Places.rank(candidates, query: listText).map { match in
            GoToRow(
                path: match.place.path, name: match.place.name, detail: Self.inThisFolder,
                nameRanges: match.nameRanges, isFavorite: false, canForget: false)
        }
    }

    /// What a folder of the folder on screen says beside its name.
    public static let inThisFolder = "In this folder"

    private var defaultSelection: Int {
        if rows.isEmpty || isPathMode { return -1 }
        return hasQuery || purpose == .goTo ? 0 : -1
    }

    /// The field shows row `index`'s path; the list stays as typed.
    private mutating func showRow(_ index: Int) {
        let nextText = fieldPath(for: rows[index])
        if !(isShowingRow && selectedIndex == index && ExactBytes.equal(text, nextText)) {
            editRevision += 1
        }
        selectedIndex = index
        text = nextText
        isShowingRow = true
        folderToCreate = nil
    }

    /// The field shows what was typed again, and the selection is what the typing chose.
    private mutating func letGoOfRow() {
        guard isShowingRow else { return }
        editRevision += 1
        text = listText
        isShowingRow = false
        selectedIndex = defaultSelection
    }

    // MARK: Keys

    /// ↓ (`step` 1) and ↑ (-1): from no selection to the first or the last row, otherwise one row, stopping at the
    /// ends; the field shows the row's path. ↑ from the first row gives the field what was typed back.
    public mutating func moveSelection(_ step: Int) {
        guard !rows.isEmpty else { return }
        if isShowingRow, selectedIndex == 0, step == -1 {
            letGoOfRow()
            return
        }
        if selectedIndex < 0 {
            showRow(step == 1 ? 0 : rows.count - 1)
        } else {
            showRow(max(0, min(rows.count - 1, selectedIndex + step)))
        }
    }

    /// Escape: a row shown in the field gives way to what was typed. False when there was none, and Escape closes the
    /// box.
    public mutating func escape() -> Bool {
        guard isShowingRow else { return false }
        letGoOfRow()
        return true
    }

    /// Tab: the selected row (or in a path, the first) goes into the field — ending in "/" for a folder so the list
    /// moves on to what is inside it, or as the file's path without "/". Nil when there is nothing to complete or the
    /// field already holds that file's exact spelling, leaving Tab to move the focus.
    public mutating func tab() -> GoToEffect? {
        guard let row = selectedRow ?? (isPathMode ? rows.first : nil) else { return nil }
        if !row.isDirectory, DiskPath(text) == DiskPath(fieldPath(for: row)) { return nil }
        return acceptRow(row)
    }

    /// Return: what can be submitted is. Nothing while a submit is under way.
    public mutating func pressReturn() -> GoToEffect {
        submission.map(GoToEffect.submit) ?? .none
    }

    /// ⌘⌫: the selected opened folder is forgotten. Nil when the key is left to the field.
    public func forgetKey() -> GoToEffect? {
        guard !isPathMode, canForgetPlaces, let row = selectedRow, row.canForget else { return nil }
        return .forget(row.path)
    }

    /// A click on a row: Go To goes there at once; when a folder is chosen for items, the field shows it, as ↓ would.
    /// Nothing while a submit is under way, so a double click goes to a place once.
    public mutating func click(_ index: Int) -> GoToEffect {
        guard !submitting, rows.indices.contains(index) else { return .none }
        switch purpose {
        case .goTo:
            return .submit(.row(path: rows[index].path, isDirectory: rows[index].isDirectory))
        case .chooseFolder:
            showRow(index)
            return .none
        }
    }

    /// A double click on a row: the items go into it.
    public mutating func doubleClick(_ index: Int) -> GoToEffect {
        guard !submitting, rows.indices.contains(index) else { return .none }
        if purpose == .chooseFolder { showRow(index) }
        return .submit(.row(path: rows[index].path, isDirectory: rows[index].isDirectory))
    }

    /// The pointer moved over row `index`: it selects the row only when it really moved since the last time, and
    /// not while the field shows a row, which stays the one chosen. Where a folder is chosen for items it selects
    /// nothing: only a click puts a folder in the field, so Return sends the items where the field says, never to a
    /// row the pointer happens to be over.
    public mutating func pointerMoved(over index: Int, at point: CGPoint) {
        let last = lastPointer
        lastPointer = point
        if let last, last != point, !isShowingRow, purpose == .goTo, rows.indices.contains(index) {
            selectedIndex = index
        }
    }

    /// Puts a row into the field — ending in "/" for a folder so the list moves on to what is inside it, or keeping
    /// the exact disk path for a file completion so Return submits it untrimmed.
    private mutating func acceptRow(_ row: GoToRow) -> GoToEffect {
        let path = fieldPath(for: row)
        let effect = setText(path)
        if !row.isDirectory {
            completedRow = (text: path, path: row.path, isDirectory: false)
        }
        return effect
    }

    // MARK: Paths

    /// Expands "~" and anchors a relative path from `currentPath` without collapsing ".." lexically and without
    /// trimming or unquoting `path`, preserving exact path bytes (including trailing spaces).
    public static func anchorExact(_ path: String, homePath: String, currentPath: String) -> String {
        let expanded = PathText2.expandHome(path, homePath: homePath)
        guard PathText2.hasPathPrefix(expanded) else { return expanded }
        guard !JSString.hasPrefix(expanded, "/"), !currentPath.isEmpty else { return expanded }
        return currentPath == "/" ? "/" + expanded : currentPath + "/" + expanded
    }

    /// Unwraps surrounding path quotes if present, trims, expands "~" and anchors a relative path from `currentPath`
    /// without collapsing ".." lexically, so the disk resolves any directory symlink before "..". A name is left as
    /// it is.
    public static func anchor(_ text: String, homePath: String, currentPath: String) -> String {
        anchorExact(PathText2.unquotedPath(text), homePath: homePath, currentPath: currentPath)
    }

    /// Resolves an already-parsed path without trimming or unquoting: expands "~", follows "." and "..", and anchors a
    /// relative path from `currentPath`. A path ending in "/" still does, so its completions are the items inside it.
    public static func resolveExact(_ path: String, homePath: String, currentPath: String) -> String {
        let expanded = PathText2.expandHome(path, homePath: homePath)
        guard PathText2.hasPathPrefix(expanded) else { return expanded }
        var joined = expanded
        if !JSString.hasPrefix(expanded, "/") {
            guard !currentPath.isEmpty else { return expanded }
            joined = currentPath + "/" + expanded
        }
        // Split at each slash byte, as the disk does: a name that starts with a combining mark makes one Character with
        // the slash before it, and split by Characters it would hide that slash and the ".." before it.
        let slash = UInt8(ascii: "/")
        var parts: [Substring.UTF8View] = []
        for part in joined.utf8.split(separator: slash, omittingEmptySubsequences: true) {
            if part.elementsEqual(".".utf8) { continue }
            if part.elementsEqual("..".utf8) {
                _ = parts.popLast()
                continue
            }
            parts.append(part)
        }
        let resolved = "/" + parts.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "/")
        return joined.utf8.last == slash && resolved != "/" ? resolved + "/" : resolved
    }

    /// What a typed path names: surrounding path quotes unwrapped, trimmed, "~" expanded, "." and ".." followed, and a
    /// path starting with "./" or "../" taken from `currentPath`. A path ending in "/" still does, so its completions
    /// are the items inside it. A name is left as it is.
    public static func resolve(_ text: String, homePath: String, currentPath: String) -> String {
        resolveExact(PathText2.unquotedPath(text), homePath: homePath, currentPath: currentPath)
    }

    /// The folder an already-parsed path names, as `resolveExact` reads it, without a "/" at its end.
    public static func folderPathExact(_ path: String, homePath: String, currentPath: String) -> String {
        let resolved = resolveExact(path, homePath: homePath, currentPath: currentPath)
        return resolved.count > 1 && resolved.utf8.last == UInt8(ascii: "/") ? String(resolved.dropLast()) : resolved
    }

    /// The folder a submitted text names, as `resolve` reads it, without a "/" at its end.
    public static func folderPath(_ text: String, homePath: String, currentPath: String) -> String {
        folderPathExact(PathText2.unquotedPath(text), homePath: homePath, currentPath: currentPath)
    }
}
