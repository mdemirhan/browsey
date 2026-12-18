// An item's path with its name as the disk keeps it, which Undo records its place by
import BrowseyFoundation
import Foundation

/// `path` with its last name as the disk keeps it, when the disk spells it otherwise only in letter case or in how
/// accents are stored; `path` itself when the name can't be read or is another name (another hard link's). What Undo
/// records an item's place by, so it puts the item back under its own name.
func pathAsOnDisk(_ path: DiskPath) -> DiskPath {
    let name = path.name
    guard let onDisk = NativeFS.nameOnDisk(path.string), !sameText(onDisk, name),
        onDisk.compare(name, options: .caseInsensitive) == .orderedSame
    else { return path }
    return path.parent.appending(onDisk)
}
