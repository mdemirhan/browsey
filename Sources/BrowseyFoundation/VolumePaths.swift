import Foundation

/// Which disk a path is on, told from the path alone, without asking the disk. macOS mounts every other volume
/// at /Volumes/<name>; everything else is on the startup disk.
public enum VolumePaths {
    private static let prefix = "/Volumes/"

    /// What the startup disk is called until the app has read its name, and in tests: the name macOS gives it.
    public static let defaultStartupDiskName = "Macintosh HD"

    /// `/Volumes/<name>` for a path on another disk, otherwise `/`.
    ///
    /// By UTF-8 bytes, not Characters: a name that starts with a combining mark ("\u{301}x") joins the slash before it
    /// into one Character, which a comparison of Characters doesn't take for a slash.
    public static func volumeRootPath(_ path: DiskPath) -> DiskPath {
        // /^\/Volumes\/([^/]+)/
        let text = path.string
        let bytes = text.utf8
        guard bytes.starts(with: prefix.utf8) else { return "/" }
        let nameStart = bytes.index(bytes.startIndex, offsetBy: prefix.utf8.count)
        let nameEnd = bytes[nameStart...].firstIndex(of: UInt8(ascii: "/")) ?? bytes.endIndex
        if nameStart == nameEnd { return "/" }
        // The root is the start of the path: as long, it is the path itself.
        return nameEnd == bytes.endIndex ? path : DiskPath(String(text[..<nameEnd]))
    }

    /// The root of a volume: the startup disk ("/") or a disk mounted at /Volumes/<name>.
    public static func isVolumeRootPath(_ path: DiskPath) -> Bool {
        volumeRootPath(path) == path
    }
}
