import BrowseyFoundation
import CBrowsey
import Darwin
import Foundation

/// An archive's own trouble, as a sentence naming it.
public struct ArchiveError: CodedError, Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case unreadable, needsPassword, empty, notQuarantined
    }

    public var reason: Reason
    public var message: String
    public var code: ErrorCode? { nil }

    init(_ reason: Reason, archivePath: DiskPath) {
        self.reason = reason
        let name = archivePath.name
        message =
            switch reason {
            case .unreadable:
                "\u{201C}\(name)\u{201D} can\u{2019}t be read. It may be damaged, or of a kind Browsey can\u{2019}t extract."
            case .needsPassword:
                "\u{201C}\(name)\u{201D} is protected with a password. Browsey can\u{2019}t open archives protected with a password yet. Archive Utility can open it."
            case .empty:
                "\u{201C}\(name)\u{201D} holds nothing to extract."
            // Mostly a folder or a disk that refuses the mark on what is put in it: another folder may take it.
            case .notQuarantined:
                "\u{201C}\(name)\u{201D} wasn\u{2019}t extracted. The archive is marked as downloaded from the internet, and its items couldn\u{2019}t be given the same mark. Without it, macOS couldn\u{2019}t check them before they open. Try extracting it into another folder, such as one on your Mac\u{2019}s own disk."
            }
    }
}

/// libarchive's work, as `archive.c` does it, on the calling thread (never the main thread).
enum NativeArchive {
    /// One archive's stop flag and progress, read from any thread while the work runs on another.
    final class Control: @unchecked Sendable {
        // Only read and set through the C functions, which are atomic.
        private let pointer: OpaquePointer

        init() {
            guard let made = browsey_archive_control_create() else { fatalError("out of memory") }
            pointer = made
            browsey_archive_control_detect_names_with(pointer) { names, length, charset, room in
                guard let names, let charset, length > 0 else { return 0 }
                let name = ArchiveNameEncoding.charset(forNames: Data(bytes: names, count: length))
                return strlcpy(charset, name, room) < room ? 1 : 0
            }
        }

        deinit { browsey_archive_control_free(pointer) }

        func stop() { browsey_archive_control_stop(pointer) }
        /// For tests: the destination is taken for a disk that keeps no extended attributes.
        func takeDiskAsKeepingNoAttributes() { browsey_archive_control_take_disk_as_keeping_no_attributes(pointer) }
        /// Bytes done: of the archive read, when extracting; of the items' data read, when compressing.
        var done: Int64 { browsey_archive_control_done(pointer) }
        var total: Int64 { browsey_archive_control_total(pointer) }
        var skipped: Int64 { browsey_archive_control_skipped(pointer) }
        /// How many times the encoding of a zip's names was asked for: once for a zip with names that aren't UTF-8,
        /// never for any other archive.
        var nameEncodingsAsked: Int64 { browsey_archive_control_names_asked(pointer) }

        fileprivate var raw: OpaquePointer { pointer }
    }

    /// The archive at `archivePath` open to be read from its start; the caller closes it. Only a file is taken: a
    /// pipe or a device named as an archive (or reached through a link named as one) is refused as unreadable, and
    /// never waited on, as opening a pipe to read waits for something to write to it, and Stop can't end that wait.
    static func open(_ archivePath: DiskPath) throws -> Int32 {
        let fd = Darwin.open(archivePath.string, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw NativeError.errno(errno, syscall: "open", path: archivePath.string) }
        var info = Darwin.stat()
        if fstat(fd, &info) != 0 {
            let failure = errno
            Darwin.close(fd)
            throw NativeError.errno(failure, syscall: "fstat", path: archivePath.string)
        }
        guard info.st_mode & S_IFMT == S_IFREG else {
            Darwin.close(fd)
            throw ArchiveError(.unreadable, archivePath: archivePath)
        }
        // A file's reads wait for the disk as any read does.
        let flags = fcntl(fd, F_GETFL)
        if flags < 0 || fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) != 0 {
            let failure = errno
            Darwin.close(fd)
            throw NativeError.errno(failure, syscall: "fcntl", path: archivePath.string)
        }
        return fd
    }

    /// Takes the archive open at `archive` (read from its start, and left open) apart into `folder`, empty and
    /// existing. `archivePath` names it in errors. `rawName`: the name a single compressed file is written as.
    /// Throws `StopError` when stopped, `ArchiveError` for the archive's own trouble, and the disk's errors as
    /// `NativeError`.
    static func extract(
        _ archive: Int32, named archivePath: DiskPath, into folder: DiskPath, rawName: String?, quarantine: Bool,
        control: Control
    ) throws {
        let code = browsey_archive_extract(archive, folder.string, rawName, quarantine ? 1 : 0, control.raw)
        try throwIfFailed(code, path: archivePath, syscall: "extract")
    }

    /// Takes the archive at `archivePath`, which must be a file, apart into `folder`, as `extract(_:named:…)` does.
    static func extract(
        _ archivePath: DiskPath, into folder: DiskPath, rawName: String?, quarantine: Bool, control: Control
    ) throws {
        let archive = try open(archivePath)
        defer { Darwin.close(archive) }
        try extract(
            archive, named: archivePath, into: folder, rawName: rawName, quarantine: quarantine, control: control)
    }

    /// Makes the zip `zipPath` (which must not exist) of the items `names` of `folder`, as Finder's Compress does.
    /// A zip left partly written by a failure or a stop is the caller's to remove.
    static func compressZip(_ names: [String], in folder: DiskPath, to zipPath: DiskPath, control: Control) throws {
        let pointers = names.map { strdup($0) }
        defer {
            for pointer in pointers { free(pointer) }
        }
        let code = pointers.map { UnsafePointer($0) }.withUnsafeBufferPointer { buffer in
            browsey_archive_compress_zip(folder.string, buffer.baseAddress, buffer.count, zipPath.string, control.raw)
        }
        // The item it failed on is the one to name, not the zip that was being made.
        let failed = browsey_archive_control_failed_path(control.raw).map { String(cString: $0) }
        try throwIfFailed(code, path: failed.map(DiskPath.init) ?? zipPath, syscall: "compress")  // path-border
    }

    private static func throwIfFailed(_ code: Int32, path: DiskPath, syscall: String) throws {
        switch code {
        case 0: return
        case ECANCELED: throw StopError()
        case Int32(BROWSEY_ARCHIVE_UNREADABLE): throw ArchiveError(.unreadable, archivePath: path)
        case Int32(BROWSEY_ARCHIVE_NEEDS_PASSWORD): throw ArchiveError(.needsPassword, archivePath: path)
        case Int32(BROWSEY_ARCHIVE_EMPTY): throw ArchiveError(.empty, archivePath: path)
        case Int32(BROWSEY_ARCHIVE_NOT_QUARANTINED): throw ArchiveError(.notQuarantined, archivePath: path)
        default: throw NativeError.errno(code, syscall: syscall, path: path.string)
        }
    }
}

/// The encoding a zip's names are in when they aren't UTF-8 and the zip doesn't say: zips made on Windows and by
/// older tools write names in the system's own encoding of the place they were made.
enum ArchiveNameEncoding {
    /// An encoding names are tried in, and the name iconv (and so libarchive's `hdrcharset`) knows it by.
    struct Candidate: Equatable {
        let charset: String
        let encoding: UInt
        /// The start of the languages (`Locale.preferredLanguages`) whose zips are most likely in it.
        let languages: [String]

        init(_ charset: String, _ encoding: CFStringEncodings, languages: [String]) {
            self.charset = charset
            self.encoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
            self.languages = languages
        }

        init(_ charset: String, _ encoding: String.Encoding) {
            self.charset = charset
            self.encoding = encoding.rawValue
            languages = []
        }
    }

    /// Japanese, Simplified Chinese, Traditional Chinese, Korean, in the order tried when no language says otherwise.
    static let eastAsian = [
        Candidate("CP932", .dosJapanese, languages: ["ja"]),
        Candidate("GB18030", .GB_18030_2000, languages: ["zh-Hans", "zh-CN", "zh-SG"]),
        Candidate("BIG5", .big5, languages: ["zh-Hant", "zh-TW", "zh-HK", "zh-MO"]),
        Candidate("CP949", .dosKorean, languages: ["ko"]),
    ]
    static let western = Candidate("CP1252", .windowsCP1252)
    /// What the zip format itself says names are in when nothing marks them: the encoding of MS-DOS. Every byte is a
    /// character in it, so it always fits.
    static let fallback = "CP437"

    /// The encodings tried, those of the user's languages first, in the languages' order; Windows-1252 last.
    static func candidates(preferredLanguages: [String]) -> [Candidate] {
        var first: [Candidate] = []
        for language in preferredLanguages {
            for candidate in eastAsian where !first.contains(candidate) {
                if candidate.languages.contains(where: { language == $0 || language.hasPrefix($0 + "-") }) {
                    first.append(candidate)
                }
            }
        }
        return first + eastAsian.filter { !first.contains($0) } + [western]
    }

    /// The encoding `names` (the names that aren't UTF-8, a line each) are most likely in, as iconv names it:
    /// Foundation's guess among the candidates, and CP437 when none of them reads the names whole.
    static func charset(forNames names: Data, preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        let candidates = candidates(preferredLanguages: preferredLanguages)
        var converted: NSString?
        var lossy: ObjCBool = false
        let found = NSString.stringEncoding(
            for: names,
            encodingOptions: [
                .suggestedEncodingsKey: candidates.map { NSNumber(value: $0.encoding) },
                .useOnlySuggestedEncodingsKey: true, .allowLossyKey: false,
            ], convertedString: &converted, usedLossyConversion: &lossy)
        guard converted != nil, !lossy.boolValue, let candidate = candidates.first(where: { $0.encoding == found })
        else { return fallback }
        return candidate.charset
    }
}
