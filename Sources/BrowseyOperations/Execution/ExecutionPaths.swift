// Posix `dirname` and `basename`, which the paste asks for of every item it writes
import BrowseyFoundation
import Foundation

/// `dirname(path)`, by bytes for the paths a paste works with (`DiskPath.parent`).
func dirnameOf(_ path: String) -> String {
    DiskPath(path).parent.string
}

/// `basename(path)`, by bytes for the paths a paste works with (`DiskPath.name`).
func basenameOf(_ path: String) -> String {
    DiskPath(path).name
}

/// `path` with its last name as the disk keeps it, when the disk spells it otherwise only in letter case or in how
/// accents are stored; `path` itself when the name can't be read or is another name (another hard link's). What Undo
/// records an item's place by, so it puts the item back under its own name.
func pathAsOnDisk(_ path: String) -> String {
    let name = basenameOf(path)
    guard let onDisk = NativeFS.nameOnDisk(path), !sameText(onDisk, name),
        onDisk.compare(name, options: .caseInsensitive) == .orderedSame
    else { return path }
    return NodePath.join(dirnameOf(path), onDisk)
}
