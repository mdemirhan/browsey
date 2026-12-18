import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing
import os

@testable import BrowseyOperations

/// Items by path, with no ids or dates; writes add and remove paths, and copies can be replaced.
private final class PathSetWriteFileSystem: WriteServiceFileSystem, @unchecked Sendable {
    private struct State {
        var existingPaths: Set<DiskPath>
        var directoryPaths: Set<DiskPath>
    }

    private let state: OSAllocatedUnfairLock<State>
    private let fileSizes: [DiskPath: Int64]
    private let childrenByDirectory: [DiskPath: [String]]
    var copyFileImpl: ((String, String, StopSignal?) throws -> Void)?
    var chmodImpl: ((String, UInt32) throws -> Void)?

    init(existingPaths: [String], directoryPaths: [String] = [], fileSizes: [String: Int64] = [:]) {
        state = OSAllocatedUnfairLock(
            initialState: State(
                existingPaths: Set(existingPaths.map(DiskPath.init)),
                directoryPaths: Set(directoryPaths.map(DiskPath.init))))
        self.fileSizes = Dictionary(uniqueKeysWithValues: fileSizes.map { (DiskPath($0.key), $0.value) })
        var children: [DiskPath: [String]] = [:]
        for path in existingPaths {
            let segments = path.split(separator: "/").map(String.init)
            for index in 1..<max(segments.count, 1) {
                let parent = DiskPath("/" + segments[0..<index].joined(separator: "/"))
                if !(children[parent] ?? []).contains(segments[index]) {
                    children[parent, default: []].append(segments[index])
                }
            }
        }
        childrenByDirectory = children
    }

    private func stats(_ path: DiskPath) throws -> WriteServiceStats {
        let (exists, directory) = state.withLock { ($0.existingPaths.contains(path), $0.directoryPaths.contains(path)) }
        guard exists else { throw codedError(.errno(ENOENT), "ENOENT: \(path)") }
        return WriteServiceStats(
            type: directory ? .directory : .file, size: fileSizes[path] ?? 0, mode: directory ? 0o755 : 0o644)
    }

    func lstat(_ path: DiskPath) throws -> WriteServiceStats { try stats(path) }
    func stat(_ path: DiskPath) throws -> WriteServiceStats { try stats(path) }
    func realpath(_ path: DiskPath) throws -> DiskPath { path }
    func readdir(_ path: DiskPath) throws -> [String] { (childrenByDirectory[path] ?? []).sorted() }
    func readlink(_ path: DiskPath) throws -> String { throw codedError(.errno(EINVAL), "EINVAL: \(path)") }

    func chmod(_ path: DiskPath, _ mode: UInt32) throws {
        try chmodImpl?(path.string, mode)
    }
    func utimes(_ path: DiskPath, _ atimeMs: Double, _ mtimeMs: Double) throws {}
    /// Only the mode goes over, as on a disk that keeps nothing else.
    func copyMetadata(_ source: DiskPath, _ destination: DiskPath) throws {
        try FolderMetadata.preserveMode(destination, try stats(source).mode, chmod)
    }
    func copyMetadataToRunInPlace(_ source: DiskPath, _ destination: DiskPath) throws {
        try copyMetadata(source, destination)
    }
    func setAcl(_ path: DiskPath, _ acl: String?) throws {}
    func trash(_ path: DiskPath) throws -> DiskPath? {
        throw noTrashHere()
    }
    func canModifyFolder(_ path: DiskPath) throws {}
    func flushToDisk(_ path: DiskPath, wholeDisk: Bool) throws {}

    func mkdir(_ path: DiskPath) throws {
        state.withLock {
            $0.existingPaths.insert(path)
            $0.directoryPaths.insert(path)
        }
    }

    func rm(_ path: DiskPath, recursive: Bool, force: Bool) throws {
        state.withLock {
            $0.existingPaths.remove(path)
            $0.directoryPaths.remove(path)
        }
    }

    func rmdir(_ path: DiskPath) throws {
        try rm(path, recursive: false, force: false)
    }

    func renameExclusive(_ from: DiskPath, _ to: DiskPath) throws {
        try state.withLock { state in
            if state.existingPaths.contains(to) {
                throw codedError(.errno(EEXIST), "EEXIST: \(to)")
            }
            func moved(_ paths: Set<DiskPath>) -> Set<DiskPath> {
                Set(
                    paths.map { path in
                        guard path == from || path.isInside(from) else { return path }
                        let rest = path.string.utf8.dropFirst(from.string.utf8.count)
                        return DiskPath(to.string + String(decoding: rest, as: UTF8.self))
                    })
            }
            state.existingPaths = moved(state.existingPaths)
            state.directoryPaths = moved(state.directoryPaths)
        }
    }

    func getFlags(_ path: DiskPath) throws -> UInt32 { 0 }
    func setFlags(_ path: DiskPath, _ flags: UInt32) throws {}

    func copyFile(
        _ source: DiskPath, _ destination: DiskPath, stop: StopSignal?, onProgress: (@Sendable (Int64) -> Void)?
    ) throws {
        if let copyFileImpl {
            return try copyFileImpl(source.string, destination.string, stop)
        }
        _ = state.withLock { $0.existingPaths.insert(destination) }
    }
}

/// Collects a service's events from any thread.
private final class Events: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: [CopyPasteProgressEvent]())

    func record(_ event: CopyPasteProgressEvent) { state.withLock { $0.append(event) } }
    var all: [CopyPasteProgressEvent] { state.withLock { $0 } }

    func terminal(_ operationId: String) -> CopyPasteProgressEvent? {
        let ends: Set<CopyPasteOperationStatus> = [.completed, .failed, .cancelled, .partial]
        return all.last { $0.operationId == operationId && ends.contains($0.status) }
    }

    func waitForTerminal(_ operationId: String) async -> CopyPasteProgressEvent? {
        _ = await waitFor { self.terminal(operationId) != nil }
        return terminal(operationId)
    }
}

/// Reviews a paste, then starts it with the default policy, as the window does.
private func startPaste(_ service: WriteService, _ mode: CopyPasteMode, _ sources: [String], into destination: String)
    async throws -> CopyPasteOperationHandle
{
    let report = try await service.analyze(
        CopyPasteAnalysisRequest(
            mode: mode, sourcePaths: sources.map(DiskPath.init), destinationDirectoryPath: DiskPath(destination)),
        signal: StopSignal())
    return try service.startCopyPaste(report: report, policy: .defaultCopyPaste)
}

/// A service on the disk itself, its events collected.
private func nativeService(_ operationId: String) -> (WriteService, Events) {
    let service = WriteService(.init(fileSystem: NativeWriteFileSystem(), createOperationId: { operationId }))
    let events = Events()
    _ = service.subscribe { events.record($0) }
    return (service, events)
}

struct WriteServicePasteTests {
    @Test func copiesSymlinksAsLinksDuringExecution() async throws {
        try await withTemporaryDirectory { root in
            try Disk.write(root.path + "/source/actual.txt", "hello")
            try Disk.makeDirectories(root.path + "/target")
            try Disk.symlink("actual.txt", root.path + "/source/alias.txt")
            let (service, events) = nativeService("symlink-op")

            _ = try await startPaste(service, .copy, [root.path + "/source/alias.txt"], into: root.path + "/target")

            _ = await events.waitForTerminal("symlink-op")
            #expect(try PosixFileSystem().readlink(DiskPath(root.path + "/target/alias.txt")) == "actual.txt")
        }
    }

    @Test func executesCutByCopyingFirstAndRemovingTheSourceAfterSuccess() async throws {
        try await withTemporaryDirectory { root in
            try Disk.write(root.path + "/source/notes.txt", "hello")
            try Disk.makeDirectories(root.path + "/target")
            let (service, events) = nativeService("cut-op")

            _ = try await startPaste(service, .cut, [root.path + "/source/notes.txt"], into: root.path + "/target")

            let terminal = await events.waitForTerminal("cut-op")
            #expect(terminal?.result?.status == .completed)
            #expect(Disk.read(root.path + "/target/notes.txt") == "hello")
            #expect(!Disk.exists(root.path + "/source/notes.txt"))
        }
    }

    @Test func supportsCooperativeCancellationAndReportsPartialCompletion() async throws {
        let fileSystem = PathSetWriteFileSystem(
            existingPaths: ["/target", "/source/one.txt", "/source/two.txt"], directoryPaths: ["/target"],
            fileSizes: ["/source/one.txt": 5, "/source/two.txt": 7])
        fileSystem.copyFileImpl = { source, _, stop in
            if source.hasSuffix("one.txt") {
                return
            }
            waitUntilStopped(stop)
            try stop?.throwIfStopped()
        }
        let service = WriteService(.init(fileSystem: fileSystem, createOperationId: { "cancel-op" }))
        let events = Events()
        _ = service.subscribe { events.record($0) }

        _ = try await startPaste(service, .copy, ["/source/one.txt", "/source/two.txt"], into: "/target")

        #expect(await waitFor { events.all.contains { $0.operationId == "cancel-op" && $0.completedItemCount == 1 } })
        #expect(service.cancelOperation("cancel-op"))

        let terminal = await events.waitForTerminal("cancel-op")
        #expect(terminal?.status == .partial)
        #expect(terminal?.result?.summary.completedItemCount == 1)
    }

    @Test func rejectsStartingASecondWriteOperationWhileOneIsAlreadyActive() async throws {
        let fileSystem = PathSetWriteFileSystem(
            existingPaths: ["/target", "/source/one.txt", "/source/two.txt"], directoryPaths: ["/target"],
            fileSizes: ["/source/one.txt": 5, "/source/two.txt": 7])
        // The first paste is still copying when the second is asked for.
        fileSystem.copyFileImpl = { source, _, stop in
            if source.hasSuffix("one.txt") {
                waitUntilStopped(stop)
                try stop?.throwIfStopped()
            }
        }
        let index = OSAllocatedUnfairLock(initialState: 0)
        let service = WriteService(
            .init(
                fileSystem: fileSystem,
                createOperationId: {
                    index.withLock { value in
                        value += 1
                        return "op-\(value)"
                    }
                }))

        _ = try await startPaste(service, .copy, ["/source/one.txt"], into: "/target")

        await #expect(throws: (any Error).self) {
            _ = try await startPaste(service, .copy, ["/source/two.txt"], into: "/target")
        }
        do {
            _ = try await startPaste(service, .copy, ["/source/two.txt"], into: "/target")
        } catch {
            #expect(errorMessage(error) == WriteServiceMessages.writeOperationBusy)
        }
        service.cancelOperation("op-1")
    }

    @Test func treatsUnsupportedChmodAsNonFatalDuringCopy() async throws {
        let fileSystem = PathSetWriteFileSystem(
            existingPaths: ["/target", "/source", "/source/run.sh"], directoryPaths: ["/target", "/source"],
            fileSizes: ["/source/run.sh": 11])
        fileSystem.chmodImpl = { _, _ in throw codedError(.errno(ENOTSUP), "Operation not supported") }
        let service = WriteService(.init(fileSystem: fileSystem, createOperationId: { "chmod-unsupported-op" }))
        let events = Events()
        _ = service.subscribe { events.record($0) }

        _ = try await startPaste(service, .copy, ["/source"], into: "/target")

        let terminal = await events.waitForTerminal("chmod-unsupported-op")
        #expect(terminal?.result?.status == .completed)
    }

    @Test func duplicatesADirectoryTreeWhenCopyPasteTargetsTheSameDirectory() async throws {
        try await withTemporaryDirectory { root in
            try Disk.write(root.path + "/workspace/source/nested/alpha.txt", "alpha")
            let (service, events) = nativeService("duplicate-dir-op")

            _ = try await startPaste(service, .copy, [root.path + "/workspace/source"], into: root.path + "/workspace")

            let terminal = await events.waitForTerminal("duplicate-dir-op")
            #expect(terminal?.result?.status == .completed)
            #expect(Disk.read(root.path + "/workspace/source copy/nested/alpha.txt") == "alpha")
        }
    }

    // The active slot is released before the terminal event goes out, so a subscriber reacting to completion can start
    // the next paste synchronously without hitting `writeOperationBusy`.
    @Test func releasesTheWriteSlotBeforeEmittingTheTerminalEvent() async throws {
        try await withTemporaryDirectory { root in
            try Disk.write(root.path + "/source/first.txt", "1")
            try Disk.write(root.path + "/source/second.txt", "2")
            try Disk.makeDirectories(root.path + "/target")
            let count = OSAllocatedUnfairLock(initialState: 0)
            let service = WriteService(
                .init(
                    fileSystem: NativeWriteFileSystem(),
                    createOperationId: {
                        count.withLock { value in
                            value += 1
                            return "seq-op-\(value)"
                        }
                    }))
            let firstReport = try await service.analyze(
                CopyPasteAnalysisRequest(
                    mode: .copy, sourcePaths: [root.path + "/source/first.txt"].map(DiskPath.init),
                    destinationDirectoryPath: DiskPath(root.path + "/target")),
                signal: StopSignal())
            let secondReport = try await service.analyze(
                CopyPasteAnalysisRequest(
                    mode: .copy, sourcePaths: [root.path + "/source/second.txt"].map(DiskPath.init),
                    destinationDirectoryPath: DiskPath(root.path + "/target")),
                signal: StopSignal())

            let events = Events()
            let secondStartError = OSAllocatedUnfairLock<String?>(initialState: nil)
            let unsubscribe = service.subscribe { [weak service] event in
                events.record(event)
                if event.operationId == "seq-op-1", event.status.isTerminal, let service {
                    do {
                        _ = try service.startCopyPaste(report: secondReport, policy: .defaultCopyPaste)
                    } catch {
                        secondStartError.withLock { $0 = errorMessage(error) }
                    }
                }
            }
            defer { unsubscribe() }

            _ = try service.startCopyPaste(report: firstReport, policy: .defaultCopyPaste)

            let firstEnd = await events.waitForTerminal("seq-op-1")
            #expect(firstEnd?.status == .completed)
            #expect(secondStartError.withLock { $0 } == nil)
            let secondEnd = await events.waitForTerminal("seq-op-2")
            #expect(secondEnd?.status == .completed)
            #expect(Disk.read(root.path + "/target/first.txt") == "1")
            #expect(Disk.read(root.path + "/target/second.txt") == "2")
        }
    }
}
