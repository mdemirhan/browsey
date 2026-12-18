import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyOperations

private let disk = PosixFileSystem()
private let reader = StampReader(disk)

private func write(_ url: URL, _ text: String) throws {
    try Data(text.utf8).write(to: url)
}

private func makeFolder(_ url: URL) throws {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
}

struct ItemIdTests {
    @Test func isKnownOnlyWhenTheDiskGivesAUsableId() {
        #expect(itemIdOf(dev: 1, ino: 2) == ItemId(dev: 1, ino: 2))
        #expect(itemIdOf(dev: nil, ino: 2) == nil)
        // FAT and exFAT give empty files ids a number can't hold.
        #expect(itemIdOf(dev: 1, ino: UInt64.max) == nil)
    }

    @Test func isNullForAnItemThatCantBeRead() throws {
        try withTemporaryDirectory(prefix: "browsey-undo-ids") { root in
            #expect(readItemId(disk.lstat, DiskPath(root.appending("gone").path)) == nil)
        }
    }

    @Test func tellsTheSameItemOnlyByTwoKnownIds() {
        #expect(sameItemId(ItemId(dev: 1, ino: 2), ItemId(dev: 1, ino: 2)))
        #expect(!sameItemId(ItemId(dev: 1, ino: 2), ItemId(dev: 3, ino: 2)))
        #expect(!sameItemId(ItemId(dev: 1, ino: 2), ItemId(dev: 1, ino: 3)))
        #expect(!sameItemId(nil, nil))
        #expect(!sameItemId(ItemId(dev: 1, ino: 2), nil))
    }

    @Test func readsAFolderIdOncePerOperation() throws {
        try withTemporaryDirectory(prefix: "browsey-undo-ids") { root in
            var ids = FolderIds()
            var reads = 0
            let stat: (DiskPath) throws -> WriteServiceStats = { path in
                reads += 1
                return try disk.stat(path)
            }
            let first = ids.id(stat, DiskPath(root.path))
            let second = ids.id(stat, DiskPath(root.path))
            #expect(first != nil)
            #expect(first == second)
            #expect(reads == 1)
        }
    }
}

struct ReadItemStampTests {
    @Test func tellsFilesFoldersAndLinksApartAndCountsWhatAFolderHolds() throws {
        try withTemporaryDirectory(prefix: "browsey-undo-ids") { root in
            try write(root.appending("a.txt"), "abc")
            try makeFolder(root.appending("Folder"))
            try write(root.appending("Folder/inside.txt"), "")
            try FileManager.default.createSymbolicLink(
                atPath: root.appending("link").path, withDestinationPath: "a.txt")

            let file = try #require(readItemStamp(reader, DiskPath(root.appending("a.txt").path)))
            #expect(file.kind == .file && file.size == 3 && file.mtimeMs != nil && file.entryCount == nil)
            #expect(file.entryNames == nil)
            let folder = try #require(readItemStamp(reader, DiskPath(root.appending("Folder").path)))
            #expect(folder.kind == .directory && folder.size == nil && folder.mtimeMs != nil && folder.entryCount == 1)
            #expect(folder.entryNames != nil)
            let link = try #require(readItemStamp(reader, DiskPath(root.appending("link").path)))
            #expect(link.kind == .symlink && link.size == nil && link.mtimeMs != nil && link.entryCount == nil)
            #expect(link.entryNames == nil)
        }
    }

    @Test func doesntCountTheFilesFinderWritesIntoAFolderOnItsOwn() throws {
        try withTemporaryDirectory(prefix: "browsey-undo-ids") { root in
            let folder = root.appending("Folder")
            try makeFolder(folder)
            try write(folder.appendingPathComponent(".DS_Store"), "")
            try write(folder.appendingPathComponent("a.txt"), "")
            try write(folder.appendingPathComponent("._a.txt"), "")
            try write(folder.appendingPathComponent(".hidden"), "")
            // An item of its own: there is no "notes" beside it.
            try write(folder.appendingPathComponent("._notes"), "")

            #expect(readItemStamp(reader, DiskPath(folder.path))?.entryCount == 3)
        }
    }

    // A folder whose item was renamed holds as many items, but not the same ones.
    @Test func tellsAFolderWhoseItemsWereRenamedFromOneLeftAsItWas() throws {
        try withTemporaryDirectory(prefix: "browsey-undo-ids") { root in
            let folder = root.appending("Folder")
            try makeFolder(folder)
            try write(folder.appendingPathComponent("a.txt"), "")
            let before = readItemStamp(reader, DiskPath(folder.path))
            try write(folder.appendingPathComponent(".DS_Store"), "")
            #expect(readItemStamp(reader, DiskPath(folder.path))?.entryNames == before?.entryNames)
            try FileManager.default.moveItem(
                at: folder.appendingPathComponent("a.txt"), to: folder.appendingPathComponent("b.txt"))
            #expect(readItemStamp(reader, DiskPath(folder.path))?.entryNames != before?.entryNames)
        }
    }

    @Test func isNullForAnItemThatCantBeRead() throws {
        try withTemporaryDirectory(prefix: "browsey-undo-ids") { root in
            #expect(readItemStamp(reader, DiskPath(root.appending("gone").path)) == nil)
        }
    }

    @Test func leavesWhatItCantTellUnknown() {
        let folder = WriteServiceStats(type: .directory)
        #expect(
            readItemStamp(StampReader(lstat: { _ in folder }), "/Folder")
                == ItemStamp(kind: .directory, size: nil, mtimeMs: nil, entryCount: nil))
        let unreadable = StampReader(lstat: { _ in folder }, readdir: { _ in throw OperationError("EACCES") })
        #expect(readItemStamp(unreadable, "/Folder")?.entryCount == nil)
        let device = StampReader(lstat: { _ in WriteServiceStats(type: .other) })
        #expect(readItemStamp(device, "/dev/thing")?.kind == .other)
    }

    // The digest is SHA-1 of the names sorted by UTF-16 code unit and joined by NUL.
    @Test func digestsTheSortedNames() {
        // printf 'a.txt\0b.txt' | shasum
        #expect(digestOfNames(["b.txt", "a.txt"]) == "6ce2420bc45fdd0df9530431b9bd05b5c9a7daf1")
        // An astral character sorts before U+FFFD by UTF-16 code unit (a surrogate), after it by scalar.
        // printf '\xf0\x9f\x98\x80\0\xef\xbf\xbd' | shasum
        #expect(digestOfNames(["\u{FFFD}", "\u{1F600}"]) == "f08f3fdc79086d68de489b447e5022bd0d2417ee")
    }
}

struct StampWithoutIdTests {
    @Test func keepsHowAnItemLooksOnlyWhenItHasNoIdToGoBy() throws {
        try withTemporaryDirectory(prefix: "browsey-undo-ids") { root in
            try write(root.appending("a.txt"), "abc")
            let path = root.appending("a.txt").path
            #expect(stampWithoutId(reader, DiskPath(path), ItemId(dev: 1, ino: 2)) == nil)
            let stamp = try #require(stampWithoutId(reader, DiskPath(path), nil))
            #expect(stamp.kind == .file && stamp.size == 3)
            #expect(stampWithoutId(reader, DiskPath(root.appending("gone").path), nil) == nil)
        }
    }
}

struct UndoLogCodingTests {
    // The JSON has null for some keys without a value, and other optional keys only when set.
    @Test func encodesStepsInTheLogsShape() throws {
        let stamp = ItemStamp(kind: .file, size: 3, mtimeMs: 1.5, entryCount: nil)
        let log = UndoLog.undoable(units: [
            UndoUnit(steps: [
                .moved(.init(from: "/a", to: "/b", id: ItemId(dev: 1, ino: 2), itemKind: .file, parentId: nil)),
                .moved(
                    .init(
                        from: "/t", to: "/c", id: nil, itemKind: nil, parentId: nil, fromTrash: true, stamp: nil,
                        locked: true)),
                .created(path: "/n", id: nil, stamp: stamp),
                .trashed(from: "/x", trashPath: "/.Trash/x", id: nil, parentId: nil, stamp: stamp),
                .batchRenamed(items: [BatchRenamedItem(from: "/p", to: "/q", id: nil, itemKind: .directory)]),
            ])
        ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let text = String(decoding: try encoder.encode(log), as: UTF8.self)
        let expected =
            #"{"undoable":true,"units":[{"steps":["#
            + #"{"from":"\/a","id":{"dev":1,"ino":2},"itemKind":"file","kind":"moved","parentId":null,"to":"\/b"},"#
            + #"{"from":"\/t","fromTrash":true,"id":null,"itemKind":null,"kind":"moved","locked":true,"parentId":null,"#
            + #""stamp":null,"to":"\/c"},"#
            + #"{"id":null,"kind":"created","path":"\/n","stamp":{"entryCount":null,"kind":"file","mtimeMs":1.5,"#
            + #""size":3}},"#
            + #"{"from":"\/x","id":null,"kind":"trashed","parentId":null,"stamp":{"entryCount":null,"kind":"file","#
            + #""mtimeMs":1.5,"size":3},"trashPath":"\/.Trash\/x"},"#
            + #"{"items":[{"from":"\/p","id":null,"itemKind":"directory","to":"\/q"}],"kind":"batchRenamed"}]}]}"#
        #expect(text == expected.replacingOccurrences(of: "\\/", with: "/"))
        #expect(try JSONDecoder().decode(UndoLog.self, from: try encoder.encode(log)) == log)
        let refused = String(decoding: try encoder.encode(UndoLog.notUndoable(reason: .deletedForGood)), as: UTF8.self)
        #expect(refused == #"{"reason":"deleted_for_good","undoable":false}"#)
    }

    // A merge, its items' units, the folder it removed with what it had, and the folder an Undo made again: written
    // and read back as they were.
    @Test func writesAndReadsAMergeWithEverythingInIt() throws {
        let id = ItemId(dev: 1, ino: 2)
        let removed = RemovedFolder(
            path: "/src/F", id: id, parentId: ItemId(dev: 1, ino: 3),
            attributes: FolderAttributes(
                mode: 0o750, flags: 0x8000, mtimeMs: 1.5,
                extendedAttributes: ["com.apple.metadata:_kMDItemUserTags": Data([1, 2])],
                acl: "!#acl 1\n"))
        let inner = UndoStep.merged(
            .init(
                from: "/src/F/Sub", to: "/dst/F/Sub",
                units: [UndoUnit(steps: [.created(path: "/dst/F/Sub/a", id: nil, stamp: nil)])], removed: nil,
                made: MadeFolder(path: "/src/F/Sub", id: id, mtimeMs: nil)))
        let log = UndoLog.undoable(units: [
            UndoUnit(steps: [
                .merged(.init(from: "/src/F", to: "/dst/F", units: [UndoUnit(steps: [inner])], removed: removed))
            ])
        ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let text = String(decoding: try encoder.encode(log), as: UTF8.self)
        #expect(text.contains(#""kind":"merged""#))
        #expect(
            text.contains(
                #""removed":{"attributes":{"acl":"!#acl 1\n","extendedAttributes":{"com.apple.metadata:_kMDItemUserTags":"AQI="},"flags":32768,"mode":488,"mtimeMs":1.5},"id":{"dev":1,"ino":2},"parentId":{"dev":1,"ino":3},"path":"/src/F"}"#
            ))
        #expect(text.contains(#""made":{"id":{"dev":1,"ino":2},"mtimeMs":null,"path":"/src/F/Sub"}"#))
        #expect(try JSONDecoder().decode(UndoLog.self, from: try encoder.encode(log)) == log)
    }

    // A disk can keep "café" composed and decomposed as two items: a step about one is not a step about the other, and
    // each path is written and read back with its own bytes.
    @Test func keepsEachSpellingOfANameAndTellsTwinsApart() throws {
        func log(_ name: String) -> UndoLog {
            let path = DiskPath("/D/\(name)")
            let setting = PermissionsSetting(mode: 0o644, locked: false, hidden: false)
            let folder = RemovedFolder(
                path: path, id: nil, parentId: nil,
                attributes: FolderAttributes(mode: nil, flags: nil, mtimeMs: nil, extendedAttributes: nil, acl: nil))
            return .undoable(units: [
                UndoUnit(steps: [
                    .moved(.init(from: path, to: path, id: nil, itemKind: nil, parentId: nil)),
                    .created(path: path, id: nil, stamp: nil),
                    .trashed(from: path, trashPath: path, id: nil, parentId: nil, stamp: nil),
                    .batchRenamed(items: [BatchRenamedItem(from: path, to: path, id: nil, itemKind: nil)]),
                    .permissions(items: [PermissionsUndoItem(path: path, id: nil, before: setting, after: setting)]),
                    .tags(items: [
                        TagsUndoItem(path: path, id: nil, before: [], after: [UndoTag(name: "Red", color: 6)])
                    ]),
                    .merged(
                        .init(
                            from: path, to: path, units: [], removed: folder,
                            made: MadeFolder(path: path, id: nil, mtimeMs: nil))),
                ])
            ])
        }
        let (composed, decomposed) = ("caf\u{E9}", "cafe\u{301}")
        #expect(log(composed) != log(decomposed))
        for (name, twin) in [(composed, decomposed), (decomposed, composed)] {
            let data = try JSONEncoder().encode(log(name))
            #expect(data.firstRange(of: Data(name.utf8)) != nil)
            #expect(data.firstRange(of: Data(twin.utf8)) == nil)
            #expect(try JSONDecoder().decode(UndoLog.self, from: data) == log(name))
        }
    }
}
