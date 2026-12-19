import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// What a write made, named as its disk holds it: what reads the write's results (the selection it leaves, Undo) then
/// finds each item by the spelling its row has. APFS keeps a name as it was made. The disk is asked for the rest: Mac OS
/// Extended (HFS+) decomposes accents by a table of its own, older than Unicode's (it keeps U+1B06 whole, so the
/// spelling Unicode gives can be another item's name), and exFAT and FAT32 hold each item by the spelling it was first
/// made or looked up by since the disk was mounted. A name with nothing beyond ASCII has one spelling and is never
/// looked at, and the disk's kind is read once for each folder a write makes something in. Any other disk is taken at
/// its word.
struct MadeNames: Sendable {
    enum Rule: Sendable {
        case asMade, asked
    }

    private var rules: [DiskPath: Rule] = [:]
    /// What the disk names the item at a path (`getattrlist`), nil when it can't say; tests give their own.
    private let nameOnDisk: @Sendable (DiskPath) -> String?

    init(nameOnDisk: @escaping @Sendable (DiskPath) -> String? = { DiskPath.nameOnDisk($0) }) {
        self.nameOnDisk = nameOnDisk
    }

    /// `path` with its name as its disk holds it; `path` itself when the disk keeps it as made, or can't say.
    mutating func held(_ path: DiskPath, _ fileSystem: some AnalysisFileSystem) -> DiskPath {
        guard Self.mayBeRespelled(path) else { return path }
        let folder = path.parent
        let rule = rules[folder] ?? Self.rule(fileSystem.fileSystemType(folder))
        rules[folder] = rule
        return spelled(path, rule)
    }

    /// Whether the disk `folder` is on keeps names as made (APFS), its kind read once for each folder.
    mutating func keepsAsMade(_ folder: DiskPath, _ fileSystem: some AnalysisFileSystem) -> Bool {
        let rule = rules[folder] ?? Self.rule(fileSystem.fileSystemType(folder))
        rules[folder] = rule
        return rule == .asMade
    }

    /// Whether `path`'s name has more than one spelling: one with nothing beyond ASCII never is looked at.
    static func mayBeRespelled(_ path: DiskPath) -> Bool { path.name.utf8.contains(where: { $0 >= 0x80 }) }

    /// `path` as its disk names it under its folder's `rule`.
    func spelled(_ path: DiskPath, _ rule: Rule) -> DiskPath {
        switch rule {
        case .asMade:
            return path
        case .asked:
            // Taken only when it is another spelling of the same name.
            let name = path.name
            guard let onDisk = nameOnDisk(path), onDisk == name else { return path }
            return path.parent.appending(onDisk)
        }
    }

    /// The paths of what one write made, each named as its disk holds it, a folder's own spelling taken into the paths
    /// of what is inside it (a folder renamed in the same batch as its items). Nil stays nil.
    mutating func held(_ paths: [DiskPath?], _ fileSystem: some AnalysisFileSystem) -> [DiskPath?] {
        Self.held(paths) { held($0, fileSystem) }
    }

    /// `held(_:_:)` of each path, by `one`.
    static func held(_ paths: [DiskPath?], one: (DiskPath) -> DiskPath) -> [DiskPath?] {
        var named = paths
        // Each path that comes out otherwise than it was made, by the path as made: the nearest of them above an item
        // gives it the spelling of every folder above it.
        var respelled: [DiskPath: DiskPath] = [:]
        let slash = UInt8(ascii: "/")
        let depths = paths.map { $0.map { $0.string.utf8.count { $0 == slash } } ?? 0 }
        for index in paths.indices.sorted(by: { depths[$0] < depths[$1] }) {
            guard let made = paths[index] else { continue }
            var path = made
            if !respelled.isEmpty {
                var above = made.parent
                while above != above.parent, respelled[above] == nil { above = above.parent }
                if let folder = respelled[above] {
                    let rest = made.string.utf8.dropFirst(above.string.utf8.count)
                    path = DiskPath(folder.string + String(decoding: rest, as: UTF8.self))
                }
            }
            let onDisk = one(path)
            if onDisk != made { respelled[made] = onDisk }
            named[index] = onDisk
        }
        return named
    }

    /// One path made by a write of a single item.
    static func held(_ path: DiskPath, _ fileSystem: some AnalysisFileSystem) -> DiskPath {
        var names = MadeNames()
        return names.held(path, fileSystem)
    }

    static func rule(_ type: String?) -> Rule {
        switch type {
        case "hfs", "msdos", "exfat": .asked
        default: .asMade
        }
    }
}

/// One `MadeNames` for the steps of a run that names what it made item by item, from several threads: each folder's
/// disk is looked at once for the whole run. No lock is held while a disk is asked but the one of the folder being
/// looked at, so a slow disk holds up only the steps that name something in that folder, which need its answer.
final class RunMadeNames: @unchecked Sendable {
    /// A folder's rule, asked of its disk under the folder's own lock.
    private final class Folder: @unchecked Sendable {
        let lock = NSLock()
        var rule: MadeNames.Rule?
    }

    private let lock = NSLock()
    private var folders: [DiskPath: Folder] = [:]
    private let names: MadeNames

    init(nameOnDisk: @escaping @Sendable (DiskPath) -> String? = { DiskPath.nameOnDisk($0) }) {
        names = MadeNames(nameOnDisk: nameOnDisk)
    }

    func held(_ path: DiskPath, _ fileSystem: some AnalysisFileSystem) -> DiskPath {
        guard MadeNames.mayBeRespelled(path) else { return path }
        let parent = path.parent
        let folder = lock.withLock {
            if let known = folders[parent] { return known }
            let made = Folder()
            folders[parent] = made
            return made
        }
        let rule = folder.lock.withLock {
            if let rule = folder.rule { return rule }
            let rule = MadeNames.rule(fileSystem.fileSystemType(parent))
            folder.rule = rule
            return rule
        }
        return names.spelled(path, rule)
    }

    func held(_ paths: [DiskPath?], _ fileSystem: some AnalysisFileSystem) -> [DiskPath?] {
        MadeNames.held(paths) { held($0, fileSystem) }
    }
}
