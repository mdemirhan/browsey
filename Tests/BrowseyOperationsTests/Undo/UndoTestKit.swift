import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
// Undo and Redo on a real disk, through the write coordinator as the app runs them
import Darwin
import Foundation
import os

@testable import BrowseyOperations

/// The disk itself (the app's native file system) with a Trash that is a plain folder, every call of which a test may
/// answer for instead. Each override is given the disk to pass the call on to.
final class UndoTestFileSystem: UndoFileSystem, @unchecked Sendable {
    let base: NativeWriteFileSystem
    private let lock = NSRecursiveLock()

    var lstatImpl: ((DiskPath) throws -> WriteServiceStats)?
    var statImpl: ((DiskPath) throws -> WriteServiceStats)?
    var renameImpl: ((DiskPath, DiskPath) throws -> Void)?
    var renameExclusiveImpl: ((DiskPath, DiskPath) throws -> Void)?
    var trashImpl: ((DiskPath) throws -> DiskPath?)?
    var getFlagsImpl: ((DiskPath) throws -> UInt32)?
    var setFlagsImpl: ((DiskPath, UInt32) throws -> Void)?
    var isPackageImpl: ((DiskPath) throws -> Bool?)?
    var rmImpl: ((DiskPath, Bool, Bool) throws -> Void)?
    var mkdirImpl: ((DiskPath) throws -> Void)?
    var itemSizeImpl: ((DiskPath) throws -> ItemSize)?
    var chmodImpl: ((DiskPath, UInt32) throws -> Void)?
    var openArchiveImpl: ((DiskPath) throws -> Int32)?
    var copyFileImpl: ((DiskPath, DiskPath, StopSignal?) throws -> Void)?
    var assertItemsCanLeaveImpl: ((DiskPath) throws -> Void)?
    var fileSystemTypeImpl: ((DiskPath) -> String?)?

    /// The disk, with a Trash that is the folder `trashDir`.
    init(trashDir: String) {
        base = NativeWriteFileSystem(trash: UndoTestFileSystem.folderTrash(trashDir))
    }

    /// `folderTrash`: a Trash that is a plain folder: each item gets a number in front of its name there.
    static func folderTrash(_ trashDir: String) -> @Sendable (DiskPath) throws -> DiskPath? {
        let count = OSAllocatedUnfairLock(initialState: 0)
        return { path in
            let number = count.withLock { value -> Int in
                value += 1
                return value
            }
            let destination = DiskPath("\(trashDir)/\(number)-\(path.name)")
            if Darwin.rename(path.string, destination.string) != 0 {
                throw NativeError.errno(errno, syscall: "rename", path: path, dest: destination)
            }
            return destination
        }
    }

    private func impl<T>(_ keyPath: KeyPath<UndoTestFileSystem, T?>) -> T? {
        lock.withLock { self[keyPath: keyPath] }
    }

    func lstat(_ path: DiskPath) throws -> WriteServiceStats { try impl(\.lstatImpl)?(path) ?? base.lstat(path) }
    func stat(_ path: DiskPath) throws -> WriteServiceStats { try impl(\.statImpl)?(path) ?? base.stat(path) }
    func realpath(_ path: DiskPath) throws -> DiskPath { try base.realpath(path) }
    func readdir(_ path: DiskPath) throws -> [String] { try base.readdir(path) }
    func readlink(_ path: DiskPath) throws -> String { try base.readlink(path) }
    func isCaseSensitive(_ path: DiskPath) throws -> Bool? { try base.isCaseSensitive(path) }
    func isPackage(_ path: DiskPath) throws -> Bool? {
        if let isPackageImpl = impl(\.isPackageImpl) { return try isPackageImpl(path) }
        return try base.isPackage(path)
    }
    func isAppleDouble(_ path: DiskPath) -> Bool { base.isAppleDouble(path) }
    func isQuarantined(_ path: DiskPath) -> Bool { base.isQuarantined(path) }
    func fileSystemType(_ path: DiskPath) -> String? {
        if let fileSystemTypeImpl = impl(\.fileSystemTypeImpl) { return fileSystemTypeImpl(path) }
        return base.fileSystemType(path)
    }
    func rename(_ from: DiskPath, _ to: DiskPath) throws {
        if let renameImpl = impl(\.renameImpl) { return try renameImpl(from, to) }
        try base.rename(from, to)
    }
    func renameExclusive(_ from: DiskPath, _ to: DiskPath) throws {
        if let renameExclusiveImpl = impl(\.renameExclusiveImpl) {
            return try renameExclusiveImpl(from, to)
        }
        try base.renameExclusive(from, to)
    }
    func mkdir(_ path: DiskPath) throws {
        if let mkdirImpl = impl(\.mkdirImpl) { return try mkdirImpl(path) }
        try base.mkdir(path)
    }
    func rm(_ path: DiskPath, recursive: Bool, force: Bool) throws {
        if let rmImpl = impl(\.rmImpl) { return try rmImpl(path, recursive, force) }
        try base.rm(path, recursive: recursive, force: force)
    }
    func rmdir(_ path: DiskPath) throws { try base.rmdir(path) }
    func copyFile(
        _ source: DiskPath, _ destination: DiskPath, stop: StopSignal?, onProgress: (@Sendable (Int64) -> Void)?
    ) throws {
        if let copy = impl(\.copyFileImpl) { return try copy(source, destination, stop) }
        try base.copyFile(source, destination, stop: stop, onProgress: onProgress)
    }
    func getFlags(_ path: DiskPath) throws -> UInt32 { try impl(\.getFlagsImpl)?(path) ?? base.getFlags(path) }
    func setFlags(_ path: DiskPath, _ flags: UInt32) throws {
        if let setFlagsImpl = impl(\.setFlagsImpl) { return try setFlagsImpl(path, flags) }
        try base.setFlags(path, flags)
    }
    func chmod(_ path: DiskPath, _ mode: UInt32) throws {
        if let chmodImpl = impl(\.chmodImpl) { return try chmodImpl(path, mode) }
        try base.chmod(path, mode)
    }
    func utimes(_ path: DiskPath, _ atimeMs: Double, _ mtimeMs: Double) throws {
        try base.utimes(path, atimeMs, mtimeMs)
    }
    func copyMetadata(_ source: DiskPath, _ destination: DiskPath) throws { try base.copyMetadata(source, destination) }
    func copyMetadataToRunInPlace(_ source: DiskPath, _ destination: DiskPath) throws {
        try base.copyMetadataToRunInPlace(source, destination)
    }
    func setAcl(_ path: DiskPath, _ acl: String?) throws { try base.setAcl(path, acl) }
    func getAcl(_ path: DiskPath) throws -> String? { try base.getAcl(path) }
    func trash(_ path: DiskPath) throws -> DiskPath? {
        if let trashImpl = impl(\.trashImpl) { return try trashImpl(path) }
        return try base.trash(path)
    }
    func canModifyFolder(_ path: DiskPath) throws { try base.canModifyFolder(path) }
    func assertItemsCanLeave(_ folder: DiskPath) throws {
        if let assertItemsCanLeaveImpl = impl(\.assertItemsCanLeaveImpl) {
            return try assertItemsCanLeaveImpl(folder)
        }
        try base.assertItemsCanLeave(folder)
    }
    func flushToDisk(_ path: DiskPath, wholeDisk: Bool) throws { try base.flushToDisk(path, wholeDisk: wholeDisk) }
    func writeNewFile(_ path: DiskPath, _ contents: Data) throws { try base.writeNewFile(path, contents) }
    func itemSize(_ path: DiskPath) throws -> ItemSize {
        if let itemSizeImpl = impl(\.itemSizeImpl) { return try itemSizeImpl(path) }
        return try base.itemSize(path)
    }
    func openArchive(_ path: DiskPath) throws -> Int32 {
        if let openArchiveImpl = impl(\.openArchiveImpl) { return try openArchiveImpl(path) }
        return try base.openArchive(path)
    }
}

/// A coordinator with a history, its Trash in `trashDir`, and helpers that run each operation to its end.
@MainActor
final class UndoTest {
    let root: String
    let trashDir: String
    let history: UndoHistory
    let fileSystem: UndoTestFileSystem
    let coordinator: WriteCoordinator
    let window = TestWindow()
    let log = LogRecorder()

    init(
        root: String, trashDir: String, configure: (UndoTestFileSystem) -> Void = { _ in },
        diskHasTrash: (@Sendable (DiskPath) throws -> Bool)? = nil,
        undoCheckWithinMs: Double = WriteCoordinator.undoCheckWithinMs, caches: WriteCaches = WriteCaches()
    ) {
        self.root = root
        self.trashDir = trashDir
        let history = UndoHistory()
        self.history = history
        fileSystem = UndoTestFileSystem(trashDir: trashDir)
        configure(fileSystem)
        let log = log
        coordinator = WriteCoordinator(
            writeService: StubWriteService(), fileSystem: fileSystem,
            options: WriteCoordinatorOptions(
                homePath: DiskPath(root), recordUndo: { history.record($0) }, diskHasTrash: diskHasTrash,
                undoHistory: history,
                undoCheckWithinMs: undoCheckWithinMs, caches: caches, logError: { log.log($0, $1) }))
    }

    /// Waits for the end of `handle`'s operation, told by the window when it comes. A poll with a 10 s deadline
    /// doesn't do: other suites can keep the main actor waiting for longer than that in a full run, and the poll then
    /// woke past the deadline before the end it had been waiting for was delivered. A hang is caught by the suite's
    /// time limit (`localOperationHang`).
    func finish(_ handle: WriteOperationHandle) async throws -> WriteOperationEvent {
        await window.ended(handle.operationId)
    }

    @discardableResult
    func rename(_ path: String, _ name: String) async throws -> WriteOperationEvent {
        try await finish(coordinator.rename(sourcePath: DiskPath(path), destinationName: name, window: window))
    }

    @discardableResult
    func newFolder(_ parent: String, _ name: String) async throws -> WriteOperationEvent {
        try await finish(
            coordinator.createFolder(parentDirectoryPath: DiskPath(parent), folderName: name, window: window))
    }

    @discardableResult
    func newFolderWithSelection(_ parent: String, _ items: [String], _ name: String = "untitled folder")
        async throws -> WriteOperationEvent
    {
        try await finish(
            coordinator.newFolderWithSelection(
                parentDirectoryPath: DiskPath(parent), itemPaths: items.map(DiskPath.init), folderName: name,
                window: window))
    }

    @discardableResult
    func trash(_ paths: String...) async throws -> WriteOperationEvent {
        try await finish(coordinator.trash(paths: paths.map(DiskPath.init), window: window))
    }

    /// `batchRename`: each item to its name (a folder when said so), a taken name numbered with a space.
    @discardableResult
    func batchRename(_ pairs: [(String, String, Bool)]) async throws -> WriteOperationEvent {
        try await batchRename(
            BatchRenameRequest(
                items: pairs.map { .init(sourcePath: DiskPath($0.0), destinationName: $0.1, isFolder: $0.2) },
                onConflict: .number, numberSeparator: " "))
    }

    @discardableResult
    func batchRename(_ pairs: [(String, String)]) async throws -> WriteOperationEvent {
        try await batchRename(pairs.map { ($0.0, $0.1, false) })
    }

    /// A rename of several items with the request as it is.
    @discardableResult
    func batchRename(_ request: BatchRenameRequest) async throws -> WriteOperationEvent {
        try await finish(coordinator.batchRename(request, window: window))
    }

    func prepare(_ direction: UndoDirection = .undo) async throws -> UndoPrepared {
        try await coordinator.prepareUndo(direction)
    }

    /// Looks first, then undoes (or redoes) all of it, as when what it asked was agreed to.
    @discardableResult
    func undo(_ direction: UndoDirection = .undo) async throws -> WriteOperationEvent {
        let prepared = try await prepare(direction)
        guard let ticket = prepared.ticket else {
            throw OperationError("Nothing to \(direction.rawValue): \(prepared.refusal?.rawValue ?? "")")
        }
        return try await finish(coordinator.startUndo(ticket: ticket, window: window))
    }

    /// `paste`: a paste through the copy engine, recorded as the coordinator records one.
    @discardableResult
    func paste(
        _ mode: CopyPasteMode, _ sources: [String], into destination: String,
        policy: CopyPastePolicy = NativePaste.keepExisting, fileSystem: (any WriteServiceFileSystem)? = nil,
        action: WriteOperationAction = .paste, cut: [String]? = nil
    ) async throws -> CopyPasteOperationResult {
        let run = try await runPaste(
            mode: mode, sources: sources, into: destination, policy: policy,
            fileSystem: fileSystem ?? NativeWriteFileSystem(), cut: cut)
        guard let result = run.result, let undoLog = result.undoLog else {
            throw OperationError("The paste recorded nothing.")
        }
        history.record(
            FinishedWrite(action: .write(action), log: undoLog, items: result.items.map(WriteOperationItem.init)))
        return result
    }

    /// Every item under `root` but the Trash: path, kind and id.
    func snapshot() -> [String] {
        UndoDisk.snapshot(root, skipping: trashDir)
    }

    /// The names in the Trash, sorted.
    func inTrash() -> [String] {
        UndoDisk.names(trashDir)
    }

    func shutDown() async {
        await coordinator.shutDown()
    }

    /// Stop pressed on the running operation, from a disk thread (a test's own disk call): the main actor is free
    /// then, waiting for the operation.
    nonisolated func pressStop() {
        DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                if let operationId = coordinator.activeOperationId {
                    coordinator.cancel(operationId, window: window)
                }
            }
        }
    }

    /// Every progress event the window was sent, in order.
    var events: [WriteOperationEvent] { window.progress }
}

/// A fresh folder with a Trash in it (`root`, `trashDir`), removed afterwards.
@MainActor
func withUndoFolder(
    _ body: @MainActor (_ root: String, _ trashDir: String) async throws -> Void
) async throws {
    let directory = try TemporaryDirectory(prefix: "browsey-undo")
    defer { directory.remove() }
    let trashDir = directory.path + "/.Trash"
    try FileManager.default.createDirectory(atPath: trashDir, withIntermediateDirectories: false)
    try await body(directory.path, trashDir)
}

/// The disk as the undo tests read and change it.
enum UndoDisk {
    static func write(_ path: String, _ text: String) throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
    }

    static func read(_ path: String) throws -> String {
        try String(contentsOfFile: path, encoding: .utf8)
    }

    static func mkdir(_ path: String) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    static func remove(_ path: String) throws {
        try FileManager.default.removeItem(atPath: path)
    }

    static func move(_ from: String, _ to: String) throws {
        if Darwin.rename(from, to) != 0 {
            throw NativeError.errno(errno, syscall: "rename", path: DiskPath(from), dest: DiskPath(to))
        }
    }

    static func exists(_ path: String) -> Bool {
        var info = Darwin.stat()
        return Darwin.lstat(path, &info) == 0
    }

    static func isDirectory(_ path: String) -> Bool {
        var info = Darwin.stat()
        return Darwin.lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    static func ino(_ path: String) -> UInt64? {
        var info = Darwin.stat()
        return Darwin.lstat(path, &info) == 0 ? UInt64(info.st_ino) : nil
    }

    static func names(_ folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted {
            $0.utf16.lexicographicallyPrecedes($1.utf16)
        }
    }

    static func snapshot(_ root: String, skipping trashDir: String) -> [String] {
        var lines: [String] = []
        func walk(_ folder: String) {
            for name in names(folder) {
                let path = folder + "/" + name
                if path == trashDir { continue }
                var info = Darwin.stat()
                guard Darwin.lstat(path, &info) == 0 else { continue }
                let isDirectory = info.st_mode & S_IFMT == S_IFDIR
                let relative = String(path.dropFirst(root.count + 1))
                lines.append("\(relative) \(isDirectory ? "dir" : "file") \(info.st_ino)")
                if isDirectory { walk(path) }
            }
        }
        walk(root)
        return lines
    }
}

/// An error with a code.
func codedError(_ code: ErrorCode, _ message: String? = nil, cause: (any Error)? = nil) -> OperationError {
    OperationError(message ?? code.name, code: code, cause: cause)
}

/// `noTrash`: the Trash failing on a disk macOS says has none.
func noTrashError() -> OperationError {
    codedError(.noTrash, "no Trash", cause: codedError(.errno(ENOTSUP), "not supported"))
}
