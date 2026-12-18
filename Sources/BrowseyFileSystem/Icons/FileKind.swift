import BrowseyFoundation
import CoreServices
import Foundation

/// What Finder shows in its Kind column for a file ("Markdown Document", "PNG image", "Plain Text
/// Document"). nil when there is none. Callers cache it per extension, since files with the same extension
/// share it.
public enum FileKind {
    /// The longest path read, in bytes; longer paths are cut there.
    static let maxPathBytes = 4095

    public static func kind(forPath path: DiskPath) -> String? {
        guard let path = clipped(path) else { return nil }
        return spotlightKind(ofPath: path) ?? fallbackKind(ofPath: path)
    }

    static func clipped(_ path: DiskPath) -> DiskPath? {
        guard !path.string.isEmpty else { return nil }
        return path.string.utf8.count > maxPathBytes
            ? DiskPath(String(decoding: Array(path.string.utf8.prefix(maxPathBytes)), as: UTF8.self)) : path
    }

    /// Spotlight's kind (kMDItemKind) is the one Finder's Kind column shows: "Markdown Document", "Plain Text
    /// Document", where the type's own description is "Markdown" or "text". It is worked out from the file when
    /// asked, indexed or not. nil for a file Spotlight cannot read.
    static func spotlightKind(ofPath path: DiskPath) -> String? {
        guard let item = MDItemCreate(kCFAllocatorDefault, path.string as CFString),
            let value = MDItemCopyAttribute(item, kMDItemKind) as? String, !value.isEmpty
        else { return nil }
        return value
    }

    /// Launch Services' kind string, deprecated but without a replacement in the same words, then the type's own
    /// description.
    private static func fallbackKind(ofPath path: DiskPath) -> String? {
        let url = path.fileURL()
        if let kind = launchServicesKind(of: url), !kind.isEmpty {
            return kind
        }
        if let description = try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey])
            .localizedTypeDescription, !description.isEmpty
        {
            return description
        }
        return nil
    }

    /// The extensions whose kinds `kind:`'s list offers: the commonest files.
    public static let commonExtensions = [
        "pdf", "jpg", "png", "heic", "mov", "mp4", "mp3", "txt", "md", "docx", "xlsx", "pptx", "key", "pages",
        "numbers", "zip", "dmg", "swift", "py", "js", "json", "html", "csv",
    ]

    /// Words `kind:` finds the commonest kinds by, in the Mac's language: the first word of what Launch Services calls
    /// each extension's kind ("Swift" of "Swift Source Code"), which the kind Spotlight gives a file of it (the Kind
    /// column's) starts with too ("Swift Source"), where the rest of the two often differ; Folder and Application first.
    public static let commonKindWords: [String] = {
        var seen = Set<String>()
        let words = commonExtensions.compactMap(firstKindWord(forExtension:))
        return (["Folder", "Application"] + words).filter { seen.insert($0.lowercased()).inserted }
    }()

    /// The first word of what Launch Services calls the kind of a file with this extension, without asking a file.
    static func firstKindWord(forExtension fileExtension: String) -> String? {
        guard let copyKindString = copyKindStringForType else { return nil }
        var kind: Unmanaged<CFString>?
        // Any type and creator: only the extension says what it is.
        let any: OSType = 0x3F3F_3F3F
        guard copyKindString(any, any, fileExtension as CFString, &kind) == 0, let kind else { return nil }
        let word = (kind.takeRetainedValue() as String).split(separator: " ").first.map(String.init)
        return word?.isEmpty == false ? word : nil
    }

    private typealias CopyKindStringForType =
        @convention(c) (OSType, OSType, CFString?, UnsafeMutablePointer<Unmanaged<CFString>?>) -> Int32

    private typealias CopyKindString = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFString>?>) -> Int32

    /// `LSCopyKindStringForTypeInfo` and `LSCopyKindStringForURL`, looked up by name so the deprecation does not become
    /// a build warning; looked up once, as the look-up costs more than a call (about 5 µs against 3).
    private static let copyKindStringForType: CopyKindStringForType? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "LSCopyKindStringForTypeInfo"
    ).map { unsafeBitCast($0, to: CopyKindStringForType.self) }
    private static let copyKindStringForURL: CopyKindString? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "LSCopyKindStringForURL"
    ).map { unsafeBitCast($0, to: CopyKindString.self) }

    /// `LSCopyKindStringForURL`'s kind of the file at `url`.
    private static func launchServicesKind(of url: URL) -> String? {
        guard let copyKindString = copyKindStringForURL else { return nil }
        var kind: Unmanaged<CFString>?
        guard copyKindString(url as CFURL, &kind) == 0, let kind else { return nil }
        return kind.takeRetainedValue() as String
    }

    /// Kinds asked of Spotlight once per content type. A file without an extension is typed by its name ("README",
    /// "Makefile"), its permissions (an executable) and Finder's type code, and Spotlight calls every file of one type
    /// the same; asking it costs most of a millisecond a file, finding the type a few hundredths. A file Spotlight
    /// cannot read gets the other words, as `kind(forPath:)` gives them, and they are not kept for its type.
    final class ByContentType: @unchecked Sendable {
        private let lock = NSLock()
        private var kinds: [String: String] = [:]

        func kind(forPath path: DiskPath) -> String? {
            answer(forPath: path)?.kind
        }

        /// The kind, and whether it is Spotlight's own (`settled`), which every file of the type is called; one in other
        /// words (Spotlight couldn't read the file, or didn't answer just then) is for this file alone.
        func answer(forPath path: DiskPath) -> (kind: String, settled: Bool)? {
            guard let path = clipped(path) else { return nil }
            guard access(path.string, R_OK) == 0,
                let type = try? path.url(isDirectory: false)
                    .resourceValues(forKeys: [.contentTypeKey]).contentType?.identifier
            else {
                // A file it can't type: Spotlight's word for it stands as before; the type's own words don't.
                return spotlightKind(ofPath: path).map { ($0, true) } ?? fallbackKind(ofPath: path).map { ($0, false) }
            }
            if let known = lock.withLock({ kinds[type] }) { return (known, true) }
            guard let spotlight = spotlightKind(ofPath: path) else {
                return fallbackKind(ofPath: path).map { ($0, false) }
            }
            lock.withLock { kinds[type] = spotlight }
            return (spotlight, true)
        }
    }
}
