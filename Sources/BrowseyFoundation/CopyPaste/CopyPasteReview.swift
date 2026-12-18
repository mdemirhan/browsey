import Foundation

/// What is at a path (`CopyPasteNodeKind`).
public enum ReviewNodeKind: String, Codable, Equatable, Sendable {
    case missing, file, directory, symlink
}

public struct ReviewFingerprint: Codable, Equatable, Sendable {
    public var exists: Bool
    public var kind: ReviewNodeKind
    public var size: Int64?
    public var mtimeMs: Double?
    /// The disk it is on, where it was read: a move to the folder pasted into on another disk can't be undone.
    public var dev: Int64?

    public init(exists: Bool, kind: ReviewNodeKind, size: Int64? = nil, mtimeMs: Double? = nil, dev: Int64? = nil) {
        self.exists = exists
        self.kind = kind
        self.size = size
        self.mtimeMs = mtimeMs
        self.dev = dev
    }
}

/// What exists only in the existing folder: kept by Merge, removed by Replace.
public struct ReviewDestinationOnly: Codable, Equatable, Sendable {
    public var count: Int
    public var samplePaths: [String]

    public init(count: Int, samplePaths: [String]) {
        self.count = count
        self.samplePaths = samplePaths
    }
}

/// An item of the analysis, as the review reads it (`CopyPasteAnalysisNode`). It decodes from the analysis report's
/// own JSON.
public struct ReviewNode: Codable, Equatable, Sendable {
    public var id: String
    public var sourcePath: DiskPath
    public var destinationPath: DiskPath
    public var sourceKind: ReviewNodeKind
    public var destinationKind: ReviewNodeKind
    public var conflictClass: ConflictClass?
    public var sourceFingerprint: ReviewFingerprint
    public var destinationFingerprint: ReviewFingerprint
    public var children: [ReviewNode]
    public var totalNodeCount: Int
    public var conflictNodeCount: Int
    public var destinationTotalNodeCount: Int?
    public var keepBothDestinationPath: DiskPath?
    public var destinationOnly: ReviewDestinationOnly?
    public var replaceBlockedReason: String?
    public var renameOnly: Bool
    /// A picked item of a paste that copies some items and moves others: what this one does, and what is inside it.
    /// Nil when the whole paste does one thing (`ReviewReport.mode`).
    public var mode: ReviewMode?

    public init(
        id: String, sourcePath: DiskPath, destinationPath: DiskPath, sourceKind: ReviewNodeKind,
        destinationKind: ReviewNodeKind, conflictClass: ConflictClass?, sourceFingerprint: ReviewFingerprint,
        destinationFingerprint: ReviewFingerprint, children: [ReviewNode] = [], totalNodeCount: Int,
        conflictNodeCount: Int, destinationTotalNodeCount: Int? = nil, keepBothDestinationPath: DiskPath? = nil,
        destinationOnly: ReviewDestinationOnly? = nil, replaceBlockedReason: String? = nil, renameOnly: Bool = false,
        mode: ReviewMode? = nil
    ) {
        self.mode = mode
        self.id = id
        self.sourcePath = sourcePath
        self.destinationPath = destinationPath
        self.sourceKind = sourceKind
        self.destinationKind = destinationKind
        self.conflictClass = conflictClass
        self.sourceFingerprint = sourceFingerprint
        self.destinationFingerprint = destinationFingerprint
        self.children = children
        self.totalNodeCount = totalNodeCount
        self.conflictNodeCount = conflictNodeCount
        self.destinationTotalNodeCount = destinationTotalNodeCount
        self.keepBothDestinationPath = keepBothDestinationPath
        self.destinationOnly = destinationOnly
        self.replaceBlockedReason = replaceBlockedReason
        self.renameOnly = renameOnly
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(String.self, forKey: .id),
            sourcePath: try values.decode(DiskPath.self, forKey: .sourcePath),
            destinationPath: try values.decode(DiskPath.self, forKey: .destinationPath),
            sourceKind: try values.decode(ReviewNodeKind.self, forKey: .sourceKind),
            destinationKind: try values.decode(ReviewNodeKind.self, forKey: .destinationKind),
            conflictClass: try values.decodeIfPresent(ConflictClass.self, forKey: .conflictClass),
            sourceFingerprint: try values.decode(ReviewFingerprint.self, forKey: .sourceFingerprint),
            destinationFingerprint: try values.decode(ReviewFingerprint.self, forKey: .destinationFingerprint),
            children: try values.decode([ReviewNode].self, forKey: .children),
            totalNodeCount: try values.decode(Int.self, forKey: .totalNodeCount),
            conflictNodeCount: try values.decode(Int.self, forKey: .conflictNodeCount),
            destinationTotalNodeCount: try values.decodeIfPresent(Int.self, forKey: .destinationTotalNodeCount),
            keepBothDestinationPath: try values.decodeIfPresent(DiskPath.self, forKey: .keepBothDestinationPath),
            destinationOnly: try values.decodeIfPresent(ReviewDestinationOnly.self, forKey: .destinationOnly),
            replaceBlockedReason: try values.decodeIfPresent(String.self, forKey: .replaceBlockedReason),
            renameOnly: try values.decodeIfPresent(Bool.self, forKey: .renameOnly) ?? false,
            mode: try values.decodeIfPresent(ReviewMode.self, forKey: .mode))
    }
}

/// Whether the paste copies the items or moves them (a cut).
public enum ReviewMode: String, Codable, Equatable, Sendable {
    case copy, cut
}

/// The analysis report, as the review reads it.
public struct ReviewReport: Codable, Equatable, Sendable {
    public struct Summary: Codable, Equatable, Sendable {
        public var totalNodeCount: Int
        public var directoryConflictCount: Int

        public init(totalNodeCount: Int, directoryConflictCount: Int) {
            self.totalNodeCount = totalNodeCount
            self.directoryConflictCount = directoryConflictCount
        }
    }

    public var analysisId: String
    public var mode: ReviewMode
    public var destinationDirectoryPath: DiskPath
    public var nodes: [ReviewNode]
    public var summary: Summary
    /// How far apart two dates of one file can be on the disks of this paste, for Replace if Newer
    /// (`CopyPasteChoices.newerToleranceMs`); nil when their dates can't be compared, and Replace if Newer isn't offered.
    public var newerToleranceMs: Double?
    /// The disk of the folder pasted into; nil when unknown.
    public var destinationDev: Int64?
    /// Whether what Replace takes there goes to the Trash; nil when not known, taken as yes.
    public var destinationHasTrash: Bool?

    public init(
        analysisId: String, mode: ReviewMode, destinationDirectoryPath: DiskPath, nodes: [ReviewNode], summary: Summary,
        newerToleranceMs: Double? = nil, destinationDev: Int64? = nil, destinationHasTrash: Bool? = nil
    ) {
        self.destinationDev = destinationDev
        self.destinationHasTrash = destinationHasTrash
        self.analysisId = analysisId
        self.mode = mode
        self.destinationDirectoryPath = destinationDirectoryPath
        self.nodes = nodes
        self.summary = summary
        self.newerToleranceMs = newerToleranceMs
    }

    /// Some items are copied and others moved: each row says which.
    public var isMixed: Bool {
        guard let first = nodes.first.map({ $0.mode ?? mode }) else { return false }
        return nodes.contains { ($0.mode ?? mode) != first }
    }
}

/// The review's choices per item, by node id.
public typealias ReviewOverrides = [String: CopyPasteChoice]

/// How a row is drawn (`ReviewTone`).
public enum ReviewTone: String, Codable, Equatable, Sendable {
    case normal, danger, muted
}

/// One row of the review sheet (`ReviewRow`).
public struct ReviewRow: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case file, folder
    }

    public var id: String
    public var node: ReviewNode
    public var depth: Int
    public var kind: Kind
    public var name: String
    /// "photos/raw/IMG_2041.dng": the path below the folder the item is copied from.
    public var relativePath: String
    /// The item's current choice; nil for an item that is simply added.
    public var choice: CopyPasteChoice?
    public var choices: [CopyPasteChoice]
    /// The name the item gets when kept next to the existing one.
    public var keepBothName: String?
    /// What the item being pasted and the one already there are, under the columns' titles, the same whatever the
    /// choice; only the first for a new item.
    public var facts: [ReviewFact] = []
    /// What happens to it, in a word or two: "Skipping", "Keeping both", "Merging", "Replacing", "Adding".
    public var action: String = ""
    /// What the choice does, where it says more than the action: where a merge adds, what Replace takes, what Skip
    /// leaves of a folder. Nil where the action says it all (Keep Both's name is `keepBothName`, beside the name).
    public var detail: String?
    public var tone: ReviewTone
    public var replaceBlockedReason: String?
    /// In a paste that copies some items and moves others, what this row's item does; nil when they all do one thing.
    public var mode: ReviewMode? = nil
}

/// What the choices will do, counted (`ReviewSummary`).
public struct ReviewSummary: Codable, Equatable, Sendable {
    public var topLevelCount = 0
    public var conflictTopLevelCount = 0
    public var newTopLevelCount = 0
    public var added = 0
    public var keptBoth = 0
    public var merged = 0
    public var replaced = 0
    public var skipped = 0

    public init(
        topLevelCount: Int = 0, conflictTopLevelCount: Int = 0, newTopLevelCount: Int = 0, added: Int = 0,
        keptBoth: Int = 0, merged: Int = 0, replaced: Int = 0, skipped: Int = 0
    ) {
        self.topLevelCount = topLevelCount
        self.conflictTopLevelCount = conflictTopLevelCount
        self.newTopLevelCount = newTopLevelCount
        self.added = added
        self.keptBoth = keptBoth
        self.merged = merged
        self.replaced = replaced
        self.skipped = skipped
    }
}

/// The "For all conflicts" buttons (`AllConflictsChoice`).
public enum AllConflictsChoice: String, Codable, CaseIterable, Equatable, Sendable {
    case skip
    case addMissing = "add_missing"
    case keepAll = "keep_all"
    case replaceOlder = "replace_older"
    case overwrite

    public var label: String {
        switch self {
        case .skip: "Skip"
        case .addMissing: "Add Missing"
        case .keepAll: "Keep Both"
        case .replaceOlder: "Replace if Newer"
        case .overwrite: "Replace All"
        }
    }
}

/// A copy-like action (`CopyLikeAction`).
public enum CopyLikeAction: String, Codable, Equatable, Sendable {
    case paste
    case copyTo = "copy_to"
    case moveTo = "move_to"
    case duplicate

    public init?(_ action: WriteOperationAction) {
        self.init(rawValue: action.rawValue)
    }
}

public enum CopyPasteReview {
    /// Pressing the primary button without changing anything never loses data.
    public static let safePolicy = CopyPastePolicy(file: .skip, directory: .skip, mismatch: .skip)
    /// Files that already arrived aren't copied again as "copy" duplicates, and half-copied
    /// folders are completed.
    public static let retryPolicy = CopyPastePolicy(file: .skip, directory: .merge, mismatch: .skip)

    public static func label(_ choice: CopyPasteChoice) -> String {
        switch choice {
        case .keepBoth: "Keep Both"
        case .overwrite: "Replace"
        case .skip: "Skip"
        case .merge: "Merge"
        }
    }

    public static func actionVerb(_ action: CopyLikeAction, mode: ReviewMode) -> String {
        if mode == .cut || action == .moveTo { return "Move" }
        return action == .duplicate ? "Duplicate" : action == .copyTo ? "Copy" : "Paste"
    }

    public static func choices(for node: ReviewNode) -> [CopyPasteChoice] {
        node.conflictClass == .directoryConflict
            ? [.merge, .keepBoth, .overwrite, .skip] : [.keepBoth, .overwrite, .skip]
    }

    /// `effectiveChoice`: decided as the paste decides it. "For all conflicts: Replace" gives an item that can't be
    /// replaced (the folder that contains what is being pasted) the safe choice instead.
    public static func effectiveChoice(_ node: ReviewNode, _ policy: CopyPastePolicy, _ overrides: ReviewOverrides)
        -> CopyPasteChoice?
    {
        guard let conflictClass = node.conflictClass else { return nil }
        return CopyPasteChoices.choiceForConflict(
            conflictClass: conflictClass, replaceBlockedReason: node.replaceBlockedReason, policy: policy,
            override: overrides[node.id], dates: modifiedDates(node), isPackage: isPackageConflict(node))
    }

    static func modifiedDates(_ node: ReviewNode) -> ModifiedDates {
        ModifiedDates(sourceMs: node.sourceFingerprint.mtimeMs, destinationMs: node.destinationFingerprint.mtimeMs)
    }

    /// What a "For all conflicts" choice does: Add Missing, Keep Both and Replace if Newer merge folders, so what is inside
    /// gets the same treatment; Skip and Replace apply to the folder as a whole. Replace if Newer replaces only files
    /// newer than the ones there by more than `toleranceMs` (the paste's `newerToleranceMs`); without it, none.
    public static func policy(for choice: AllConflictsChoice, toleranceMs: Double? = nil) -> CopyPastePolicy {
        switch choice {
        case .skip: CopyPastePolicy(file: .skip, directory: .skip, mismatch: .skip)
        case .addMissing: CopyPastePolicy(file: .skip, directory: .merge, mismatch: .skip, addMissing: true)
        case .keepAll: CopyPastePolicy(file: .keepBoth, directory: .merge, mismatch: .keepBoth)
        case .replaceOlder:
            CopyPastePolicy(
                file: .overwrite, directory: .merge, mismatch: .skip,
                replaceOlderToleranceMs: toleranceMs ?? .greatestFiniteMagnitude)
        case .overwrite: CopyPastePolicy(file: .overwrite, directory: .overwrite, mismatch: .overwrite)
        }
    }

    /// Add Missing only differs from Skip when a folder already exists, and a move leaves it
    /// out: it would split the folder between both places. Replace if Newer is offered only where the disks keep dates
    /// that can be compared (`newerToleranceMs`), for a copy or a move.
    public static func allConflictsChoices(_ report: ReviewReport) -> [AllConflictsChoice] {
        // A folder moved in a paste of both counts as a move.
        let movesAFolderThere = report.nodes.contains { $0.mode == .cut && $0.conflictClass == .directoryConflict }
        var choices: [AllConflictsChoice] =
            report.mode == .cut || movesAFolderThere || report.summary.directoryConflictCount == 0
            ? [.skip, .keepAll] : [.skip, .addMissing, .keepAll]
        if report.newerToleranceMs != nil { choices.append(.replaceOlder) }
        return choices + [.overwrite]
    }

    /// `currentAllConflictsChoice`: the "For all conflicts" value, or nil when items were set differently. It comes
    /// from what every listed conflict will actually do, so setting an item back shows the single value again.
    public static func currentAllConflictsChoice(
        _ report: ReviewReport, _ policy: CopyPastePolicy, _ overrides: ReviewOverrides
    ) -> AllConflictsChoice? {
        // The buttons' own value comes first when several match (a stable sort, as `Array.sort` is).
        let offered = allConflictsChoices(report)
        let tolerance = report.newerToleranceMs
        let candidates =
            offered.filter { Self.policy(for: $0, toleranceMs: tolerance) == policy }
            + offered.filter { Self.policy(for: $0, toleranceMs: tolerance) != policy }
        return candidates.first {
            sameDecisions(report.nodes, policy, overrides, Self.policy(for: $0, toleranceMs: tolerance))
        }
    }

    /// `sameDecisions`: whether the choices do what `expected` does with no per-item choices, inside merged folders too.
    private static func sameDecisions(
        _ nodes: [ReviewNode], _ policy: CopyPastePolicy, _ overrides: ReviewOverrides, _ expected: CopyPastePolicy
    ) -> Bool {
        for node in nodes where node.conflictClass != nil {
            let choice = effectiveChoice(node, policy, overrides)
            if choice != effectiveChoice(node, expected, [:]) { return false }
            if choice == .merge, !sameDecisions(node.children, policy, overrides, expected) { return false }
        }
        return true
    }

    /// The conflicts (and, on request, the new top-level items), with what is inside merged folders
    /// under them.
    public static func rows(
        _ report: ReviewReport, policy: CopyPastePolicy, overrides: ReviewOverrides, showNewItems: Bool, now: Double,
        dates: ReviewDateText = .shared, action: CopyLikeAction = .paste
    ) -> [ReviewRow] {
        var rows: [ReviewRow] = []
        let mixed = report.isMixed
        let words = RowWords(
            report: report, policy: policy, overrides: overrides, action: action, now: now, dates: dates)
        // What is inside a picked item goes as it does.
        func visit(_ nodes: [ReviewNode], _ depth: Int, _ basePath: String, _ inherited: ReviewMode) {
            for node in nodes {
                let mode = depth == 0 ? node.mode ?? report.mode : inherited
                let choice = effectiveChoice(node, policy, overrides)
                if choice == nil, !(showNewItems && depth == 0) { continue }
                // Nested paths are shown below the folder the top-level item was copied from.
                let base = depth == 0 ? dirname(node.sourcePath.string) : basePath
                let leftByReplaceOlder = node.conflictClass.flatMap {
                    CopyPasteChoices.replaceOlderSkip(
                        conflictClass: $0, policy: policy, override: overrides[node.id], dates: modifiedDates(node),
                        isPackage: isPackageConflict(node))
                }
                var row = words.row(node, depth, choice, mode, base, leftByReplaceOlder: leftByReplaceOlder)
                if mixed { row.mode = mode }
                rows.append(row)
                if choice == .merge { visit(node.children, depth + 1, base, mode) }
            }
        }
        visit(report.nodes, 0, "", report.mode)
        return rows
    }

    public static func summarize(_ report: ReviewReport, policy: CopyPastePolicy, overrides: ReviewOverrides)
        -> ReviewSummary
    {
        var summary = ReviewSummary(
            topLevelCount: report.nodes.count,
            conflictTopLevelCount: report.nodes.filter { $0.conflictClass != nil }.count,
            newTopLevelCount: report.nodes.filter { $0.conflictClass == nil }.count)
        func visit(_ nodes: [ReviewNode]) {
            for node in nodes {
                switch effectiveChoice(node, policy, overrides) {
                case nil: summary.added += 1
                case .keepBoth: summary.keptBoth += 1
                case .overwrite: summary.replaced += 1
                case .skip: summary.skipped += 1
                case .merge:
                    summary.merged += 1
                    visit(node.children)
                }
            }
        }
        visit(report.nodes)
        return summary
    }

    // MARK: Paths

    /// `leafName`: the last name of a path, trailing slashes ignored.
    public static func leafName(_ path: String) -> String {
        PathText.leafName(path)
    }

    public static func leafName(_ path: DiskPath) -> String {
        PathText.leafName(path)
    }

    /// The folder a path is in; "/" at the top.
    public static func dirname(_ path: String) -> String {
        var units = Array(path.utf16)
        while units.last == 0x2F { units.removeLast() }
        guard let index = units.lastIndex(of: 0x2F), index > 0 else { return "/" }
        return JSString.string(units[..<index])
    }
}
