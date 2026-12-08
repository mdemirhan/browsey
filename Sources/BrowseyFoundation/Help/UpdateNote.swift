import Foundation

/// The note after an update: the first launch of a new minor or major version says so, once, with the way to its notes
/// on the guide's What's New. A patch, which only fixes things, says nothing. The app connects to nothing for it: it
/// only compares its own version with the one it noted at its last launch, and the notes open in the browser.
public enum UpdateNote {
    public static func title(_ version: String) -> String { "Browsey was updated to \(version)" }
    public static let message = "See what’s new in this version in the Browsey Guide."
    public static let seeWhatsNew = "See What’s New"
    public static let close = "Close"

    /// A version's numbers, "3.0.0" of "3.0.0+dev.7": a build made after a release has the release's numbers, so it is
    /// never taken for a newer version. Nil when the text doesn't start with three numbers.
    public static func release(of version: String) -> String? {
        let numbers = version.prefix { $0 != "+" && $0 != "-" }.split(separator: ".", omittingEmptySubsequences: false)
        guard numbers.count == 3, numbers.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } })
        else { return nil }
        return numbers.map { String(Int($0) ?? 0) }.joined(separator: ".")
    }

    /// The version the note names, or nil for none. It comes when the major or minor number is newer than the one that
    /// ran last (3.1.0 or 4.0.0, and 3.1.2 straight from 3.0.0), and not for a patch of it (3.1.1 after 3.1.0). None at
    /// the first launch, which shows the Welcome instead, and none for the same version or an older one. A launch after
    /// one that noted no version is after 3.0.0, the last release before the note.
    public static func version(running: String, lastRun: String?, firstLaunch: Bool) -> String? {
        guard !firstLaunch, let running = release(of: running) else { return nil }
        let last = lastRun.flatMap(release(of:)) ?? lastReleaseBeforeTheNote
        return feature(last).lexicographicallyPrecedes(feature(running)) ? running : nil
    }

    static let lastReleaseBeforeTheNote = "3.0.0"

    /// The release's notes on the guide's What's New, whose heading for each release has the id "v3.0.0". The releases
    /// are newest first, so the ones since the last version run are just under it.
    public static func whatsNewURL(for version: String) -> URL {
        URL(string: "\(HelpSite.address)whats-new.html#v\(version)")!
    }

    /// The major and minor numbers: what a patch leaves as they are.
    private static func feature(_ version: String) -> [Int] {
        Array(version.split(separator: ".").compactMap { Int($0) }.prefix(2))
    }
}
