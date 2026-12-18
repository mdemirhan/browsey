// A paste, a rename and a Trash, each undone, on a disk that keeps "café" composed and decomposed as two items
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyOperations

/// The stand-in disk as the local operations and Undo use it: what it doesn't keep (a file's contents, an archive)
/// isn't asked of it here.
extension MockWriteServiceFileSystem: UndoFileSystem {
    func itemSize(_ path: DiskPath) throws -> ItemSize {
        let stats = try lstat(path)
        return ItemSize(
            kind: stats.isDirectory ? .folder : .file, sizeBytes: stats.size, diskBytes: stats.size,
            dev: stats.dev ?? 1)
    }

    func writeNewFile(_ path: DiskPath, _ contents: Data) throws {
        throw OperationError("writeNewFile isn't used by these tests")
    }

    func openArchive(_ path: DiskPath) throws -> Int32 {
        throw OperationError("openArchive isn't used by these tests")
    }
}

/// Every write that names an item names the one asked for, never its twin, and Undo puts back only that one. Each
/// test changes one of the two and checks the other is where it was, as it was.
@MainActor
@Suite(.localOperationHang) struct TwinsThroughTheWritesTests {
    private let composed: DiskPath = "/T/caf\u{E9}"
    private let decomposed: DiskPath = "/T/cafe\u{301}"

    /// The two twins (of different sizes, so each is told by its own), a folder to paste into, and a Trash that keeps
    /// what it is given. Names are compared byte for byte: the disk keeps both spellings.
    private func disk() -> MockWriteServiceFileSystem {
        let fileSystem = MockWriteServiceFileSystem([
            ("/T", .directory()), (composed.string, .file(size: 1)), (decomposed.string, .file(size: 2)),
            ("/D", .directory()), ("/.Trash", .directory()),
        ])
        fileSystem.foldImpl = { $0 }
        fileSystem.enableTrash()
        let count = Locked(0)
        fileSystem.trashImpl = { [unowned fileSystem] path in
            count.mutate { $0 += 1 }
            let there = "/.Trash/\(count.value)-\(NodePath.basename(path))"
            try fileSystem.renameDirectly(path, there)
            return there
        }
        return fileSystem
    }

    /// Every item and its size, by its exact path.
    private func items(_ fileSystem: MockWriteServiceFileSystem) -> [DiskPath: Int64?] {
        var all: [DiskPath: Int64?] = [:]
        for path in fileSystem.paths where !path.hasPrefix("/.Trash/") {
            all[DiskPath(path)] = try? fileSystem.lstat(DiskPath(path)).size
        }
        return all
    }

    private func coordinator(_ fileSystem: MockWriteServiceFileSystem) -> (WriteCoordinator, UndoHistory) {
        let history = UndoHistory()
        let coordinator = WriteCoordinator(
            writeService: StubWriteService(), fileSystem: fileSystem,
            options: WriteCoordinatorOptions(
                homePath: "/Users/demo", recordUndo: { history.record($0) }, undoHistory: history))
        return (coordinator, history)
    }

    private func undo(_ coordinator: WriteCoordinator, _ window: TestWindow) async throws -> WriteOperationEvent {
        let prepared = try await coordinator.prepareUndo(.undo)
        let ticket = try #require(prepared.ticket)
        return await window.ended(try await coordinator.startUndo(ticket: ticket, window: window).operationId)
    }

    @Test func pastesOneTwinAndUndoTakesOnlyItsCopyAway() async throws {
        let fileSystem = disk()
        let before = items(fileSystem)
        let run = try await runPaste(mode: .copy, sources: [composed.string], into: "/D", fileSystem: fileSystem)
        let made: DiskPath = "/D/caf\u{E9}"
        #expect(items(fileSystem)[made] == .some(1))
        #expect(items(fileSystem)["/D/cafe\u{301}"] == nil)
        guard case .undoable(let units)? = run.result?.undoLog else {
            Issue.record("Not undoable: \(String(describing: run.result?.undoLog))")
            return
        }
        let undone = UndoExecution.runUndo(units, UndoRunOptions(direction: .undo, fileSystem: fileSystem))
        #expect(undone.items.map(\.status) == [.completed])
        #expect(items(fileSystem) == before)
    }

    @Test func renamesOneTwinAndUndoNamesOnlyItBack() async throws {
        let fileSystem = disk()
        let before = items(fileSystem)
        let (coordinator, _) = coordinator(fileSystem)
        let window = TestWindow()
        let renamed = await window.ended(
            try await coordinator.rename(sourcePath: decomposed, destinationName: "other", window: window)
                .operationId)
        #expect(renamed.status == .completed)
        #expect(items(fileSystem)[composed] == .some(1))
        #expect(items(fileSystem)[decomposed] == nil)
        #expect(items(fileSystem)["/T/other"] == .some(2))
        #expect(try await undo(coordinator, window).status == .completed)
        #expect(items(fileSystem) == before)
        await coordinator.shutDown()
    }

    @Test func trashesOneTwinAndUndoPutsOnlyItBack() async throws {
        let fileSystem = disk()
        let before = items(fileSystem)
        let (coordinator, _) = coordinator(fileSystem)
        let window = TestWindow()
        let trashed = await window.ended(
            try await coordinator.trash(paths: [composed], window: window).operationId)
        #expect(trashed.status == .completed)
        #expect(items(fileSystem)[composed] == nil)
        #expect(items(fileSystem)[decomposed] == .some(2))
        #expect(try await undo(coordinator, window).status == .completed)
        #expect(items(fileSystem) == before)
        await coordinator.shutDown()
    }
}
