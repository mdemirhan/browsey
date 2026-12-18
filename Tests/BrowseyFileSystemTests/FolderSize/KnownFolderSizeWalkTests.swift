import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFileSystem

/// root/ a.txt (10), outer/ b.txt (20), sub/ c.txt (5), deep/ d.txt (100)
private func makeTree(_ root: String) throws {
    try makeFolder("\(root)/outer/sub/deep")
    try write("\(root)/a.txt", 10)
    try write("\(root)/outer/b.txt", 20)
    try write("\(root)/outer/sub/c.txt", 5)
    try write("\(root)/outer/sub/deep/d.txt", 100)
}

/// Totals no walk of the tree could give, so a total that has them took them.
private let planted = FolderTotals(
    sizeBytes: 1_000_000, diskBytes: 2_000_000, fileCount: 70, folderCount: 9, partial: .noAccess)

extension RealWalks {
    @MainActor @Suite struct KnownFolderSizeWalkTests {
        @Test func aKnownSizeIsCountedInsteadOfWalked() async throws {
            try await withTemporaryDirectory(prefix: "known-size-walk") { directory in
                let root = directory.path
                try makeTree(root)
                let full = try await measure(NativeFolderSize(), root)
                let sub = try #require(full.dirs["\(root)/outer/sub"])
                let dev = try #require(full.result.dev)

                let walk = try await measure(
                    NativeFolderSize(), root, background: true,
                    known: [KnownFolderSize(path: "\(root)/outer/sub", totals: planted, dev: dev)])

                #expect(walk.result.taken == ["\(root)/outer/sub"])
                #expect(walk.result.total == full.result.total - sub.sizeBytes + planted.sizeBytes)
                #expect(walk.result.diskTotal == full.result.diskTotal - sub.diskBytes + planted.diskBytes)
                #expect(walk.result.fileCount == full.result.fileCount - sub.fileCount + planted.fileCount)
                #expect(walk.result.folderCount == full.result.folderCount - sub.folderCount + planted.folderCount)
                #expect(walk.result.partial == .noAccess)
                // A folder in between counts it too, and nothing inside it is walked or reported.
                let outer = try #require(walk.dirs["\(root)/outer"])
                let fullOuter = try #require(full.dirs["\(root)/outer"])
                #expect(outer.sizeBytes == fullOuter.sizeBytes - sub.sizeBytes + planted.sizeBytes)
                #expect(outer.folderCount == fullOuter.folderCount - sub.folderCount + planted.folderCount)
                #expect(outer.partial == .noAccess)
                #expect(walk.dirs["\(root)/outer/sub"] == nil)
                #expect(walk.dirs["\(root)/outer/sub/deep"] == nil)
            }
        }

        @Test func aSizeOfAnotherDiskIsWalked() async throws {
            try await withTemporaryDirectory(prefix: "known-size-walk") { directory in
                let root = directory.path
                try makeTree(root)
                let full = try await measure(NativeFolderSize(), root)
                let dev = try #require(full.result.dev)

                let walk = try await measure(
                    NativeFolderSize(), root, background: true,
                    known: [KnownFolderSize(path: "\(root)/outer/sub", totals: planted, dev: dev + 1)])

                #expect(walk.result.taken.isEmpty)
                #expect(walk.result.total == full.result.total)
                #expect(walk.result.folderCount == full.result.folderCount)
            }
        }

        @Test func aLinkToAFolderIsntTakenForTheFolder() async throws {
            try await withTemporaryDirectory(prefix: "known-size-walk") { directory in
                let root = directory.path
                try makeTree(root)
                try FileManager.default.createSymbolicLink(
                    atPath: "\(root)/linked", withDestinationPath: "\(root)/outer/sub")
                let full = try await measure(NativeFolderSize(), root)
                let dev = try #require(full.result.dev)

                let walk = try await measure(
                    NativeFolderSize(), root, background: true,
                    known: [KnownFolderSize(path: "\(root)/linked", totals: planted, dev: dev)])

                #expect(walk.result.taken.isEmpty)
                #expect(walk.result.total == full.result.total)
                #expect(walk.result.fileCount == full.result.fileCount)
            }
        }

        @Test func onlyTheSizesMetAreTaken() async throws {
            try await withTemporaryDirectory(prefix: "known-size-walk") { directory in
                let root = directory.path
                try makeTree(root)
                let full = try await measure(NativeFolderSize(), root)
                let dev = try #require(full.result.dev)

                // One gone, one spelled otherwise than the folder, one met.
                let walk = try await measure(
                    NativeFolderSize(), root, background: true,
                    known: [
                        KnownFolderSize(path: "\(root)/gone", totals: planted, dev: dev),
                        KnownFolderSize(path: "\(root)/Outer", totals: planted, dev: dev),
                        KnownFolderSize(path: "\(root)/outer/sub/deep", totals: planted, dev: dev),
                    ])

                #expect(walk.result.taken == ["\(root)/outer/sub/deep"])
                let deep = try #require(full.dirs["\(root)/outer/sub/deep"])
                #expect(walk.result.total == full.result.total - deep.sizeBytes + planted.sizeBytes)
            }
        }

        @Test func aSizeIsTakenUnderTheSpellingTheDiskHoldsOnly() async throws {
            try await withTemporaryDirectory(prefix: "known-size-walk") { directory in
                let root = directory.path
                // The folder's name with its accent as two characters, as the disk keeps it.
                let held = "\(root)/cafe\u{301}"
                try makeFolder(held)
                try write("\(held)/a.txt", 10)
                let full = try await measure(NativeFolderSize(), root)
                let dev = try #require(full.result.dev)

                let otherSpelling = try await measure(
                    NativeFolderSize(), root, background: true,
                    known: [KnownFolderSize(path: "\(root)/caf\u{E9}", totals: planted, dev: dev)])
                #expect(otherSpelling.result.taken.isEmpty)
                #expect(otherSpelling.result.total == full.result.total)

                let heldSpelling = try await measure(
                    NativeFolderSize(), root, background: true,
                    known: [KnownFolderSize(path: DiskPath(held), totals: planted, dev: dev)])
                #expect(heldSpelling.result.taken == [DiskPath(held)])
            }
        }
    }
}
