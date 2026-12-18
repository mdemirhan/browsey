// The file a viewer shows, kept to as the disk has it: watched, followed where it is moved or renamed, and told of as
// it changes or goes, for every kind of file
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// What a viewer's file tracking asks of the viewer and tells it.
@MainActor
protocol ViewerFileTrackingHost: AnyObject {
    /// The path the file is shown by: the file itself, or a link or an alias to it; nil with nothing shown.
    var path: String? { get }
    /// Several items show together: they have no file of their own, each of their pictures read again as it changes.
    var showsSeveralItems: Bool { get }
    /// A save is under way: it writes the file itself, and the disk is looked at once it ends.
    var isSaving: Bool { get }
    /// The date of the version of the file the text shown was read or saved as.
    var knownModified: Date? { get }
    /// The file shown was moved or renamed: the path it was shown by, and the one it has now.
    var onMoved: (_ from: String, _ to: String) -> Void { get }
    /// One of the picture shown's sidecars changed, or may have.
    func sidecarMayHaveChanged()
    /// The file on disk is another version than the one shown, dated `modified`: read again, or told of over the
    /// edits.
    func fileChangedOnDisk(modified: Date?)
    /// The file went, as `how` says.
    func fileWent(_ how: ViewerController.GoneFile)
    /// The file that went is shown again where a write of this app put it.
    func fileCameBack()
    /// The file shown itself is at `new` now, its picture with it.
    func shownFileMoved(from old: String, to new: String)
    /// The link or the alias shown is at `new` now; its original stayed.
    func shownLinkMoved(to new: String)
    /// The file, still being read at its old path, is read where it is now.
    func showMovedBeforeRead(_ path: String)
    /// A save under way that writes `old` writes `new` from now on: written before the move, it is this file.
    func saveTargetMoved(from old: String, to new: String)
    /// The pictures shown beside the file (several shown together, Compare's candidate) go on where `moves` put them.
    func followPicturesBeside(_ moves: [PathMove])
    /// Several shown follow their items where `moves` put them.
    func followSeveral(_ moves: [PathMove])
    func refreshChrome()
}

/// The file a viewer shows, as the disk has it, for every kind of file: what it is (its identity, so it is known
/// wherever it is moved or renamed), where it is now, and whether it went. Its folder is watched while it shows, and
/// the disk asked off the main thread at each change; a write of this app (a rename, a move) is followed by what the
/// write says, with nothing asked of the disk. What it finds it tells the viewer (`ViewerFileTrackingHost`): another
/// version to read, a sidecar that may have changed, the file moved, gone, or back.
@MainActor
final class ViewerFileTracking {
    weak var host: ViewerFileTrackingHost?

    /// The file shown as it was read, at the path it has now and with what it is; nil until it is read.
    private(set) var file: ViewerFile?
    /// How the file shown went while it was shown: moved to the Trash, or nowhere it can be found. Nil while it is
    /// there.
    private(set) var gone: ViewerController.GoneFile?
    /// Counts what `changedOnDisk` asked of the disk: only the last answer is taken.
    private var diskChecks = 0
    private var stopWatching: (@Sendable () -> Void)?
    /// Disk checks currently running off the main thread (`changedOnDisk`), for deterministic tests.
    private(set) var diskChecksInFlight = 0
    /// The file whose folder's watch has begun (`watch`), for a test that changes the folder only once it has.
    private(set) var watchBegun: String?

    /// Watches a folder (its path, what changed in it, the watch failing, the watch begun) until the function it
    /// gives back is called.
    typealias WatchFolder = (
        String, @escaping @MainActor (String?) -> Void, @escaping @MainActor () -> Void,
        @escaping @MainActor () -> Void
    ) -> @Sendable () -> Void

    /// Watches a folder for file changes; tests inject a deterministic fake instead of real FSEvents.
    var watchFolder: WatchFolder = { path, onChange, onFail, onStart in
        FSEventsFolderWatcher.watchFolder(path: path, onChange: onChange, onFail: onFail, onStart: onStart)
    }

    isolated deinit {
        stopWatching?()
    }

    /// `file`, read, is the file shown from now on, read again in place of the one before.
    func took(_ file: ViewerFile) {
        self.file = file
    }

    /// Nothing is known of the next file until it is read.
    func forgetFile() {
        file = nil
    }

    /// What is read, saved and watched: the file shown, or the original of a symbolic link or an alias shown.
    var filePath: String? { file?.path ?? host?.path }

    /// The file shown is let go: its watch stops, a look at the disk begun for it isn't taken (even where the next is
    /// the same file again), and whether it went is forgotten.
    func letGo() {
        diskChecks += 1
        stopWatching?()
        stopWatching = nil
        gone = nil
    }

    /// A save begins: a look at the disk begun before isn't taken, as the save's own write would answer it. One is
    /// taken after.
    func setAsideChecksBegun() {
        diskChecks += 1
    }

    /// The file was written where it is, and is the file from now on: `identity` is what it is now, nil where it is
    /// to be taken again by the look at the disk after the save. A file that went is back.
    func written(identity: ViewerFileIdentity?) {
        file?.identity = identity
        gone = nil
    }

    func watch(_ path: String) {
        // The original's real path, as the watch's events spell the folder's names. A name that differs only by its
        // letter case or the way its accents are stored is let through: the file renamed to one is told of by its new
        // name, and whether it is the file is found by asking the disk.
        let folder = NodePath.dirname(path)
        let name = Self.nameAnySpelling(NodePath.basename(path))
        // One watch at a time: the one before, if any, stops.
        stopWatching?()
        stopWatching = nil
        watchBegun = nil
        stopWatching = watchFolder(
            folder,
            { [weak self] changed in
                // One of the picture's sidecars: what it says is looked at, where nothing else may tell of it (a
                // search's results, whose folders nothing else watches).
                if changed.map({ Self.isSidecarName($0, of: name) }) ?? true { self?.host?.sidecarMayHaveChanged() }
                guard changed.map({ Self.nameAnySpelling($0) == name }) ?? true else { return }
                self?.changedOnDisk()
            },
            {},
            // The watch starts a moment after the file was read, and tells only of what changes from then on: a
            // change made in that moment is found by the file's date.
            { [weak self] in
                self?.watchBegun = path
                self?.changedOnDisk()
            })
    }

    /// Whether `changed` may be a sidecar of the file named `name`, whatever their spellings: a sidecar's
    /// extension (`SidecarIndex.extensions`) after the file's whole name or its name without its extension.
    static func isSidecarName(_ changed: String, of name: String) -> Bool {
        let (changed, name) = (nameAnySpelling(changed) as NSString, nameAnySpelling(name))
        guard SidecarIndex.extensions.contains(changed.pathExtension) else { return false }
        let base = changed.deletingPathExtension
        return base == name || base == (name as NSString).deletingPathExtension
    }

    /// A name with its letter case and the way its accents are stored set aside: what a disk that ignores them takes
    /// for one name.
    private static func nameAnySpelling(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Something changed in the file's folder, or its watch began, as it does for each file shown: the file changed
    /// where it is, was moved or renamed, or went. The disk is asked off the main thread, as a step through a
    /// folder on a slow disk or a server would otherwise wait for it; only the last answer asked for is taken.
    func changedOnDisk() {
        // Several shown have no file of their own to check: their pictures are each read as theirs change.
        guard let host, let path = filePath, !host.showsSeveralItems else { return }
        // A save under way writes the file itself: the disk is looked at once it ends (`saveEnded`), against the date
        // it wrote, so its own write is never taken for another app's change, nor its new file for the old one gone.
        guard !host.isSaving else { return }
        diskChecks += 1
        diskChecksInFlight += 1
        let number = diskChecks
        let identity = file?.identity
        let wasGone = gone != nil
        let trash = Self.trash
        Task { [weak self] in
            let check = await BlockingWork.run {
                DiskCheck(path, identity: identity, wasGone: wasGone, trash: trash)
            }
            guard let self else { return }
            self.diskChecksInFlight -= 1
            guard let host = self.host, number == self.diskChecks, !host.showsSeveralItems,
                self.filePath.map({ samePath($0, path) }) == true
            else {
                return
            }
            // Gone or back meanwhile, by a write of this app's (`follow`): asked again as it stands now.
            guard (self.gone != nil) == wasGone else { return self.changedOnDisk() }
            self.changedOnDisk(path, check)
        }
    }

    /// What the disk says of the file shown, read off the main thread for `changedOnDisk`.
    private struct DiskCheck: Sendable {
        var exists: Bool
        /// The name the disk has for it now, for one that is there.
        var named: String?
        var modified: Date?
        /// For one no longer there, where it is found by what it is, and whether that is in the Trash.
        var found: String?
        var foundInTrash = false
        /// For one there again after it went, what it is now; for one there whose identity couldn't be taken as it
        /// was read, its identity taken now, so a move or a rename after is followed.
        var identity: ViewerFileIdentity?

        nonisolated init(_ path: String, identity: ViewerFileIdentity?, wasGone: Bool, trash: TrashFolders) {
            exists = access(path, F_OK) == 0
            guard exists else {
                found = identity?.currentPath
                foundInTrash = found.map(trash.holds) == true
                return
            }
            if wasGone {
                // There again: what it is, and its date, which a save of the edits over it then expects.
                self.identity = ViewerFileIdentity(path: path)
                modified =
                    (try? DiskPath(path).url(isDirectory: false).resourceValues(forKeys: [
                        .contentModificationDateKey
                    ]))?
                    .contentModificationDate
                return
            }
            if identity == nil { self.identity = ViewerFileIdentity(path: path) }
            // Renamed to another spelling of its name (its letter case, the way its accents are stored): the path
            // still opens it on a disk that ignores those, so the disk is asked how it names the file now.
            named = DiskPath(path).namedAsOnDisk().string
            modified =
                (try? DiskPath(path).url(isDirectory: false).resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
        }
    }

    /// What `changedOnDisk` found of the file shown at `path`.
    private func changedOnDisk(_ path: String, _ check: DiskCheck) {
        guard let host else { return }
        guard check.exists else {
            fileLeft(path, found: check.found, inTrash: check.foundInTrash)
            return
        }
        if gone != nil {
            // A file is there again (Undo of Move to Trash, another app writing it anew): it is the file shown, as
            // the disk has it now; with edits, the one there now is the version Save replaces, once the person saw it
            // there.
            gone = nil
            file?.identity = check.identity
            host.refreshChrome()
            host.fileChangedOnDisk(modified: check.modified)
            return
        }
        if file?.identity == nil { file?.identity = check.identity }
        if let named = check.named, !samePath(named, path) {
            fileMoved(from: path, to: named)
            return
        }
        guard check.modified != host.knownModified else { return }
        host.fileChangedOnDisk(modified: check.modified)
    }

    /// The Trash folders, to tell a file moved to the Trash from one moved elsewhere.
    private static let trash = TrashFolders()

    /// Nothing is at the file's path any more: it is found where it was moved or renamed to (`found`, by what it is),
    /// or it went. One that went keeps its edits on screen, if it has any; without, the viewer says so.
    private func fileLeft(_ path: String, found: String?, inTrash: Bool) {
        if let found, !samePath(found, path), !inTrash {
            fileMoved(from: path, to: found)
            return
        }
        // Several shown read no file of their own: the list's next read takes one that went out of the selection.
        guard let host, !host.showsSeveralItems else { return }
        let how: ViewerController.GoneFile = inTrash ? .trashed : .missing
        guard gone != how else { return }
        gone = how
        host.fileWent(how)
    }

    /// Browsey renamed or moved items, the file shown or a folder it is in perhaps among them: the viewer goes
    /// along by what the write says, on any disk, with nothing asked of the disk. A file the watch already took for
    /// gone, on a disk that can't tell where it went, is shown again.
    func follow(_ moves: [PathMove]) {
        guard let host else { return }
        host.followPicturesBeside(moves)
        if host.showsSeveralItems {
            // Several shown read no file of their own: they follow theirs where they are now, kept as they show, and the
            // selection, read again there, shows them on.
            host.followSeveral(moves)
            return
        }
        guard let old = filePath else { return }
        let new = ExplorerTabs.followMovedPath(old, moves)
        guard !samePath(new, old) else {
            // A link or an alias shown was renamed itself: its original stayed.
            if let shown = host.path, !samePath(shown, old) {
                let renamed = ExplorerTabs.followMovedPath(shown, moves)
                guard !samePath(renamed, shown) else { return }
                host.shownLinkMoved(to: renamed)
                host.refreshChrome()
                host.onMoved(shown, renamed)
            }
            return
        }
        guard file != nil else {
            // Still being read where it was: read where it is, the same file.
            if host.path.map({ samePath($0, old) }) == true { host.showMovedBeforeRead(new) }
            return
        }
        let wasGone = gone != nil
        gone = nil
        fileMoved(from: old, to: new)
        // The file's identity is asked for where it is now: a disk without file ids knows it by its path alone.
        file?.identity = ViewerFileIdentity(path: new)
        guard wasGone else { return }
        host.fileCameBack()
    }

    /// The file was moved or renamed: it is shown, read, watched and saved where it is now, its edits kept. A link or
    /// an alias shown keeps its own name: only its original moved.
    private func fileMoved(from old: String, to new: String) {
        guard let host else { return }
        let shownItself = host.path.map { samePath($0, old) } ?? false
        file?.path = new
        host.saveTargetMoved(from: old, to: new)
        if shownItself { host.shownFileMoved(from: old, to: new) }
        // Watched where it is now, the watch before stopped; once it runs, the watch looks at the file's date: one
        // changed meanwhile is read again.
        watch(new)
        host.refreshChrome()
        if shownItself { host.onMoved(old, new) }
    }
}
