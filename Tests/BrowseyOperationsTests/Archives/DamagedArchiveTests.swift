import BrowseyFoundation
import BrowseyTestSupport
// Archives that aren't what they say: cut short, counts and sizes that don't match what is there, names longer than
// a disk takes. Each fails and leaves nothing, or leaves out what can't be made and says so; none hangs or crashes
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

@Suite struct DamagedArchiveTests {
    typealias Folders = ArchiveFormatsTests.Folders

    /// Takes `archive` apart into `folder` as Extract does (in a hidden folder first, removed whatever happens): how
    /// many items were left out.
    static func extract(_ archive: String, into folder: String) throws -> Int64 {
        try WriteCoordinator.extractOne(
            DiskPath(archive), into: DiskPath(folder), NativeWriteFileSystem(), NativeArchive.Control()
        ).skipped
    }

    static func names(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
    }

    /// Cut short in the middle of an item's data (a download that stopped), each kind of archive fails, and nothing
    /// of what came out before the cut is left.
    @Test(arguments: [
        ("cut.tar", ["-c"]), ("cut.tar.gz", ["-cz"]), ("cut.tar.bz2", ["-cj"]), ("cut.tar.xz", ["-cJ"]),
        ("cut.7z", ["-c", "--format", "7zip"]), ("cut.zip", ["-c", "--format", "zip"]),
        ("cut.xar", ["-c", "--format", "xar"]),
    ])
    func anArchiveCutShortFailsAndLeavesNothing(name: String, options: [String]) throws {
        let folders = try Folders()
        defer { folders.directory.remove() }
        // Noise doesn't compress: the cut falls in its data whatever the format.
        try ArchivePipe.noise(400_000).write(to: URL(fileURLWithPath: "\(folders.source)/noise.bin"))
        let archive = try folders.archive(name, options, of: ["Photos", "noise.bin", "notes.txt"])
        let whole = try Data(contentsOf: URL(fileURLWithPath: archive))
        try whole.prefix(whole.count * 3 / 5).write(to: URL(fileURLWithPath: archive))
        #expect(throws: (any Error).self) { try Self.extract(archive, into: folders.out) }
        #expect(try Self.names(folders.out).isEmpty)
    }

    /// A tar whose item says it holds far more than the archive has (4 GB, here) fails once the data runs out, with
    /// nothing written beyond what was there and nothing left.
    @Test func anItemClaimingMoreThanTheArchiveHoldsFailsAndLeavesNothing() throws {
        let folders = try Folders()
        defer { folders.directory.remove() }
        var tar = TarBuilder()
        tar.add("first.txt", contents: "first")
        tar.add("big.bin", contents: String(repeating: "x", count: 4096))
        let archive = "\(folders.root)/big.tar"
        try tar.write(to: archive)
        var bytes = try Data(contentsOf: URL(fileURLWithPath: archive))
        // The second header's size field (at 1024 + 124): 4 GB in octal, with the header's checksum made again.
        let header = 1024
        let size = Array(String(4 << 30, radix: 8).utf8)
        let field = Array(String(repeating: "0", count: 11 - size.count).utf8) + size
        bytes.replaceSubrange((header + 124)..<(header + 135), with: field)
        bytes.replaceSubrange((header + 148)..<(header + 156), with: [UInt8](repeating: 0x20, count: 8))
        let sum = bytes[header..<(header + 512)].reduce(0) { $0 + Int($1) }
        let octal = Array(String(sum, radix: 8).utf8)
        bytes.replaceSubrange(
            (header + 148)..<(header + 156),
            with: Array(String(repeating: "0", count: 6 - octal.count).utf8) + octal + [0, 0x20])
        try bytes.write(to: URL(fileURLWithPath: archive))
        #expect(throws: (any Error).self) { try Self.extract(archive, into: folders.out) }
        #expect(try Self.names(folders.out).isEmpty)
    }

    /// A zip whose list of items says it holds thousands while it holds two: it is read by what is there, or fails
    /// and leaves nothing; it never makes up items.
    @Test func aZipClaimingMoreItemsThanItHoldsMakesUpNone() throws {
        let folders = try Folders()
        defer { folders.directory.remove() }
        var zip = ZipBuilder()
        zip.add(name: Array("one.txt".utf8), contents: "one")
        zip.add(name: Array("two.txt".utf8), contents: "two")
        let archive = "\(folders.root)/counted.zip"
        try zip.write(to: archive)
        var bytes = try Data(contentsOf: URL(fileURLWithPath: archive))
        // The end record is the last 22 bytes: its two counts of items, at 8 and 10, said as 65,535.
        let end = bytes.count - 22
        bytes.replaceSubrange((end + 8)..<(end + 12), with: [0xFF, 0xFF, 0xFF, 0xFF])
        try bytes.write(to: URL(fileURLWithPath: archive))
        do {
            #expect(try Self.extract(archive, into: folders.out) == 0)
            #expect(try Self.names(folders.out) == ["counted"])
            #expect(try Self.names("\(folders.out)/counted") == ["one.txt", "two.txt"])
        } catch {
            #expect(error is ArchiveError, "\(error)")
            #expect(try Self.names(folders.out).isEmpty)
        }
    }

    /// A name longer than a disk takes for one item (255 bytes), or a path longer than the system takes whole, is
    /// left out and counted; the archive's other items come out.
    @Test func namesTooLongForTheDiskAreLeftOutAndCounted() throws {
        let folders = try Folders()
        defer { folders.directory.remove() }
        let long = String(repeating: "n", count: 300)
        let deep = (0..<12).map { _ in String(repeating: "d", count: 100) }.joined(separator: "/")
        // The system's tar writes the long names in a header of their own (pax), as other tools do.
        let archive = "\(folders.root)/long.tar"
        try ArchiveOperationsTests.run(
            "/usr/bin/tar",
            [
                "-c", "-f", archive, "-s", ",^notes.txt$,\(long).txt,", "-s", ",^Photos/a.txt$,\(deep)/a.txt,",
                "notes.txt", "Photos/a.txt", "Photos/sub/b.txt",
            ],
            in: folders.source)
        let listed = try ArchiveOperationsTests.run("/usr/bin/tar", ["-tf", archive])
        #expect(listed.contains("\(long).txt") && listed.contains("\(deep)/a.txt"))
        #expect(try Self.extract(archive, into: folders.out) == 2)
        #expect(try Self.names(folders.out) == ["Photos"])
        #expect(try String(contentsOfFile: "\(folders.out)/Photos/sub/b.txt", encoding: .utf8) == "b")
    }

    /// Bytes that are no archive of any kind, or none at all, are unreadable and leave nothing.
    @Test(arguments: [0, 3, 512, 100_000]) func bytesThatAreNoArchiveAreUnreadable(count: Int) throws {
        let folders = try Folders()
        defer { folders.directory.remove() }
        let archive = "\(folders.root)/noise.zip"
        try ArchivePipe.noise(count).write(to: URL(fileURLWithPath: archive))
        let error = #expect(throws: ArchiveError.self) { try Self.extract(archive, into: folders.out) }
        #expect(error?.reason == .unreadable)
        #expect(try Self.names(folders.out).isEmpty)
    }
}
