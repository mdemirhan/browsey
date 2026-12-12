import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
import os

@testable import BrowseyFileSystem

/// The looks for a picture's sidecars go by its folder's names, read whole once while the folder stays as it was.
struct ListedSidecarsTests {
    /// Counts the folders read.
    private final class Reads: Sendable {
        let count = OSAllocatedUnfairLock(initialState: 0)
    }

    /// Names read by a clock an hour on, so a folder just made has settled; on a disk of this Mac's whose times say
    /// every change.
    private func listed(
        reads: Reads = Reads(), local: Bool = true, trusted: Bool = true, now: TimeInterval? = nil,
        readNames: (@Sendable (String) -> [String]?)? = nil
    ) -> ListedSidecars {
        ListedSidecars(
            now: { now ?? Date().timeIntervalSince1970 + 60 * 60 }, isLocal: { _ in local },
            trustsTimes: { _ in trusted },
            readNames: { folder in
                reads.count.withLock { $0 += 1 }
                return readNames.map { $0(folder) } ?? ListedSidecars.possibleSidecars(inFolder: folder)
            })
    }

    private func sidecar(_ url: URL, _ attributes: String) throws {
        let packet = """
            <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/"
             xmlns:tiff="http://ns.adobe.com/tiff/1.0/" \(attributes)/>
            </rdf:RDF></x:xmpmeta>
            """
        try Data(packet.utf8).write(to: url)
    }

    // A folder's names are read once and kept while it is as it was; a sidecar added, or the folder's time set back
    // after one was (as a sync or restore tool does), has them read again. A name the folder hasn't isn't looked for.
    @Test func aFoldersNamesAreReadOnceWhileItIsAsItWas() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let raw = root.appending("IMG_0150.ARW")
        #expect(TestPictures.write(raw.path, type: UTType.jpeg.identifier, width: 60, height: 40))
        let reads = Reads()
        let names = listed(reads: reads)
        #expect(names.names(besidePicture: raw.path) == [])
        #expect(names.names(besidePicture: raw.path) == [])
        #expect(reads.count.withLock { $0 } == 1)

        try sidecar(root.appending("IMG_0150.xmp"), #"tiff:Orientation="6" xmp:Rating="3""#)
        try Data("x".utf8).write(to: root.appending("IMG_0150.AAE"))
        let both = try #require(names.names(besidePicture: raw.path))
        #expect(both == [ListedSidecars.folded("IMG_0150.xmp"), ListedSidecars.folded("IMG_0150.AAE")])
        #expect(reads.count.withLock { $0 } == 2)
        #expect(XMPLookup.sidecars(ofPicture: raw.path, listed: both).count == 1)
        #expect(XMPLookup.otherSidecars(ofPicture: raw.path, listed: both).count == 1)
        // Names the folder hasn't are not looked for, though the files are there.
        #expect(XMPLookup.sidecars(ofPicture: raw.path, listed: []).isEmpty)
        #expect(XMPLookup.otherSidecars(ofPicture: raw.path, listed: []).isEmpty)

        // A third file, and the folder's modified time set back to what it was for the names just read: its changed
        // time still moved.
        let listedAt = try #require(FolderStamp.read(root.path)).modified
        try Data("x".utf8).write(to: root.appending("IMG_0150.pp3"))
        var times = [timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT)), listedAt]
        #expect(utimensat(AT_FDCWD, root.path, &times, 0) == 0)
        let restored = try #require(FolderStamp.read(root.path))
        #expect(restored.modified.tv_sec == listedAt.tv_sec && restored.modified.tv_nsec == listedAt.tv_nsec)
        #expect(names.names(besidePicture: raw.path)?.count == 3)
        #expect(reads.count.withLock { $0 } == 3)
    }

    // A folder changed less than 2 s before isn't read: its picture's sidecars are looked for name by name, and its
    // names are read once it has settled.
    @Test func aFolderChangedJustNowIsntRead() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let reads = Reads()
        let picture = root.appending("a.jpg").path
        let stamp = try #require(FolderStamp.read(root.path))
        let fresh = listed(reads: reads, now: stamp.lastChange + 1.5)
        #expect(fresh.names(besidePicture: picture) == nil)
        #expect(reads.count.withLock { $0 } == 0)
        let settled = listed(reads: reads, now: stamp.lastChange + 2.5)
        #expect(settled.names(besidePicture: picture) == [])
        #expect(reads.count.withLock { $0 } == 1)
    }

    // A share is looked in name by name: its listing may be one its client kept from before, which no time shows; so is
    // a disk whose times don't say every change (FAT, exFAT).
    @Test func aShareOrADiskWhoseTimesCanBeSetBackIsntRead() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let reads = Reads()
        let picture = root.appending("a.jpg").path
        #expect(listed(reads: reads, local: false).names(besidePicture: picture) == nil)
        #expect(listed(reads: reads, trusted: false).names(besidePicture: picture) == nil)
        #expect(reads.count.withLock { $0 } == 0)
        // This Mac's own disk is APFS.
        #expect(ListedSidecars.diskTrustsTimes(root.path))
    }

    // On the disks people use: APFS and HFS+ move a folder's changed time with every change, which can't be set back;
    // FAT and exFAT keep one time for both, which a sync tool sets back.
    @Test(.tags(.diskImage), .diskImages, arguments: [DiskImage.Kind.apfs, .hfs, .exfat, .fat32])
    func onlyDisksWhoseTimesSayEveryChangeAreRead(kind: DiskImage.Kind) async throws {
        try await DiskImage.withSharedVolume(kind) { folder in
            #expect(ListedSidecars.diskTrustsTimes(folder.path) == (kind == .apfs || kind == .hfs), "\(kind.rawValue)")
        }
    }

    // A picture or a possible sidecar named beyond ASCII has its sidecars looked for name by name: a disk may take such a
    // name for another (HFS+ passes over some characters, a disk that ignores case takes ẞ for SS and K for k). The
    // folder isn't read again for each.
    @Test func namesBeyondASCIIAreLookedForNameByName() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let reads = Reads()
        let names = listed(reads: reads)
        #expect(names.names(besidePicture: root.appending("STRA\u{1E9E}E.ARW").path) == nil)
        #expect(reads.count.withLock { $0 } == 0)
        #expect(names.names(besidePicture: root.appending("STRASSE.ARW").path) == [])
        let other = try TemporaryDirectory()
        defer { other.remove() }
        try Data("x".utf8).write(to: other.appending("STRA\u{1E9E}E.xmp"))
        #expect(names.names(besidePicture: other.appending("STRASSE.ARW").path) == nil)
        #expect(names.names(besidePicture: other.appending("STRASSE.ARW").path) == nil)
        #expect(reads.count.withLock { $0 } == 2)
    }

    // While a folder is being read, another look at it looks name by name rather than read it again.
    @Test func aFolderIsReadByOneLookAtATime() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let picture = root.appending("a.jpg").path
        let reads = Reads()
        let inner = OSAllocatedUnfairLock<Set<String>??>(initialState: nil)
        let holder = OSAllocatedUnfairLock<ListedSidecars?>(initialState: nil)
        let names = listed(
            reads: reads,
            readNames: { folder in
                let during = holder.withLock { $0 }?.names(besidePicture: picture)
                inner.withLock { $0 = .some(during) }
                return ListedSidecars.possibleSidecars(inFolder: folder)
            })
        holder.withLock { $0 = names }
        #expect(names.names(besidePicture: picture) == [])
        #expect(inner.withLock { $0 } == .some(nil))
        #expect(reads.count.withLock { $0 } == 1)
        holder.withLock { $0 = nil }
    }

    // A folder that can't be read to its end, or that changes while it is read, isn't kept: it is read again next time.
    @Test func aFolderReadPartlyOrChangedWhileReadIsntKept() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let picture = root.appending("a.jpg").path
        let reads = Reads()
        let failing = listed(reads: reads, readNames: { _ in nil })
        #expect(failing.names(besidePicture: picture) == nil)
        #expect(failing.names(besidePicture: picture) == nil)
        #expect(reads.count.withLock { $0 } == 2)
        let changing = listed(
            reads: reads,
            readNames: { folder in
                let names = ListedSidecars.possibleSidecars(inFolder: folder)
                try? Data("x".utf8).write(to: URL(fileURLWithPath: folder).appendingPathComponent("a.xmp"))
                return names
            })
        #expect(changing.names(besidePicture: picture) == nil)
        // Not a folder at all.
        #expect(listed().names(besidePicture: root.appending("nowhere/a.jpg").path) == nil)
    }

    // A folder put in the place of the one read, even at the same times, has its names read again.
    @Test func anotherFolderInItsPlaceIsReadAgain() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let shoot = root.appending("Shoot")
        try FileManager.default.createDirectory(at: shoot, withIntermediateDirectories: false)
        let reads = Reads()
        let names = listed(reads: reads)
        let picture = shoot.appendingPathComponent("a.jpg").path
        #expect(names.names(besidePicture: picture) == [])
        try FileManager.default.moveItem(at: shoot, to: root.appending("Old"))
        try FileManager.default.createDirectory(at: shoot, withIntermediateDirectories: false)
        try Data("x".utf8).write(to: shoot.appendingPathComponent("a.xmp"))
        #expect(names.names(besidePicture: picture)?.count == 1)
        #expect(reads.count.withLock { $0 } == 2)
    }

    // The names are every possible sidecar's, hidden ones too, never a folder's.
    @Test func theNamesAreEveryPossibleSidecarsHiddenOnesToo() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        for name in ["IMG_0001.JPG", "IMG_0001.XMP", "IMG_0002.pp3", "notes.txt", ".hidden.xmp", "flagged.xmp"] {
            try Data("x".utf8).write(to: root.appending(name))
        }
        #expect(chflags(root.appending("flagged.xmp").path, UInt32(UF_HIDDEN)) == 0)
        try FileManager.default.createDirectory(at: root.appending("Folder.xmp"), withIntermediateDirectories: false)
        let names = try #require(listed().names(besidePicture: root.appending("x.jpg").path))
        #expect(
            names == Set(["IMG_0001.XMP", "IMG_0002.pp3", ".hidden.xmp", "flagged.xmp"].map(ListedSidecars.folded)))
        #expect(
            ListedSidecars.possibleSidecars(inFolder: root.path)?.sorted()
                == [".hidden.xmp", "IMG_0001.XMP", "IMG_0002.pp3", "flagged.xmp"])
    }

    // A name may be a sidecar's by its extension, in any case, or by a letter beyond ASCII in it, which a disk may take
    // for another; nothing else.
    @Test func aSidecarsNameIsToldByItsExtension() {
        for name in [
            "a.xmp", "A.XMP", "b.Pp3", "IMG_0001.ARW.aae", "c.dop", "d.on1", "e.cos", "f.ACR", ".xmp", "a.x\u{200C}mp",
            "a.xmp\u{200C}", "Caf\u{E9}.xmp", "a.x\u{01}mp",
        ] {
            #expect(ListedSidecars.mayBeSidecar(name), "\(name)")
        }
        for name in [
            "a.xmpx", "a.xm", "a.jpg", "xmp", "a.", "", "a.xmp.jpg", "Caf\u{E9}.jpg", "R\u{E9}sum\u{E9}", "Icon\r",
        ] {
            #expect(!ListedSidecars.mayBeSidecar(name), "\(name)")
        }
    }

    // Plain names are one when compared whatever their case; the extension is added in the same form.
    @Test func plainNamesAreOneWhateverTheirCase() {
        #expect(ListedSidecars.folded("IMG_0001.xmp") == ListedSidecars.folded("img_0001.XMP"))
        #expect(ListedSidecars.folded("IMG_0001.xmp") != ListedSidecars.folded("IMG_0002.xmp"))
        #expect(ListedSidecars.folded(base: "img_0001", fileExtension: "xmp") == ListedSidecars.folded("IMG_0001.XMP"))
        #expect(ListedSidecars.isPlain("IMG_0001 (2).xmp") && !ListedSidecars.isPlain("Caf\u{E9}.xmp"))
        // HFS+ passes over some control characters, and finds a long name by one with # and its number.
        #expect(!ListedSidecars.isPlain("IMG\u{01}.xmp") && !ListedSidecars.isPlain("IMG\u{7F}.xmp"))
        #expect(!ListedSidecars.isPlain("A long picture name of many words#1A2B3C.ARW"))
    }
}
