import Foundation

/// What the review sheet says for its choices.
public struct ReviewSheetText: Equatable, Sendable {
    public var title: String
    public var message: String
    /// "Paste", or "Replace 2 and Paste" once something is replaced.
    public var primaryLabel: String
    /// Something is replaced: the primary button is red, Return doesn't start, and the note warns.
    public var replacing: Bool
    /// The footer note.
    public var note: String
    /// Whether the note is the warning, with its glyph.
    public var noteIsWarning: Bool
    /// The new top-level items, for "Show N new items".
    public var showNewItemsLabel: String?
    /// The sheet lists conflicts and has the "For all conflicts" bar.
    public var hasConflicts: Bool
    /// "Paste", "Move", "Copy", "Duplicate": the verb of the title and the lines.
    public var verb: String

    /// `trash`: what Replace takes as chosen (`CopyPasteReview.trashCount`); without it, only the summary's count.
    public init(
        _ report: ReviewReport, action: CopyLikeAction, summary: ReviewSummary, trash: ReviewTrashCount? = nil
    ) {
        let verb = CopyPasteReview.actionVerb(action, mode: report.mode)
        self.verb = verb
        let destination = CopyPasteReview.leafName(report.destinationDirectoryPath)
        let hasConflicts = summary.conflictTopLevelCount > 0
        self.hasConflicts = hasConflicts
        let conflicts = summary.conflictTopLevelCount
        if hasConflicts {
            if summary.topLevelCount == 1 {
                let name = CopyPasteReview.leafName(report.nodes.first?.sourcePath ?? "")
                title = "\u{201C}\(name)\u{201D} already exists in \u{201C}\(destination)\u{201D}"
            } else {
                let items = ReviewCount.pluralize(summary.topLevelCount, "item")
                let exist = conflicts == 1 ? "exists" : "exist"
                title =
                    "\(ReviewCount.format(conflicts)) of \(items) already \(exist) in \u{201C}\(destination)\u{201D}"
            }
        } else {
            title =
                "\(verb) \(ReviewCount.pluralize(summary.topLevelCount, "item")) into \u{201C}\(destination)\u{201D}?"
        }
        let addedVerb = ReviewVerb.past(verb)
        if hasConflicts {
            var sentences = ["Nothing is replaced unless you choose Replace."]
            if summary.newTopLevelCount > 0 {
                sentences.append(
                    summary.newTopLevelCount == 1
                        ? "The other item will be \(addedVerb)."
                        : "The other \(ReviewCount.pluralize(summary.newTopLevelCount, "item")) will be \(addedVerb).")
            }
            // By bytes: two folders spelled otherwise on a disk that keeps both are two.
            let folders = Set(report.nodes.map { $0.sourcePath.parent })
            let from = folders.count == 1 ? folders.first.map(CopyPasteReview.leafName) : nil
            if let counted = CopyPasteReview.sameNameLine(
                CopyPasteReview.sameNameCounts(report), from: from, into: destination)
            {
                sentences.append(counted)
            }
            message = sentences.joined(separator: " ")
        } else {
            message =
                "That\u{2019}s \(ReviewCount.pluralize(report.summary.totalNodeCount, "item")) in all, counting what is in the folders."
        }
        replacing = summary.replaced > 0
        primaryLabel = replacing ? "Replace \(ReviewCount.format(summary.replaced)) and \(verb)" : verb
        noteIsWarning = replacing
        if replacing {
            var count = trash ?? ReviewTrashCount()
            if trash == nil { count.items = summary.replaced }
            note = CopyPasteReview.trashLine(
                count, destination: destination, hasTrash: report.destinationHasTrash ?? true,
                undoable: CopyPasteReview.canUndoReplace(report))
        } else {
            note = CopyPasteReview.formatSummary(summary, verb: verb)
        }
        showNewItemsLabel =
            summary.newTopLevelCount > 0 ? "Show \(ReviewCount.pluralize(summary.newTopLevelCount, "new item"))" : nil
    }

    /// "Hide new items", once they are shown.
    public static let hideNewItems = "Hide new items"
    /// "For all conflicts:".
    public static let allConflictsLabel = "For all conflicts:"

    /// "Show all 1,200": the row after the first rows.
    public static func showAll(_ count: Int) -> String { "Show all \(ReviewCount.format(count))" }

    /// The one item that already exists is asked about in a plain alert, as Finder does, unless it is a folder: the
    /// sheet shows what adding to it would replace inside, item by item.
    public static func singleConflict(_ report: ReviewReport, summary: ReviewSummary) -> ReviewNode? {
        guard summary.conflictTopLevelCount > 0, summary.topLevelCount == 1, let node = report.nodes.first,
            let conflictClass = node.conflictClass, conflictClass != .directoryConflict
        else { return nil }
        return node
    }

    /// The single-conflict alert's message: what both items are, and what Keep Both and Replace do.
    public static func singleConflictMessage(
        _ node: ReviewNode, report: ReviewReport, action: CopyLikeAction, now: Double, dates: ReviewDateText = .shared
    ) -> String {
        CopyPasteReview.singleConflictMessage(node, report: report, action: action, now: now, dates: dates)
    }

    /// A row's popup items: "Replace (it is a disk mounted here)" where Replace can't be done, which is then
    /// disabled: the row's reason, its first letter lowercase and its period dropped.
    public static func choiceTitle(_ choice: CopyPasteChoice, blockedReason: String?) -> String {
        if choice == .overwrite, let blockedReason {
            let reason = blockedReason.prefix(1).lowercased() + blockedReason.dropFirst()
            return "\(CopyPasteReview.label(choice)) (\(reason.hasSuffix(".") ? String(reason.dropLast()) : reason))"
        }
        return CopyPasteReview.label(choice)
    }

    /// "in a/b/c": where a row deeper than the indent goes is.
    public static func folderHint(_ row: ReviewRow, maxIndentDepth: Int) -> String? {
        guard row.depth > maxIndentDepth else { return nil }
        let folder = CopyPasteReview.dirname("/\(row.relativePath)")
        return "in \(JSString.string(Array(folder.utf16).dropFirst()))"
    }
}

extension CopyPasteReview {
    /// A row's choice. One that matches "For all conflicts" isn't a separate choice for the item; one made
    /// for an item Replace can't take is always kept, as "For all" may only match it because the safe choice stands in
    /// for Replace there.
    public static func overrides(
        setting choice: CopyPasteChoice, for node: ReviewNode, policy: CopyPastePolicy, overrides: ReviewOverrides
    ) -> ReviewOverrides {
        var next = overrides
        if node.replaceBlockedReason == nil, effectiveChoice(node, policy, [:]) == choice {
            next[node.id] = nil
        } else {
            next[node.id] = choice
        }
        return next
    }
}
