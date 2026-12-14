import Foundation

/// One line of what a conflict's two items are: "Pasting 2.1 MB · today, 14:02 · newer and larger".
public struct ReviewFact: Codable, Equatable, Sendable {
    /// "Pasting", "Copying", "Moving", "Duplicating"; "Already there".
    public var label: String
    /// "2.1 MB · today, 14:02", "Folder · 15 items", "Symbolic link · Dec 3".
    public var text: String
    /// "newer", "larger", "newer and larger", "same size and date"; only between two plain files.
    public var tag: String?

    public init(label: String, text: String, tag: String? = nil) {
        self.label = label
        self.text = text
        self.tag = tag
    }

    /// The tag of two files that look the same.
    public static let sameTag = "same size and date"

    /// The tag as the words drawn one by one: ["newer", "larger"]; "same size and date" stays whole.
    public var tags: [String] {
        guard let tag else { return [] }
        return tag == Self.sameTag ? [tag] : tag.components(separatedBy: " and ")
    }

    /// The line as plain text, for an alert: "Pasting: 2.1 MB · today, 14:02 · newer and larger".
    public var line: String {
        "\(label): \(text)" + (tag.map { " \u{B7} \($0)" } ?? "")
    }
}

/// The words of a paste's verb.
public enum ReviewVerb {
    /// "Pasting", from "Paste".
    public static func ing(_ verb: String) -> String {
        switch verb {
        case "Move": "Moving"
        case "Copy": "Copying"
        case "Duplicate": "Duplicating"
        default: "Pasting"
        }
    }

    /// "pasted".
    public static func past(_ verb: String) -> String {
        switch verb {
        case "Move": "moved"
        case "Copy": "copied"
        case "Duplicate": "duplicated"
        default: "pasted"
        }
    }

    /// "pastes", as in "Keep Both pastes yours as …".
    public static func third(_ verb: String) -> String {
        switch verb {
        case "Move": "moves"
        case "Copy": "copies"
        case "Duplicate": "duplicates"
        default: "pastes"
        }
    }
}

/// The plain files of the same name, sorted by how they compare: the message's count line.
public struct SameNameCounts: Equatable, Sendable {
    public var total = 0
    /// Equal sizes, and dates within the paste's tolerance.
    public var same = 0
    /// Yours is later by more than the tolerance.
    public var newer = 0
    public var older = 0
    /// Equal dates, different sizes.
    public var sizeOnly = 0
    /// A date or a size missing.
    public var unknown = 0
    /// Some are inside folders that clash, not only among the items pasted.
    public var nested = false

    public init() {}
}

/// What Replace takes from the folder pasted into, counted as the paste will take it.
public struct ReviewTrashCount: Equatable, Sendable {
    /// Every item replaced, a folder or a package as one.
    public var items = 0
    /// The replaced items that are folders there (not packages).
    public var folders = 0
    /// What is inside those folders, where every one was counted.
    public var folderItems = 0
    /// Every replaced folder's contents were counted.
    public var folderItemsKnown = true

    public init() {}
}

extension CopyPasteReview {
    /// What the selected button does, shown under the buttons, in the paste's verb.
    public static func describe(_ choice: AllConflictsChoice?, _ report: ReviewReport, verb: String = "Paste")
        -> String
    {
        let past = ReviewVerb.past(verb)
        let destination = leafName(report.destinationDirectoryPath)
        let folders = report.summary.directoryConflictCount > 0
        let trash = report.destinationHasTrash ?? true
        let noTrash = " (this disk has no Trash, and you\u{2019}ll be asked first)"
        switch choice {
        case nil: return "Set separately for some items below."
        case .skip:
            let lead =
                "Nothing with the same name is \(past). Everything already in \u{201C}\(destination)\u{201D} stays as it is."
            return folders
                ? lead + " A folder with the same name is left out whole, with what\u{2019}s new inside it." : lead
        case .addMissing:
            return
                "Only what \u{201C}\(destination)\u{201D} doesn\u{2019}t have yet is \(past), inside folders too. Nothing already there changes."
        case .keepAll:
            return folders
                ? "Everything is \(past). Folders with the same name are merged. Where a file\u{2019}s name is taken, yours gets a \u{201C}copy\u{201D} name. Nothing already there changes."
                : "Everything is \(past). Where a name is taken, yours gets a \u{201C}copy\u{201D} name. Nothing already there changes."
        case .replaceOlder:
            let gone = trash ? "the older one goes to the Trash." : "the older one is deleted\(noTrash)."
            let files = "A file replaces the one already there only if yours is newer, and \(gone)"
            let text = folders ? "Folders with the same name are merged. " + files : files
            // Said only when a package is among the clashes: its date says nothing of what changed inside, so
            // Replace if Newer leaves it, and the line would otherwise promise it is brought up to date.
            return hasPackageConflict(report.nodes) ? text + " Packages are left as they are." : text
        case .overwrite:
            let folderThere = report.nodes.contains {
                $0.conflictClass != nil && $0.destinationKind == .directory && !isPackageConflict($0)
            }
            let withFolders = folderThere ? ", a folder with everything in it" : ""
            return trash
                ? "Everything with the same name is replaced, and what was there goes to the Trash\(withFolders)."
                : "Everything with the same name is replaced, and what was there is deleted\(withFolders)\(noTrash)."
        }
    }

    /// What the start button will do, as a sentence: "3 items will be pasted, 1 left out", in the paste's verb.
    public static func formatSummary(_ summary: ReviewSummary, verb: String = "Paste") -> String {
        let past = ReviewVerb.past(verb)
        let copyName = "with a \u{201C}copy\u{201D} name"
        var parts: [String] = []
        let count = ReviewCount.pluralize
        // The first part says "will be", and so carries its verb.
        func add(_ number: Int, noun: String, lead: String, follow: String) {
            guard number > 0 else { return }
            parts.append(
                parts.isEmpty
                    ? "\(count(number, noun)) will be \(lead)" : "\(ReviewCount.format(number)) \(follow)")
        }
        // What is kept beside the one there is pasted too: counted with the rest, "8 of them" said after, so the first
        // number is everything pasted.
        let pasted = summary.added + summary.keptBoth
        if summary.added > 0 {
            add(pasted, noun: "item", lead: past, follow: past)
            if summary.keptBoth > 0 { parts.append("\(ReviewCount.format(summary.keptBoth)) of them \(copyName)") }
        } else {
            add(summary.keptBoth, noun: "item", lead: "\(past) \(copyName)", follow: "\(past) \(copyName)")
        }
        if summary.merged > 0 {
            parts.append(
                parts.isEmpty
                    ? "\(count(summary.merged, "folder")) will be merged" : "\(count(summary.merged, "folder")) merged")
        }
        add(summary.replaced, noun: "item", lead: "replaced", follow: "replaced")
        add(summary.skipped, noun: "item", lead: "left out", follow: "left out")
        return parts.joined(separator: ", ")
    }

    /// The plain files of the same name, at any depth, whatever is chosen for them.
    public static func sameNameCounts(_ report: ReviewReport) -> SameNameCounts {
        let tolerance = report.newerToleranceMs ?? RowWords.defaultTolerance
        var counts = SameNameCounts()
        func visit(_ nodes: [ReviewNode], _ depth: Int) {
            for node in nodes {
                if isPlainFileConflict(node) {
                    if depth > 0 { counts.nested = true }
                    counts.total += 1
                    switch compare(node, tolerance: tolerance) {
                    case .same: counts.same += 1
                    case .newer: counts.newer += 1
                    case .older: counts.older += 1
                    case .sizeOnly: counts.sizeOnly += 1
                    case .unknown: counts.unknown += 1
                    }
                }
                visit(node.children, depth + 1)
            }
        }
        visit(report.nodes, 0)
        return counts
    }

    /// "Of the 20 files with the same name, 12 look the same, 5 of yours are newer and 3 are older."; nil for fewer
    /// than two.
    public static func sameNameLine(_ counts: SameNameCounts) -> String? {
        guard counts.total >= 2 else { return nil }
        let files =
            counts.nested ? "files with the same name, counting those inside folders" : "files with the same name"
        let lead = "Of the \(ReviewCount.format(counts.total)) \(files),"
        // All of one kind: "both look the same", "all 5 of yours are newer".
        let all = counts.total == 2 ? "both" : "all \(ReviewCount.format(counts.total))"
        for (number, words) in [
            (counts.same, "look the same"), (counts.newer, "of yours are newer"), (counts.older, "of yours are older"),
            (counts.sizeOnly, "differ only in size"), (counts.unknown, "can\u{2019}t be compared"),
        ] where number == counts.total {
            return "\(lead) \(all) \(words)."
        }
        func part(_ number: Int, _ one: String, _ many: String) -> String? {
            number > 0 ? "\(ReviewCount.format(number)) \(number == 1 ? one : many)" : nil
        }
        let parts = [
            part(counts.same, "looks the same", "look the same"),
            part(counts.newer, "of yours is newer", "of yours are newer"),
            // "of yours" goes with the first of newer and older, which says whose they are.
            counts.newer > 0
                ? part(counts.older, "is older", "are older")
                : part(counts.older, "of yours is older", "of yours are older"),
            part(counts.sizeOnly, "differs only in size", "differ only in size"),
            part(counts.unknown, "can\u{2019}t be compared", "can\u{2019}t be compared"),
        ].compactMap { $0 }
        let listed =
            parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + (parts.last ?? "") : parts[0]
        return "\(lead) \(listed)."
    }

    /// What Replace takes, walking the choices as `summarize` does: into merged folders, not into what is replaced.
    public static func trashCount(_ report: ReviewReport, policy: CopyPastePolicy, overrides: ReviewOverrides)
        -> ReviewTrashCount
    {
        var count = ReviewTrashCount()
        func visit(_ nodes: [ReviewNode]) {
            for node in nodes {
                switch effectiveChoice(node, policy, overrides) {
                case .overwrite:
                    count.items += 1
                    guard node.destinationKind == .directory, !isPackageConflict(node) else { continue }
                    count.folders += 1
                    if let inside = node.destinationTotalNodeCount {
                        count.folderItems += inside
                    } else {
                        count.folderItemsKnown = false
                    }
                case .merge: visit(node.children)
                default: break
                }
            }
        }
        visit(report.nodes)
        return count
    }

    /// The footer's warning: "3 items in “Photos” will go to the Trash, 1 of them a folder with 5 items. Undo puts
    /// them back."
    public static func trashLine(
        _ count: ReviewTrashCount, destination: String, hasTrash: Bool, undoable: Bool
    ) -> String {
        let fate = hasTrash ? "go to the Trash" : "be deleted"
        let place = "in \u{201C}\(destination)\u{201D}"
        let lead: String
        if count.folders == count.items {
            // Only folders: "1 folder in “Photos” will go to the Trash, with 5 items in it."
            let inside: String
            if !count.folderItemsKnown {
                inside = ", with everything in \(count.folders == 1 ? "it" : "them")"
            } else if count.folderItems == 0 {
                inside = ""
            } else {
                let items = ReviewCount.pluralize(count.folderItems, "item")
                inside = count.folders == 1 ? ", with \(items) in it" : ", with \(items) in all"
            }
            let empty = count.folderItemsKnown && count.folderItems == 0 ? "empty " : ""
            let noun = count.folders == 1 ? "\(empty)folder" : "\(empty)folders"
            lead = "\(ReviewCount.format(count.folders)) \(noun) \(place) will \(fate)\(inside)"
        } else {
            var folders = ""
            if count.folders > 0 {
                let many = count.folders > 1
                let what =
                    !count.folderItemsKnown
                    ? (many ? "folders" : "a folder")
                    : count.folderItems == 0
                        ? (many ? "empty folders" : "an empty folder")
                        : many
                            ? "folders with \(ReviewCount.pluralize(count.folderItems, "item")) in all"
                            : "a folder with \(ReviewCount.pluralize(count.folderItems, "item"))"
                folders = ", \(ReviewCount.format(count.folders)) of them \(what)"
            }
            lead = "\(ReviewCount.pluralize(count.items, "item")) \(place) will \(fate)\(folders)"
        }
        let them = count.items == 1 ? "it" : "them"
        if !hasTrash { return lead + ". This disk has no Trash, so you\u{2019}ll be asked first." }
        return undoable ? lead + ". Undo puts \(them) back." : lead + "."
    }

    /// Whether Undo can take back what Replace takes: the folder pasted into has a Trash, and every item moved there
    /// is on its disk (a move to another disk can't be undone).
    public static func canUndoReplace(_ report: ReviewReport) -> Bool {
        guard report.destinationHasTrash ?? true else { return false }
        return report.nodes.allSatisfy { node in
            guard (node.mode ?? report.mode) == .cut else { return true }
            guard let destination = report.destinationDev, let source = node.sourceFingerprint.dev else {
                return false
            }
            return source == destination
        }
    }

    /// The one-file alert's message: the two lines, then what Keep Both and Replace do.
    public static func singleConflictMessage(
        _ node: ReviewNode, report: ReviewReport, action: CopyLikeAction, now: Double, dates: ReviewDateText = .shared
    ) -> String {
        let mode = node.mode ?? report.mode
        let verb = rowVerb(action, mode: mode)
        let words = RowWords(
            report: report, policy: safePolicy, overrides: [:], action: action, now: now, dates: dates)
        let facts = words.facts(node, verb: verb).map(\.line).joined(separator: "\n")
        let name = node.keepBothDestinationPath.map { "as \u{201C}\(leafName($0))\u{201D}" } ?? "with a new name"
        var sentences = ["Keep Both \(ReviewVerb.third(verb)) yours \(name)."]
        if let reason = node.replaceBlockedReason {
            sentences.append("Can\u{2019}t replace: \(reason)")
        } else {
            let folder = node.destinationKind == .directory && !isPackageConflict(node)
            let inside =
                !folder
                ? ""
                : node.destinationTotalNodeCount.map {
                    $0 == 0 ? "" : " with the \(ReviewCount.pluralize($0, "item")) in it"
                } ?? " with everything in it"
            let what = folder ? "the folder already there" : "the one already there"
            if report.destinationHasTrash ?? true {
                sentences.append("Replace moves \(what) to the Trash\(inside).")
                if canUndoReplace(report) { sentences.append("Undo puts it back.") }
            } else {
                sentences.append(
                    "Replace deletes \(what)\(inside), as this disk has no Trash. You\u{2019}ll be asked first.")
            }
        }
        return facts + "\n\n" + sentences.joined(separator: " ")
    }

    /// A row's verb: its own, as its chip says, so an item a move copies (a sidecar a picture left behind still needs)
    /// is "Copying", where the sheet's title says "Move".
    static func rowVerb(_ action: CopyLikeAction, mode: ReviewMode) -> String {
        mode == .copy && action == .moveTo ? "Copy" : actionVerb(action, mode: mode)
    }

    // MARK: Kinds

    /// Two packages (apps, Keynote documents) clash like two files: one replaces the other or both are kept.
    static func isPackageConflict(_ node: ReviewNode) -> Bool {
        node.sourceKind == .directory && node.conflictClass == .fileConflict
    }

    /// A package clashes with one already there, among these items or in the folders they would merge into.
    static func hasPackageConflict(_ nodes: [ReviewNode]) -> Bool {
        nodes.contains { isPackageConflict($0) || hasPackageConflict($0.children) }
    }

    /// Two plain files of the same name: the only clash whose sizes and dates are compared.
    static func isPlainFileConflict(_ node: ReviewNode) -> Bool {
        node.conflictClass == .fileConflict && node.sourceKind == .file && node.destinationKind == .file
    }

    enum Comparison { case same, newer, older, sizeOnly, unknown }

    /// How two plain files of the same name compare, by the paste's tolerance for dates.
    static func compare(_ node: ReviewNode, tolerance: Double) -> Comparison {
        let yours = node.sourceFingerprint
        let theirs = node.destinationFingerprint
        guard let mine = yours.mtimeMs, let other = theirs.mtimeMs else { return .unknown }
        if mine - other > tolerance { return .newer }
        if other - mine > tolerance { return .older }
        guard let mySize = yours.size, let otherSize = theirs.size else { return .unknown }
        return mySize == otherSize ? .same : .sizeOnly
    }
}

/// The words of the review's rows, for one paste and its choices.
struct RowWords {
    /// Where the disks give no tolerance for dates: a second, the same moment for people.
    static let defaultTolerance = 1000.0

    let report: ReviewReport
    let policy: CopyPastePolicy
    let overrides: ReviewOverrides
    let action: CopyLikeAction
    let now: Double
    let dates: ReviewDateText

    private var tolerance: Double { report.newerToleranceMs ?? Self.defaultTolerance }
    private var hasTrash: Bool { report.destinationHasTrash ?? true }

    func row(
        _ node: ReviewNode, _ depth: Int, _ choice: CopyPasteChoice?, _ mode: ReviewMode, _ basePath: String,
        leftByReplaceOlder: ReplaceOlderSkip? = nil
    ) -> ReviewRow {
        let verb = CopyPasteReview.rowVerb(action, mode: mode)
        var detail: (text: String, tone: ReviewTone)
        switch leftByReplaceOlder {
        case .notNewer: detail = (leftOut("yours isn\u{2019}t newer", node, mode, verb), .muted)
        case .packageNotCompared:
            detail = (leftOut("Replace if Newer doesn\u{2019}t compare packages", node, mode, verb), .muted)
        case .differentKind:
            detail = (leftOut("they aren\u{2019}t the same kind of item", node, mode, verb), .muted)
        case nil: detail = describeChoice(node, choice, mode, verb)
        }
        // Say why Replace isn't offered here, not only inside the disabled menu item.
        if choice != nil, let reason = node.replaceBlockedReason {
            detail.text += " Can\u{2019}t replace: \(reason)"
        }
        let relativePath: String
        if !basePath.isEmpty, JSString.hasPrefix(node.sourcePath, basePath + "/") {
            relativePath = JSString.string(Array(node.sourcePath.utf16).dropFirst(basePath.utf16.count + 1))
        } else if basePath == "/", JSString.hasPrefix(node.sourcePath, "/") {
            relativePath = JSString.string(Array(node.sourcePath.utf16).dropFirst())
        } else {
            relativePath = CopyPasteReview.leafName(node.sourcePath)
        }
        return ReviewRow(
            id: node.id, node: node, depth: depth, kind: node.sourceKind == .directory ? .folder : .file,
            name: CopyPasteReview.leafName(node.sourcePath), relativePath: relativePath, choice: choice,
            choices: node.conflictClass == nil ? [] : CopyPasteReview.choices(for: node),
            keepBothName: choice == .keepBoth ? node.keepBothDestinationPath.map(CopyPasteReview.leafName) : nil,
            facts: node.conflictClass == nil ? [] : facts(node, verb: verb),
            contents: node.conflictClass == .directoryConflict ? contents(node) : nil, detail: detail.text,
            tone: detail.tone, replaceBlockedReason: node.replaceBlockedReason)
    }

    // MARK: Facts

    /// The two lines: what is pasted, and what is already there.
    func facts(_ node: ReviewNode, verb: String) -> [ReviewFact] {
        let mismatch = node.conflictClass == .typeMismatch
        let package = CopyPasteReview.isPackageConflict(node)
        var yoursTag: String?
        var theirsTag: String?
        if CopyPasteReview.isPlainFileConflict(node) {
            let yours = node.sourceFingerprint
            let theirs = node.destinationFingerprint
            if CopyPasteReview.compare(node, tolerance: tolerance) == .same {
                yoursTag = ReviewFact.sameTag
            } else {
                func qualities(_ a: ReviewFingerprint, _ b: ReviewFingerprint) -> String? {
                    var words: [String] = []
                    if let mine = a.mtimeMs, let other = b.mtimeMs, mine - other > tolerance { words.append("newer") }
                    if let mine = a.size, let other = b.size, mine > other { words.append("larger") }
                    return words.isEmpty ? nil : words.joined(separator: " and ")
                }
                yoursTag = qualities(yours, theirs)
                theirsTag = qualities(theirs, yours)
            }
        }
        return [
            ReviewFact(
                label: ReviewVerb.ing(verb),
                text: text(
                    node.sourceKind, node.sourceFingerprint, package: package, items: node.totalNodeCount - 1,
                    showFileKind: mismatch),
                tag: yoursTag),
            ReviewFact(
                label: "Already there",
                text: text(
                    node.destinationKind, node.destinationFingerprint, package: package,
                    items: node.destinationTotalNodeCount, showFileKind: mismatch),
                tag: theirsTag),
        ]
    }

    /// "2.1 MB · today, 14:02", "Folder · 15 items", "Package · Dec 3", "Symbolic link · Dec 3".
    private func text(
        _ kind: ReviewNodeKind, _ fingerprint: ReviewFingerprint, package: Bool, items: Int?, showFileKind: Bool
    ) -> String {
        let date = fingerprint.mtimeMs.map { dates.format($0, now: now) }
        switch kind {
        case .directory where package:
            return (["Package"] + [date].compactMap { $0 }).joined(separator: " \u{B7} ")
        case .directory:
            return items.map { "Folder \u{B7} \(ReviewCount.pluralize($0, "item"))" } ?? "Folder"
        case .symlink:
            return (["Symbolic link"] + [date].compactMap { $0 }).joined(separator: " \u{B7} ")
        case .file, .missing:
            let parts = [showFileKind ? "File" : nil, fingerprint.size.map { SizeText.size($0) }, date].compactMap {
                $0
            }
            return parts.isEmpty ? "File" : parts.joined(separator: " \u{B7} ")
        }
    }

    /// "Inside: 12 new · 3 with the same name · 2 only in the one already there".
    private func contents(_ node: ReviewNode) -> String? {
        let parts = [
            (node.totalNodeCount - node.conflictNodeCount, "new"),
            (node.conflictNodeCount - 1, "with the same name"),
            (node.destinationOnly?.count ?? 0, "only in the one already there"),
        ].filter { $0.0 > 0 }.map { "\(ReviewCount.format($0.0)) \($0.1)" }
        return parts.isEmpty ? nil : "Inside: " + parts.joined(separator: " \u{B7} ")
    }

    // MARK: Outcomes

    /// " it stays in “Downloads”": where a moved item left out stays.
    private func whereItStays(_ node: ReviewNode) -> String {
        "it stays in \u{201C}\(CopyPasteReview.leafName(CopyPasteReview.dirname(node.sourcePath)))\u{201D}"
    }

    /// An item Replace if Newer leaves: "Not pasted: yours isn’t newer. The one already there stays."
    private func leftOut(_ why: String, _ node: ReviewNode, _ mode: ReviewMode, _ verb: String) -> String {
        mode == .cut
            ? "Not moved: \(why). Both stay where they are."
            : "Not \(ReviewVerb.past(verb)): \(why). The one already there stays."
    }

    private func describeChoice(_ node: ReviewNode, _ choice: CopyPasteChoice?, _ mode: ReviewMode, _ verb: String)
        -> (text: String, tone: ReviewTone)
    {
        let past = ReviewVerb.past(verb)
        let folders = node.conflictClass == .directoryConflict
        guard let choice else {
            // A folder renamed whole wasn't read inside: what it holds isn't known.
            let text =
                node.renameOnly
                ? "New folder"
                : node.sourceKind == .directory
                    ? "New folder \u{B7} \(ReviewCount.pluralize(node.totalNodeCount - 1, "item"))"
                    : "New \u{B7} \(sizeAndDate(node.sourceFingerprint))"
            return (text, .normal)
        }
        switch choice {
        case .skip:
            let newInside = folders ? node.totalNodeCount - node.conflictNodeCount : 0
            let there = folders ? "The folder already there stays as it is." : nil
            if mode == .cut {
                let with = newInside > 0 ? ", with the \(ReviewCount.pluralize(newInside, "new item")) inside" : ""
                return (
                    "Not moved: \(whereItStays(node))\(with). \(there ?? "The one already there stays too.")", .muted
                )
            }
            let notEven = newInside > 0 ? ", not even the \(ReviewCount.pluralize(newInside, "new item")) inside" : ""
            return ("Not \(past)\(notEven). \(there ?? "The one already there stays.")", .muted)
        case .keepBoth:
            let how = mode == .cut ? "moved here" : past
            let name =
                node.keepBothDestinationPath.map { "\(how) as \u{201C}\(CopyPasteReview.leafName($0))\u{201D}" }
                ?? "\(how) with a new name"
            let text = "Both kept: yours is \(name)."
            return (folders ? text + " The folder already there stays as it is." : text, .normal)
        case .merge:
            return (describeMerge(node), .normal)
        case .overwrite:
            return (describeReplacement(node), .danger)
        }
    }

    /// "Merged: 12 new items go in, the 3 with the same name are listed below, and the 2 only in the one already
    /// there stay.", counted as the choices inside make it.
    private func describeMerge(_ node: ReviewNode) -> String {
        var goingIn = 0
        var listed = 0
        // What is only there includes what is only in the folders inside, which a Replace there takes.
        var taken = 0
        func visit(_ nodes: [ReviewNode]) {
            for child in nodes {
                guard child.conflictClass != nil else {
                    goingIn += child.totalNodeCount
                    continue
                }
                listed += 1
                switch CopyPasteReview.effectiveChoice(child, policy, overrides) {
                case .merge: visit(child.children)
                case .overwrite where child.conflictClass == .directoryConflict:
                    taken += child.destinationOnly?.count ?? 0
                case .overwrite where child.destinationKind == .directory && !CopyPasteReview.isPackageConflict(child):
                    // A folder there under an item of another kind is all only there, itself and what is in it.
                    taken += 1 + (child.destinationTotalNodeCount ?? 0)
                default: break
                }
            }
        }
        visit(node.children)
        let only = max(0, (node.destinationOnly?.count ?? 0) - taken)
        var parts: [String] = []
        if goingIn > 0 {
            parts.append("\(ReviewCount.pluralize(goingIn, "new item")) \(goingIn == 1 ? "goes" : "go") in")
        }
        if listed > 0 {
            parts.append(
                "the \(ReviewCount.format(listed)) with the same name \(listed == 1 ? "is" : "are") listed below")
        }
        if only > 0 {
            parts.append(
                "the \(ReviewCount.format(only)) only in the one already there \(only == 1 ? "stays" : "stay")")
        }
        guard let last = parts.last else { return "Merged into the folder already there." }
        let listedParts =
            parts.count == 1
            ? last : parts.dropLast().joined(separator: ", ") + (parts.count > 2 ? ", and " : " and ") + last
        return "Merged: \(listedParts)."
    }

    /// What Replace takes: "Yours takes its place. The one already there goes to the Trash."
    private func describeReplacement(_ node: ReviewNode) -> String {
        /// The sentence for the item there, whose subject and what goes with it are `there` and `with`: "The folder
        /// already there goes to the Trash with the 5 items in it." `compared` follows it.
        func told(_ there: String, with: String = "", _ compared: String = "") -> String {
            hasTrash
                ? "Yours takes its place. \(there) goes to the Trash\(with).\(compared)"
                : "Yours takes its place. \(there) is deleted\(with), as this disk has no Trash.\(compared) You\u{2019}ll be asked first."
        }
        guard node.destinationKind == .directory, !CopyPasteReview.isPackageConflict(node) else {
            return told("The one already there")
        }
        // Only a folder over a folder has items of its own to set beside those there.
        let only = node.conflictClass == .directoryConflict ? node.destinationOnly : nil
        /// "“d.jpg” and 2 more", or "3 items" with no name to give.
        func named(_ only: ReviewDestinationOnly) -> String {
            guard let first = only.samplePaths.first else { return ReviewCount.pluralize(only.count, "item") }
            let others = only.count - 1
            return others > 0
                ? "\u{201C}\(first)\u{201D} and \(ReviewCount.format(others)) more" : "\u{201C}\(first)\u{201D}"
        }
        func isnt(_ count: Int) -> String { count == 1 ? "isn\u{2019}t" : "aren\u{2019}t" }
        guard let count = node.destinationTotalNodeCount else {
            // Not counted: what is known to be only there is still said.
            let compared = only.flatMap { $0.count > 0 ? " \(named($0)) \(isnt($0.count)) in yours." : nil }
            return told("The folder already there", with: " with everything in it", compared ?? "")
        }
        if count == 0 { return told("The empty folder already there") }
        var compared = ""
        if let only {
            if only.count == 0 {
                compared = count == 1 ? " It is also in yours." : " All of them are also in yours."
            } else if only.count >= count {
                compared = count == 1 ? " It isn\u{2019}t in yours." : " None of them are in yours."
            } else {
                let sample = only.samplePaths.isEmpty ? "" : " (\(named(only)))"
                compared = " \(ReviewCount.format(only.count)) of them \(isnt(only.count)) in yours\(sample)."
            }
        }
        return told(
            "The folder already there", with: " with the \(ReviewCount.pluralize(count, "item")) in it", compared)
    }

    private func sizeAndDate(_ fingerprint: ReviewFingerprint) -> String {
        var parts: [String] = []
        if let size = fingerprint.size { parts.append(SizeText.size(size)) }
        if let mtime = fingerprint.mtimeMs { parts.append(dates.format(mtime, now: now)) }
        return parts.joined(separator: ", ")
    }
}
