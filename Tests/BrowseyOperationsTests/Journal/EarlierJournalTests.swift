// Checks that a journal an earlier build wrote is read and acted on: the entries below are frozen, written by hand
// in the format the journal's own tests pin, and never made from what the code writes now
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyOperations

struct EarlierJournalTests {
    /// The entries as the app's journal wrote them on 2026-12-17, one of each kind it reads and one of a kind it
    /// doesn't, in its own order: `@ROOT@` stands for the folder they were in and `@DISK@` for `,"disk":"<its id>"`.
    /// Names composed ("caf\u{E9}"), decomposed ("cafe\u{301}", "Ame\u{301}lie") and beyond the basic plane
    /// (U+1F600) are written as their bytes, as the journal writes them.
    private static let frozenEntries = [
        #"{"id":"0011223344556677","stagingPath":"@ROOT@/.caf\#u{E9}.txt.browsey-0a1b2c3d","finalPath":"@ROOT@/caf\#u{E9}.txt","sourcePath":"@ROOT@/source/caf\#u{E9}.txt","moved":false,"staged":true@DISK@}"#,
        #"{"kind":"partial_file","id":"8899aabbccddeeff","partialPath":"@ROOT@/.cafe\#u{301} film.mov.browsey-11223344","finalPath":"@ROOT@/cafe\#u{301} film.mov"@DISK@}"#,
        #"{"kind":"batch_rename","id":"0123456789abcdef","items":[{"temporaryPath":"@ROOT@/trip/.browsey-rename-0a1b2c3d4e5f","originalPath":"@ROOT@/trip/\#u{1F600} a.jpg","newPath":"@ROOT@/trip/\#u{1F600} b.jpg"},{"temporaryPath":"@ROOT@/trip/.browsey-rename-a0b1c2d3e4f5","originalPath":"@ROOT@/trip/Ame\#u{301}lie.jpg","newPath":"@ROOT@/trip/Ame\#u{301}lie 2.jpg"}]@DISK@}"#,
        #"{"kind":"something_newer","id":"n","hiddenPath":"@ROOT@/.n\#u{E9}e\#u{301}\#u{1F600}.browsey-0a1b2c3d"@DISK@}"#,
    ]

    private func bytes(_ names: [String]) -> [[UInt8]] {
        names.map { Array($0.utf8) }.sorted { $0.lexicographicallyPrecedes($1) }
    }

    // Each entry is read back with its paths' bytes as they were, so writing it again gives the frozen text; recovery
    // then puts the Replace's copy in place, removes the part of a large file and puts the renamed items back, each
    // under its name as the entry spells it; the entry of a kind this build doesn't know is kept, its item untouched.
    @Test func recoveryActsOnAJournalAnEarlierBuildWrote() throws {
        try withTemporaryDirectory { directory in
            let root = directory.path
            let disk = NativeFS.diskId(of: DiskPath(root)).map { #","disk":"\#($0)""# } ?? ""
            let entries = Self.frozenEntries.map {
                $0.replacingOccurrences(of: "@ROOT@", with: root).replacingOccurrences(of: "@DISK@", with: disk)
            }
            let filePath = root + "/replace-journal.json"
            try Disk.write(filePath, "[" + entries.joined(separator: ",") + "]")
            try Disk.write(root + "/.caf\u{E9}.txt.browsey-0a1b2c3d", "new contents")
            try Disk.write(root + "/.cafe\u{301} film.mov.browsey-11223344", "part of it")
            try Disk.write(root + "/trip/.browsey-rename-0a1b2c3d4e5f", "a")
            try Disk.write(root + "/trip/.browsey-rename-a0b1c2d3e4f5", "b")
            let newerHidden = root + "/.n\u{E9}e\u{301}\u{1F600}.browsey-0a1b2c3d"
            try Disk.write(newerHidden, "only copy")

            let journal = FileWriteJournal.open(filePath)
            let read = journal.entries()
            #expect(read.map(\.id) == ["0011223344556677", "8899aabbccddeeff", "0123456789abcdef"])
            #expect(
                read.map { Array(JournalJSON.object($0.jsonObject).utf8) } == entries.prefix(3).map { Array($0.utf8) })

            let report = recoverWrites(journal, NativeWriteFileSystem(), logger: RecordingLogger().logger)

            #expect(journal.entries().isEmpty)
            #expect(Disk.read(root + "/caf\u{E9}.txt") == "new contents")
            #expect(
                bytes(Disk.list(root))
                    == bytes([
                        "caf\u{E9}.txt", "trip", "replace-journal.json", ".n\u{E9}e\u{301}\u{1F600}.browsey-0a1b2c3d",
                    ]))
            #expect(bytes(Disk.list(root + "/trip")) == bytes(["\u{1F600} a.jpg", "Ame\u{301}lie.jpg"]))
            #expect(Disk.read(root + "/trip/\u{1F600} a.jpg") == "a")
            #expect(Disk.read(root + "/trip/Ame\u{301}lie.jpg") == "b")
            #expect(report.notices.count == 1)
            #expect(Disk.read(newerHidden) == "only copy")
            // The newer entry stays in the file, as it was, for the build that wrote it.
            let text = try #require(Disk.read(filePath))
            let kept = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [NSDictionary])
            let newer = try #require(try JSONSerialization.jsonObject(with: Data(entries[3].utf8)) as? NSDictionary)
            #expect(kept == [newer])
            #expect(Array((kept.first?["hiddenPath"] as? String ?? "").utf8) == Array(newerHidden.utf8))
        }
    }
}
