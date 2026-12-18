import BrowseyFileSystem
import BrowseyFoundation
import Darwin
import Foundation
import os

/// Keeps the writes in progress that leave items under hidden names (Replaces, folder copies, large file copies)
/// in a small file, so the next start can finish or undo one that a crash or force quit interrupted. Each change
/// is in the file before the write goes on.
public final class FileWriteJournal: WriteJournal, @unchecked Sendable {
    private struct State {
        /// By id, in the order first added.
        var order: [String] = []
        var entries: [String: WriteJournalEntry] = [:]
        /// The entries in the file this build can't read (a kind a newer one added, or a shape it changed), each as
        /// the JSON text it was read as: written back after the others at every save, as they were, so a newer
        /// build opened later still finds them and puts right what they were kept for. Never acted on here.
        var unread: [String] = []
    }

    private let filePath: String
    /// What tells the disk holding a path from every other, written into each entry (`WriteJournalEntry.disk`);
    /// nil for a journal that doesn't keep it (the tests', whose files must read the same on every Mac).
    private let diskId: (@Sendable (DiskPath) -> String?)?
    /// `(path, contents, flush)`.
    private let writeFile: (String, String, Bool) throws -> Void
    // Held while the file is written, so one write happens at a time and an older list never lands over a newer
    // one. (`writeFile` is only called with it held.)
    private let state: OSAllocatedUnfairLock<State>

    private init(
        filePath: String, read: ReadEntries, diskId: (@Sendable (DiskPath) -> String?)? = nil,
        writeFile: @escaping (String, String, Bool) throws -> Void
    ) {
        self.diskId = diskId
        self.filePath = filePath
        self.writeFile = writeFile
        var state = State(unread: read.unread)
        for entry in read.entries {
            if state.entries[entry.id] == nil {
                state.order.append(entry.id)
            }
            state.entries[entry.id] = entry
        }
        self.state = OSAllocatedUnfairLock(initialState: state)
    }

    /// The journal kept in `filePath`, with what it already holds. A file that can't be read as one is put aside
    /// (`<file>.unreadable-<ms>`), so the next write doesn't erase what it may still say, and the journal starts
    /// empty.
    public static func open(_ filePath: String) -> FileWriteJournal {
        open(filePath, writeFileFlushing: writeWhole)
    }

    /// The app's journal: each entry also says which disk its hidden item is on (`diskId`: `NativeFS.diskId`), so
    /// recovery tells a folder gone from a disk that is connected from a disk that is away.
    public static func open(_ filePath: String, diskId: @escaping @Sendable (DiskPath) -> String?) -> FileWriteJournal {
        FileWriteJournal(
            filePath: filePath, read: readEntries(filePath), diskId: diskId, writeFile: writeWhole)
    }

    /// `open` writing the file with `writeFile(path, contents)`: a test's, that fails as a full disk does.
    static func open(_ filePath: String, writeFile: @escaping (String, String) throws -> Void) -> FileWriteJournal {
        open(filePath, writeFileFlushing: { path, contents, _ in try writeFile(path, contents) })
    }

    /// `open` writing the file with `writeFile(path, contents, flush)`: a test's, that sees which writes are flushed.
    static func open(_ filePath: String, writeFileFlushing writeFile: @escaping (String, String, Bool) throws -> Void)
        -> FileWriteJournal
    {
        FileWriteJournal(filePath: filePath, read: readEntries(filePath), writeFile: writeFile)
    }

    /// What it holds that this build can read, in the order the entries were first added. Those it can't read are
    /// kept in the file and never given here, so neither recovery nor its retries act on them.
    public func entries() -> [WriteJournalEntry] {
        state.withLock { state in state.order.compactMap { state.entries[$0] } }
    }

    public func add(_ entry: WriteJournalEntry) throws {
        try add(entry, flush: false)
    }

    public func addFlushed(_ entry: WriteJournalEntry) throws {
        try add(entry, flush: true)
    }

    private func add(_ entry: WriteJournalEntry, flush: Bool) throws {
        // The disk of the hidden item, for recovery to know it again: read once, when the entry is first added.
        let entry = withDisk(entry)
        try state.withLock { state in
            var next = state
            if next.entries[entry.id] == nil {
                next.order.append(entry.id)
            }
            next.entries[entry.id] = entry
            try save(next, flush: flush)
            // Only once the file says so: what it holds and what is kept here never part.
            state = next
        }
    }

    private func withDisk(_ entry: WriteJournalEntry) -> WriteJournalEntry {
        guard let diskId, entry.disk == nil else { return entry }
        var known = entry
        known.disk =
            state.withLock { $0.entries[entry.id]?.disk }
            ?? entry.hiddenPath.flatMap { diskId($0.parent) }
        return known
    }

    public func remove(_ id: String) throws {
        try state.withLock { state in
            var next = state
            guard next.entries.removeValue(forKey: id) != nil else { return }
            next.order.removeAll { $0 == id }
            // An entry whose removal couldn't be written stays, here as in the file, for the next start to see to.
            try save(next, flush: false)
            state = next
        }
    }

    private func save(_ state: State, flush: Bool) throws {
        let known = state.order.compactMap { state.entries[$0]?.jsonObject }.map(JournalJSON.object)
        let snapshot = "[" + (known + state.unread).joined(separator: ",") + "]"
        do {
            try writeFile(filePath, snapshot, flush)
        } catch {
            throw Self.recoveryInfoError(error)
        }
    }

    /// The file is on the startup disk, wherever the items go: a failure to write it is said as that, never as
    /// the destination's ("There isn't enough free space on the destination disk.").
    static func recoveryInfoError(_ error: any Error) -> OperationError {
        OperationError(
            errorCode(error) == .errno(ENOSPC)
                ? "Browsey couldn\u{2019}t save its recovery information because the startup disk is full. Free some space there and try again."
                : "Browsey couldn\u{2019}t save its recovery information.",
            cause: error)
    }

    /// What `readEntries` found: the entries this build reads, and the JSON text of each it can't (see
    /// `State.unread`).
    struct ReadEntries {
        var entries: [WriteJournalEntry] = []
        var unread: [String] = []
    }

    /// The entries in the file: none when there is no file. A file that can't be read (its permissions, a failing
    /// disk) or that isn't a list of entries is kept aside under `.unreadable-<ms>`, so the next write starts a new
    /// one instead of writing over what it may still say of items left under hidden names. An entry this build
    /// can't read is kept as its JSON text, written by `JSONSerialization` (the journal's own writer knows only the
    /// values its entries hold, and would lose a number).
    static func readEntries(_ filePath: String) -> ReadEntries {
        switch readWhole(filePath) {
        case .missing:
            return ReadEntries()
        case .read(let data):
            if let text = String(data: data, encoding: .utf8),
                let parsed = try? JSONSerialization.jsonObject(
                    with: Data(text.utf8), options: [.fragmentsAllowed]), let list = parsed as? [Any]
            {
                var read = ReadEntries()
                for element in list {
                    if let entry = WriteJournalEntry(json: element) {
                        read.entries.append(entry)
                    } else if let kept = try? JSONSerialization.data(
                        withJSONObject: element, options: [.fragmentsAllowed, .withoutEscapingSlashes]),
                        let keptText = String(data: kept, encoding: .utf8)
                    {
                        read.unread.append(keptText)
                    }
                }
                return read
            }
        case .unreadable:
            break
        }
        let milliseconds = Int64((Date().timeIntervalSince1970 * 1000).rounded(.down))
        _ = Darwin.rename(filePath, "\(filePath).unreadable-\(milliseconds)")
        return ReadEntries()
    }

    private enum FileRead {
        case missing
        case read(Data)
        case unreadable
    }

    /// The whole file, told apart from no file at all: only ENOENT is none.
    private static func readWhole(_ filePath: String) -> FileRead {
        let descriptor = Darwin.open(filePath, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            return errno == ENOENT ? .missing : .unreadable
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            // Nothing to read is an empty file, which isn't a list of entries either.
            return .read(try handle.readToEnd() ?? Data())
        } catch {
            return .unreadable
        }
    }

    /// Written next to the file, then renamed over it: a crash or force quit mid-write leaves the previous list,
    /// never half of one. Unless `flush` says so it isn't flushed to the drive, which on macOS costs milliseconds
    /// each time and a paste writes many times, so a power cut may lose the latest changes. Flushed, the file and
    /// then its folder are on the drive itself before this returns.
    ///
    /// A folder that is gone (the data folder deleted while the app runs) is made again: the journal is written before
    /// every folder copy, and each would otherwise fail. It costs nothing while the folder is there.
    static func writeWhole(_ filePath: String, _ contents: String, flush: Bool) throws {
        // The app's own file, in its data folder: named as the app names it, never compared with a listing.
        let file = DiskPath(filePath)
        let temporary = DiskPath("\(filePath).tmp")
        let temporaryPath = temporary.string
        var descriptor = Darwin.open(temporaryPath, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o666)
        if descriptor < 0, errno == ENOENT {
            try? FileManager.default.createDirectory(atPath: file.parent.string, withIntermediateDirectories: true)
            descriptor = Darwin.open(temporaryPath, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o666)
        }
        guard descriptor >= 0 else {
            throw NativeError.errno(errno, syscall: "open", path: temporary)
        }
        let bytes = Array(contents.utf8)
        var written = 0
        while written < bytes.count {
            let count = bytes[written...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            if count < 0 {
                let errnum = errno
                if errnum == EINTR { continue }
                close(descriptor)
                throw NativeError.errno(errnum, syscall: "write", path: temporary)
            }
            written += count
        }
        if flush && !FlushCalls.toDrive(descriptor) {
            let errnum = errno
            close(descriptor)
            throw NativeError.errno(errnum, syscall: "fsync", path: temporary)
        }
        if close(descriptor) != 0 {
            throw NativeError.errno(errno, syscall: "close", path: temporary)
        }
        if Darwin.rename(temporaryPath, filePath) != 0 {
            throw NativeError.errno(errno, syscall: "rename", path: temporary, dest: file)
        }
        if flush {
            // The rename is in the folder: it goes to the drive too.
            let folder = file.parent
            let folderDescriptor = Darwin.open(folder.string, O_RDONLY | O_CLOEXEC)
            guard folderDescriptor >= 0 else {
                throw NativeError.errno(errno, syscall: "open", path: folder)
            }
            defer { close(folderDescriptor) }
            if !FlushCalls.toDrive(folderDescriptor) {
                throw NativeError.errno(errno, syscall: "fsync", path: folder)
            }
        }
    }
}

/// The journal's plain values as compact JSON text, keys in the order given.
enum JournalJSON {
    /// The kinds of value an entry is written with, and no other: a field of another type (a path) doesn't compile
    /// until it says which of these it is written as. Written as `null`, a path would make its entry one this build
    /// can't read, which recovery never acts on, and the item it guards would stay under its hidden name.
    enum Value {
        case string(String)
        case bool(Bool)
        case object([(String, Value)])
        case array([Value])
    }

    static func object(_ members: [(String, Value)]) -> String {
        "{" + members.map { string($0.0) + ":" + value($0.1) }.joined(separator: ",") + "}"
    }

    private static func value(_ value: Value) -> String {
        switch value {
        case .string(let text): string(text)
        case .bool(let flag): flag ? "true" : "false"
        case .object(let members): object(members)
        case .array(let list): "[" + list.map(Self.value).joined(separator: ",") + "]"
        }
    }

    static func string(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    let hex = String(scalar.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}
