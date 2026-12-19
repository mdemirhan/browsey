// A name the disk holds in bytes that aren't UTF-8, as a share of another system can: the listing and the search show
// it repaired, and mark it, so nothing acts on it by the path its repaired text makes.
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyFileSystem

/// "bad", a byte no UTF-8 has, ".txt".
private let badBytes: [UInt8] = Array("bad".utf8) + [0xFF] + Array(".txt".utf8)
/// What `badBytes` read as text: the byte repaired to U+FFFD.
private let repaired = "bad\u{FFFD}.txt"

/// A record as the native read makes one of `bytes`.
private func record(_ bytes: [UInt8]) -> DirectoryRecord {
    let name = DiskNames.read(bytes)
    return DirectoryRecord(name: name.text, type: .file, nameIsUnreadable: name.isUnreadable)
}

struct UnreadableNamesTests {
    @Test func bytesThatArentUTF8AreReadRepairedAndMarked() {
        let read = DiskNames.read(badBytes)
        #expect(read.text == repaired)
        #expect(read.isUnreadable)
    }

    // A valid name is never marked: plain, accented either way, or really holding U+FFFD.
    @Test func validNamesAreNotMarked() {
        for name in ["plain.txt", "caf\u{E9}.txt", "cafe\u{301}.txt", repaired, ""] {
            let read = DiskNames.read(Array(name.utf8))
            #expect(!read.isUnreadable, "\(DiskPath(name).debugDescription)")
            #expect(Array(read.text.utf8) == Array(name.utf8))
        }
    }

    // The listing marks the row of the bad bytes, and only it: not the item really named with U+FFFD beside it, which
    // shares its path, nor an accented one.
    @Test func theListingMarksOnlyTheRowOfTheBadBytes() async throws {
        let fake = FakeFileSystem()
        fake.statHandler = { path in fakeStats(directory: path == "/share", file: path != "/share", size: 3) }
        fake.lstatHandler = fake.statHandler
        fake.directory = { path in
            guard path == "/share" else { throw ExplorerError.system(code: ENOENT, path: path) }
            return [record(badBytes), record(Array(repaired.utf8)), record(Array("caf\u{E9}.txt".utf8))]
        }
        let service = DirectoryService(fileSystem: fake, cache: ResponseCache(), kinds: KindLabeler(describer: nil))
        let entries = try await service.snapshot(path: "/share").entries
        #expect(entries.count == 3)
        #expect(entries.filter { $0.nameIsUnreadable == true }.count == 1)
        #expect(entries.filter { $0.nameIsUnreadable == true }.map(\.path) == [DiskPath("/share/" + repaired)])
        #expect(entries.first { $0.name == "caf\u{E9}.txt" }?.nameIsUnreadable == nil)
    }

    // A search result is marked when its name, or a folder's on its path, isn't UTF-8; others aren't.
    @Test func theSearchMarksAResultWhosePathHasBadBytes() throws {
        let request = SearchRequest(rootPath: "/share", query: "", conditions: [])
        let walk = WalkSearchRuntime.Walk(
            rootPath: "/share", match: try SearchNameMatch(request), conditions: SearchConditionCheck([]), limit: 10,
            threads: 1)
        func keep(_ folder: [UInt8], _ name: [UInt8]) {
            let path = folder + [UInt8(ascii: "/")] + name
            path.withUnsafeBytes { bytes in
                _ = walk.keep(bytes, nameOffset: folder.count + 1, isFolder: false, isHidden: false, isLink: false)
            }
        }
        let share = Array("/share".utf8)
        keep(share, badBytes)
        keep(share + [UInt8(ascii: "/")] + badBytes, Array("inside.txt".utf8))
        keep(share, Array(repaired.utf8))
        keep(share, Array("caf\u{E9}.txt".utf8))
        let items = walk.items(from: 0).items
        #expect(items.map(\.nameIsUnreadable) == [true, true, false, false])
        #expect(items.map { SearchResults.entry($0).nameIsUnreadable } == [true, true, nil, nil])
    }
}
