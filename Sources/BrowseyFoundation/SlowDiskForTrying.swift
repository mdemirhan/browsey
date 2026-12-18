// A slow disk to try the app on by hand, in a debug build: the reads of files wait as a share's or an external disk's
import Foundation

/// A disk that is slow to answer, for trying by hand how the app does on one, in a debug build only:
/// `BROWSEY_SLOW_DISK_MS` makes each read of a file's header or picture, and each save of a text in the viewer, wait
/// that many milliseconds, and the files named in `BROWSEY_STUCK_FILES` (comma-separated names) wait three seconds, as a
/// share that stopped answering does.
/// What is kept on this Mac (the previews' and the facts' caches) isn't slowed. A release build reads at once.
public enum SlowDiskForTrying {
    #if DEBUG
        static let delay: TimeInterval =
            (ProcessInfo.processInfo.environment["BROWSEY_SLOW_DISK_MS"].flatMap(Double.init) ?? 0) / 1000
        static let stuck = Set(
            (ProcessInfo.processInfo.environment["BROWSEY_STUCK_FILES"] ?? "").split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            })
    #endif

    /// Waits before `path` is read or written, as the slow disk would.
    public static func wait(before path: String) {
        wait(before: DiskPath(path))
    }

    /// Waits before `path` is read or written, as the slow disk would.
    public static func wait(before path: DiskPath) {
        #if DEBUG
            if !stuck.isEmpty, stuck.contains(path.name) { Thread.sleep(forTimeInterval: 3) }
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        #endif
    }
}
