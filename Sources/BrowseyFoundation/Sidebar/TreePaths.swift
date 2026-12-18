import Foundation

/// Which folders the sidebar's tree holds, where it is rooted, and which hidden folders and packages stay on the way
/// to the folder on screen.
public enum TreePaths {
    /// Two paths are the same when their bytes are: the NFC and NFD spellings of a name differ.
    public static func same(_ first: DiskPath, _ second: DiskPath) -> Bool {
        first == second
    }

    // MARK: Tree root

    /// Whether `path` is `rootPath` or inside it, by code units; everything is within "/".
    public static func isWithinRoot(_ path: DiskPath, _ rootPath: DiskPath) -> Bool {
        var path = path.string
        var root = rootPath.string
        return path.withUTF8 { path in
            root.withUTF8 { root in
                if root.count == 1, root[0] == slash { return true }
                // `root` itself, or `root` then "/".
                guard path.count >= root.count,
                    root.isEmpty || memcmp(path.baseAddress, root.baseAddress, root.count) == 0
                else { return false }
                return path.count == root.count || path[root.count] == slash
            }
        }
    }

    /// Every folder that holds one of `paths`, each of them included: the roots other than "/" that `isWithinRoot`
    /// holds each path within, by code units. Whether a folder is on the way to any of the paths is then one lookup,
    /// however many paths there are.
    public static func foldersHolding(_ paths: [DiskPath]) -> Set<DiskPath> {
        var folders = Set<DiskPath>()
        for path in paths {
            folders.insert(path)
            // Each part of the path before a "/": `isWithinRoot(path, part)`.
            let bytes = path.string.utf8
            for index in bytes.indices where bytes[index] == slash {
                folders.insert(DiskPath(String(decoding: bytes[..<index], as: UTF8.self)))
            }
        }
        return folders
    }

    private static let slash = UInt8(ascii: "/")

    /// Whether the folder tree rooted at `rootPath` holds `path`. Rooted at the startup disk ("/") it
    /// holds the startup disk's own folders only: another disk, though mounted inside it at /Volumes, is shown from
    /// its own top.
    public static func isWithinTreeRoot(_ path: DiskPath, _ rootPath: DiskPath) -> Bool {
        if rootPath.isRoot {
            return VolumePaths.volumeRootPath(path.string) == "/"
        }
        return isWithinRoot(path, rootPath)
    }

    /// The top the tree takes for `path` when it is not rooted somewhere holding it:
    /// Home for what is in Home, the disk for what is on another disk, otherwise the startup disk.
    public static func resolveRootPath(for path: DiskPath, homePath: DiskPath) -> DiskPath {
        if !homePath.string.isEmpty, isWithinRoot(path, homePath) { return homePath }
        return DiskPath(VolumePaths.volumeRootPath(path.string))
    }

    // MARK: Paths in the tree

    /// The folder `path` is in; nil for "/".
    public static func parent(of path: DiskPath) -> DiskPath? {
        if path.isRoot { return nil }
        let parts = JSString.components(path.string, separator: 0x2F)
        if parts.count <= 1 { return "/" }
        return DiskPath("/" + parts.dropLast().joined(separator: "/"))
    }

    /// From the tree's root down to `path`; just the root when `path` is outside it.
    public static func ancestorChain(from rootPath: DiskPath, to path: DiskPath) -> [DiskPath] {
        if !isWithinRoot(path, rootPath) || rootPath == path { return [rootPath] }
        var ancestors: [DiskPath] = []
        var current: DiskPath? = path
        while let candidate = current, !candidate.string.isEmpty, candidate != rootPath {
            ancestors.append(candidate)
            current = parent(of: candidate)
        }
        ancestors.append(rootPath)
        return ancestors.reversed()
    }

    /// Each ancestor and the child to open under it.
    public static func seedChain(from rootPath: DiskPath, to focusPath: DiskPath) -> [(
        path: DiskPath, childPath: DiskPath?
    )] {
        let chain = ancestorChain(from: rootPath, to: focusPath)
        return chain.enumerated().map { index, path in
            (path, index + 1 < chain.count ? chain[index + 1] : nil)
        }
    }

    static func segmentName(_ path: DiskPath) -> String {
        if path.isRoot { return "/" }
        return JSString.components(path.string, separator: 0x2F).last ?? path.string
    }

    /// Hidden files can be off while the selection lives under a hidden folder.
    public static func hasHiddenSegment(_ path: DiskPath, withinRoot rootPath: DiskPath) -> Bool {
        guard isWithinRoot(path, rootPath) else { return false }
        if rootPath == path { return ItemNames.isHidden(segmentName(path)) }
        return JSString.components(relativePath(path, under: rootPath), separator: 0x2F).contains(
            where: ItemNames.isHidden)
    }

    /// What `path` holds past `rootPath` and the slash after it, which `isWithinRoot` has found there byte for byte. Cut
    /// by bytes too: a name that starts with a combining mark makes one Character of it and the slash before it.
    private static func relativePath(_ path: DiskPath, under rootPath: DiskPath) -> String {
        let skipped = rootPath.isRoot ? 1 : rootPath.string.utf8.count + 1
        return String(decoding: path.string.utf8.dropFirst(skipped), as: UTF8.self)
    }

    /// The child of `parentPath` that `activePath` is, or is inside.
    public static func childPath(of parentPath: DiskPath, towards activePath: DiskPath) -> DiskPath? {
        guard isWithinRoot(activePath, parentPath), activePath != parentPath else { return nil }
        guard let next = JSString.components(relativePath(activePath, under: parentPath), separator: 0x2F).first else {
            return nil
        }
        return DiskPath(parentPath.isRoot ? "/\(next)" : "\(parentPath.string)/\(next)")
    }

    /// The one hidden child of `parentPath` that stays listed so the folder on
    /// screen does not disappear from the tree while hidden files are off.
    public static func forcedVisibleHiddenChild(of parentPath: DiskPath, activePath: DiskPath) -> DiskPath? {
        guard let child = childPath(of: parentPath, towards: activePath), ItemNames.isHidden(segmentName(child)) else {
            return nil
        }
        return child
    }

    /// The tree lists no packages, so one that is open, or that the open folder is
    /// inside (Show Package Contents), is added under `parentPath` to keep the path to it in the tree. Which folders
    /// are packages only the tree's read tells (the system is asked about some), so this is the child on the way to
    /// the open folder whose name has an extension, as every package's has: `withPackageChild` adds it only when the
    /// read left it out.
    public static func forcedVisiblePackageChild(of parentPath: DiskPath, activePath: DiskPath) -> DiskPath? {
        guard let child = childPath(of: parentPath, towards: activePath), ItemNames.hasExtension(segmentName(child))
        else { return nil }
        return child
    }

    /// One row of a folder read for the tree.
    public struct Child: Equatable, Sendable {
        public var path: DiskPath
        public var name: String
        public var isHidden: Bool
        public var isSymlink: Bool

        public init(path: DiskPath, name: String, isHidden: Bool, isSymlink: Bool) {
            self.path = path
            self.name = name
            self.isHidden = isHidden
            self.isSymlink = isSymlink
        }
    }

    /// `withPackageChild`: `children` with the package at `packagePath` among them, in the order the tree lists names.
    public static func withPackageChild(_ children: [Child], packagePath: DiskPath) -> [Child] {
        if children.contains(where: { $0.path == packagePath }) { return children }
        let name = segmentName(packagePath)
        let package = Child(path: packagePath, name: name, isHidden: ItemNames.isHidden(name), isSymlink: false)
        let index = children.firstIndex { naturalCompare($0.name, name) == .orderedDescending }
        guard let index else { return children + [package] }
        var next = children
        next.insert(package, at: index)
        return next
    }
}
