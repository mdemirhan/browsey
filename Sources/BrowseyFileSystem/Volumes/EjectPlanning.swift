import BrowseyFoundation
import Foundation

/// What Eject does with a disk: eject it at once, or first ask whether to eject the other volumes on the same
/// physical disk too (a partitioned drive), as Finder asks.
public enum EjectPlan: Sendable, Equatable {
    case eject(path: DiskPath)
    case askWhichVolumes(path: DiskPath, name: String, otherNames: [String])
}

public struct EjectNotice: Sendable, Equatable {
    public var title: String
    public var message: String
}

public enum EjectPlanning {
    /// The plan names the disk as the mount table spells it: a path asked by another spelling of its accent is taken
    /// for it here, once (`Volume.isMounted(at:)`), and everything after compares exactly.
    public static func planEject(_ volumes: [Volume], path: DiskPath) -> EjectPlan? {
        guard let volume = volumes.first(where: { $0.isMounted(at: path) }), volume.canEject else { return nil }
        let others =
            volume.disk == nil
            ? [] : volumes.filter { $0.disk == volume.disk && $0.path != volume.path }
        return others.isEmpty
            ? .eject(path: volume.path)
            : .askWhichVolumes(path: volume.path, name: volume.name, otherNames: others.map(\.name))
    }

    public enum FocusedPane: Sendable { case tree, content }

    /// The disk Cmd-E ejects: the sidebar's selected row, when it is a disk that can be ejected (its Locations
    /// row, or the top of a tree rooted at it). With the file list in front, Cmd-E would act on its selection,
    /// which never holds a disk, so nothing is ejected. Tree item ids are "location:<path>" and "fs:<path>".
    public static func resolveEjectTargetPath(
        focusedPane: FocusedPane?, selectedTreeItemId: String?, volumes: [Volume]
    ) -> DiskPath? {
        if focusedPane == .content { return nil }
        guard let id = selectedTreeItemId else { return nil }
        // Cut by bytes: a path whose first name starts with a combining mark would join it to the ":" by `Character`.
        let bytes = id.utf8
        guard let prefix = ["location:", "fs:"].first(where: { bytes.starts(with: $0.utf8) }) else { return nil }
        let path = DiskPath(String(decoding: bytes.dropFirst(prefix.utf8.count), as: UTF8.self))
        // As the mount table spells it.
        return volumes.first { $0.isMounted(at: path) && $0.canEject }?.path
    }

    public static func isEjectablePath(_ volumes: [Volume], path: DiskPath?) -> Bool {
        guard let path else { return false }
        return volumes.contains { $0.isMounted(at: path) && $0.canEject }
    }

    private static func volumeName(_ volumes: [Volume], _ path: DiskPath) -> String {
        if let volume = volumes.first(where: { $0.isMounted(at: path) }) { return volume.name }
        let name = path.name
        return name.isEmpty ? path.string : name
    }

    /// "disk" for a drive or a disk image, "volume" for a network share, as Finder words it.
    private static func noun(_ volumes: [Volume], _ path: DiskPath) -> String {
        volumes.first(where: { $0.isMounted(at: path) })?.isLocal == false ? "volume" : "disk"
    }

    private static let listedNames = 3

    private static func listNames(_ names: [String]) -> String {
        let quoted = names.prefix(listedNames).map { "\u{201C}\($0)\u{201D}" }
        let unlisted = names.count - quoted.count
        if unlisted > 0 {
            return "\(quoted.joined(separator: ", ")) and \(FormatLocale.count(unlisted)) more"
        }
        if quoted.count <= 1 { return quoted.joined() }
        return "\(quoted.dropLast().joined(separator: ", ")) and \(quoted[quoted.count - 1])"
    }

    /// Finder's question for one volume of a disk that holds others: Eject All is the default.
    public static func describeWhichVolumesQuestion(name: String, otherNames: [String]) -> EjectNotice {
        let total = otherNames.count + 1
        return EjectNotice(
            title:
                "Do you want to eject \u{201C}\(name)\u{201D} only, or all \(FormatLocale.count(total)) volumes on its disk?",
            message:
                "The disk also holds \(listNames(otherNames)). Eject All lets you disconnect the disk. Eject leaves the others mounted."
        )
    }

    /// Finder's alert for a disk that something still has a file open on.
    public static func describeEjectBusy(_ volumes: [Volume], busyPath: DiskPath) -> EjectNotice {
        let kind = noun(volumes, busyPath)
        return EjectNotice(
            title:
                "The \(kind) \u{201C}\(volumeName(volumes, busyPath))\u{201D} wasn\u{2019}t ejected because one or more programs may be using it.",
            message:
                "To eject the \(kind) immediately, click Force Eject. A program using it may lose changes it hasn\u{2019}t saved."
        )
    }

    public static func describeEjectFailure(
        _ volumes: [Volume], path: DiskPath, failedPath: DiskPath?, errnum: Int32?, reason: String?
    ) -> EjectNotice {
        // A failure after the volumes were unmounted is the disk's own (/dev/diskN): it is named by the
        // volume asked for. By bytes, as a name that starts with a combining mark joins the slash before it into one
        // `Character`.
        let failedVolume = failedPath.flatMap { $0.string.utf8.starts(with: "/Volumes/".utf8) ? $0 : nil } ?? path
        let kind = noun(volumes, failedVolume)
        let title = "The \(kind) \u{201C}\(volumeName(volumes, failedVolume))\u{201D} couldn\u{2019}t be ejected."
        if let reason, !reason.isEmpty {
            return EjectNotice(title: title, message: reason)
        }
        switch errnum {
        case ETIMEDOUT:
            return EjectNotice(
                title: title, message: "The \(kind) didn\u{2019}t answer in time. Try again in a moment.")
        case EPERM, EACCES:
            return EjectNotice(title: title, message: "macOS didn\u{2019}t allow Browsey to eject it.")
        case let errnum?:
            return EjectNotice(
                title: title, message: "macOS couldn\u{2019}t eject it. \(Errno.description(of: errnum)).")
        case nil:
            return EjectNotice(title: title, message: "An unexpected error occurred.")
        }
    }
}
