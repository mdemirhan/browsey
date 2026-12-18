import BrowseyFoundation
import Foundation

public enum ApplicationPaths {
    /// Finder's application bundle. "Open With" passing this path means "Show in Finder".
    public static let finderAppPath: DiskPath = "/System/Library/CoreServices/Finder.app"

    /// An absolute path to a `.app` with no `..` part. Cut at each slash by bytes: a name that starts with a
    /// combining mark is a name of its own, where cut by `Character` it would join the slash before it.
    public static func isValidBundlePath(_ application: DiskPath) -> Bool {
        let trimmed = trimmed(application.string)
        guard trimmed.utf8.first == UInt8(ascii: "/") else { return false }
        if trimmed.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
            .contains(where: { $0.elementsEqual("..".utf8) })
        {
            return false
        }
        return normalize(trimmed).lowercased().hasSuffix(".app")
    }

    public static func invalidPathMessage(_ application: DiskPath) -> String {
        "Invalid application path: \(application.string). Expected an absolute path to a .app bundle."
    }

    /// The app's file name without `.app`.
    public static func displayName(_ application: DiskPath) -> String {
        let trimmed = trimmed(application.string)
        let bundleName = DiskPath(trimmed).name
        if bundleName.lowercased().hasSuffix(".app") {
            let name = String(bundleName.dropLast(4))
            return name.isEmpty ? trimmed : name
        }
        return bundleName.isEmpty ? trimmed : bundleName
    }

    /// Whether the app is Finder, however its path is written (`normalize`).
    static func isFinder(_ application: DiskPath) -> Bool {
        DiskPath(normalize(trimmed(application.string))) == finderAppPath
    }

    /// Normalizes an absolute path: collapses repeated slashes and `.` parts; a trailing slash is kept. Cut at each
    /// slash by bytes, as `isValidBundlePath` is.
    static func normalize(_ path: String) -> String {
        let slash = UInt8(ascii: "/")
        let parts = path.utf8.split(separator: slash, omittingEmptySubsequences: true)
            .filter { !$0.elementsEqual(".".utf8) }.map { String(decoding: $0, as: UTF8.self) }
        var result = "/" + parts.joined(separator: "/")
        if path.utf8.last == slash && result != "/" { result += "/" }
        return result
    }

    /// The app's path without the whitespace and line terminators at either end.
    static func trimmed(_ application: DiskPath) -> DiskPath { DiskPath(trimmed(application.string)) }

    /// The text without the whitespace and line terminators at either end.
    static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Copy Path: a path with whitespace is quoted for a shell, `'…'` with `'\''` for a quote inside.
public func formatPathForShell(_ path: String) -> String {
    guard path.unicodeScalars.contains(where: { $0.properties.isWhitespace }) else { return path }
    return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
}
