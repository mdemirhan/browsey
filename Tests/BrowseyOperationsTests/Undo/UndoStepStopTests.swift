import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
// A step that sets the tags or the permissions of many items, one after another: Stop ends it between two items, what
// is left waits for the next Undo, and the progress moves item by item
import Darwin
import Foundation
import Testing
import os

@testable import BrowseyOperations

struct UndoStepStopTests {
    /// The Undo of `step`, stopped as it reaches the item at `stopAt`; with each place the progress was told.
    private func undoStopped(_ step: UndoStep, at stopAt: Int) -> (run: UndoRun, told: [(String, Int)]) {
        let signal = StopSignal()
        let told = OSAllocatedUnfairLock(initialState: [(String, Int)]())
        let options = UndoRunOptions(
            direction: .undo, fileSystem: NativeWriteFileSystem(), signal: signal,
            onStepStart: { path, done in
                let count = told.withLock { told in
                    told.append((path.string, done))
                    return told.count
                }
                // The step itself is told first, then each item after its first.
                if count == stopAt { signal.stop() }
            })
        let run = UndoExecution.runUndo([UndoUnit(steps: [step])], options)
        return (run, told.withLock { $0 })
    }

    @Test func stopsAChangeOfPermissionsBetweenTwoItemsAndLeavesTheRestForTheNextUndo() throws {
        try withTemporaryDirectory(prefix: "undo-stop") { root in
            let paths = (0..<5).map { "\(root.path)/\($0).txt" }
            for path in paths {
                try Data("x".utf8).write(to: URL(fileURLWithPath: path))
                #expect(chmod(path, 0o600) == 0)
            }
            let items = paths.map {
                PermissionsUndoItem(
                    path: DiskPath($0), id: nil, before: PermissionsSetting(mode: 0o644, locked: false, hidden: false),
                    after: PermissionsSetting(mode: 0o600, locked: false, hidden: false))
            }

            let (run, told) = undoStopped(.permissions(items: items), at: 3)

            #expect(run.cancelled)
            #expect(paths.map { Disk.lstat($0).map { $0.mode & 0o777 } } == [0o644, 0o644, 0o600, 0o600, 0o600])
            #expect(run.items.map(\.sourcePath?.string) == Array(paths.prefix(2)))
            #expect(run.leftover == [UndoUnit(steps: [.permissions(items: Array(items.suffix(3)))])])
            #expect(run.done == [UndoUnit(steps: [.permissions(items: items.prefix(2).map(\.reversed))])])
            #expect(told.map(\.0) == [paths[0], paths[1], paths[2]])
            #expect(told.map(\.1) == [0, 1, 2])
        }
    }

    @Test func stopsAChangeOfTagsBetweenTwoItemsAndLeavesTheRestForTheNextUndo() throws {
        try withTemporaryDirectory(prefix: "undo-stop") { root in
            let work = FinderTag(name: "Work", color: .blue)
            let paths = (0..<4).map { "\(root.path)/\($0).txt" }
            for path in paths {
                try Data("x".utf8).write(to: URL(fileURLWithPath: path))
                try FinderTags.write([work], to: DiskPath(path))
            }
            let items = paths.map {
                TagsUndoItem(path: DiskPath($0), id: nil, before: [], after: TagsWrite.undoTags([work]))
            }

            let (run, told) = undoStopped(.tags(items: items), at: 2)

            #expect(run.cancelled)
            #expect(paths.map { try? FinderTags.read(DiskPath($0)) } == [[], [work], [work], [work]])
            #expect(run.leftover == [UndoUnit(steps: [.tags(items: Array(items.suffix(3)))])])
            #expect(told.map(\.1) == [0, 1])
        }
    }
}
