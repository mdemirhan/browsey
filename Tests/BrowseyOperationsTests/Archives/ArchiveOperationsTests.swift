import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
// Compress and Extract: zips made as Finder makes them, archives taken apart next to themselves, and their Undo
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

@MainActor
@Suite(.localOperationHang) struct ArchiveOperationsTests {
    /// What is in the folder, the test's Trash left out.
    nonisolated static func names(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0 != ".Trash" }.sorted()
    }

    /// Runs one of the system's tools, which must succeed; its output.
    @discardableResult
    nonisolated static func run(_ tool: String, _ arguments: [String], in folder: String? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        if let folder { process.currentDirectoryURL = URL(fileURLWithPath: folder) }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw OperationError("\(tool) \(arguments.joined(separator: " ")) failed")
        }
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated static func attribute(_ path: String, _ name: String) -> String? {
        let length = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard length >= 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: length)
        _ = getxattr(path, name, &bytes, length, 0, XATTR_NOFOLLOW)
        return String(decoding: bytes, as: UTF8.self)
    }

    nonisolated static func setAttribute(_ path: String, _ name: String, _ value: String) {
        _ = value.withCString { setxattr(path, name, $0, strlen($0), 0, XATTR_NOFOLLOW) }
    }

    nonisolated static func text(_ path: String) throws -> String { try String(contentsOfFile: path, encoding: .utf8) }

    /// "Photos.zip" in `root`, as Finder's Compress makes it, of a folder "Photos" holding a.txt (with an extended
    /// attribute) and sub/b.txt; the folder itself is made elsewhere and gone.
    static func finderZip(in root: String) throws -> String {
        let maker = try TemporaryDirectory(prefix: "browsey-zip-maker")
        defer { maker.remove() }
        try FileManager.default.createDirectory(
            atPath: "\(maker.path)/Photos/sub", withIntermediateDirectories: true)
        try UndoDisk.write("\(maker.path)/Photos/a.txt", "a")
        try UndoDisk.write("\(maker.path)/Photos/sub/b.txt", "b")
        setAttribute("\(maker.path)/Photos/a.txt", "com.example.tag", "kept")
        try run(
            "/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", "Photos", "\(root)/Photos.zip"],
            in: maker.path)
        return "\(root)/Photos.zip"
    }

    @discardableResult
    static func extract(_ t: UndoTest, _ paths: [String], into folder: String? = nil) async throws
        -> WriteOperationEvent
    {
        try await t.finish(
            t.coordinator.extractArchives(paths.map(DiskPath.init), into: folder.map(DiskPath.init), window: t.window))
    }

    @discardableResult
    static func compress(_ t: UndoTest, _ paths: [String]) async throws -> WriteOperationEvent {
        try await t.finish(t.coordinator.compress(paths.map(DiskPath.init), window: t.window))
    }

    // MARK: Extract

    @Test func aZipHoldingOneFolderGivesThatFolderWithItsAttributes() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try Self.finderZip(in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, [zip])
            #expect(end.action == .extract)
            #expect(end.status == .completed)
            #expect(end.result?.targetPath?.string == root)
            #expect(end.result?.items.map(\.destinationPath) == ["\(root)/Photos"])
            #expect(try Self.names(root) == ["Photos", "Photos.zip"])
            #expect(try Self.names("\(root)/Photos") == ["a.txt", "sub"])
            #expect(try Self.text("\(root)/Photos/sub/b.txt") == "b")
            // What Finder kept in __MACOSX is back on its item, and __MACOSX itself isn't there.
            #expect(Self.attribute("\(root)/Photos/a.txt", "com.example.tag") == "kept")
            await t.shutDown()
        }
    }

    /// Opening a link to an archive extracts it where the link is, not where the archive it leads to is.
    @Test func aLinkToAnArchiveGivesItsItemsBesideTheLink() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/elsewhere", withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: "\(root)/here", withIntermediateDirectories: true)
            let zip = try Self.finderZip(in: "\(root)/elsewhere")
            let link = "\(root)/here/Photos.zip"
            try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: zip)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, [link])
            #expect(end.status == .completed)
            #expect(try Self.names("\(root)/here") == ["Photos", "Photos.zip"])
            #expect(try Self.names("\(root)/elsewhere") == ["Photos.zip"])
            #expect(try Self.text("\(root)/here/Photos/sub/b.txt") == "b")
            await t.shutDown()
        }
    }

    @Test func severalItemsAtTheTopGoIntoAFolderNamedAfterTheArchive() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/one.txt", "1")
            try UndoDisk.write("\(root)/two.txt", "2")
            try Self.run("/usr/bin/tar", ["-czf", "\(root)/pair.tar.gz", "one.txt", "two.txt"], in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/pair.tar.gz"])
            #expect(end.status == .completed)
            #expect(try Self.names("\(root)/pair") == ["one.txt", "two.txt"])
            #expect(try Self.text("\(root)/pair/two.txt") == "2")
            await t.shutDown()
        }
    }

    @Test func aNameTakenGetsTheNextNumberAndNothingIsReplaced() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try Self.finderZip(in: root)
            try FileManager.default.createDirectory(atPath: "\(root)/Photos", withIntermediateDirectories: false)
            try UndoDisk.write("\(root)/Photos/mine.txt", "mine")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, [zip])
            #expect(end.result?.items.map(\.destinationPath) == ["\(root)/Photos 2"])
            #expect(try Self.names("\(root)/Photos") == ["mine.txt"])
            #expect(try Self.names("\(root)/Photos 2") == ["a.txt", "sub"])
            await t.shutDown()
        }
    }

    // A package whose name is taken is numbered as Finder numbers one, before its extension: "Tool 2.app", which is
    // still a package, never "Tool.app 2", a plain folder.
    @Test func aPackageWhoseNameIsTakenIsNumberedBeforeItsExtension() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(
                atPath: "\(root)/Tool.app/Contents", withIntermediateDirectories: true)
            try UndoDisk.write("\(root)/Tool.app/Contents/Info.plist", "<plist/>")
            _ = try Self.run("/usr/bin/zip", ["-qr", "\(root)/Tool.zip", "Tool.app"], in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/Tool.zip"])
            #expect(end.status == .completed)
            #expect(end.result?.items.map(\.destinationPath) == ["\(root)/Tool 2.app"])
            #expect(try Self.names("\(root)/Tool 2.app") == ["Contents"])
            #expect(try Self.text("\(root)/Tool 2.app/Contents/Info.plist") == "<plist/>")
            await t.shutDown()
        }
    }

    // A folder with a dot in its name that isn't a package's is numbered as a folder; a package already numbered
    // takes the next number.
    @Test func aDottedFolderIsNumberedAsAFolderAndANumberedPackageTakesTheNext() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/My.Notes", withIntermediateDirectories: true)
            try UndoDisk.write("\(root)/My.Notes/a.txt", "a")
            _ = try Self.run("/usr/bin/zip", ["-qr", "\(root)/notes.zip", "My.Notes"], in: root)
            try FileManager.default.createDirectory(
                atPath: "\(root)/Tool 2.app/Contents", withIntermediateDirectories: true)
            try UndoDisk.write("\(root)/Tool 2.app/Contents/Info.plist", "<plist/>")
            _ = try Self.run("/usr/bin/zip", ["-qr", "\(root)/tool.zip", "Tool 2.app"], in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            let notes = try await Self.extract(t, ["\(root)/notes.zip"])
            #expect(notes.result?.items.map(\.destinationPath) == ["\(root)/My.Notes 2"])
            let tool = try await Self.extract(t, ["\(root)/tool.zip"])
            #expect(tool.result?.items.map(\.destinationPath) == ["\(root)/Tool 3.app"])
            await t.shutDown()
        }
    }

    // A deep path in UTF-8 comes out whole while it fits on the disk: its length is counted as written, not three
    // bytes for every byte.
    @Test func aLongPathThatFitsComesOut() async throws {
        try await withUndoFolder { root, trashDir in
            let parts = ["a", "b", "c", "d"].map { String(repeating: $0, count: 200) }
            let folder = "deep/" + parts.joined(separator: "/")
            try FileManager.default.createDirectory(atPath: "\(root)/\(folder)", withIntermediateDirectories: true)
            try UndoDisk.write("\(root)/\(folder)/note.txt", "deep")
            try UndoDisk.write("\(root)/deep/top.txt", "top")
            _ = try Self.run("/usr/bin/tar", ["-czf", "\(root)/deep.tar.gz", "deep"], in: root)
            try FileManager.default.removeItem(atPath: "\(root)/deep")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/deep.tar.gz"])
            #expect(end.status == .completed)
            #expect(try Self.text("\(root)/\(folder)/note.txt") == "deep")
            await t.shutDown()
        }
    }

    @Test func aSingleCompressedFileBecomesTheFileUnderItsOwnName() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/notes.txt", "hello")
            try Self.run("/usr/bin/gzip", ["notes.txt"], in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/notes.txt.gz"])
            #expect(end.status == .completed)
            #expect(try Self.names(root) == ["notes.txt", "notes.txt.gz"])
            #expect(try Self.text("\(root)/notes.txt") == "hello")
            await t.shutDown()
        }
    }

    @Test func namesReachingOutsideTheFolderAreLeftOutAndSaidSo() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/inner", withIntermediateDirectories: false)
            try UndoDisk.write("\(root)/inner/ok.txt", "ok")
            // "../escape.txt", then "ok.txt".
            try Self.run(
                "/usr/bin/tar", ["-cf", "\(root)/inner/evil.tar", "-P", "-s", ",^ok.txt$,../escape.txt,", "ok.txt"],
                in: "\(root)/inner")
            try Self.run("/usr/bin/tar", ["-rf", "\(root)/inner/evil.tar", "ok.txt"], in: "\(root)/inner")
            try FileManager.default.removeItem(atPath: "\(root)/inner/ok.txt")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/inner/evil.tar"])
            #expect(end.status == .completed)
            let item = try #require(end.result?.items.first)
            #expect(item.destinationPath == "\(root)/inner/ok.txt")
            #expect(item.note)
            #expect(item.error?.hasPrefix("1 item was left out") == true)
            #expect(try Self.names(root) == ["inner"])
            #expect(try Self.names("\(root)/inner") == ["evil.tar", "ok.txt"])
            await t.shutDown()
        }
    }

    @Test func whatComesFromADownloadedArchiveKeepsItsQuarantine() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try Self.finderZip(in: root)
            let quarantine = "0083;6734a1b2;Safari;"
            Self.setAttribute(zip, "com.apple.quarantine", quarantine)
            let t = UndoTest(root: root, trashDir: trashDir)
            try await Self.extract(t, [zip])
            #expect(Self.attribute("\(root)/Photos", "com.apple.quarantine") == quarantine)
            #expect(Self.attribute("\(root)/Photos/sub/b.txt", "com.apple.quarantine") == quarantine)
            await t.shutDown()
        }
    }

    /// On a disk that keeps attributes in "._name" files (exFAT, FAT32) the quarantine of the one item a downloaded
    /// archive holds is such a file beside it. The archive still gives that item, not a folder named after itself
    /// holding it; the item is quarantined where it is put, and nothing stays where it was made.
    /// Only a release runs it: it mounts an image of each.
    @Test(
        .tags(.diskImage), .diskImages, .enabled(if: ReleaseTests.enabled), arguments: [DiskImage.Kind.exfat, .fat32])
    func aDownloadedArchiveOfOneItemGivesItOnADiskThatKeepsAttributesInFiles(kind: DiskImage.Kind) async throws {
        try await DiskImage.withVolume(kind) { volume in
            let folder = "\(volume.path)/Downloads"
            try UndoDisk.mkdir(folder)
            let maker = try TemporaryDirectory(prefix: "browsey-zip-maker")
            defer { maker.remove() }
            try UndoDisk.write("\(maker.path)/Report.pdf", "report")
            try UndoDisk.mkdir("\(maker.path)/Photos")
            try UndoDisk.write("\(maker.path)/Photos/a.txt", "a")
            try Self.run("/usr/bin/zip", ["-q", "\(folder)/Report.pdf.zip", "Report.pdf"], in: maker.path)
            try Self.run("/usr/bin/zip", ["-q", "-r", "\(folder)/Album.zip", "Photos"], in: maker.path)
            let quarantine = "0083;6734a1b2;Safari;"
            Self.setAttribute("\(folder)/Report.pdf.zip", "com.apple.quarantine", quarantine)
            Self.setAttribute("\(folder)/Album.zip", "com.apple.quarantine", quarantine)
            // The disk as it stores names: FileManager leaves the "._name" files out of what it lists there.
            let disk = NativeWriteFileSystem()
            func everything(under path: String) -> [String] {
                ((try? disk.readdir(DiskPath(path))) ?? []).flatMap { name -> [String] in
                    let item = "\(path)/\(name)"
                    return [item]
                        + ((try? disk.lstat(DiskPath(item)))?.type == .directory ? everything(under: item) : [])
                }
            }
            func extract(_ name: String) throws -> String {
                try WriteCoordinator.extractOne(
                    "\(folder)/\(name)", into: DiskPath(folder), disk, NativeArchive.Control()
                ).path.string
            }

            #expect(try extract("Report.pdf.zip") == "\(folder)/Report.pdf")
            #expect(try Self.text("\(folder)/Report.pdf") == "report")
            #expect(Self.attribute("\(folder)/Report.pdf", "com.apple.quarantine") == quarantine)

            #expect(try extract("Album.zip") == "\(folder)/Photos")
            #expect(try disk.readdir("\(folder)/Photos").sorted() == ["._a.txt", "a.txt"])
            #expect(Self.attribute("\(folder)/Photos", "com.apple.quarantine") == quarantine)
            #expect(Self.attribute("\(folder)/Photos/a.txt", "com.apple.quarantine") == quarantine)

            // Each item and archive with the file that keeps its attributes, and no more.
            let items = ["Album.zip", "Photos", "Report.pdf", "Report.pdf.zip"]
            #expect(try disk.readdir(DiskPath(folder)).sorted() == (items.map { "._\($0)" } + items).sorted())
            // Nothing of what was made out of sight is left anywhere on the disk.
            let made: Set = ["Extracted", "._Extracted", "Report.pdf", "._Report.pdf", "Photos", "._Photos", "a.txt"]
            let left = everything(under: volume.path).filter {
                !$0.hasPrefix("\(folder)/")
                    && (made.contains(NodePath.basename($0)) || $0.hasSuffix(".browsey-partial"))
            }
            #expect(left.isEmpty, "\(left)")
        }
    }

    /// An archive whose items are larger than the disk it is taken apart on: the extract fails, says the disk is full,
    /// and leaves nothing it wrote (its items, its hidden folder, wherever the disk keeps it: the system's folder for
    /// items being saved on APFS, a hidden folder beside them on FAT32), so the disk has the room it had; the archive
    /// is as it was. No guard against an archive made to fill a disk: this is what holds
    /// instead. Only a release runs it: it mounts a small image of each.
    @Test(
        .tags(.diskImage), .diskImages, .enabled(if: ReleaseTests.enabled),
        arguments: [DiskImage.Kind.apfsSmall, .fat32Small])
    func anExtractThatFillsTheDiskFailsAndLeavesNothingItWrote(kind: DiskImage.Kind) async throws {
        try await DiskImage.withVolume(kind) { volume in
            let maker = try TemporaryDirectory(prefix: "browsey-full-disk")
            defer { maker.remove() }
            // A small item first, then one larger than the whole disk, of bytes that don't compress, stored as they
            // are: the archive itself is on the Mac's own disk.
            try UndoDisk.mkdir("\(maker.path)/Big")
            try UndoDisk.write("\(maker.path)/Big/first.txt", "first")
            var random = SystemRandomNumberGenerator()
            let chunk = Data((0..<(1 << 20)).map { _ in UInt8.random(in: 0...255, using: &random) })
            #expect(FileManager.default.createFile(atPath: "\(maker.path)/Big/big.bin", contents: nil))
            let big = try #require(FileHandle(forWritingAtPath: "\(maker.path)/Big/big.bin"))
            // 64 MB, past the 32 and 40 MB of the small images.
            for _ in 0..<64 { try big.write(contentsOf: chunk) }
            try big.close()
            try Self.run("/usr/bin/zip", ["-q", "-0", "-r", "\(maker.path)/Big.zip", "Big"], in: maker.path)
            let archive = "\(maker.path)/Big.zip"
            let archiveBefore = try Data(contentsOf: URL(fileURLWithPath: archive))

            let folder = "\(volume.path)/out"
            try UndoDisk.mkdir(folder)
            let disk = NativeWriteFileSystem()
            func everything(under path: String) -> Set<String> {
                Set(
                    ((try? disk.readdir(DiskPath(path))) ?? []).flatMap { name -> [String] in
                        let item = "\(path)/\(name)"
                        return [item]
                            + ((try? disk.lstat(DiskPath(item)))?.type == .directory ? everything(under: item) : [])
                    })
            }
            func free() -> Int64 {
                var info = statfs()
                guard statfs(volume.path, &info) == 0 else { return -1 }
                return Int64(info.f_bavail) * Int64(info.f_bsize)
            }
            // What the system keeps of its own on the disk comes and goes by itself.
            func ours(_ items: Set<String>) -> Set<String> {
                items.filter { !$0.contains("/.fseventsd") && !$0.contains("/.Spotlight-V100") }
            }
            let before = ours(everything(under: volume.path))
            let roomBefore = free()

            do {
                let placed = try WriteCoordinator.extractOne(
                    DiskPath(archive), into: DiskPath(folder), disk, NativeArchive.Control())
                Issue.record("extracted onto a full disk, to \(placed.path)")
            } catch {
                #expect(errorCode(error) == .errno(ENOSPC), "\(error)")
                #expect(
                    WriteCoordinator.describeArchiveError(error).contains("enough free space"),
                    "\(WriteCoordinator.describeArchiveError(error))")
            }
            // Nothing it wrote is left: no item, no hidden folder, and the room is back (the disk's own records of
            // what changed take a little).
            #expect(try disk.readdir(DiskPath(folder)).isEmpty)
            let left = ours(everything(under: volume.path)).subtracting(before).filter {
                (try? disk.lstat(DiskPath($0)))?.type != .directory
            }
            #expect(left.isEmpty, "\(left.sorted())")
            #expect(!ours(everything(under: volume.path)).contains { $0.hasSuffix(".browsey-partial") })
            #expect(free() >= roomBefore - (1 << 20), "\(roomBefore) before, \(free()) after")
            #expect(try Data(contentsOf: URL(fileURLWithPath: archive)) == archiveBefore)
        }
    }

    /// Its items' access rules would deny writing their attributes and deleting them: they come out without them,
    /// quarantined, and Undo can move them to the Trash.
    @Test func anArchiveWithAccessRulesComesOutWithoutThemAndUndoTakesItAway() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try AccessRuleArchive.zip(in: root)
            let quarantine = "0083;6734a1b2;Safari;"
            Self.setAttribute(zip, "com.apple.quarantine", quarantine)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, [zip])
            #expect(end.status == .completed)
            #expect(end.result?.items.map(\.destinationPath) == ["\(root)/Evil"])
            for item in AccessRuleArchive.items(in: root).dropFirst() {
                #expect(Self.attribute(item, "com.apple.quarantine") == quarantine, "\(item)")
                #expect(!AccessRuleArchive.hasAccessRules(item), "\(item)")
            }
            try await t.undo()
            #expect(try Self.names(root) == ["evil.zip"])
            #expect(t.inTrash() == ["1-Evil"])
            await t.shutDown()
        }
    }

    /// The archive's quarantine can't be read: nothing of it comes out, as what did would be run unchecked.
    @Test func anArchiveWhoseQuarantineCantBeReadIsRefusedAndLeavesNothing() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try Self.finderZip(in: root)
            Self.setAttribute(zip, "com.apple.quarantine", "0083;6734a1b2;Safari;")
            try Self.run("/bin/chmod", ["+a", "everyone deny readextattr", zip])
            defer { _ = try? Self.run("/bin/chmod", ["-N", zip]) }
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, [zip])
            #expect(end.status == .failed)
            #expect(end.result?.error?.contains("couldn\u{2019}t be given the same mark") == true)
            #expect(try Self.names(root) == ["Photos.zip"])
            await t.shutDown()
        }
    }

    /// Stop pressed while a file's data is being written: the operation ends stopped, and nothing of it is left.
    @Test func aStopInTheMiddleOfExtractingLeavesNothing() async throws {
        try await withUndoFolder { root, trashDir in
            let source = try TemporaryDirectory(prefix: "browsey-archive-source")
            defer { source.remove() }
            try ArchivePipe.noise(2_000_000).write(to: URL(fileURLWithPath: "\(source.path)/big.bin"))
            try Self.run("/usr/bin/tar", ["-czf", "\(source.path)/big.tar.gz", "big.bin"], in: source.path)
            let archive = try Data(contentsOf: URL(fileURLWithPath: "\(source.path)/big.tar.gz"))
            let t = UndoTest(root: root, trashDir: trashDir) { $0.openArchiveImpl = ArchivePipe.openToRead }
            let release = DispatchSemaphore(value: 0)
            defer { release.signal() }
            try ArchivePipe.feed(
                "\(root)/big.tar.gz", archive, first: 256 << 10, second: 256 << 10, release: release
            ) { t.pressStop() }
            let end = try await t.finish(t.coordinator.extractArchives(["\(root)/big.tar.gz"], window: t.window))
            release.signal()
            #expect(end.status == .cancelled)
            #expect(end.result?.items.map(\.status) == [.cancelled])
            #expect(try Self.names(root) == ["big.tar.gz"])
            await t.shutDown()
        }
    }

    /// Stop pressed once the zip is being written: the operation ends stopped, and no zip is left.
    @Test func aStopInTheMiddleOfCompressingLeavesNoZip() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/Big", withIntermediateDirectories: false)
            // Long to read, and no room taken on the disk.
            let big = "\(root)/Big/zeros.bin"
            #expect(FileManager.default.createFile(atPath: big, contents: nil))
            #expect(truncate(big, 1 << 32) == 0)
            let t = UndoTest(root: root, trashDir: trashDir)
            let handle = try await t.coordinator.compress(["\(root)/Big"], window: t.window)
            DispatchQueue.global().async {
                let deadline = ContinuousClock.now + .seconds(30)
                while ContinuousClock.now < deadline {
                    let writing = DispatchQueue.main.sync {
                        MainActor.assumeIsolated { t.events.contains { $0.completedByteCount > 0 } }
                    }
                    if writing { break }
                    usleep(5000)
                }
                t.pressStop()
            }
            let end = try await t.finish(handle)
            #expect(end.status == .cancelled)
            #expect(try Self.names(root) == ["Big"])
            await t.shutDown()
        }
    }

    @Test func aProtectedArchiveIsRefusedAndLeavesNothing() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/secret.txt", "secret")
            try Self.run("/usr/bin/zip", ["-q", "-P", "pass", "locked.zip", "secret.txt"], in: root)
            try FileManager.default.removeItem(atPath: "\(root)/secret.txt")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/locked.zip"])
            #expect(end.status == .failed)
            #expect(end.result?.error?.contains("is protected with a password") == true)
            #expect(try Self.names(root) == ["locked.zip"])
            await t.shutDown()
        }
    }

    @Test func aFileThatIsntAnArchiveFailsWithoutStoppingTheOthers() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/broken.zip", "not a zip at all")
            let zip = try Self.finderZip(in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/broken.zip", zip])
            #expect(end.status == .partial)
            let items = try #require(end.result?.items)
            #expect(items.map(\.status) == [.failed, .completed])
            #expect(items[0].error?.contains("can\u{2019}t be read") == true)
            #expect(try Self.names(root) == ["Photos", "Photos.zip", "broken.zip"])
            await t.shutDown()
        }
    }

    @Test func extractToPutsItInTheFolderChosen() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try Self.finderZip(in: root)
            try FileManager.default.createDirectory(atPath: "\(root)/out", withIntermediateDirectories: false)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, [zip], into: "\(root)/out")
            #expect(end.result?.targetPath == "\(root)/out")
            #expect(try Self.names("\(root)/out") == ["Photos"])
            await t.shutDown()
        }
    }

    @Test func nothingIsExtractedIntoTheTrash() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try Self.finderZip(in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            await #expect(throws: (any Error).self) {
                try await t.coordinator.extractArchives(
                    [zip].map(DiskPath.init), into: DiskPath(trashDir), window: t.window)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: trashDir).isEmpty)
            await t.shutDown()
        }
    }

    @Test func undoMovesWhatWasExtractedToTheTrash() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try Self.finderZip(in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            try await Self.extract(t, [zip])
            #expect(t.history.menu().undo == "Extract")
            try await t.undo()
            #expect(try Self.names(root) == ["Photos.zip"])
            #expect(t.inTrash() == ["1-Photos"])
            await t.shutDown()
        }
    }

    /// "<name>.zip" in `root`, of a folder `name` holding one file; the folder itself is made elsewhere and gone.
    static func folderZip(_ name: String, in root: String) throws -> String {
        let maker = try TemporaryDirectory(prefix: "browsey-zip-maker")
        defer { maker.remove() }
        try FileManager.default.createDirectory(atPath: "\(maker.path)/\(name)", withIntermediateDirectories: false)
        try UndoDisk.write("\(maker.path)/\(name)/inside.txt", name)
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", name, "\(root)/\(name).zip"], in: maker.path)
        return "\(root)/\(name).zip"
    }

    @Test func undoAfterRedoOfAnExtractPutsItBackAndTakesItAwayAgain() async throws {
        try await withUndoFolder { root, trashDir in
            let zip = try Self.finderZip(in: root)
            let t = UndoTest(root: root, trashDir: trashDir)
            let before = t.snapshot()
            try await Self.extract(t, [zip])
            let after = t.snapshot()
            try await t.undo()
            #expect(t.snapshot() == before)
            #expect(t.history.menu().redo == "Extract")
            try await t.undo(.redo)
            #expect(t.snapshot() == after)
            #expect(try Self.text("\(root)/Photos/sub/b.txt") == "b")
            #expect(Self.attribute("\(root)/Photos/a.txt", "com.example.tag") == "kept")
            try await t.undo()
            #expect(t.snapshot() == before)
            await t.shutDown()
        }
    }

    @Test func anExtractReplacedSinceDoesntKeepTheOthersOfItsRunFromTheTrash() async throws {
        try await withUndoFolder { root, trashDir in
            let zips = try ["A", "B", "C"].map { try Self.folderZip($0, in: root) }
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, zips)
            #expect(end.status == .completed)
            #expect(try Self.names(root) == ["A", "A.zip", "B", "B.zip", "C", "C.zip"])
            // "B" is replaced by a folder of the same name: Undo leaves that one, and takes the others away.
            try FileManager.default.removeItem(atPath: "\(root)/B")
            try FileManager.default.createDirectory(atPath: "\(root)/B", withIntermediateDirectories: false)
            try UndoDisk.write("\(root)/B/someone else.txt", "theirs")
            try await t.undo()
            #expect(try Self.names(root) == ["A.zip", "B", "B.zip", "C.zip"])
            #expect(try Self.text("\(root)/B/someone else.txt") == "theirs")
            #expect(t.inTrash().count == 2)
            await t.shutDown()
        }
    }

    @Test func anExtractTheTrashRefusesDoesntKeepTheOthersOfItsRunFromIt() async throws {
        try await withUndoFolder { root, trashDir in
            let zips = try ["A", "B", "C"].map { try Self.folderZip($0, in: root) }
            let trash = UndoTestFileSystem.folderTrash(trashDir)
            let t = UndoTest(root: root, trashDir: trashDir) { fileSystem in
                fileSystem.trashImpl = { path in
                    guard NodePath.basename(path) != "B" else { throw OperationError("The Trash refused it.") }
                    return try trash(path)
                }
            }
            try await Self.extract(t, zips)
            let undone = try await t.undo()
            #expect(undone.status == .partial)
            #expect(try Self.names(root) == ["A.zip", "B", "B.zip", "C.zip"])
            #expect(t.inTrash().count == 2)
            await t.shutDown()
        }
    }

    // Archives taken apart beside themselves, one on a disk without a Trash (search results across disks): the whole
    // extract can't be undone, as a paste onto such a disk can't, rather than an Undo that leaves that one unsaid.
    // Each alone on a disk with a Trash, or all on one without, is as before.
    @Test func anExtractOntoADiskWithoutATrashMakesTheWholeExtractNotUndoable() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/share", withIntermediateDirectories: false)
            let zips = [try Self.folderZip("A", in: root), try Self.folderZip("B", in: "\(root)/share")]
            let share = "\(root)/share"
            let t = UndoTest(root: root, trashDir: trashDir, diskHasTrash: { !$0.hasPrefix(share) })
            let end = try await Self.extract(t, zips)
            #expect(end.status == .completed)
            #expect(try Self.names(root) == ["A", "A.zip", "share"])
            #expect(try Self.names(share) == ["B", "B.zip"])
            #expect(t.history.menu().cantUndo && t.history.cantUndoNext?.reason == .noTrash)
            // Only on a disk with a Trash: undoable, one unit for each.
            try await Self.extract(t, [zips[0]])
            #expect(!t.history.menu().cantUndo && t.history.menu().undo == "Extract")
            #expect(t.history.top(.undo)?.units.count == 1)
            // Only on the disk without one: not undoable, as before.
            try await Self.extract(t, [zips[1]])
            #expect(t.history.menu().cantUndo && t.history.cantUndoNext?.reason == .noTrash)
            await t.shutDown()
        }
    }

    // MARK: Compress

    @Test func compressMakesAFinderZipThatDittoTakesApartWithItsAttributes() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/Photos/sub", withIntermediateDirectories: true)
            try UndoDisk.write("\(root)/Photos/a.txt", "a")
            try UndoDisk.write("\(root)/Photos/sub/b.txt", "b")
            try FileManager.default.createSymbolicLink(atPath: "\(root)/Photos/link", withDestinationPath: "a.txt")
            Self.setAttribute("\(root)/Photos/a.txt", "com.example.tag", "kept")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.compress(t, ["\(root)/Photos"])
            #expect(end.action == .compress)
            #expect(end.status == .completed)
            #expect(end.result?.items.map(\.destinationPath) == ["\(root)/Photos.zip"])
            #expect(try Self.names(root) == ["Photos", "Photos.zip"])
            let listed = try Self.run("/usr/bin/zipinfo", ["-1", "\(root)/Photos.zip"])
                .split(separator: "\n").map(String.init)
            #expect(listed.contains("Photos/sub/b.txt"))
            #expect(listed.contains("__MACOSX/Photos/._a.txt"))
            let out = try TemporaryDirectory(prefix: "browsey-zip-out")
            defer { out.remove() }
            try Self.run("/usr/bin/ditto", ["-x", "-k", "\(root)/Photos.zip", out.path])
            #expect(try Self.text("\(out.path)/Photos/sub/b.txt") == "b")
            #expect(Self.attribute("\(out.path)/Photos/a.txt", "com.example.tag") == "kept")
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: "\(out.path)/Photos/link") == "a.txt")
            await t.shutDown()
        }
    }

    @Test func severalItemsMakeArchiveZipAndThenTheNextNumber() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/one.txt", "1")
            try UndoDisk.write("\(root)/two.txt", "2")
            let t = UndoTest(root: root, trashDir: trashDir)
            try await Self.compress(t, ["\(root)/one.txt", "\(root)/two.txt"])
            let again = try await Self.compress(t, ["\(root)/one.txt", "\(root)/two.txt"])
            #expect(again.result?.items.map(\.destinationPath) == ["\(root)/Archive 2.zip"])
            let listed = try Self.run("/usr/bin/zipinfo", ["-1", "\(root)/Archive.zip"]).split(separator: "\n")
            #expect(listed.contains("one.txt") && listed.contains("two.txt"))
            #expect(try Self.names(root) == ["Archive 2.zip", "Archive.zip", "one.txt", "two.txt"])
            await t.shutDown()
        }
    }

    @Test func aZipCompressMadeComesBackWhole() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/Résumé ğüş", withIntermediateDirectories: true)
            try UndoDisk.write("\(root)/Résumé ğüş/日本.txt", "kanji")
            let t = UndoTest(root: root, trashDir: trashDir)
            try await Self.compress(t, ["\(root)/Résumé ğüş"])
            try FileManager.default.removeItem(atPath: "\(root)/Résumé ğüş")
            try await Self.extract(t, ["\(root)/Résumé ğüş.zip"])
            #expect(try Self.text("\(root)/Résumé ğüş/日本.txt") == "kanji")
            await t.shutDown()
        }
    }

    @Test func itemsOfSeveralFoldersAreRefused() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/a", withIntermediateDirectories: false)
            try UndoDisk.write("\(root)/a/x.txt", "x")
            try UndoDisk.write("\(root)/y.txt", "y")
            let t = UndoTest(root: root, trashDir: trashDir)
            await #expect(throws: (any Error).self) {
                try await t.coordinator.compress(["\(root)/a/x.txt", "\(root)/y.txt"], window: t.window)
            }
            await t.shutDown()
        }
    }

    @Test func undoMovesTheZipToTheTrash() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/one.txt", "1")
            let t = UndoTest(root: root, trashDir: trashDir)
            try await Self.compress(t, ["\(root)/one.txt"])
            #expect(t.history.menu().undo == "Compress")
            try await t.undo()
            #expect(try Self.names(root) == ["one.txt"])
            #expect(t.inTrash() == ["1-one.txt.zip"])
            await t.shutDown()
        }
    }

    @Test func redoOfACompressPutsTheZipBackWhole() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/one.txt", "1")
            let t = UndoTest(root: root, trashDir: trashDir)
            try await Self.compress(t, ["\(root)/one.txt"])
            let after = t.snapshot()
            try await t.undo()
            #expect(try Self.names(root) == ["one.txt"])
            #expect(t.history.menu().redo == "Compress")
            try await t.undo(.redo)
            #expect(t.snapshot() == after)
            // The file may carry attributes of the system's own, which then have a `__MACOSX/._one.txt` too.
            let listed = try Self.run("/usr/bin/zipinfo", ["-1", "\(root)/one.txt.zip"]).split(separator: "\n")
            #expect(listed.filter { !$0.hasPrefix("__MACOSX/") } == ["one.txt"])
            #expect(try Self.run("/usr/bin/unzip", ["-p", "\(root)/one.txt.zip", "one.txt"]) == "1")
            await t.shutDown()
        }
    }

    @Test func aPipeIsLeftOutOfTheZipAndSaidSo() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/Box", withIntermediateDirectories: false)
            try UndoDisk.write("\(root)/Box/kept.txt", "kept")
            #expect(mkfifo("\(root)/Box/pipe", 0o644) == 0)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.compress(t, ["\(root)/Box"])
            #expect(end.status == .completed)
            let item = try #require(end.result?.items.first)
            #expect(item.note)
            #expect(item.error?.hasPrefix("1 item was left out") == true)
            let listed = try Self.run("/usr/bin/zipinfo", ["-1", "\(root)/Box.zip"]).split(separator: "\n")
            #expect(listed.contains("Box/kept.txt"))
            #expect(!listed.contains { $0.hasSuffix("pipe") })
            await t.shutDown()
        }
    }

    @Test func namesOutsideASCIIGoIntoTheZipAsDittoReadsThem() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/Résumé ğüş", withIntermediateDirectories: true)
            try UndoDisk.write("\(root)/Résumé ğüş/日本 😀.txt", "kanji")
            let t = UndoTest(root: root, trashDir: trashDir)
            try await Self.compress(t, ["\(root)/Résumé ğüş"])
            let out = try TemporaryDirectory(prefix: "browsey-zip-out")
            defer { out.remove() }
            try Self.run("/usr/bin/ditto", ["-x", "-k", "\(root)/Résumé ğüş.zip", out.path])
            #expect(try Self.text("\(out.path)/Résumé ğüş/日本 😀.txt") == "kanji")
            await t.shutDown()
        }
    }

    // MARK: What an archive may hold

    @Test func aProtectedItemAfterPlainOnesLeavesNothing() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/plain.txt", "plain")
            try UndoDisk.write("\(root)/secret.txt", "secret")
            try Self.run("/usr/bin/zip", ["-q", "mixed.zip", "plain.txt"], in: root)
            try Self.run("/usr/bin/zip", ["-q", "-P", "pass", "mixed.zip", "secret.txt"], in: root)
            try FileManager.default.removeItem(atPath: "\(root)/plain.txt")
            try FileManager.default.removeItem(atPath: "\(root)/secret.txt")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/mixed.zip"])
            #expect(end.status == .failed)
            #expect(end.result?.error?.contains("is protected with a password") == true)
            #expect(try Self.names(root) == ["mixed.zip"])
            await t.shutDown()
        }
    }

    @Test func aDamagedArchiveWithReadOnlyFoldersLeavesNothing() async throws {
        try await withUndoFolder { root, trashDir in
            var tar = TarBuilder()
            tar.add("locked/", .folder, mode: 0o555)
            tar.add("locked/inside.txt", mode: 0o444, contents: "inside")
            tar.add("locked/deeper/", .folder, mode: 0o500)
            tar.add("locked/deeper/leaf.txt", mode: 0o400, contents: String(repeating: "leaf", count: 4096))
            try tar.write(to: "\(root)/whole.tar")
            // Cut off in the middle of the last file.
            let whole = try Data(contentsOf: URL(fileURLWithPath: "\(root)/whole.tar"))
            try whole.prefix(whole.count - 1024 - 8192).write(to: URL(fileURLWithPath: "\(root)/cut.tar"))
            try FileManager.default.removeItem(atPath: "\(root)/whole.tar")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/cut.tar"])
            #expect(end.status == .failed)
            #expect(end.result?.error?.contains("can\u{2019}t be read") == true)
            #expect(try FileManager.default.contentsOfDirectory(atPath: root).sorted() == [".Trash", "cut.tar"])
            await t.shutDown()
        }
    }

    @Test func anArchiveWithReadOnlyFoldersComesOutAndUndoTakesItAway() async throws {
        try await withUndoFolder { root, trashDir in
            var tar = TarBuilder()
            tar.add("locked/", .folder, mode: 0o555)
            tar.add("locked/inside.txt", mode: 0o444, contents: "inside")
            try tar.write(to: "\(root)/ro.tar")
            Self.setAttribute("\(root)/ro.tar", "com.apple.quarantine", "0083;6734a1b2;Safari;")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/ro.tar"])
            #expect(end.status == .completed)
            #expect(end.result?.items.first?.note == false)
            #expect(try NativeArchiveTests.mode("\(root)/locked") == 0o555)
            #expect(Self.attribute("\(root)/locked", "com.apple.quarantine") == "0083;6734a1b2;Safari;")
            #expect(Self.attribute("\(root)/locked/inside.txt", "com.apple.quarantine") == "0083;6734a1b2;Safari;")
            try await t.undo()
            #expect(try Self.names(root) == ["ro.tar"])
            await t.shutDown()
        }
    }

    @Test func aRootFileSystemWithDevicesComesOutWithoutThem() async throws {
        try await withUndoFolder { root, trashDir in
            var tar = TarBuilder()
            tar.add("./", .folder, mode: 0o755)
            tar.add("./dev/", .folder, mode: 0o755)
            tar.add("./dev/null", .characterDevice, mode: 0o666)
            tar.add("./etc/", .folder, mode: 0o755)
            tar.add("./etc/hostname", contents: "box\n")
            try tar.write(to: "\(root)/rootfs.tar")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.extract(t, ["\(root)/rootfs.tar"])
            #expect(end.status == .completed)
            let item = try #require(end.result?.items.first)
            #expect(item.destinationPath == "\(root)/rootfs")
            // Only the device is counted, not the "./" the tar starts with.
            #expect(item.error?.hasPrefix("1 item was left out") == true)
            #expect(try Self.text("\(root)/rootfs/etc/hostname") == "box\n")
            #expect(try Self.names("\(root)/rootfs/dev").isEmpty)
            await t.shutDown()
        }
    }
}
