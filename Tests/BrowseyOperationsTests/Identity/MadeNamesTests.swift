// What a write made is named as its disk holds it: as made on APFS, as the disk answers on HFS+, FAT32 and exFAT
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

/// "café" typed, its "é" one scalar, and as HFS+ stores it, an "e" and its accent.
private let typed = "caf\u{E9}"
private let decomposed = "cafe\u{301}"

/// A disk of a given kind that counts how often its kind is asked.
private final class KindOfDisk: ReadOnlyWriteFileSystem, @unchecked Sendable {
    let kind: String?
    private let lock = NSLock()
    private var asked = 0

    init(_ kind: String?) { self.kind = kind }

    var askedCount: Int { lock.withLock { asked } }

    func fileSystemType(_ path: DiskPath) -> String? {
        lock.withLock { asked += 1 }
        return kind
    }

    func lstat(_ path: DiskPath) throws -> WriteServiceStats { throw codedError(.errno(ENOENT)) }
    func stat(_ path: DiskPath) throws -> WriteServiceStats { throw codedError(.errno(ENOENT)) }
    func realpath(_ path: DiskPath) throws -> DiskPath { path }
    func readdir(_ path: DiskPath) throws -> [String] { [] }
    func readlink(_ path: DiskPath) throws -> String { throw codedError(.errno(EINVAL)) }
}

/// Names asked of the disk, answered as HFS+ answers for a name it decomposes; nil once told to say nothing.
private final class NamesAsked: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [DiskPath] = []
    let answers: Bool

    init(answers: Bool = true) { self.answers = answers }

    var paths: [DiskPath] { lock.withLock { asked } }

    func names() -> MadeNames {
        MadeNames { path in
            self.lock.withLock { self.asked.append(path) }
            return self.answers ? path.name.decomposedStringWithCanonicalMapping : nil
        }
    }
}

/// An HFS+ disk whose answers for the folder "/Slow" wait until let go, as a share that stopped answering does: its
/// kind (`slowKind`), or what it names an item (`slowName`).
private final class SlowDisk: ReadOnlyWriteFileSystem, @unchecked Sendable {
    let slowKind: Bool
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var asked = 0

    init(slowKind: Bool) { self.slowKind = slowKind }

    var askedCount: Int { lock.withLock { asked } }

    func wait(_ path: DiskPath) {
        guard path == "/Slow" || path.parent == "/Slow" else { return }
        entered.signal()
        release.wait()
    }

    func fileSystemType(_ path: DiskPath) -> String? {
        lock.withLock { asked += 1 }
        if slowKind { wait(path) }
        return "hfs"
    }

    func names() -> RunMadeNames {
        RunMadeNames { path in
            if !self.slowKind { self.wait(path) }
            return path.name.decomposedStringWithCanonicalMapping
        }
    }

    func lstat(_ path: DiskPath) throws -> WriteServiceStats { throw codedError(.errno(ENOENT)) }
    func stat(_ path: DiskPath) throws -> WriteServiceStats { throw codedError(.errno(ENOENT)) }
    func realpath(_ path: DiskPath) throws -> DiskPath { path }
    func readdir(_ path: DiskPath) throws -> [String] { [] }
    func readlink(_ path: DiskPath) throws -> String { throw codedError(.errno(EINVAL)) }
}

struct MadeNamesTests {
    // A name with nothing beyond ASCII has one spelling: the disk isn't looked at, whatever its kind.
    @Test func neverLooksAtANameOfOnlyASCII() {
        let disk = KindOfDisk("msdos")
        let asked = NamesAsked()
        var names = asked.names()
        #expect(names.held("/D/plain.txt", disk) == "/D/plain.txt")
        #expect(names.held("/D/\(typed)/plain.txt", disk) == "/D/\(typed)/plain.txt")
        #expect(disk.askedCount == 0)
        #expect(asked.paths.isEmpty)
    }

    // APFS keeps a name as it was made: its kind is read once for the folder, and nothing else is asked.
    @Test func keepsANameAsMadeOnAPFSLookingOncePerFolder() {
        let disk = KindOfDisk("apfs")
        var names = MadeNames()
        for index in 0..<100 {
            let path = DiskPath("/D/\(typed) \(index)")
            #expect(names.held(path, disk) == path)
        }
        #expect(disk.askedCount == 1)
    }

    // HFS+, exFAT and FAT32 are asked what they name the item, once for each name.
    @Test(arguments: ["hfs", "exfat", "msdos"]) func asksTheDiskForTheName(kind: String) {
        let asked = NamesAsked()
        var names = asked.names()
        #expect(names.held(DiskPath("/D/\(typed).txt"), KindOfDisk(kind)) == DiskPath("/D/\(decomposed).txt"))
        #expect(asked.paths == [DiskPath("/D/\(typed).txt")])
    }

    // A disk that can't say (the item gone, the call refused): the name is kept as made.
    @Test func keepsANameAsMadeWhenTheDiskCantSay() {
        let path = DiskPath("/D/\(typed).txt")
        var names = NamesAsked(answers: false).names()
        #expect(names.held(path, KindOfDisk("hfs")) == path)
    }

    // An answer that isn't another spelling of the same name (another case, another name): the name is kept as made.
    @Test(arguments: ["CAFE\u{301}.txt", "other.txt"])
    func keepsANameAsMadeWhenTheDiskAnswersAnotherName(answer: String) {
        let path = DiskPath("/D/\(typed).txt")
        var names = MadeNames { _ in answer }
        #expect(names.held(path, KindOfDisk("hfs")) == path)
    }

    // A disk not known (a network share), or one that doesn't say, is taken at its word.
    @Test func takesAnyOtherDiskAtItsWord() {
        #expect(MadeNames.held(DiskPath("/D/\(typed)"), KindOfDisk("smbfs")) == DiskPath("/D/\(typed)"))
        #expect(MadeNames.held(DiskPath("/D/\(typed)"), KindOfDisk(nil)) == DiskPath("/D/\(typed)"))
    }

    // A run's names asked from several threads: a disk slow to say its kind, or to name an item, holds up only the
    // names in its folder; another folder's is given at once.
    @Test(arguments: [true, false]) func aSlowDiskHoldsUpOnlyTheNamesInItsFolder(slowKind: Bool) {
        let disk = SlowDisk(slowKind: slowKind)
        let names = disk.names()
        let slowDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            _ = names.held(DiskPath("/Slow/\(typed)"), disk)
            slowDone.signal()
        }
        #expect(disk.entered.wait(timeout: .now() + 10) == .success)
        let fast = Box<DiskPath?>(nil)
        let fastDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            fast.value = names.held(DiskPath("/Fast/\(typed)"), disk)
            fastDone.signal()
        }
        let given = fastDone.wait(timeout: .now() + 5)
        disk.release.signal()
        #expect(given == .success)
        #expect(fast.value == DiskPath("/Fast/\(decomposed)"))
        #expect(slowDone.wait(timeout: .now() + 10) == .success)
        if given != .success { _ = fastDone.wait(timeout: .now() + 10) }
    }

    // Many steps of a run asking names in one folder at once: its disk's kind is asked once.
    @Test func aFoldersDiskIsAskedOnceForARunFromEveryThread() {
        let disk = KindOfDisk("hfs")
        let names = RunMadeNames { $0.name.decomposedStringWithCanonicalMapping }
        DispatchQueue.concurrentPerform(iterations: 64) { index in
            _ = names.held(DiskPath("/D/\(typed) \(index)"), disk)
        }
        #expect(disk.askedCount == 1)
        #expect(names.held(DiskPath("/E/\(typed)"), disk) == DiskPath("/E/\(decomposed)"))
        #expect(disk.askedCount == 2)
    }

    // A folder renamed in the same batch as an item in it: the item's path takes the folder's own spelling.
    @Test func givesTheItemsOfAFolderRespelledTheFoldersSpelling() {
        var names = NamesAsked().names()
        let held = names.held(
            [DiskPath("/D/\(typed)/\(typed).txt"), nil, DiskPath("/D/\(typed)")], KindOfDisk("hfs"))
        #expect(held == [DiskPath("/D/\(decomposed)/\(decomposed).txt"), nil, DiskPath("/D/\(decomposed)")])
    }

    // Three levels renamed together, each respelled, in any order: each item takes the spelling of every folder above
    // it, the middle one's too.
    @Test func givesEachLevelTheSpellingOfEveryFolderAboveIt() {
        let (o, u) = ("\u{F6}", "\u{DC}")
        let made = [
            DiskPath("/D/\(typed)/\(u)/\(o).txt"), DiskPath("/D/\(typed)"), DiskPath("/D/\(typed)/\(u)/plain"),
            DiskPath("/D/\(typed)/\(u)"), DiskPath("/D/\(typed)/\(u)/plain/\(o)"),
        ]
        let (od, ud) = ("o\u{308}", "U\u{308}")
        var names = NamesAsked().names()
        #expect(
            names.held(made, KindOfDisk("hfs")) == [
                DiskPath("/D/\(decomposed)/\(ud)/\(od).txt"), DiskPath("/D/\(decomposed)"),
                DiskPath("/D/\(decomposed)/\(ud)/plain"), DiskPath("/D/\(decomposed)/\(ud)"),
                DiskPath("/D/\(decomposed)/\(ud)/plain/\(od)"),
            ])
    }
}

/// The names in `folder` as the disk holds them (the engine's own reading), without the "._name" files.
private func held(in folder: String) throws -> [String] {
    try PosixFileSystem().readdir(DiskPath(folder)).filter { !$0.utf8.starts(with: "._".utf8) }
}

/// The one name in `folder` that is another spelling of `name`.
private func heldSpelling(of name: String, in folder: String) throws -> String? {
    try held(in: folder).first { $0 == name }
}

/// A rename, a new folder and a paste, each naming what it made as the disk holds it, on each kind of disk; each then
/// undone.
@MainActor
@Suite(.localOperationHang) struct MadeNamesDiskTests {
    nonisolated private static let disks = [DiskImage.Kind.hfs, .fat32, .exfat, .apfs]

    /// HFS+ stores the name decomposed; the others hold it as it was made.
    private func expected(_ kind: DiskImage.Kind, _ name: String) -> String {
        kind == .hfs ? name.decomposedStringWithCanonicalMapping : name
    }

    // Names whose decomposition HFS+ takes otherwise than Unicode's, or not at all: the name given is the one the disk
    // holds, on each kind of disk.
    @Test(.tags(.diskImage), .diskImages, arguments: disks)
    func namesWhatWasMadeAsTheDiskHoldsIt(kind: DiskImage.Kind) async throws {
        try await DiskImage.withSharedVolume(kind) { volume in
            let folder = volume.path
            let names = [
                typed, "\u{212B}ngstr\u{F6}m", "\u{D55C}\u{AE00}", "\u{F900}\u{F901}", "\u{1E9B}\u{323}",
                "A\u{30A}\u{301}", "\u{1F600} smile",
                // Letters whose decomposition came into Unicode after HFS+'s own table was made.
                "\u{1B06}", "\u{1109A}",
            ]
            var madeNames = MadeNames()
            for name in names {
                let made = folder + "/" + name
                let file = open(made, O_CREAT | O_WRONLY, 0o644)
                #expect(file >= 0, "open \(name)")
                close(file)
                let onDisk = try #require(try held(in: folder).first { $0 == name }, "\(name)")
                #expect(
                    madeNames.held(DiskPath(made), NativeWriteFileSystem()) == DiskPath(folder + "/" + onDisk),
                    "\(DiskPath(name).debugDescription) held as \(DiskPath(onDisk).debugDescription)")
            }
        }
    }

    @Test(.tags(.diskImage), .diskImages, arguments: disks)
    func aRenameNamesTheItemAsTheDiskHoldsIt(kind: DiskImage.Kind) async throws {
        try await DiskImage.withSharedVolume(kind) { volume in
            let root = volume.path
            let trash = root + "/Trash"
            #expect(mkdir(trash, 0o755) == 0)
            try UndoDisk.write(root + "/plain.txt", "x")
            let t = UndoTest(root: root, trashDir: trash)
            let renamed = try await t.rename(root + "/plain.txt", typed + ".txt")
            let made = try #require(renamed.result?.items.first?.destinationPath)
            let onDisk = try #require(try heldSpelling(of: typed + ".txt", in: root))
            #expect(made == DiskPath(root + "/" + onDisk))
            #expect(DiskPath(onDisk) == DiskPath(expected(kind, typed + ".txt")))
            #expect(try await t.undo().status == .completed)
            #expect(try held(in: root).contains("plain.txt"))
            await t.shutDown()
        }
    }

    @Test(.tags(.diskImage), .diskImages, arguments: disks)
    func aNewFolderIsNamedAsTheDiskHoldsIt(kind: DiskImage.Kind) async throws {
        try await DiskImage.withSharedVolume(kind) { volume in
            let root = volume.path
            let trash = root + "/Trash"
            #expect(mkdir(trash, 0o755) == 0)
            let t = UndoTest(root: root, trashDir: trash)
            let made = try #require(try await t.newFolder(root, typed).result?.items.first?.destinationPath)
            let onDisk = try #require(try heldSpelling(of: typed, in: root))
            #expect(made == DiskPath(root + "/" + onDisk))
            #expect(DiskPath(onDisk) == DiskPath(expected(kind, typed)))
            // Undo takes it away by the name it was given.
            #expect(try await t.undo().status == .completed)
            #expect(try heldSpelling(of: typed, in: root) == nil)
            await t.shutDown()
        }
    }

    @Test(.tags(.diskImage), .diskImages, arguments: disks)
    func aPastedItemIsNamedAsTheDiskHoldsIt(kind: DiskImage.Kind) async throws {
        try await DiskImage.withSharedVolume(kind) { volume in
            let root = volume.path
            let (source, into, trash) = (root + "/from", root + "/into", root + "/Trash")
            #expect(mkdir(source, 0o755) == 0 && mkdir(into, 0o755) == 0 && mkdir(trash, 0o755) == 0)
            let file = open(source + "/" + typed + ".txt", O_CREAT | O_WRONLY, 0o644)
            close(file)
            let t = UndoTest(root: root, trashDir: trash)
            let pasted = try await t.paste(.copy, [source + "/" + typed + ".txt"], into: into)
            let made = try #require(pasted.items.first?.destinationPath)
            let onDisk = try #require(try heldSpelling(of: typed + ".txt", in: into))
            #expect(made == DiskPath(into + "/" + onDisk))
            #expect(DiskPath(onDisk) == DiskPath(expected(kind, typed + ".txt")))
            #expect(try await t.undo().status == .completed)
            #expect(try held(in: into).isEmpty)
            await t.shutDown()
        }
    }

    // A folder pasted: the items inside it are named as the disk holds them too, under the folder's own spelling.
    @Test(.tags(.diskImage), .diskImages, arguments: disks)
    func theItemsInAPastedFolderAreNamedAsTheDiskHoldsThem(kind: DiskImage.Kind) async throws {
        try await DiskImage.withSharedVolume(kind) { volume in
            let root = volume.path
            let (source, into, trash) = (root + "/from", root + "/into", root + "/Trash")
            #expect(mkdir(source, 0o755) == 0 && mkdir(into, 0o755) == 0 && mkdir(trash, 0o755) == 0)
            // A folder inside it with an accent too, and a file of plain ASCII in that.
            let nested = "\u{C9}t\u{E9}"
            #expect(mkdir(source + "/" + typed, 0o755) == 0 && mkdir(source + "/" + typed + "/" + nested, 0o755) == 0)
            for name in [typed + ".txt", "plain.txt", nested + "/plain.txt"] {
                close(open(source + "/" + typed + "/" + name, O_CREAT | O_WRONLY, 0o644))
            }
            let t = UndoTest(root: root, trashDir: trash)
            let pasted = try await t.paste(.copy, [source + "/" + typed], into: into)
            let folder = try #require(try heldSpelling(of: typed, in: into))
            let inside = into + "/" + folder
            // The files, as the disk lists each folder (the item pasted, and the files: the folders done aren't named).
            func files(_ folder: String) throws -> [DiskPath] {
                try held(in: folder).flatMap { name -> [DiskPath] in
                    var info = stat()
                    let path = folder + "/" + name
                    return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFDIR
                        ? try files(path) : [DiskPath(path)]
                }
            }
            let expected = Set([DiskPath(inside)] + (try files(inside)))
            #expect(expected.count == 4)
            let made = Set(pasted.items.map(\.destinationPath))
            #expect(made == expected, "\(made.map(\.debugDescription)) \(expected.map(\.debugDescription))")
            await t.shutDown()
        }
    }
}

/// A value set on one thread and read on another after a semaphore says it was set.
private final class Box<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}
