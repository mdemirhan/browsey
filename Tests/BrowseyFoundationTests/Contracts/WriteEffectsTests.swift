import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFoundation

struct WriteEffectsTests {
    typealias Item = WriteEffectItem

    /// A small seeded generator, so a failure can be run again from its seed. It wraps in 64 bits.
    static func randomPaths(seed: Int, count: Int) -> [String] {
        var state = UInt64(seed)
        func next(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(limit))
        }
        let names = ["a", "b", "ab", "a b", ".Trash", "\u{E9}"]
        return (0..<count).map { _ in
            var path = ""
            for _ in 0..<next(5) {
                path += "/\(names[next(names.count)])"
            }
            // Now and then the odd forms a path can be written in.
            let form = next(10)
            return path.isEmpty ? "/" : form == 0 ? "\(path)/" : form == 1 ? "/\(path)" : path
        }
    }

    static func changed(
        _ items: [(String?, String?)], target: String? = nil, directory: String? = nil, trashed: [String] = []
    )
        -> [String]
    {
        WriteEffects.pathsChangedByWrite(
            targetPath: target.map(DiskPath.init), destinationDirectoryPath: directory.map(DiskPath.init),
            items: items.map { (sourcePath: $0.0.map(DiskPath.init), destinationPath: $0.1.map(DiskPath.init)) },
            trashedPaths: trashed.map(DiskPath.init)
        ).map(\.string)
    }

    // MARK: pathsChangedByWrite

    @Test func listsTheFolderWrittenIntoAndEveryItemMovedMadeOrRemoved() {
        let paths = Self.changed(
            [("/Users/demo/a.txt", "/Users/demo/Dest/a.txt"), ("/Users/demo/Old", nil)],
            target: "/Users/demo/Dest")
        #expect(paths.sorted() == ["/Users/demo/Dest", "/Users/demo/Old", "/Users/demo/a.txt"])
    }

    @Test func listsWhereInTheTrashTheItemsAReplaceMovedOutOfTheWayWent() {
        let paths = Self.changed(
            [("/Users/demo/a.txt", "/Users/demo/Dest/a.txt")], directory: "/Users/demo/Dest",
            trashed: ["/Users/demo/.Trash/a.txt"])
        #expect(paths.sorted() == ["/Users/demo/.Trash/a.txt", "/Users/demo/Dest", "/Users/demo/a.txt"])
    }

    @Test func leavesOutAPathInsideAnotherWhichChangesNothingItCovers() {
        for seed in 1...200 {
            let all = Self.randomPaths(seed: seed, count: 1 + seed % 9)
            let changed = Self.changed(all.map { ($0, nil) })
            for path in changed {
                #expect(
                    !changed.contains {
                        $0 != path && WriteEffects.isAffectedByChange(DiskPath(path), changedPaths: [DiskPath($0)])
                    })
            }
            for path in Self.randomPaths(seed: seed * 7_919, count: 40) {
                #expect(
                    WriteEffects.isAffectedByChange(DiskPath(path), changedPaths: changed.map(DiskPath.init))
                        == WriteEffects.isAffectedByChange(DiskPath(path), changedPaths: all.map(DiskPath.init)),
                    "seed \(seed), \(path) against \(all)")
            }
        }
    }

    @Test func keepsOnlyTheFolderOfACopyOfManyFiles() {
        var items: [(String?, String?)] = (0..<1_000).map {
            ("/Users/demo/Photos/\($0 % 100)/IMG_\($0).jpg", "/Volumes/Backup/Photos/\($0 % 100)/IMG_\($0).jpg")
        }
        items.append(("/Users/demo/Photos", "/Volumes/Backup/Photos"))
        let paths = Self.changed(items, directory: "/Volumes/Backup")
        #expect(paths.sorted() == ["/Users/demo/Photos", "/Volumes/Backup"])
    }

    @Test func skipsEmptyPathsAndKeepsFirstSeenOrder() {
        #expect(Self.changed([("", nil), (nil, "")], target: "") == [])
        #expect(Self.changed([("/b", "/a"), ("/a", "/b")]) == ["/b", "/a"])
    }

    // MARK: isAffectedByChange

    @Test func coversTheItemWhatHoldsItAndWhatIsInsideIt() {
        let changed = ["/Users/demo/Projects/app"]
        #expect(WriteEffects.isAffectedByChange("/Users/demo/Projects/app", changedPaths: changed.map(DiskPath.init)))
        #expect(WriteEffects.isAffectedByChange("/Users/demo/Projects", changedPaths: changed.map(DiskPath.init)))
        #expect(WriteEffects.isAffectedByChange("/", changedPaths: changed.map(DiskPath.init)))
        #expect(
            WriteEffects.isAffectedByChange("/Users/demo/Projects/app/src", changedPaths: changed.map(DiskPath.init)))
    }

    @Test func leavesFoldersBesideItAlone() {
        let changed = ["/Users/demo/Projects/app"]
        #expect(
            !WriteEffects.isAffectedByChange(
                "/Users/demo/Projects/application", changedPaths: changed.map(DiskPath.init)))
        #expect(!WriteEffects.isAffectedByChange("/Users/demo/Music", changedPaths: changed.map(DiskPath.init)))
    }

    // MARK: ChangeMatcher

    /// A change somewhere inside the path, never the path itself.
    static func holdsAny(_ path: String, _ changed: [String]) -> Bool {
        let prefix = path.hasSuffix("/") ? path : "\(path)/"
        return changed.contains { $0 != path && $0.hasPrefix(prefix) }
    }

    static func isAtOrInsideAny(_ path: String, _ changed: [String]) -> Bool {
        changed.contains {
            let prefix = $0.hasSuffix("/") ? $0 : "\($0)/"
            return path == $0 || path.hasPrefix(prefix)
        }
    }

    @Test func answersAsAskingAboutEachChangeInTurnDoes() {
        for seed in 1...200 {
            let changed = Self.randomPaths(seed: seed, count: 1 + seed % 7)
            let matcher = ChangeMatcher(changedPaths: changed.map(DiskPath.init))
            for path in Self.randomPaths(seed: seed * 7_919, count: 40) {
                #expect(
                    matcher.holdsChange(DiskPath(path)) == Self.holdsAny(path, changed), "seed \(seed), \(path) holds")
                #expect(
                    matcher.isAtOrInsideChange(DiskPath(path)) == Self.isAtOrInsideAny(path, changed),
                    "seed \(seed), \(path) at or inside")
                #expect(
                    matcher.isAffected(DiskPath(path))
                        == WriteEffects.isAffectedByChange(DiskPath(path), changedPaths: changed.map(DiskPath.init)),
                    "seed \(seed), \(path) affected")
            }
        }
    }

    // A change written with a "/" at its end holds what is in it, "/a//b" is inside "/a", a name that starts with a
    // combining mark is a name of its own, and "" holds every path from the top.
    @Test func aChangeHoldsWhatIsInsideItByItsBytes() {
        #expect(WriteEffects.isAffectedByChange("/a/b", changedPaths: ["/a/"]))
        #expect(WriteEffects.isAffectedByChange("/a//b", changedPaths: ["/a"]))
        #expect(!WriteEffects.isAffectedByChange("/ab", changedPaths: ["/a"]))
        #expect(WriteEffects.isAffectedByChange("/a/\u{301}b", changedPaths: ["/a"]))
        #expect(!WriteEffects.isAffectedByChange("/a\u{301}/b", changedPaths: ["/a"]))
        #expect(WriteEffects.isAffectedByChange("/a", changedPaths: [""]))
        #expect(WriteEffects.isAffectedByChange("/", changedPaths: ["/a"]))
        #expect(!WriteEffects.isAffectedByChange("/b", changedPaths: ["/a"]))
    }

    @Test func coversTheChangeWhatHoldsItAndWhatIsInsideItAndNothingBesideIt() {
        let matcher = ChangeMatcher(changedPaths: ["/Users/demo/Projects/app"])
        #expect(matcher.holdsChange("/Users/demo/Projects"))
        #expect(matcher.holdsChange("/"))
        #expect(!matcher.holdsChange("/Users/demo/Projects/app"))
        // Written with a "/" at the end, it still doesn't hold itself.
        #expect(!ChangeMatcher(changedPaths: ["/Users/demo/Projects/"]).holdsChange("/Users/demo/Projects/"))
        #expect(matcher.isAtOrInsideChange("/Users/demo/Projects/app"))
        #expect(matcher.isAtOrInsideChange("/Users/demo/Projects/app/src"))
        #expect(!matcher.isAffected("/Users/demo/Projects/application"))
        #expect(!matcher.isAffected("/Users/demo/Music"))
    }

    @Test func answersForManyPathsAgainstManyChangesQuickly() {
        // 40 million pairs: every pair asked about would take seconds.
        let changed = (0..<2_000).map { "/Users/demo/Projects/p\($0 % 50)/src/file\($0).ts" }
        let cached = (0..<20_000).map { "/Users/demo/Library/Caches/c\($0 % 500)/d\($0)/e" }
        // CPU time of this thread, not wall time, so a busy machine does not fail it.
        let (affected, seconds) = CPUTime.measureThread {
            let matcher = ChangeMatcher(changedPaths: changed.map(DiskPath.init))
            return cached.filter { matcher.isAffected(DiskPath($0)) }
        }
        // About 0.2 s of an unoptimized build; the bound only catches going back to every pair.
        #expect(seconds < 0.8, "\(seconds)")
        #expect(affected.isEmpty)
    }

    // MARK: itemsForOtherWindows

    static func item(_ source: String?, _ destination: String?, _ status: WriteItemEndStatus = .completed) -> Item {
        Item(sourcePath: source.map(DiskPath.init), destinationPath: destination.map(DiskPath.init), status: status)
    }

    @Test func leavesOutAnItemInAFolderAlreadyKnownToHoldWhatChanged() {
        let items = [
            Self.item("/a/F", "/b/F"), Self.item("/a/F/x", "/b/F/x"), Self.item("/a/F/y", "/b/F/y"),
            Self.item("/a/F/z", nil),
        ]
        #expect(
            WriteEffects.itemsForOtherWindows(action: .paste, targetPath: "/b", items: items) == Array(items[0..<2]))
    }

    @Test func takesAChangeWrittenWithATrailingSlashAsHoldingWhatIsInsideIt() {
        let items = [Self.item("/b/x", nil), Self.item("/b/y", nil)]
        #expect(WriteEffects.itemsForOtherWindows(action: .trash, targetPath: "/b/", items: items) == [])
    }

    @Test func keepsAnItemATabWouldFollowOnItsOwn() {
        let items = [Self.item("/a/F", "/b/F", .failed), Self.item("/a/F/x", "/b/F/x")]
        #expect(WriteEffects.itemsForOtherWindows(action: .moveTo, items: items) == items)
        #expect(WriteEffects.isFollowedMove(items[0], action: .batchRename))
        #expect(!WriteEffects.isFollowedMove(Self.item("/a", "/a"), action: .rename))
    }

    // A write of 100,000 items in one folder hands the other windows one of them, in time for the number of items:
    // each item's folder is told from the one before it by its bytes, with nothing made for it.
    @Test func leavesOutTheItemsOfALargeWriteQuickly() {
        let items = (0..<100_000).map { Self.item("/Users/demo/Big/file-\($0)", nil) }
        // CPU time of this thread, not wall time, so a busy machine does not fail it.
        let (kept, seconds) = CPUTime.measureThread {
            WriteEffects.itemsForOtherWindows(action: .trash, targetPath: "/Users/demo/Big", items: items)
        }
        #expect(kept.count == 1, "\(kept.count)")
        // About 0.07 s of an unoptimized build (0.2 s when each folder was an array of bytes of its own).
        #expect(seconds < 0.4, "\(seconds)")
    }

    // A move of 100,000 items from one folder into another changed 200,000 paths, none inside another: each folder
    // above them is looked at once, in time for the number of paths.
    @Test func findsWhatAWriteOfManyItemsChangedQuickly() {
        let items = (0..<100_000).map {
            (
                sourcePath: DiskPath?("/Users/demo/Big/file-\($0)"),
                destinationPath: DiskPath?("/Users/demo/Other/file-\($0)")
            )
        }
        // CPU time of this thread, not wall time, so a busy machine does not fail it.
        let (changed, seconds) = CPUTime.measureThread { WriteEffects.pathsChangedByWrite(items: items) }
        #expect(changed.count == 200_000)
        // About 0.33 s of an unoptimized build (0.5 s when each folder was an array of bytes of its own).
        #expect(seconds < 1, "\(seconds)")
    }

    @Test func goesByTheNamesAloneForPathsThatArentAbsolute() {
        let items = [Self.item("x", nil), Self.item("x", nil), Self.item("y", "")]
        let kept = WriteEffects.itemsForOtherWindows(action: .trash, items: items)
        #expect(kept == [items[0], items[2]])
    }

    // MARK: Golden

    struct GoldenItem: Codable, Sendable {
        let sourcePath: String?
        let destinationPath: String?
        let status: String?
    }

    struct GoldenInput: Codable, Sendable {
        let fn: String
        let targetPath: String?
        let destinationDirectoryPath: String?
        let items: [GoldenItem]?
        let trashedPaths: [String]?
        let path: String?
        let changed: [String]?
        let action: String?
        let item: GoldenItem?
    }

    struct GoldenOutput: Codable, Equatable, Sendable {
        var paths: [String]?
        var value: Bool?
        var matcher: [Bool]?
        var indices: [Int]?
    }

    /// The golden's item, with its status as the item's own (a missing one is "completed").
    static func effectItem(_ item: GoldenItem) -> Item {
        guard let name = item.status else {
            return Item(
                sourcePath: item.sourcePath.map(DiskPath.init), destinationPath: item.destinationPath.map(DiskPath.init)
            )
        }
        guard let status = WriteItemEndStatus(rawValue: name) else {
            Issue.record("unknown item status \(name) in the golden")
            return Item(
                sourcePath: item.sourcePath.map(DiskPath.init), destinationPath: item.destinationPath.map(DiskPath.init)
            )
        }
        return Item(
            sourcePath: item.sourcePath.map(DiskPath.init), destinationPath: item.destinationPath.map(DiskPath.init),
            status: status)
    }

    /// The golden's action, by its name in the file: "delete" is Delete Immediately.
    static func action(_ name: String?) -> WriteOperationAction? {
        guard let name else {
            Issue.record("no action in the golden case")
            return nil
        }
        guard let action = name == "delete" ? .deleteImmediately : WriteOperationAction(rawValue: name) else {
            Issue.record("unknown action \(name) in the golden")
            return nil
        }
        return action
    }

    /// An item that remembers its place, since equal items are told apart in the golden by identity.
    struct Indexed: WrittenItem {
        let index: Int
        let item: Item
        var sourcePath: DiskPath? { item.sourcePath }
        var destinationPath: DiskPath? { item.destinationPath }
        var status: WriteItemEndStatus { item.status }
    }

    static func run(_ input: GoldenInput) -> GoldenOutput {
        var output = GoldenOutput()
        switch input.fn {
        case "pathsChangedByWrite":
            output.paths = WriteEffects.pathsChangedByWrite(
                targetPath: input.targetPath.map(DiskPath.init),
                destinationDirectoryPath: input.destinationDirectoryPath.map(DiskPath.init),
                items: (input.items ?? []).map {
                    (
                        sourcePath: $0.sourcePath.map(DiskPath.init),
                        destinationPath: $0.destinationPath.map(DiskPath.init)
                    )
                },
                trashedPaths: (input.trashedPaths ?? []).map(DiskPath.init)
            ).map(\.string)
        case "isAffectedByChange":
            output.value = WriteEffects.isAffectedByChange(
                DiskPath(input.path ?? ""), changedPaths: (input.changed ?? []).map(DiskPath.init))
        case "changeMatcher":
            let matcher = ChangeMatcher(changedPaths: (input.changed ?? []).map(DiskPath.init))
            let path = DiskPath(input.path ?? "")
            output.matcher = [matcher.holdsChange(path), matcher.isAtOrInsideChange(path), matcher.isAffected(path)]
        case "isFollowedMove":
            guard let action = action(input.action) else { break }
            output.value = input.item.map { WriteEffects.isFollowedMove(effectItem($0), action: action) }
        case "itemsForOtherWindows":
            guard let action = action(input.action) else { break }
            let items = (input.items ?? []).enumerated().map { Indexed(index: $0.offset, item: effectItem($0.element)) }
            let kept = WriteEffects.itemsForOtherWindows(
                action: action, targetPath: input.targetPath.map(DiskPath.init), items: items
            ).map(\.index)
            output.indices = kept
        default:
            Issue.record("unknown golden function \(input.fn)")
        }
        return output
    }

    @Test func effectsMatchTheGoldenFile() throws {
        let cases: [GoldenCase<GoldenInput, GoldenOutput>] = try Golden.load(suite: "write-effects")
        #expect(cases.count == 57)
        Golden.expectMatches(cases) { Self.run($0) }
    }
}
