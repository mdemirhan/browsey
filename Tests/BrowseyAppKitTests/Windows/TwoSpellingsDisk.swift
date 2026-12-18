// A disk that keeps two folders whose names differ only in how an accent is encoded, for the twin tests
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

/// A disk that keeps two folders whose names differ only in how an accent is encoded, as FAT and some network disks
/// can: each is a folder of its own under the name it is asked by, and `realpath` gives each as it is spelled.
final class TwoSpellingsDisk: ExplorerFileSystem, @unchecked Sendable {
    private let real = NativeFileSystem()
    private let parent: DiskPath
    /// Each folder's name on this disk, and the name of the folder of the real disk that stands behind it.
    private let folders: [(name: String, behind: String)]

    /// Names of the folders that the parent's listing leaves out, by their bytes, as a listing that has not caught up
    /// with one: the folder is there for everything else.
    var leftOut: [String] = []

    init(parent: String, folders: [(name: String, behind: String)]) {
        self.parent = DiskPath(parent)
        self.folders = folders
    }

    /// Which of the two folders `path` is at or inside, if any.
    private func folder(of path: String) -> (name: String, behind: String)? {
        folders.first { DiskPath(path).isAtOrInside(parent.appending($0.name)) }
    }

    /// The path of the real disk that stands behind `path`.
    private func behind(_ path: String) -> String {
        guard let folder = folder(of: path) else { return path }
        let own = parent.appending(folder.name).string
        let rest = path.utf8.index(path.utf8.startIndex, offsetBy: own.utf8.count)
        return parent.appending(folder.behind).string + path[rest...]
    }

    func readDirectory(_ path: DiskPath) throws -> [DirectoryRecord] {
        let path = path.string
        var records = try real.readDirectory(DiskPath(behind(path)))
        guard DiskPath(path) == parent else { return records }
        for index in records.indices {
            if let folder = folders.first(where: { DiskPath($0.behind) == DiskPath(records[index].name) }) {
                records[index].name = folder.name
            }
        }
        return records.filter { record in !leftOut.contains { DiskPath($0) == DiskPath(record.name) } }
    }

    func stat(_ path: DiskPath) throws -> FileStats { try real.stat(DiskPath(behind(path.string))) }
    func lstat(_ path: DiskPath) throws -> FileStats { try real.lstat(DiskPath(behind(path.string))) }

    func realpath(_ path: DiskPath) throws -> DiskPath {
        let path = path.string
        guard folder(of: path) != nil else { return try real.realpath(DiskPath(path)) }
        _ = try real.stat(DiskPath(behind(path)))
        return DiskPath(path)
    }
}

extension TwoSpellingsDisk {
    /// "café" twice in `parent`, its accent composed and apart, each a folder of its own holding `files`. Behind
    /// each is a folder of the real disk; with `composedOnDisk` the composed one's is the real disk's own "café", so
    /// what the app's file operations write into the composed folder lands there.
    static func twins(in parent: String, files: [String], composedOnDisk: Bool = false) -> (
        disk: TwoSpellingsDisk, composed: String, decomposed: String
    ) {
        let behind = [composedOnDisk ? "caf\u{E9}" : "behind-composed", "behind-decomposed"]
        for name in behind {
            // mkdir(2) and open(2) keep a name as given; Foundation would decompose it.
            #expect(mkdir(parent + "/" + name, 0o755) == 0)
            for file in files {
                let descriptor = open(parent + "/" + name + "/" + file, O_CREAT | O_WRONLY, 0o644)
                #expect(descriptor >= 0)
                close(descriptor)
            }
        }
        let disk = TwoSpellingsDisk(
            parent: parent, folders: [("caf\u{E9}", behind[0]), ("cafe\u{301}", behind[1])])
        return (disk, parent + "/caf\u{E9}", parent + "/cafe\u{301}")
    }
}
