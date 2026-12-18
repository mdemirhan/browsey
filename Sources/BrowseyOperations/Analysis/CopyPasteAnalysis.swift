import BrowseyFoundation
import Foundation

/// Every path resolved, repeats dropped, and any path inside another picked left out. The items moved and those
/// renamed when their name is shared are kept only among the items left; a paste whose every item is moved is a
/// move, and one with none a copy.
public func normalizeCopyPasteAnalysisRequest(_ request: CopyPasteAnalysisRequest) -> CopyPasteAnalysisRequest {
    var seen = Set<DiskPath>()
    var unique: [DiskPath] = []
    for path in request.sourcePaths.map(\.resolved) where seen.insert(path).inserted {
        unique.append(path)
    }
    let sources = Paths.withoutNestedPaths(unique)
    func amongSources(_ paths: [DiskPath]?) -> [DiskPath] {
        let named = Set((paths ?? []).map(\.resolved))
        return sources.filter { named.contains($0) }
    }
    var mode = request.mode
    var cut: [DiskPath]?
    if mode == .copy {
        let moved = amongSources(request.cutSourcePaths)
        if !sources.isEmpty && moved.count == sources.count {
            mode = .cut
        } else if !moved.isEmpty {
            cut = moved
        }
    }
    let renamed = amongSources(request.renamedIfSharedSourcePaths)
    return CopyPasteAnalysisRequest(
        mode: mode, sourcePaths: sources, destinationDirectoryPath: request.destinationDirectoryPath.resolved,
        cutSourcePaths: cut, renamedIfSharedSourcePaths: renamed.isEmpty ? nil : renamed)
}

/// The review of a paste: each item and what is in its way, and the issues that refuse it. Reads the disk on the
/// calling thread; `signal` stops it with a `StopError`.
public func buildCopyPasteAnalysisReport(
    analysisId: String, request: CopyPasteAnalysisRequest, fileSystem: some AnalysisFileSystem,
    signal: StopSignal? = nil
) throws -> CopyPasteAnalysisReport {
    var request = request
    request.sourcePaths = withoutPickedAppleDoubleFiles(request.sourcePaths, fileSystem)
    return try ReportBuilder(request: request, fileSystem: fileSystem, signal: signal).build(analysisId: analysisId)
}

/// The picked items without the AppleDouble files of other picked items: on FAT, exFAT and SMB disks "._name" beside
/// "name" holds "name"'s attributes, and with hidden files shown both can be picked (Select All). "name" carries them
/// along; "._name" moved as an item of its own, before "name", would take them away from it. As for the items in a
/// pasted folder (`withoutAppleDoubleFiles`). Only a name that starts with "._" is looked at on disk.
func withoutPickedAppleDoubleFiles(_ sourcePaths: [DiskPath], _ fileSystem: some AnalysisFileSystem) -> [DiskPath] {
    let picked = Set(sourcePaths)
    return sourcePaths.filter { path in
        let folder = path.parent
        let isCompanion = CopyPasteNames.isAppleDoubleCompanionName(path.name) { sibling in
            picked.contains(folder.appending(sibling))
        }
        return !(isCompanion && fileSystem.isAppleDouble(path))
    }
}

/// Reads one item again from disk, as the review would read it now: used when the item changed after the review
/// (a file saved as a package, a package saved anew) and the person chose to go on, so what is pasted is what is
/// there, not what was there. Throws when the item now holds two names the destination can't tell apart.
public func analyzeItemAgain(
    id: String, sourcePath: DiskPath, destinationPath: DiskPath, fileSystem: some AnalysisFileSystem,
    caseSensitive: Bool,
    signal: StopSignal? = nil
) throws -> CopyPasteAnalysisNode {
    let walker = NodeWalker(
        fileSystem: fileSystem, cache: DestinationScanCache(caseSensitive: caseSensitive), signal: signal)
    let node = try walker.analyzeNode(id: id, sourcePath: sourcePath, destinationPath: destinationPath)
    if let collision = walker.cache.nameCollisions.first {
        throw OperationError(
            "\u{201C}\(collision.sourcePath.name)\u{201D} and \u{201C}\(collision.otherSourcePath.name)\u{201D} would both end up as one item, because the destination doesn\u{2019}t tell upper and lower case apart."
        )
    }
    return node
}

/// What kind of clash an item has with what is at its destination. Two folders can be merged, unless either is a
/// package (an app, a Keynote document): those are replaced or kept beside each other whole, like files, since
/// mixing two versions breaks them.
public func classifyConflict(
    _ fileSystem: some AnalysisFileSystem, source: (path: DiskPath, kind: CopyPasteNodeKind),
    destination: (path: DiskPath, kind: CopyPasteNodeKind)
) -> ConflictClass? {
    if destination.kind == .missing {
        return nil
    }
    if source.kind == .directory && destination.kind == .directory {
        let packaged = isPackageFolder(fileSystem, source.path) || isPackageFolder(fileSystem, destination.path)
        return packaged ? .fileConflict : .directoryConflict
    }
    if source.kind != .directory && destination.kind == source.kind {
        return .fileConflict
    }
    return .typeMismatch
}

// MARK: The report

private struct ReportBuilder<FileSystem: AnalysisFileSystem> {
    let request: CopyPasteAnalysisRequest
    let fileSystem: FileSystem
    let signal: StopSignal?

    func build(analysisId: String) throws -> CopyPasteAnalysisReport {
        var issues: [CopyPasteAnalysisIssue] = []
        var nodes: [CopyPasteAnalysisNode] = []
        let destinationDirectory = request.destinationDirectoryPath
        // A symlink to a folder is pasted into as that folder.
        let destinationFingerprint = captureFolderFingerprint(fileSystem, destinationDirectory)
        // Asked once per analysis: everything pasted lands on the destination folder's volume.
        let caseSensitive =
            destinationFingerprint.kind == .directory
            ? detectCaseSensitivity(fileSystem, in: destinationDirectory) : false
        let pathKey = { (path: DiskPath) in NameKeys.exactDestinationKey(path.string, caseSensitive: caseSensitive) }
        let nameKey = { (name: String) in NameKeys.exactDestinationKey(name, caseSensitive: caseSensitive) }
        let walker = NodeWalker(
            fileSystem: fileSystem, cache: DestinationScanCache(caseSensitive: caseSensitive), signal: signal)
        // APFS is case- and normalization-insensitive by default, so "report.pdf" from one folder and
        // "Report.pdf" from another land on the same entry.
        var claimedDestinationNames: [NameKeys.Exact: DiskPath] = [:]
        // The same, as whole destination paths, for picking free names.
        var plannedDestinationKeys = Set<NameKeys.Exact>()

        if !destinationFingerprint.exists {
            issues.append(
                CopyPasteAnalysisIssue(
                    code: .destinationMissing, message: "Destination does not exist.", sourcePath: nil,
                    destinationPath: destinationDirectory))
        } else if destinationFingerprint.kind != .directory {
            issues.append(
                CopyPasteAnalysisIssue(
                    code: .destinationNotDirectory, message: "Destination must be an existing directory.",
                    sourcePath: nil, destinationPath: destinationDirectory))
        }

        // The destination folder may be reached through another path (a symlinked folder or a different letter
        // case), so "same folder" compares identities, not just strings.
        var sameDirectoryCache: [DiskPath: Bool] = [:]
        func isDestinationDirectory(_ directoryPath: DiskPath) -> Bool {
            if directoryPath == destinationDirectory {
                return true
            }
            if let cached = sameDirectoryCache[directoryPath] {
                return cached
            }
            let same = isSameExistingItem(captureFolderFingerprint(fileSystem, directoryPath), destinationFingerprint)
            sameDirectoryCache[directoryPath] = same
            return same
        }

        // The destination folder and each folder holding it, by identity, found once: a folder pasted into any
        // of them would be pasted into itself. Paths alone miss one reached by another spelling: the real path
        // of a folder in Home can still start with the firmlinked "/System/Volumes/Data", and the copied
        // folder's with "/Users".
        var destinationHolderIds: Set<String>?
        func holdsDestination(_ source: NodeFingerprint, _ destinationRealPath: DiskPath) -> Bool {
            guard let dev = source.dev, let ino = source.ino else { return false }
            let ids = destinationHolderIds ?? folderIdsHolding(fileSystem, destinationRealPath)
            destinationHolderIds = ids
            return ids.contains("\(dev):\(ino)")
        }

        let modes = CopyPasteItemModes(request)

        // Items that keep their own name claim it first, so a " copy" name picked for an item copied into its
        // own folder, or for an item renamed because another item of the paste has its name, never takes it,
        // whatever order the items come in.
        var keptNameOwners: [NameKeys.Exact: [DiskPath]] = [:]
        for sourcePath in request.sourcePaths where !modes.isRenamedIfShared(sourcePath) {
            let pastingIntoSourceFolder = isDestinationDirectory(sourcePath.parent)
            if modes.mode(of: sourcePath) == .copy && pastingIntoSourceFolder { continue }
            let destinationPath = destinationDirectory.appending(sourcePath.name)
            plannedDestinationKeys.insert(pathKey(destinationPath))
            keptNameOwners[nameKey(destinationPath.name), default: []].append(sourcePath)
        }
        /// Whether an item other than `sourcePath` keeps the name `nameKey` in this paste.
        func nameKeptByAnother(_ nameKey: NameKeys.Exact, _ sourcePath: DiskPath) -> Bool {
            (keptNameOwners[nameKey] ?? []).contains { $0 != sourcePath }
        }

        for (index, sourcePath) in request.sourcePaths.enumerated() {
            try signal?.throwIfStopped()
            let sourceFingerprint = captureFingerprint(fileSystem, sourcePath)
            let itemMode = modes.mode(of: sourcePath)
            var destinationPath = destinationDirectory.appending(sourcePath.name)
            let pastingIntoSourceFolder = isDestinationDirectory(sourcePath.parent)

            if itemMode == .copy && pastingIntoSourceFolder {
                // Duplicating "a.txt" and "a copy.txt" together gives "a copy 2.txt" and "a copy 3.txt": a name
                // an earlier item took is skipped, like Finder.
                let isDirectory = sourceFingerprint.kind == .directory
                destinationPath = try resolveDuplicateName(
                    sourcePath.name, in: destinationDirectory, fileSystem,
                    reserved: plannedDestinationKeys,
                    options: .init(
                        isDirectory: isDirectory, isPackage: isDirectory && isPackageFolder(fileSystem, sourcePath),
                        caseSensitive: caseSensitive))
            }

            if !sourceFingerprint.exists || sourceFingerprint.kind == .missing {
                issues.append(
                    CopyPasteAnalysisIssue(
                        code: .sourceMissing, message: "Source does not exist: \(sourcePath)", sourcePath: sourcePath,
                        destinationPath: destinationPath))
                continue
            }

            if sourcePath == destinationPath || (itemMode == .cut && pastingIntoSourceFolder)
                || isSameExistingItem(sourceFingerprint, captureFingerprint(fileSystem, destinationPath))
            {
                issues.append(
                    CopyPasteAnalysisIssue(
                        code: .samePath, message: "Cannot paste \(sourcePath) onto itself.", sourcePath: sourcePath,
                        destinationPath: destinationPath))
                continue
            }

            if destinationFingerprint.exists && destinationFingerprint.kind == .directory
                && sourceFingerprint.kind == .directory
            {
                do {
                    let sourceRealPath = try fileSystem.realpath(sourcePath)
                    let destinationRealPath = try fileSystem.realpath(destinationDirectory)
                    if destinationRealPath.isAtOrInside(sourceRealPath)
                        || holdsDestination(sourceFingerprint, destinationRealPath)
                    {
                        issues.append(
                            CopyPasteAnalysisIssue(
                                code: .parentIntoChild, message: "Cannot paste \(sourcePath) into its own descendant.",
                                sourcePath: sourcePath, destinationPath: destinationPath))
                        continue
                    }
                } catch {
                    issues.append(
                        CopyPasteAnalysisIssue(
                            code: .sourceMissing, message: "Source does not exist: \(sourcePath)",
                            sourcePath: sourcePath, destinationPath: destinationPath))
                    continue
                }
            }

            var destinationNameKey = nameKey(destinationPath.name)
            // Two items of one name the person chose to keep both of: the one marked takes a name of its own, as
            // Keep Both names one, free here and among what this paste puts here.
            if modes.isRenamedIfShared(sourcePath) && !(itemMode == .copy && pastingIntoSourceFolder)
                && (claimedDestinationNames[destinationNameKey] != nil
                    || nameKeptByAnother(destinationNameKey, sourcePath))
            {
                let isDirectory = sourceFingerprint.kind == .directory
                destinationPath = try resolveDuplicateName(
                    sourcePath.name, in: destinationDirectory, fileSystem,
                    reserved: plannedDestinationKeys,
                    options: .init(
                        isDirectory: isDirectory, isPackage: isDirectory && isPackageFolder(fileSystem, sourcePath),
                        caseSensitive: caseSensitive))
                destinationNameKey = nameKey(destinationPath.name)
            }
            if let claimingSourcePath = claimedDestinationNames[destinationNameKey] {
                issues.append(
                    CopyPasteAnalysisIssue(
                        code: .duplicateDestinationName,
                        message:
                            "\(sourcePath) and \(claimingSourcePath) would both end up as \(destinationPath.name).",
                        sourcePath: sourcePath, destinationPath: destinationPath, otherSourcePath: claimingSourcePath))
                continue
            }
            claimedDestinationNames[destinationNameKey] = sourcePath
            plannedDestinationKeys.insert(pathKey(destinationPath))

            // A folder moved on its own disk is renamed whole when its name is free: reading all that is inside
            // it (a project with its node_modules) would only take time. Not a lone app in quarantine: a rename
            // leaves it translocated, so it is copied and its original removed (see movesAppByCopy).
            let renameIfFree =
                itemMode == .cut && sourceFingerprint.dev != nil
                && sourceFingerprint.dev == destinationFingerprint.dev
                && !(request.sourcePaths.count == 1 && hasAppExtension(sourcePath)
                    && fileSystem.isQuarantined(sourcePath))
            var node = try walker.analyzeNode(
                id: "item-\(index + 1)", sourcePath: sourcePath, destinationPath: destinationPath,
                renameIfFree: renameIfFree)
            if modes.isMixed {
                node.mode = itemMode
            }
            // A disk mounted inside a folder being moved: a move that copies the folder would copy that disk's
            // items too, then remove them from it. Refused before anything is written.
            let mountPoint =
                itemMode == .cut
                ? findMountPointMovedByCopy(
                    node, toAnotherDisk: node.sourceFingerprint.dev != destinationFingerprint.dev) : nil
            if let mountPoint {
                issues.append(
                    CopyPasteAnalysisIssue(
                        code: .sourceUnreadable,
                        message:
                            "\u{201C}\(sourcePath.name)\u{201D} can\u{2019}t be moved because a disk is mounted inside it (\u{201C}\(mountPoint.name)\u{201D}).",
                        sourcePath: sourcePath, destinationPath: destinationPath))
                continue
            }
            nodes.append(node)
        }

        for collision in walker.cache.nameCollisions {
            issues.append(
                CopyPasteAnalysisIssue(
                    code: .duplicateDestinationName,
                    message:
                        "\(collision.sourcePath) and \(collision.otherSourcePath) would both end up as \(collision.destinationPath.name), because the destination doesn\u{2019}t tell upper and lower case apart.",
                    sourcePath: collision.sourcePath, destinationPath: collision.destinationPath,
                    otherSourcePath: collision.otherSourcePath))
        }

        // Replacing an item that is, or holds, any item of this paste would destroy that item too. Items inside
        // merged folders are checked as well: a Replace offered there would only be refused when the paste
        // reaches it. `holderDev` is the disk of the folder the item would be replaced in: the destination folder,
        // or the merged folder it is in.
        let pasted = PastedItems(realPaths: realItemPaths(fileSystem, nodes.map(\.sourcePath)))
        func annotate(_ node: inout CopyPasteAnalysisNode, holderDev: Int64?) {
            node.replaceBlockedReason = findReplaceBlockedReason(node, fileSystem, pasted, holderDev: holderDev)
            if node.conflictClass == .directoryConflict {
                for index in node.children.indices {
                    annotate(&node.children[index], holderDev: node.destinationFingerprint.dev)
                }
            }
        }
        for index in nodes.indices {
            annotate(&nodes[index], holderDev: destinationFingerprint.dev)
        }

        try annotateKeepBothNames(&nodes, fileSystem, caseSensitive: caseSensitive, signal: signal)
        // Replace if Newer compares dates only where every disk involved keeps them so they can be.
        let fileSystems = ([destinationDirectory] + request.sourcePaths).map { fileSystem.fileSystemType($0) }
        return CopyPasteAnalysisReport(
            analysisId: analysisId, mode: request.mode, sourcePaths: request.sourcePaths,
            destinationDirectoryPath: destinationDirectory, nodes: nodes, issues: issues,
            summary: summarizeAnalysis(nodes), destinationCaseSensitive: caseSensitive,
            newerToleranceMs: CopyPasteChoices.newerToleranceMs(fileSystems: fileSystems),
            cutSourcePaths: modes.isMixed ? request.cutSourcePaths : nil, destinationDev: destinationFingerprint.dev)
    }
}

// MARK: Reading the items

/// Folders at the destination read once per analysis, and what the walk found that the destination can't hold.
final class DestinationScanCache {
    struct NameCollision {
        var sourcePath: DiskPath
        var otherSourcePath: DiskPath
        var destinationPath: DiskPath
    }

    let caseSensitive: Bool
    /// Item counts of existing folders (nil when unreadable).
    var counts: [DiskPath: Int?] = [:]
    /// Sorted folder listings, so each existing folder is read once per analysis.
    var entries: [DiskPath: [String]] = [:]
    /// Items inside pasted folders whose names the destination can't tell apart.
    var nameCollisions: [NameCollision] = []

    init(caseSensitive: Bool) {
        self.caseSensitive = caseSensitive
    }

    /// How names are compared on the destination volume (see `NameKeys.destinationPathKey`).
    func pathKey(_ path: DiskPath) -> NameKeys.Exact {
        NameKeys.exactDestinationKey(path.string, caseSensitive: caseSensitive)
    }

    func nameKey(_ name: String) -> NameKeys.Exact {
        NameKeys.exactDestinationKey(name, caseSensitive: caseSensitive)
    }
}

private struct NodeWalker<FileSystem: AnalysisFileSystem> {
    let fileSystem: FileSystem
    let cache: DestinationScanCache
    let signal: StopSignal?

    /// `insideWholePackage`: inside a package that replaces or sits beside another, everything in it is written
    /// anew, so nothing at the destination is looked at. `renameIfFree`: a folder that, with nothing at its
    /// destination, is renamed there, so it isn't read inside.
    func analyzeNode(
        id: String, sourcePath: DiskPath, destinationPath: DiskPath, insideWholePackage: Bool = false,
        renameIfFree: Bool = false
    ) throws -> CopyPasteAnalysisNode {
        try signal?.throwIfStopped()
        let sourceFingerprint = captureFingerprint(fileSystem, sourcePath)
        let destinationFingerprint =
            insideWholePackage ? NodeFingerprint.missing : captureFingerprint(fileSystem, destinationPath)
        let sourceKind = sourceFingerprint.kind
        let destinationKind = destinationFingerprint.kind
        let conflictClass = classifyConflict(
            fileSystem, source: (sourcePath, sourceKind), destination: (destinationPath, destinationKind))
        let wholePackage =
            insideWholePackage
            || (sourceKind == .directory && conflictClass != nil && conflictClass != .directoryConflict)
        let renameOnly = renameIfFree && sourceKind == .directory && conflictClass == nil
        var children: [CopyPasteAnalysisNode] = []
        var totalNodeCount = 1
        var conflictNodeCount = conflictClass == nil ? 0 : 1
        var unreadableReason: String?

        if sourceKind == .directory && !renameOnly {
            var sourceChildren: [String] = []
            do {
                let names = try fileSystem.readdir(sourcePath)
                sourceChildren = withoutAppleDoubleFiles(sourcePath, sortedJS(names))
            } catch {
                // One folder that can't be read (no permission, say) fails on its own when the paste runs; it
                // must not stop everything else from being pasted.
                unreadableReason = describeCopyPasteError(error)
            }
            // A folder from a disk that tells "A.txt" from "a.txt" may hold both; on a destination that doesn't,
            // they would land on one name and one would replace the other.
            var claimedChildNames: [NameKeys.Exact: String] = [:]
            for childName in sourceChildren {
                try signal?.throwIfStopped()
                let childSourcePath = sourcePath.appending(childName)
                let childDestinationPath = destinationPath.appending(childName)
                // Merging into a folder that has its own view settings (.DS_Store): they are kept, and the pasted
                // folder's are left out rather than asked about as a clash.
                if conflictClass == .directoryConflict && !wholePackage
                    && CopyPasteNames.isFolderViewFile(childName)
                    && captureFingerprint(fileSystem, childDestinationPath).exists
                {
                    continue
                }
                let childKey = cache.nameKey(childName)
                if let claimedBy = claimedChildNames[childKey] {
                    cache.nameCollisions.append(
                        .init(
                            sourcePath: childSourcePath, otherSourcePath: sourcePath.appending(claimedBy),
                            destinationPath: childDestinationPath))
                } else {
                    claimedChildNames[childKey] = childName
                }
                let childNode = try analyzeNode(
                    id: "\(id)/\(childName)", sourcePath: childSourcePath, destinationPath: childDestinationPath,
                    insideWholePackage: wholePackage)
                children.append(childNode)
                totalNodeCount += childNode.totalNodeCount
                conflictNodeCount += childNode.conflictNodeCount
            }
        }

        var destinationTotalNodeCount: Int?
        var destinationOnly: CopyPasteDestinationOnlySummary?
        // An existing folder in the way: what only it holds is kept by Merge and lost by Replace.
        if conflictClass != nil && destinationKind == .directory {
            destinationTotalNodeCount = try countDirectoryItems(destinationPath, dev: destinationFingerprint.dev)
            // A package is replaced as one item: what is inside it isn't anyone's to list.
            destinationOnly =
                conflictClass == .fileConflict
                ? nil
                : try summarizeDestinationOnly(
                    destinationPath, dev: destinationFingerprint.dev,
                    sourceChildren: conflictClass == .directoryConflict ? children : [])
        }

        return CopyPasteAnalysisNode(
            id: id, sourcePath: sourcePath, destinationPath: destinationPath, sourceKind: sourceKind,
            destinationKind: destinationKind, conflictClass: conflictClass, sourceFingerprint: sourceFingerprint,
            destinationFingerprint: destinationFingerprint, children: children,
            issueCode: unreadableReason == nil ? nil : .sourceUnreadable, issueMessage: unreadableReason,
            totalNodeCount: totalNodeCount, conflictNodeCount: conflictNodeCount,
            destinationTotalNodeCount: destinationTotalNodeCount, keepBothDestinationPath: nil,
            destinationOnly: destinationOnly, replaceBlockedReason: nil, renameOnly: renameOnly)
    }

    /// A folder's items without the AppleDouble files kept beside them on FAT, exFAT and SMB disks: the copy of
    /// "name" carries its attributes, and "._name" copied as a file of its own would only be clutter (and counted
    /// as an item). On APFS a "._name" file is an item like any other (its contents go nowhere else), so it is
    /// kept (see `isAppleDouble`).
    private func withoutAppleDoubleFiles(_ folderPath: DiskPath, _ names: [String]) -> [String] {
        let siblings = Set(names.map(NameKeys.Exact.init))
        return names.filter { name in
            !(CopyPasteNames.isAppleDoubleCompanionName(name, hasSibling: { siblings.contains(NameKeys.Exact($0)) })
                && fileSystem.isAppleDouble(folderPath.appending(name)))
        }
    }

    private static var destinationOnlySampleLimit: Int { 5 }

    private func summarizeDestinationOnly(
        _ destinationPath: DiskPath, dev: Int64?, sourceChildren: [CopyPasteAnalysisNode]
    ) throws -> CopyPasteDestinationOnlySummary? {
        var summary = CopyPasteDestinationOnlySummary(count: 0, samplePaths: [])
        let complete = try collectDestinationOnly(
            destinationPath, dev: dev, sourceChildren, prefix: "", into: &summary)
        return complete ? summary : nil
    }

    /// Walks the existing folder next to the pasted one (`dev` is the disk it is on). Entries with no pasted
    /// counterpart (or a pasted file standing in for a folder) exist only at the destination; folders present on
    /// both sides are compared recursively. Returns false when unreadable.
    private func collectDestinationOnly(
        _ destinationPath: DiskPath, dev: Int64?, _ sourceChildren: [CopyPasteAnalysisNode], prefix: String,
        into summary: inout CopyPasteDestinationOnlySummary
    ) throws -> Bool {
        let entries: [String]
        do {
            entries = try readDestinationEntries(destinationPath)
        } catch {
            return false
        }
        var sourceByName: [NameKeys.Exact: CopyPasteAnalysisNode] = [:]
        for child in sourceChildren {
            sourceByName[cache.nameKey(child.sourcePath.name)] = child
        }
        let limit = Self.destinationOnlySampleLimit
        for entry in entries {
            try signal?.throwIfStopped()
            if CopyPasteNames.isFolderViewFile(entry) {
                continue
            }
            let entryPath = destinationPath.appending(entry)
            let counterpart = sourceByName[cache.nameKey(entry)]
            if let counterpart, counterpart.sourceKind == .directory && counterpart.destinationKind == .directory {
                // A package on both sides is one item, kept or replaced whole: nothing inside it is only there.
                if counterpart.conflictClass == .fileConflict { continue }
                // Nested folders are analyzed first; reuse their summary instead of walking again.
                if let nested = counterpart.destinationOnly {
                    summary.count += nested.count
                    for samplePath in nested.samplePaths where summary.samplePaths.count < limit {
                        summary.samplePaths.append("\(prefix)\(entry)/\(samplePath)")
                    }
                    continue
                }
                if !(try collectDestinationOnly(
                    entryPath, dev: counterpart.destinationFingerprint.dev, counterpart.children,
                    prefix: "\(prefix)\(entry)/", into: &summary))
                {
                    return false
                }
                continue
            }
            if let counterpart, counterpart.destinationKind != .directory {
                continue
            }
            summary.count += 1
            if summary.samplePaths.count < limit {
                summary.samplePaths.append("\(prefix)\(entry)")
            }
            do {
                let stats = try fileSystem.lstat(entryPath)
                if stats.isDirectory && !isMountPoint(dev: stats.dev, holderDev: dev) {
                    guard let nestedCount = try countDirectoryItems(entryPath, dev: stats.dev) else {
                        return false
                    }
                    summary.count += nestedCount
                }
            } catch let error as StopError {
                throw error
            } catch {
                return false
            }
        }
        return true
    }

    private func readDestinationEntries(_ directoryPath: DiskPath) throws -> [String] {
        if let cached = cache.entries[directoryPath] {
            return cached
        }
        let names = try fileSystem.readdir(directoryPath)
        let entries = sortedJS(names)
        cache.entries[directoryPath] = entries
        return entries
    }

    /// Every item an existing folder holds, nested ones included, without Finder's ".DS_Store"; nil when any of
    /// it can't be read. `dev` is the disk the folder is on: a folder inside that another disk is mounted on counts
    /// as one item and is not gone into, as what is on that disk is not the folder's (a Replace sends the folder to
    /// the Trash with the disk still mounted in it, and never deletes it for good while it is).
    func countDirectoryItems(_ directoryPath: DiskPath, dev: Int64?) throws -> Int? {
        if let cached = cache.counts[directoryPath] {
            return cached
        }
        do {
            try signal?.throwIfStopped()
            let entries = try readDestinationEntries(directoryPath).filter { !CopyPasteNames.isFolderViewFile($0) }
            var count = entries.count
            for entry in entries {
                try signal?.throwIfStopped()
                let entryPath = directoryPath.appending(entry)
                let stats = try fileSystem.lstat(entryPath)
                if stats.isDirectory && !isMountPoint(dev: stats.dev, holderDev: dev) {
                    guard let nestedCount = try countDirectoryItems(entryPath, dev: stats.dev) else {
                        cache.counts[directoryPath] = .some(nil)
                        return nil
                    }
                    count += nestedCount
                }
            }
            cache.counts[directoryPath] = count
            return count
        } catch let error as StopError {
            throw error
        } catch {
            cache.counts[directoryPath] = .some(nil)
            return nil
        }
    }
}

/// Names in the order of their UTF-16 code units: the same order on every Mac, whatever its language.
func sortedJS(_ names: [String]) -> [String] {
    names.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
}

// MARK: Annotations

/// The names "Keep Both" would use, reserved across the items of each folder the same way the paste itself will
/// pick them.
private func annotateKeepBothNames(
    _ nodes: inout [CopyPasteAnalysisNode], _ fileSystem: some AnalysisFileSystem, caseSensitive: Bool,
    signal: StopSignal?
) throws {
    var reservedPaths = Set(
        nodes.map { NameKeys.exactDestinationKey($0.destinationPath.string, caseSensitive: caseSensitive) })
    for index in nodes.indices {
        try signal?.throwIfStopped()
        if nodes[index].conflictClass != nil {
            let node = nodes[index]
            let isDirectory = node.sourceKind == .directory
            let keepBoth = try resolveDuplicateName(
                node.sourcePath.name, in: node.destinationPath.parent, fileSystem,
                reserved: reservedPaths,
                options: .init(
                    isDirectory: isDirectory, isPackage: isDirectory && isPackageFolder(fileSystem, node.sourcePath),
                    caseSensitive: caseSensitive))
            nodes[index].keepBothDestinationPath = keepBoth
            reservedPaths.insert(NameKeys.exactDestinationKey(keepBoth.string, caseSensitive: caseSensitive))
        }
        if nodes[index].conflictClass == .directoryConflict {
            try annotateKeepBothNames(&nodes[index].children, fileSystem, caseSensitive: caseSensitive, signal: signal)
        }
    }
}

/// Replacing an item that is, or contains, the item being pasted would destroy the source; so would replacing a
/// folder that holds another item of the same paste. A folder a disk is mounted on (it is on another disk than
/// `holderDev`, the disk of the folder it is in) is never replaced: what would go is that whole disk.
private func findReplaceBlockedReason(
    _ node: CopyPasteAnalysisNode, _ fileSystem: some AnalysisFileSystem, _ pasted: PastedItems, holderDev: Int64?
) -> String? {
    if node.conflictClass == nil {
        return nil
    }
    let relation = findSourceRelation(
        fileSystem, sourcePath: node.sourcePath, destinationPath: node.destinationPath,
        destination: node.destinationFingerprint)
    if relation == .same {
        return "It is the item being copied or moved."
    }
    if relation == .contains {
        return "It contains the item being copied or moved."
    }
    if node.destinationKind == .directory && holdsAnyOf(fileSystem, node.destinationPath, pasted) {
        return "It contains another item being copied or moved."
    }
    // Pasting "/x/a.txt" over "/d/a.txt" while "/d/a.txt" is pasted too (search results), told by identity as
    // the paste itself tells it, so another spelling of its path counts.
    if isAnyOf(fileSystem, node.destinationPath, pasted) {
        return "It is another item being copied or moved."
    }
    if isMountPoint(node.destinationFingerprint, holderDev: holderDev) {
        return "It is a disk mounted here."
    }
    return nil
}

/// A folder inside `node` that is on another disk than the folder holding it (a disk mounted there), when a move
/// would copy it rather than rename it along with its folder: always on the way to another disk, and on the same
/// disk inside folders merged into others, whose items are moved one by one (each folder that isn't merged is
/// renamed whole).
private func findMountPointMovedByCopy(_ node: CopyPasteAnalysisNode, toAnotherDisk: Bool) -> DiskPath? {
    if !toAnotherDisk && node.conflictClass != .directoryConflict {
        return nil
    }
    for child in node.children {
        if child.sourceKind == .directory, let childDev = child.sourceFingerprint.dev,
            let dev = node.sourceFingerprint.dev, childDev != dev
        {
            return child.sourcePath
        }
        if let found = findMountPointMovedByCopy(child, toAnotherDisk: toAnotherDisk) {
            return found
        }
    }
    return nil
}

/// The identities ("dev:ino") of the folder at `realPath` and of every folder holding it. A real path has no
/// symlinks left in it, so its ancestors are the folders that really hold it (as findSourceRelation walks them).
private func folderIdsHolding(_ fileSystem: some AnalysisFileSystem, _ realPath: DiskPath) -> Set<String> {
    var ids = Set<String>()
    var folder = realPath
    while true {
        let fingerprint = captureFingerprint(fileSystem, folder)
        if let dev = fingerprint.dev, let ino = fingerprint.ino {
            ids.insert("\(dev):\(ino)")
        }
        let parent = folder.parent
        if parent == folder {
            return ids
        }
        folder = parent
    }
}

/// The counts of the whole review, walked with a list rather than by recursion.
private func summarizeAnalysis(_ nodes: [CopyPasteAnalysisNode]) -> CopyPasteAnalysisSummary {
    var summary = CopyPasteAnalysisSummary(
        topLevelItemCount: nodes.count, totalNodeCount: 0, totalBytes: 0, fileConflictCount: 0,
        directoryConflictCount: 0, mismatchConflictCount: 0)
    // What a folder renamed whole holds wasn't read: the size of the whole isn't known.
    var bytesKnown = true
    var totalBytes: Int64 = 0
    var stack: [CopyPasteAnalysisNode] = nodes
    while let node = stack.popLast() {
        summary.totalNodeCount += 1
        bytesKnown = bytesKnown && !node.renameOnly
        if let size = node.sourceFingerprint.size {
            totalBytes += size
        }
        switch node.conflictClass {
        case .fileConflict: summary.fileConflictCount += 1
        case .directoryConflict: summary.directoryConflictCount += 1
        case .typeMismatch: summary.mismatchConflictCount += 1
        case nil: break
        }
        stack.append(contentsOf: node.children)
    }
    summary.totalBytes = bytesKnown ? totalBytes : nil
    return summary
}
