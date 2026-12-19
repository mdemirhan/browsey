// A Trash of the tests' own, so that no test run can leave anything in the user's
import BrowseyFoundation
import BrowseyOperations
import BrowseyTestSupport
import Foundation

extension TrashItem {
    /// Moves an item to a folder of this test process and says where it went, as the system's Trash does (a name taken
    /// there gets a new one). Undo puts it back from there.
    static var standIn: TrashItem {
        let fileSystem = PosixFileSystem()
        return TrashItem(
            trash: { path in
                let manager = FileManager.default
                let folder = StandInTrash.folder
                try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                let name = (path.string as NSString).lastPathComponent
                var target = folder.appendingPathComponent(name)
                // Asked without following a link: one in the Trash that leads nowhere now still takes its name.
                if (try? manager.attributesOfItem(atPath: target.path)) != nil {
                    target = folder.appendingPathComponent(UUID().uuidString + " " + name)
                }
                try manager.moveItem(atPath: path.string, toPath: target.path)
                return DiskPath(target.path)
            },
            lstat: { try fileSystem.lstat($0) }, getFlags: NativeFS.getFlags,
            homePath: DiskPath(FileManager.default.homeDirectoryForCurrentUser.path))
    }
}

/// In this process's own folder of window tests, which goes when the process ends (or the next run, if it was
/// killed), not in the system's temporary folder, where one was left behind by every test process.
enum StandInTrash {
    static let folder =
        ((try? ShallowTestFolders.root())
        ?? FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("browsey-test-trash-\(getpid())"))
        .appendingPathComponent("trash/.Trash")
}
