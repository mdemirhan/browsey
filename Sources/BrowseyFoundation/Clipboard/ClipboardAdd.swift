// Add to Copied Items and Add to Cut Items: what an Add would do, worked out before anything changes so a clash of
// names can be asked about first, and the clipboard once it is done
import Foundation

/// An item an Add puts on the clipboard whose name another item there has (`ClipboardAddPlan`).
public struct ClipboardNameClash: Equatable, Sendable {
    /// The item being added.
    public var path: String
    /// The item of its name on the clipboard already, or added before it by the same Add.
    public var otherPath: String

    public init(path: String, otherPath: String) {
        self.path = path
        self.otherPath = otherPath
    }

    public static func == (lhs: ClipboardNameClash, rhs: ClipboardNameClash) -> Bool {
        JSString.equals(lhs.path, rhs.path) && JSString.equals(lhs.otherPath, rhs.otherPath)
    }
}

/// Two lists of paths are the same when each path is, byte for byte.
private func samePaths(_ left: [String], _ right: [String]) -> Bool {
    left.elementsEqual(right, by: JSString.equals)
}

/// What the person answers about the items an Add brings whose names others on the clipboard have.
public enum ClipboardClashAnswer: Equatable, Sendable {
    /// Both stay; the one added is pasted under a name of its own.
    case keepBoth
    /// The one added stays, and the other of its name comes off.
    case useThisOne
    /// The items whose names clash are left off; the rest of the selection is added.
    case dontAdd
}

/// What an Add of `paths` to the clipboard would do (`ClipboardRules.planAdd`).
public struct ClipboardAddPlan: Equatable, Sendable {
    public var mode: ClipboardMode
    /// Items not on the clipboard, in the order they are added.
    public var added: [String]
    /// Items on the clipboard with the other intent: they switch to this one.
    public var switched: [String]
    /// Items on the clipboard with this intent already: nothing changes for them.
    public var alreadyThere: [String]
    /// Items on the clipboard inside a folder being added: they come off once it is on, and go with the folder.
    public var absorbed: [String]
    /// Items inside a folder on the clipboard: left off, as they go with it already.
    public var insideListed: [(path: String, folder: String)]
    /// Items added whose names others have: asked about before anything changes.
    public var clashes: [ClipboardNameClash]
    /// What is known of each item added, by its path.
    public var entries: [DiskPath: ClipboardSourceEntry]

    public static func == (lhs: ClipboardAddPlan, rhs: ClipboardAddPlan) -> Bool {
        lhs.mode == rhs.mode && samePaths(lhs.added, rhs.added) && samePaths(lhs.switched, rhs.switched)
            && samePaths(lhs.alreadyThere, rhs.alreadyThere) && samePaths(lhs.absorbed, rhs.absorbed)
            && samePaths(lhs.insideListed.map(\.path), rhs.insideListed.map(\.path))
            && samePaths(lhs.insideListed.map(\.folder), rhs.insideListed.map(\.folder))
            && lhs.clashes == rhs.clashes && lhs.entries == rhs.entries
    }

    /// Nothing would change: every item is on the clipboard already with this intent, or inside a folder there.
    public var changesNothing: Bool { added.isEmpty && switched.isEmpty }
}

/// What an Add did, for the toast that says so (`ClipboardTexts.addMessage`).
public struct ClipboardAddReport: Equatable, Sendable {
    public var mode: ClipboardMode
    public var added: [String]
    public var switched: [String]
    public var alreadyThere: [String]
    /// Items that came off as they are inside a folder added.
    public var absorbed: [String]
    /// Items inside a folder that is still on the clipboard: left off, as they go with it.
    public var insideListed: [(path: String, folder: String)]
    /// Items inside a folder that was on the clipboard until this Add took it off for another of its name (Use
    /// These): left off, as their names were never weighed against the rest.
    public var insideReplaced: [String]
    /// Items this Add marked to be pasted under a name of their own, as another item has theirs: those added beside
    /// another of their name, and an item inside a folder that didn't go on whose name an item added has (`applyAdd`).
    public var keptBoth: [String]
    /// Items that came off for one added of their name (Use This One).
    public var replacedOnClipboard: [String]
    /// Items left off as their names clashed (Don't Add).
    public var leftOff: [String]
    /// The clipboard was empty: the Add was a Copy or a Cut.
    public var startedClipboard: Bool

    public static func == (lhs: ClipboardAddReport, rhs: ClipboardAddReport) -> Bool {
        lhs.mode == rhs.mode && samePaths(lhs.added, rhs.added) && samePaths(lhs.switched, rhs.switched)
            && samePaths(lhs.alreadyThere, rhs.alreadyThere) && samePaths(lhs.absorbed, rhs.absorbed)
            && samePaths(lhs.insideListed.map(\.path), rhs.insideListed.map(\.path))
            && samePaths(lhs.insideListed.map(\.folder), rhs.insideListed.map(\.folder))
            && samePaths(lhs.insideReplaced, rhs.insideReplaced) && samePaths(lhs.keptBoth, rhs.keptBoth)
            && samePaths(lhs.replacedOnClipboard, rhs.replacedOnClipboard) && samePaths(lhs.leftOff, rhs.leftOff)
            && lhs.startedClipboard == rhs.startedClipboard
    }
}

extension ClipboardRules {
    /// What adding `paths` with `mode` would do. Nothing is changed: a clash of names is asked about first.
    public static func planAdd(
        _ clipboard: CopyPasteClipboard, _ mode: ClipboardMode, _ paths: [String],
        entries: [DiskPath: ClipboardSourceEntry] = [:]
    ) -> ClipboardAddPlan {
        let picked = Paths.withoutNestedPaths(paths.filter { !$0.isEmpty })
        let picks = clipboard.picks
        let onClipboard = Dictionary(picks.map { (ExactKey($0.path), $0) }, uniquingKeysWith: { first, _ in first })
        var plan = ClipboardAddPlan(
            mode: mode, added: [], switched: [], alreadyThere: [], absorbed: [], insideListed: [], clashes: [],
            entries: [:])

        let pickedKeys = Set(picked.map(ExactKey.init))
        for path in picked {
            if let pick = onClipboard[ExactKey(path)] {
                if pick.mode == mode {
                    plan.alreadyThere.append(path)
                } else {
                    plan.switched.append(path)
                }
                continue
            }
            // A folder on the clipboard holding it: it goes with that folder already.
            if let folder = deepestHolder(parentPrefix(path), { onClipboard[ExactKey($0)] != nil }),
                !pickedKeys.contains(ExactKey(folder))
            {
                plan.insideListed.append((path, folder))
                continue
            }
            plan.added.append(path)
            if let entry = entry(entries, path) { plan.entries[DiskPath(path)] = entry }
        }

        // Items on the clipboard inside a folder now added come off, whatever their intent: they go with it.
        let addedKeys = Set(plan.added.map(ExactKey.init))
        plan.absorbed = picks.map(\.path).filter { path in
            deepestHolder(parentPrefix(path), { addedKeys.contains(ExactKey($0)) }) != nil
        }

        // Names, as one folder would hold them: what stays on the clipboard, then each item as it is added.
        let absorbedKeys = Set(plan.absorbed.map(ExactKey.init))
        var holders: [NameKeys.Exact: String] = [:]
        for pick in picks where !absorbedKeys.contains(ExactKey(pick.path)) {
            let key = sharedNameKey(pick.path)
            if holders[key] == nil { holders[key] = pick.path }
        }
        for path in plan.added {
            let key = sharedNameKey(path)
            if let other = holders[key] {
                plan.clashes.append(ClipboardNameClash(path: path, otherPath: other))
            } else {
                holders[key] = path
            }
        }
        return plan
    }

    /// The clipboard once `plan` is done, the clashes answered with `answer`. On an empty clipboard an Add is a Copy
    /// or Cut, under `stamp` as its `capturedAt`; on one with items it keeps theirs, and is then one to put back if a
    /// Copy or Cut replaces it. What it added or switched is marked at `stamp`, so those marks flash.
    public static func applyAdd(
        _ plan: ClipboardAddPlan, to clipboard: CopyPasteClipboard, answer: ClipboardClashAnswer = .keepBoth,
        stamp: String
    ) -> (clipboard: CopyPasteClipboard, report: ClipboardAddReport) {
        var report = ClipboardAddReport(
            mode: plan.mode, added: [], switched: plan.switched, alreadyThere: plan.alreadyThere,
            absorbed: [], insideListed: plan.insideListed, insideReplaced: [], keptBoth: [], replacedOnClipboard: [],
            leftOff: [], startedClipboard: !clipboard.hasItems)
        // Items inside a folder the plan adds come off only once that folder is on: one left off (Don't Add) or
        // replaced by a later one of its name (Use This One) leaves them where they are. Until then their names were
        // never weighed (`planAdd`), so Use This One takes none of them off.
        let insideAdded = Set(plan.absorbed.map(ExactKey.init))
        let switching = Set(plan.switched.map(ExactKey.init))
        var picks: [ClipboardPick] = clipboard.picks.map { pick in
            var pick = pick
            if switching.contains(ExactKey(pick.path)) {
                pick.mode = plan.mode
                pick.markedAt = stamp
            }
            return pick
        }
        let clashing = Set(plan.clashes.map { ExactKey($0.path) })
        // Use These may replace thousands of clashing items: index kept picks by name once rather than scanning the
        // whole clipboard for every clash.
        let replacingByName = answer == .useThisOne && !clashing.isEmpty
        var byName: [NameKeys.Exact: [Int]] = [:]
        var kept: [Bool] = []
        let initialCount = picks.count
        if replacingByName {
            picks.reserveCapacity(initialCount + plan.added.count)
            kept = Array(repeating: true, count: initialCount)
            kept.reserveCapacity(initialCount + plan.added.count)
            for (index, pick) in picks.enumerated() where !insideAdded.contains(ExactKey(pick.path)) {
                byName[sharedNameKey(pick.path), default: []].append(index)
            }
        }
        for path in plan.added {
            var pick = ClipboardPick(
                path: path, mode: plan.mode, entry: plan.entries[DiskPath(path)], markedAt: stamp)
            let pathKey = ExactKey(path)
            var nameKey: NameKeys.Exact?
            if clashing.contains(pathKey) {
                switch answer {
                case .keepBoth:
                    pick.renamedIfShared = true
                    report.keptBoth.append(path)
                case .useThisOne:
                    let key = sharedNameKey(path)
                    nameKey = key
                    if let others = byName.removeValue(forKey: key) {
                        for index in others {
                            kept[index] = false
                            report.replacedOnClipboard.append(picks[index].path)
                        }
                    }
                case .dontAdd:
                    report.leftOff.append(path)
                    continue
                }
            }
            if replacingByName {
                let newIndex = picks.count
                picks.append(pick)
                kept.append(true)
                if !insideAdded.contains(pathKey) {
                    byName[nameKey ?? sharedNameKey(path), default: []].append(newIndex)
                }
            } else {
                picks.append(pick)
                report.added.append(path)
            }
        }
        if replacingByName {
            // An item this same Add put on and later took off was never on the clipboard to the person.
            report.added = (initialCount..<picks.count).compactMap { kept[$0] ? picks[$0].path : nil }
            picks = picks.indices.compactMap { kept[$0] ? picks[$0] : nil }
            let planned = Set(plan.added.map(ExactKey.init))
            report.replacedOnClipboard.removeAll { planned.contains(ExactKey($0)) }
            // An item left off as it is inside a folder on the clipboard is told so only while that folder is on it.
            // Adding it now would need its name weighed against everything again, so it stays off.
            if !report.insideListed.isEmpty && !report.replacedOnClipboard.isEmpty {
                let replaced = Set(report.replacedOnClipboard.map(ExactKey.init))
                report.insideReplaced = report.insideListed.filter { replaced.contains(ExactKey($0.folder)) }
                    .map(\.path)
                report.insideListed.removeAll { replaced.contains(ExactKey($0.folder)) }
            }
        }
        // What is inside a folder now on the clipboard comes off: it goes with the folder.
        let addedKeys = Set(report.added.map(ExactKey.init))
        report.absorbed = plan.absorbed.filter { path in
            deepestHolder(parentPrefix(path), { addedKeys.contains(ExactKey($0)) }) != nil
        }
        let absorbed = Set(report.absorbed.map(ExactKey.init))
        picks.removeAll { absorbed.contains(ExactKey($0.path)) }
        // A child on the clipboard inside a folder this Add was to put on goes with that folder, so its name was never
        // weighed (`planAdd`). When the folder didn't go on (Don't Add left it off, or Use These put a later one of its
        // name on instead), the child stays, and an item this Add put on may have its name: one of the two is renamed
        // on paste, so the Add never leaves two items of one name both keeping it. Under Don't Add it is the item
        // added, as Keep Both would have it, since what was there keeps its name; under Use These it is the child, as
        // the item added was meant to keep the name. Either way the toast names it.
        if insideAdded.count != absorbed.count && !addedKeys.isEmpty {
            let unabsorbed = insideAdded.subtracting(absorbed)
            let (keeping, renaming) = answer == .useThisOne ? (addedKeys, unabsorbed) : (unabsorbed, addedKeys)
            var kept = Set<NameKeys.Exact>()
            for pick in picks where keeping.contains(ExactKey(pick.path)) {
                kept.insert(sharedNameKey(pick.path))
            }
            if !kept.isEmpty {
                for index in picks.indices
                where !picks[index].renamedIfShared
                    && renaming.contains(ExactKey(picks[index].path))
                    && kept.contains(sharedNameKey(picks[index].path))
                {
                    picks[index].renamedIfShared = true
                    report.keptBoth.append(picks[index].path)
                }
            }
        }
        // An item that came off (replaced by another of its name, or absorbed into a folder) neither switched nor
        // stayed on the clipboard.
        if !report.switched.isEmpty || !report.alreadyThere.isEmpty {
            let remaining = Set(picks.map { ExactKey($0.path) })
            report.switched.removeAll { !remaining.contains(ExactKey($0)) }
            report.alreadyThere.removeAll { !remaining.contains(ExactKey($0)) }
        }
        let wasEmpty = !clipboard.hasItems
        let next: CopyPasteClipboard =
            wasEmpty
            ? .holding(picks, capturedAt: stamp, grown: false)
            : .holding(
                picks, capturedAt: clipboard.capturedAt ?? stamp, grown: clipboard.isGrown || !report.added.isEmpty)
        return (settled(next), report)
    }
}
