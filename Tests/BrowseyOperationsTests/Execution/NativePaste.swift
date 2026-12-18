import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
// The paste engine as the app runs it, for real-disk tests (the native copy, exclusive rename, lock flags, and a Trash
// that keeps what goes into it), and the mock helpers (createResolvedOperation)
import Darwin
import Foundation
import os

@testable import BrowseyOperations

/// A file system with any call replaced; the rest go to `base`.
final class TestFileSystem: WriteServiceFileSystem, @unchecked Sendable {
    let base: any WriteServiceFileSystem
    var lstatImpl: ((String) throws -> WriteServiceStats)?
    var statImpl: ((String) throws -> WriteServiceStats)?
    var renameExclusiveImpl: ((String, String) throws -> Void)?
    var mkdirImpl: ((String) throws -> Void)?
    var rmdirImpl: ((String) throws -> Void)?
    var rmImpl: ((String, Bool, Bool) throws -> Void)?
    /// `rm(_:recursive:force:stop:)`, the removal that can be stopped part way.
    var rmStoppingImpl: ((String, StopSignal?) throws -> Void)?
    var copyFileImpl: ((String, String, StopSignal?, (@Sendable (Int64) -> Void)?) throws -> Void)?
    var getFlagsImpl: ((String) throws -> UInt32)?
    var isPackageImpl: ((String) throws -> Bool?)?
    var chmodImpl: ((String, UInt32) throws -> Void)?
    var utimesImpl: ((String, Double, Double) throws -> Void)?
    var trashImpl: ((String) throws -> String?)?
    var setAclImpl: ((String, String?) throws -> Void)?

    init(_ base: any WriteServiceFileSystem = NativeWriteFileSystem()) {
        self.base = base
    }

    func lstat(_ path: DiskPath) throws -> WriteServiceStats { try lstatImpl?(path.string) ?? base.lstat(path) }
    func stat(_ path: DiskPath) throws -> WriteServiceStats { try statImpl?(path.string) ?? base.stat(path) }
    func realpath(_ path: DiskPath) throws -> DiskPath { try base.realpath(path) }
    func readdir(_ path: DiskPath) throws -> [String] { try base.readdir(path) }
    func readlink(_ path: DiskPath) throws -> String { try base.readlink(path) }
    func isCaseSensitive(_ path: DiskPath) throws -> Bool? { try base.isCaseSensitive(path) }
    func isPackage(_ path: DiskPath) throws -> Bool? {
        if let isPackageImpl { return try isPackageImpl(path.string) }
        return try base.isPackage(path)
    }
    func isAppleDouble(_ path: DiskPath) -> Bool { base.isAppleDouble(path) }
    func isQuarantined(_ path: DiskPath) -> Bool { base.isQuarantined(path) }
    func fileSystemType(_ path: DiskPath) -> String? { base.fileSystemType(path) }
    func chmod(_ path: DiskPath, _ mode: UInt32) throws {
        if let chmodImpl { return try chmodImpl(path.string, mode) }
        try base.chmod(path, mode)
    }
    func utimes(_ path: DiskPath, _ atimeMs: Double, _ mtimeMs: Double) throws {
        if let utimesImpl { return try utimesImpl(path.string, atimeMs, mtimeMs) }
        try base.utimes(path, atimeMs, mtimeMs)
    }
    func copyMetadata(_ source: DiskPath, _ destination: DiskPath) throws { try base.copyMetadata(source, destination) }
    func copyMetadataToRunInPlace(_ source: DiskPath, _ destination: DiskPath) throws {
        try base.copyMetadataToRunInPlace(source, destination)
    }
    func setAcl(_ path: DiskPath, _ acl: String?) throws {
        if let setAclImpl { return try setAclImpl(path.string, acl) }
        try base.setAcl(path, acl)
    }
    func trash(_ path: DiskPath) throws -> DiskPath? {
        if let trashImpl { return try trashImpl(path.string).map(DiskPath.init) }
        return try base.trash(path)
    }
    func canModifyFolder(_ path: DiskPath) throws { try base.canModifyFolder(path) }
    func flushToDisk(_ path: DiskPath, wholeDisk: Bool) throws { try base.flushToDisk(path, wholeDisk: wholeDisk) }
    func renameExclusive(_ from: DiskPath, _ to: DiskPath) throws {
        if let renameExclusiveImpl { return try renameExclusiveImpl(from.string, to.string) }
        try base.renameExclusive(from, to)
    }
    func mkdir(_ path: DiskPath) throws {
        if let mkdirImpl { return try mkdirImpl(path.string) }
        try base.mkdir(path)
    }
    func rm(_ path: DiskPath, recursive: Bool, force: Bool) throws {
        if let rmImpl { return try rmImpl(path.string, recursive, force) }
        try base.rm(path, recursive: recursive, force: force)
    }
    func rm(_ path: DiskPath, recursive: Bool, force: Bool, stop: StopSignal?) throws {
        if let rmStoppingImpl { return try rmStoppingImpl(path.string, stop) }
        if let rmImpl {
            try stop?.throwIfStopped()
            return try rmImpl(path.string, recursive, force)
        }
        try base.rm(path, recursive: recursive, force: force, stop: stop)
    }
    func rmdir(_ path: DiskPath) throws {
        if let rmdirImpl { return try rmdirImpl(path.string) }
        try base.rmdir(path)
    }
    func copyFile(
        _ source: DiskPath, _ destination: DiskPath, stop: StopSignal?, onProgress: (@Sendable (Int64) -> Void)?
    ) throws {
        if let copyFileImpl { return try copyFileImpl(source.string, destination.string, stop, onProgress) }
        try base.copyFile(source, destination, stop: stop, onProgress: onProgress)
    }
    func getFlags(_ path: DiskPath) throws -> UInt32 { try getFlagsImpl?(path.string) ?? base.getFlags(path) }
    func setFlags(_ path: DiskPath, _ flags: UInt32) throws { try base.setFlags(path, flags) }
}

enum NativePaste {
    static let replaceAll = CopyPastePolicy(file: .overwrite, directory: .overwrite, mismatch: .overwrite)
    static let keepExisting = CopyPastePolicy(file: .skip, directory: .merge, mismatch: .skip)

    /// The native file system with a Trash, a folder items are moved into as "<n>-<name>", so a test can see what a
    /// Replace removed. `flushCalls`: the system calls it writes a disk out with.
    static func withTrash(_ trashDir: String, flushCalls: FlushCalls = FlushCalls()) -> NativeWriteFileSystem {
        let count = OSAllocatedUnfairLock(initialState: 0)
        return NativeWriteFileSystem(
            trash: { path in
                let number = count.withLock { value in
                    value += 1
                    return value
                }
                let inTrash = trashDir + "/\(number)-\(NodePath.basename(path))"
                if Darwin.rename(path, inTrash) != 0 {
                    throw NativeError.errno(errno, syscall: "rename", path: path, dest: inTrash)
                }
                return inTrash
            }, flushCalls: flushCalls)
    }

    /// `asOnAnotherDisk(sourceFolder, fileSystem)`: what is in `sourceFolder` seems to be on a disk of its own,
    /// and can't be renamed out of it (EXDEV), so a move copies it and removes the originals.
    static func asOnAnotherDisk(_ sourceFolder: String, _ base: any WriteServiceFileSystem = NativeWriteFileSystem())
        -> TestFileSystem
    {
        let fileSystem = TestFileSystem(base)
        let isOnIt = { (path: String) in sameText(path, sourceFolder) || path.hasPrefix(sourceFolder + "/") }
        let onItsDisk = { (path: String, stats: WriteServiceStats) -> WriteServiceStats in
            var stats = stats
            if isOnIt(path), let dev = stats.dev {
                stats.dev = dev + 1
            }
            return stats
        }
        fileSystem.lstatImpl = { path in onItsDisk(path, try base.lstat(DiskPath(path))) }
        fileSystem.statImpl = { path in onItsDisk(path, try base.stat(DiskPath(path))) }
        fileSystem.renameExclusiveImpl = { from, to in
            if isOnIt(from) != isOnIt(to) {
                throw NativeError(message: "EXDEV: \(from)", code: .errno(EXDEV), path: from)
            }
            try base.renameExclusive(DiskPath(from), DiskPath(to))
        }
        return fileSystem
    }
}

/// A copy that takes its time: waits until `stop` is stopped (or `timeout` passes), as a copy still running when
/// Stop is pressed does, whatever the machine's load.
func waitUntilStopped(_ stop: StopSignal?, timeout: TimeInterval = 10) {
    let deadline = Date().addingTimeInterval(timeout)
    while stop?.isStopped == false && Date() < deadline {
        usleep(1000)
    }
}

/// What a test paste did: its review, its result (nil when the review refused it), the questions it asked and
/// its events.
struct PasteRun {
    var report: CopyPasteAnalysisReport
    var result: CopyPasteOperationResult?
    var conflicts: [CopyPasteRuntimeConflict]
    var events: [CopyPasteProgressEvent]
}

/// Collects what a paste sends, from whichever thread sends it.
final class PasteRecorder: Sendable {
    private struct State {
        var events: [CopyPasteProgressEvent] = []
        var conflicts: [CopyPasteRuntimeConflict] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func record(_ event: CopyPasteProgressEvent) {
        state.withLock { $0.events.append(event) }
    }

    func asked(_ conflict: CopyPasteRuntimeConflict) {
        state.withLock { $0.conflicts.append(conflict) }
    }

    var events: [CopyPasteProgressEvent] { state.withLock { $0.events } }
    var conflicts: [CopyPasteRuntimeConflict] { state.withLock { $0.conflicts } }
    var result: CopyPasteOperationResult? { events.last { $0.result != nil }?.result }
}

/// A source folder that seems to be on a disk of its own (another device number, EXDEV out of it), and a destination
/// beside it: a move between them copies and then removes the originals, as one to a real other disk does. The engine
/// tells disks apart by device number alone.
func withOtherDisk(
    _ body: (_ source: String, _ destination: String, _ fileSystem: TestFileSystem) async throws -> Void
) async throws {
    try await withTemporaryDirectory { root in
        let (source, destination) = (root.path + "/src", root.path + "/dst")
        try Disk.makeDirectories(source)
        try Disk.makeDirectories(destination)
        try await body(source, destination, NativePaste.asOnAnotherDisk(source))
    }
}

/// `runPaste`: reviews and pastes as the write service would, answering each question with `resolve` ("skip"
/// without one). `overrides` gives the choices made for single rows of the review, from its report.
func runPaste(
    mode: CopyPasteMode, sources: [String], into destination: String,
    policy: CopyPastePolicy = NativePaste.keepExisting,
    fileSystem: any WriteServiceFileSystem = NativeWriteFileSystem(), signal: StopSignal = StopSignal(),
    writeJournal: (any WriteJournal)? = nil, beforeExecute: (() throws -> Void)? = nil,
    overrides: ((CopyPasteAnalysisReport) -> [CopyPasteNodeOverride])? = nil,
    resolve: (@Sendable (CopyPasteRuntimeConflict) -> CopyPasteChoice?)? = nil,
    onEvent: (@Sendable (CopyPasteProgressEvent) -> Void)? = nil, cut: [String]? = nil,
    renamedIfShared: [String]? = nil
) async throws -> PasteRun {
    let request = normalizeCopyPasteAnalysisRequest(
        CopyPasteAnalysisRequest(
            mode: mode, sourcePaths: sources.map(DiskPath.init), destinationDirectoryPath: DiskPath(destination),
            cutSourcePaths: cut?.map(DiskPath.init), renamedIfSharedSourcePaths: renamedIfShared?.map(DiskPath.init)))
    let report = try await WriteService.withRoomForDepth(name: "test review") {
        try buildCopyPasteAnalysisReport(
            analysisId: "analysis-test", request: request, fileSystem: fileSystem)
    }
    let recorder = PasteRecorder()
    if !report.issues.isEmpty {
        return PasteRun(report: report, result: nil, conflicts: [], events: [])
    }
    let chosen = overrides?(report) ?? []
    let resolvedNodes = try await WriteService.withRoomForDepth(name: "test plan") {
        try resolveAnalysisWithPolicy(report: report, policy: policy, overrides: chosen, fileSystem: fileSystem)
    }
    try beforeExecute?()
    await executeCopyPasteFromAnalysis(
        CopyPasteRun(
            operationId: "op-test", report: report, mode: report.mode, policy: policy, fileSystem: fileSystem,
            signal: signal, resolvedNodes: resolvedNodes,
            emit: { event in
                recorder.record(event)
                onEvent?(event)
            },
            requestResolution: { conflict in
                recorder.asked(conflict)
                return .immediate(resolve?(conflict) ?? .skip)
            }, writeJournal: writeJournal))
    return PasteRun(report: report, result: recorder.result, conflicts: recorder.conflicts, events: recorder.events)
}

/// `createResolvedOperation`: the review of a paste on a mock disk and its resolution with `policy`.
func createResolvedOperation(
    _ fileSystem: some WriteServiceFileSystem, mode: CopyPasteMode = .copy, sources: [String], into destination: String,
    policy: CopyPastePolicy = CopyPastePolicy(file: .skip, directory: .merge, mismatch: .skip),
    overrides: [CopyPasteNodeOverride] = []
) throws -> (report: CopyPasteAnalysisReport, resolvedNodes: [ResolvedCopyPasteNode]) {
    let report = try buildCopyPasteAnalysisReport(
        analysisId: "analysis-1",
        request: CopyPasteAnalysisRequest(
            mode: mode, sourcePaths: sources.map(DiskPath.init), destinationDirectoryPath: DiskPath(destination)),
        fileSystem: fileSystem)
    let resolvedNodes = try resolveAnalysisWithPolicy(
        report: report, policy: policy, overrides: overrides, fileSystem: fileSystem)
    return (report, resolvedNodes)
}

/// `executeCopyPasteFromAnalysis` on a reviewed paste, with the test's answers; returns its events.
@discardableResult
func execute(
    _ fileSystem: any WriteServiceFileSystem,
    _ operation: (report: CopyPasteAnalysisReport, resolvedNodes: [ResolvedCopyPasteNode]),
    mode: CopyPasteMode? = nil, operationId: String = "copy-op-1",
    policy: CopyPastePolicy = CopyPastePolicy(file: .skip, directory: .merge, mismatch: .skip),
    overrides: [CopyPasteNodeOverride] = [], signal: StopSignal = StopSignal(),
    writeJournal: (any WriteJournal)? = nil, recorder: PasteRecorder = PasteRecorder(),
    onEvent: (@Sendable (CopyPasteProgressEvent) -> Void)? = nil,
    requestResolution: (@Sendable (CopyPasteRuntimeConflict) -> RuntimeAnswer)? = nil,
    autoResolve: (@Sendable (CopyPasteRuntimeConflict) -> CopyPasteChoice?)? = nil
) async -> [CopyPasteProgressEvent] {
    await executeCopyPasteFromAnalysis(
        CopyPasteRun(
            operationId: operationId, report: operation.report, mode: mode ?? operation.report.mode, policy: policy,
            overrides: overrides, fileSystem: fileSystem, now: { Date(timeIntervalSince1970: 1_773_187_200) },
            signal: signal, resolvedNodes: operation.resolvedNodes,
            emit: { event in
                recorder.record(event)
                onEvent?(event)
            },
            requestResolution: { conflict in
                recorder.asked(conflict)
                return requestResolution?(conflict) ?? .immediate(nil)
            }, autoResolve: autoResolve ?? { _ in nil }, writeJournal: writeJournal))
    return recorder.events
}

/// A journal in memory: each add and remove, in order.
final class MemoryJournal: WriteJournal {
    enum Write: Equatable {
        case add(WriteJournalEntry)
        case remove(String)
    }

    private struct State {
        var entries: [WriteJournalEntry] = []
        var writes: [Write] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    /// The error a call of add or remove fails with, if any, decided by the write it is asked for.
    let failOn: (@Sendable (Write) -> (any Error)?)?

    init(failOn: (@Sendable (Write) -> (any Error)?)? = nil) {
        self.failOn = failOn
    }

    func add(_ entry: WriteJournalEntry) throws {
        if let error = failOn?(.add(entry)) { throw error }
        state.withLock { state in
            state.writes.append(.add(entry))
            if let index = state.entries.firstIndex(where: { $0.id == entry.id }) {
                state.entries[index] = entry
            } else {
                state.entries.append(entry)
            }
        }
    }

    func remove(_ id: String) throws {
        if let error = failOn?(.remove(id)) { throw error }
        state.withLock { state in
            state.writes.append(.remove(id))
            state.entries.removeAll { $0.id == id }
        }
    }

    var entries: [WriteJournalEntry] { state.withLock { $0.entries } }
    var writes: [Write] { state.withLock { $0.writes } }
}

/// Files and folders for real-disk tests, each made with the folders it needs.
enum Disk {
    static func write(_ path: String, _ content: String) throws {
        let parent = NodePath.dirname(path)
        try makeDirectories(parent)
        guard ExecScenarioFiles.writeFile(path, content) else {
            throw NativeError.errno(errno, syscall: "open", path: path)
        }
    }

    static func makeDirectories(_ path: String) throws {
        var made = ""
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            made += "/" + part
            if Darwin.mkdir(made, 0o777) != 0 && errno != EEXIST {
                throw NativeError.errno(errno, syscall: "mkdir", path: made)
            }
        }
    }

    static func read(_ path: String) -> String? {
        FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
    }

    static func exists(_ path: String) -> Bool {
        var info = Darwin.stat()
        return Darwin.lstat(path, &info) == 0
    }

    /// The names in a folder, sorted by UTF-16 code unit; [] when it can't be read.
    static func list(_ path: String) -> [String] {
        ((try? PosixFileSystem().readdir(DiskPath(path))) ?? []).sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
    }

    static func symlink(_ target: String, _ path: String) throws {
        if Darwin.symlink(target, path) != 0 {
            throw NativeError.errno(errno, syscall: "symlink", path: path)
        }
    }

    static func chmod(_ path: String, _ mode: mode_t) {
        _ = Darwin.chmod(path, mode)
    }

    static func lock(_ path: String) {
        _ = lchflags(path, UInt32(UF_IMMUTABLE))
    }

    static func flags(_ path: String) -> UInt32 {
        (try? NativeFS.getFlags(path)) ?? 0
    }

    static func lstat(_ path: String) -> WriteServiceStats? {
        try? PosixFileSystem().lstat(DiskPath(path))
    }

    // The same for a path already typed, as the journal's entries hold theirs.

    static func write(_ path: DiskPath, _ content: String) throws { try write(path.string, content) }
    static func makeDirectories(_ path: DiskPath) throws { try makeDirectories(path.string) }
    static func read(_ path: DiskPath) -> String? { read(path.string) }
    static func exists(_ path: DiskPath) -> Bool { exists(path.string) }
    static func chmod(_ path: DiskPath, _ mode: mode_t) { chmod(path.string, mode) }
    static func lock(_ path: DiskPath) { lock(path.string) }
    static func list(_ path: DiskPath) -> [String] { list(path.string) }
}

/// Opens, truncates and writes in place, so an existing file keeps its inode.
enum ExecScenarioFiles {
    static func writeFile(_ path: String, _ content: String) -> Bool {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o666)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        let bytes = Array(content.utf8)
        return bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) } == bytes.count
    }
}
