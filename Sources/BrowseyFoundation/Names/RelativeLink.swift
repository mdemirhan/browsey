/// What a relative symbolic link holds: the way from the folder it is in to its original, so the link still leads there
/// when both move together (the folder renamed, copied to another disk, archived).
public enum RelativeLink {
    /// The way from `folder` to `original`: its name beside it ("IMG_0001.CR3"), "Raw/IMG_0001.CR3" below, and
    /// "../Raw/IMG_0001.CR3" from a folder beside Raw. Both are real paths, every link on the way followed, as the
    /// system follows ".." from where the link really is, and the original's own name isn't followed: a link to a link
    /// leads to that link. Compared as the disk spells them, so a folder whose name differs only in how an accent is
    /// spelled is another folder.
    public static func text(to original: DiskPath, from folder: DiskPath) -> String {
        // The deepest folder holding both, and how many steps up from `folder` it is.
        var common = folder
        var steps = 0
        while !original.isInside(common), !common.isRoot {
            common = common.parent
            steps += 1
        }
        // The names from that folder down to the original.
        var names: [String] = []
        var below = original
        while below != common, !below.isRoot {
            names.append(below.name)
            below = below.parent
        }
        return (Array(repeating: "..", count: steps) + names.reversed()).joined(separator: "/")
    }
}
