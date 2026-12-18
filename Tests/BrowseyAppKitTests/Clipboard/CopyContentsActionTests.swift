// Copy Contents in the app: real files read as an image or text, what goes on a private clipboard, and what is asked
// and said around it
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import os

@testable import BrowseyAppKit

@MainActor
@Suite struct CopyContentsActionTests {
    /// A folder of its own for each test, removed after it.
    final class Folder {
        let path = NSTemporaryDirectory() + "browsey-copy-contents-\(UUID().uuidString)"
        init() { try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(atPath: path) }

        @discardableResult
        func write(_ name: String, _ data: Data) -> String {
            let file = "\(path)/\(name)"
            FileManager.default.createFile(atPath: file, contents: data)
            return file
        }
    }

    /// A `width` by `height` image encoded as `type`, with its EXIF orientation when given.
    static func image(_ type: UTType, width: Int = 4, height: Int = 2, orientation: Int? = nil) -> Data {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let out = NSMutableData()
        let destination = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)!
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        CGImageDestinationAddImage(destination, context.makeImage()!, properties)
        CGImageDestinationFinalize(destination)
        return out as Data
    }

    static func size(ofPNG data: Data) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetType(source) as String? == UTType.png.identifier,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (width, height)
    }

    // MARK: Reading

    @Test func aPNGOrAJPEGIsCopiedAsItIsWithNothingElse() throws {
        let folder = Folder()
        let png = Self.image(.png)
        let read = FileContents.readNow(DiskPath(folder.write("shot.png", png)), guess: .image)
        #expect(read == .success(.image(type: "public.png", data: png, png: nil)))
        let jpeg = Self.image(.jpeg)
        #expect(
            FileContents.readNow(DiskPath(folder.write("photo.jpg", jpeg)), guess: .image)
                == .success(.image(type: "public.jpeg", data: jpeg, png: nil)))
    }

    @Test func anotherImageKeepsItsBytesAndGetsAPNGCopyTurnedAsItIsShown() throws {
        let folder = Folder()
        // A 4×2 TIFF that says it is shown turned a quarter (orientation 6): its PNG is 2×4.
        let tiff = Self.image(.tiff, orientation: 6)
        guard
            case .success(.image(let type, let data, let png)) = FileContents.readNow(
                DiskPath(folder.write("scan.tiff", tiff)), guess: .image)
        else {
            Issue.record("not read as an image")
            return
        }
        #expect(type == "public.tiff" && data == tiff)
        let size = try #require(png.flatMap(Self.size(ofPNG:)))
        #expect(size == (2, 4))
    }

    // A PNG copy is made of a picture as large as the viewer makes one whole: 50 megapixels and 16,384 pixels on a
    // side, a RAW by the Mac's memory (37 megapixels on any Mac, a 50 MP one from 16 GB).
    @Test func aPNGCopyIsMadeOnlyWithinTheViewersRulesForAWholePicture() {
        let gigabyte: UInt64 = 1 << 30
        #expect(FileContents.makesPNG(width: 10_000, height: 5_000, isRaw: false, physicalMemory: 8 * gigabyte))
        #expect(!FileContents.makesPNG(width: 10_000, height: 5_001, isRaw: false, physicalMemory: 128 * gigabyte))
        #expect(FileContents.makesPNG(width: 16_384, height: 100, isRaw: false, physicalMemory: 8 * gigabyte))
        #expect(!FileContents.makesPNG(width: 16_385, height: 100, isRaw: false, physicalMemory: 128 * gigabyte))
        #expect(FileContents.makesPNG(width: 7_400, height: 5_000, isRaw: true, physicalMemory: 8 * gigabyte))
        #expect(!FileContents.makesPNG(width: 8_640, height: 5_760, isRaw: true, physicalMemory: 8 * gigabyte))
        #expect(FileContents.makesPNG(width: 8_640, height: 5_760, isRaw: true, physicalMemory: 16 * gigabyte))
    }

    // A 20,000-pixel square scan, a few megabytes of TIFF, goes on as its own bytes alone: no PNG is made, which
    // decoded it whole at 1.6 GB and took 5 GB and 10 s to write. Read in well under a second, its pixels never
    // decoded.
    @Test func aHugeScanIsCopiedAsItsOwnBytesWithNoPNG() throws {
        let folder = Folder()
        let path = folder.path + "/scan.tiff"
        try TestPictures.writeFlatTIFF(path, width: 20_000, height: 20_000)
        let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
        let before = Self.footprint()
        let peak = OSAllocatedUnfairLock(initialState: before)
        let sampling = OSAllocatedUnfairLock(initialState: true)
        let sampler = Thread {
            while sampling.withLock({ $0 }) {
                let now = Self.footprint()
                peak.withLock { $0 = max($0, now) }
                usleep(2_000)
            }
        }
        sampler.start()
        let started = ContinuousClock.now
        let read = FileContents.readNow(DiskPath(path), guess: .image)
        let took = ContinuousClock.now - started
        sampling.withLock { $0 = false }
        let grew = peak.withLock { $0 } - before

        #expect(read == .success(.image(type: "public.tiff", data: bytes, png: nil)))
        #expect(took < .seconds(2), "\(took)")
        // The file's 6 MB, read once, and ImageIO's look at its header: never its 400 MB of pixels.
        #expect(grew < 200 << 20, "grew by \(grew >> 20) MB")
    }

    // A RAW named by its extension is read as one: a Sony ARW, which ImageIO takes for a TIFF with no picture when
    // given its bytes alone, is copied as its own bytes under its own type. Within the RAW rule its PNG copy is made
    // in its turn; past it (a 50 MP ARW on an 8 GB Mac), its own bytes alone.
    @Test func aSonyRawIsReadAsARaw() async throws {
        let arw = NSHomeDirectory() + "/Library/Caches/browsey-dev/guide-raw/2023_08_07_164049_1.ARW"
        try #require(FileManager.default.fileExists(atPath: arw), "the guide's fixtures aren't made")
        let bytes = try Data(contentsOf: URL(fileURLWithPath: arw))
        #expect(
            FileContents.readNow(DiskPath(arw), guess: .image, physicalMemory: 8 << 30)
                == .success(.image(type: "com.sony.arw-raw-image", data: bytes, png: nil)))
        guard
            case .raw(let type, let data) = FileContents.readFile(
                DiskPath(arw), guess: .image, physicalMemory: 64 << 30)
        else {
            Issue.record("not handed back to have its PNG made")
            return
        }
        #expect(type == "com.sony.arw-raw-image" && data == bytes)
        // Its PNG at all its 50 megapixels takes seconds and gigabytes: a release's large-file run makes it, off the
        // main thread as the app does, which the tests running beside it wait on (a minute held there starved one).
        guard ProcessInfo.processInfo.environment["BROWSEY_LARGE_FILE_TESTS"] == "1" else { return }
        let png = await Task.detached { FileContents.rawPNG(data, type: type) }.value
        let size = try #require(png.flatMap(Self.size(ofPNG:)))
        #expect(size.0 * size.1 > 40_000_000, "\(size)")
    }

    // A small RAW (a DNG) is copied as its own bytes and a PNG of it rendered, through the read the app makes, its
    // PNG in its turn with the viewer's RAWs.
    @Test func aRawWithinItsRuleGetsAPNGCopy() async throws {
        let folder = Folder()
        let path = folder.path + "/small.dng"
        try TestPictures.writeDNG(path)
        let read = await FileContents.read(DiskPath(path), guess: .image)
        guard case .success(.image(let type, let data, let png)) = read else {
            Issue.record("not read as an image: \(read)")
            return
        }
        #expect(type == "com.adobe.raw-image")
        #expect(data == (try Data(contentsOf: URL(fileURLWithPath: path))))
        let size = try #require(png.flatMap(Self.size(ofPNG:)))
        #expect(size.0 > 0 && size.1 > 0)
    }

    /// The process's memory footprint now, as Activity Monitor counts it.
    nonisolated static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }

    @Test func aFileNamedAsAnImageThatIsntOneSaysSo() {
        let folder = Folder()
        #expect(
            FileContents.readNow(DiskPath(folder.write("fake.png", Data("not an image".utf8))), guess: .image)
                == .failure(.notAnImage))
    }

    @Test func textIsReadAsUTF8OrUTF16AndAnythingElseIsRefused() {
        let folder = Folder()
        #expect(
            FileContents.readNow(DiskPath(folder.write("notes.md", Data("# Notes\nhé".utf8))), guess: .text)
                == .success(.text("# Notes\nhé", rtf: nil)))
        let utf16 = "hé".data(using: .utf16)!
        #expect(
            FileContents.readNow(DiskPath(folder.write("a.txt", utf16)), guess: .text)
                == .success(.text("hé", rtf: nil)))
        #expect(
            FileContents.readNow(DiskPath(folder.write("latin.txt", Data([0x63, 0x61, 0x66, 0xE9]))), guess: .text)
                == .failure(.unknownEncoding))
    }

    @Test func anRTFFileKeepsItsStylesBesideItsText() throws {
        let folder = Folder()
        let styled = NSAttributedString(string: "Bold", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
        let rtf = try styled.data(
            from: NSRange(location: 0, length: styled.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        #expect(
            FileContents.readNow(DiskPath(folder.write("letter.rtf", rtf)), guess: .text)
                == .success(.text("Bold", rtf: rtf)))
    }

    @Test func aFileWhoseNameDoesntSayIsReadForAnImageThenForText() {
        let folder = Folder()
        let png = Self.image(.png)
        #expect(
            FileContents.readNow(DiskPath(folder.write("picture", png)), guess: .unknown)
                == .success(.image(type: "public.png", data: png, png: nil)))
        #expect(
            FileContents.readNow(DiskPath(folder.write("Makefile", Data("all:\n\tmake\n".utf8))), guess: .unknown)
                == .success(.text("all:\n\tmake\n", rtf: nil)))
        #expect(
            FileContents.readNow(DiskPath(folder.write("blob", Data([0x50, 0x4B, 0x03, 0x04, 0x00]))), guess: .unknown)
                == .failure(.notImageOrText))
        #expect(
            FileContents.readNow(
                DiskPath(folder.write("backup.zip", Data([0x50, 0x4B, 0x03, 0x04, 0x00]))), guess: .other)
                == .failure(.notImageOrText))
    }

    // A `.key` is read to tell a private key from a Keynote document, whether one file (a zip archive) or a package.
    @Test func aKeyIsCopiedAsTextAndAKeynoteDocumentIsNeither() throws {
        let folder = Folder()
        let key = "-----BEGIN PRIVATE KEY-----\nMC4CAQAwBQYDK2VwBCIEIA==\n-----END PRIVATE KEY-----\n"
        #expect(
            FileContents.readNow(
                DiskPath(folder.write("tls.key", Data(key.utf8))), guess: CopyContents.guess(forName: "tls.key"))
                == .success(.text(key, rtf: nil)))
        let zip = Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00, 0x08, 0x00])
        #expect(
            FileContents.readNow(DiskPath(folder.write("Talk.key", zip)), guess: .unknown) == .failure(.notImageOrText))
        let package = "\(folder.path)/Deck.key"
        try FileManager.default.createDirectory(atPath: package, withIntermediateDirectories: false)
        FileManager.default.createFile(atPath: "\(package)/Index.zip", contents: zip)
        #expect(FileContents.readNow(DiskPath(package), guess: .unknown) == .failure(.notImageOrText))
        // A link to it too.
        try FileManager.default.createSymbolicLink(atPath: "\(folder.path)/link.key", withDestinationPath: package)
        #expect(FileContents.readNow("\(folder.path)/link.key", guess: .unknown) == .failure(.notImageOrText))
        // A certificate in binary.
        #expect(
            FileContents.readNow(
                DiskPath(folder.write("root.cer", Data([0x30, 0x82, 0x01, 0x0A, 0x02, 0x01, 0x00]))), guess: .unknown)
                == .failure(.notImageOrText))
    }

    @Test func anEmptyOrTooLargeFileIsNotRead() throws {
        let folder = Folder()
        #expect(FileContents.readNow(DiskPath(folder.write("empty.txt", Data())), guess: .text) == .failure(.empty))
        // Sparse: the size is all there is to it.
        let big = folder.write("big.log", Data())
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: big))
        try handle.truncate(atOffset: UInt64(CopyContents.textLimit + 1))
        try handle.close()
        #expect(FileContents.readNow(DiskPath(big), guess: .text) == .failure(.tooLarge(.text)))
        let huge = folder.write("huge.png", Data())
        let hugeHandle = try FileHandle(forWritingTo: URL(fileURLWithPath: huge))
        try hugeHandle.truncate(atOffset: UInt64(CopyContents.imageLimit + 1))
        try hugeHandle.close()
        #expect(FileContents.readNow(DiskPath(huge), guess: .image) == .failure(.tooLarge(.image)))
    }

    // "Too large" is for an image or text that would be copied if it were smaller: a large file that is neither (a
    // disk image, a Keynote document) is said to be neither, whatever its size.
    @Test func aLargeFileThatIsNeitherImageNorTextSaysSo() throws {
        let folder = Folder()
        func sparse(_ name: String, _ head: Data, size: Int64) throws -> String {
            let path = folder.write(name, head)
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
            try handle.truncate(atOffset: UInt64(size))
            try handle.close()
            return path
        }
        let binary = Data([0x7F, 0x45, 0x4C, 0x46, 0x00, 0x01])
        let image = try sparse("disk.dmg", binary, size: CopyContents.imageLimit + 1)
        #expect(FileContents.readNow(DiskPath(image), guess: .other) == .failure(.notImageOrText))
        let blob = try sparse("BLOB", binary, size: CopyContents.imageLimit + 1)
        #expect(FileContents.readNow(DiskPath(blob), guess: .unknown) == .failure(.notImageOrText))
        // A kind that is neither, between the two limits and with no zero byte at its start, is neither too.
        let pages = try sparse("talk.key", Data(repeating: 0x61, count: 64), size: CopyContents.textLimit + 1)
        #expect(FileContents.readNow(DiskPath(pages), guess: .other) == .failure(.notImageOrText))
        // An image too large is still told as one.
        let picture = try sparse("PICTURE", Self.image(.png), size: CopyContents.imageLimit + 1)
        #expect(FileContents.readNow(DiskPath(picture), guess: .unknown) == .failure(.tooLarge(.image)))
    }

    // A name that doesn't say what the file holds: more than the text copied is turned down by its size, before
    // any of it is read as text.
    @Test func aFileWithNoKnownKindLargerThanTheTextCopiedIsNotDecoded() throws {
        let folder = Folder()
        // Text all the way but for its last byte, which no encoding read has: decoding it whole would say "not text".
        var long = Data(repeating: 0x61, count: Int(CopyContents.textLimit))
        long.append(0xFF)
        #expect(
            FileContents.readNow(DiskPath(folder.write("LONGLOG", long)), guess: .unknown) == .failure(.tooLarge(.text))
        )
        // At the limit it is still read, and told for what it is.
        #expect(
            FileContents.readNow(DiskPath(folder.write("EDGE", long.dropLast(2) + [0x62])), guess: .unknown)
                == .success(.text(String(repeating: "a", count: Int(CopyContents.textLimit) - 1) + "b", rtf: nil)))
        // A large file that begins as no text does is neither, as a small one is.
        var blob = Data([0x7F, 0x45, 0x4C, 0x46, 0x00, 0x01])
        blob.append(Data(repeating: 0x61, count: Int(CopyContents.textLimit)))
        #expect(
            FileContents.readNow(DiskPath(folder.write("BLOB", blob)), guess: .unknown) == .failure(.notImageOrText))
        // A large image is still an image.
        let png = Self.image(.png) + Data(repeating: 0, count: Int(CopyContents.textLimit))
        #expect(
            FileContents.readNow(DiskPath(folder.write("PICTURE", png)), guess: .unknown)
                == .success(.image(type: "public.png", data: png, png: nil)))
    }

    @Test func aLinkIsReadForWhatItPointsToAndAMissingFileSaysWhy() throws {
        let folder = Folder()
        let target = folder.write("notes.txt", Data("linked".utf8))
        try FileManager.default.createSymbolicLink(atPath: "\(folder.path)/link.txt", withDestinationPath: target)
        #expect(
            FileContents.readNow("\(folder.path)/link.txt", guess: .text) == .success(.text("linked", rtf: nil)))
        guard case .failure(.unreadable(let reason)) = FileContents.readNow("\(folder.path)/gone.txt", guess: .text)
        else {
            Issue.record("a missing file was read")
            return
        }
        #expect(reason == "It’s no longer there.")
        #expect(
            CopyContents.unreadableMessage("gone.txt", reason)
                == "Browsey couldn’t read “gone.txt”. It’s no longer there.")
    }

    // MARK: The clipboard

    /// The clipboard holds what was written.
    static func wrote(_ write: PasteboardWrite) -> Bool {
        if case .written = write { true } else { false }
    }

    static func privateBoard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("browsey-test-\(UUID().uuidString)"))
    }

    @Test func anImageGoesOnTheClipboardInItsOwnFormatFirstAndPasteAsFileTakesItBack() {
        let board = Self.privateBoard()
        defer { board.releaseGlobally() }
        let heic = Data([1, 2, 3])
        let contents = FileContents.image(type: "public.heic", data: heic, png: Data([4, 5]))
        #expect(Self.wrote(contents.write(to: board, concealed: false)))
        let types = board.types?.map(\.rawValue) ?? []
        #expect(Array(types.prefix(2)) == ["public.heic", "public.png"])
        #expect(board.data(forType: NSPasteboard.PasteboardType("public.heic")) == heic)
        #expect(SystemClipboard(board).choice == .image(.heic))
    }

    @Test func textGoesOnAsPlainTextAndAnRTFFileAsItsStylesToo() {
        let board = Self.privateBoard()
        defer { board.releaseGlobally() }
        #expect(Self.wrote(FileContents.text("hello", rtf: nil).write(to: board, concealed: false)))
        #expect(board.string(forType: .string) == "hello")
        #expect(board.data(forType: .rtf) == nil)
        let rtf = Data("{\\rtf1 hi}".utf8)
        #expect(Self.wrote(FileContents.text("hi", rtf: rtf).write(to: board, concealed: false)))
        #expect(board.data(forType: .rtf) == rtf && board.string(forType: .string) == "hi")
        #expect(SystemClipboard(board).choice == .text)
    }

    @Test func aSecretIsMarkedAsPrivateOnTheClipboard() {
        let board = Self.privateBoard()
        defer { board.releaseGlobally() }
        #expect(Self.wrote(FileContents.text("KEY=1", rtf: nil).write(to: board, concealed: true)))
        #expect(PasteAsFile.isConcealed(types: board.types?.map(\.rawValue) ?? []))
        #expect(Self.wrote(FileContents.text("plain", rtf: nil).write(to: board, concealed: false)))
        #expect(!PasteAsFile.isConcealed(types: board.types?.map(\.rawValue) ?? []))
    }

    // MARK: The action

    /// A window's notifications, kept until the test is over. Each goes four seconds after it came by the real clock,
    /// which a busy moment of the test run (another suite holding the main actor) can pass between a copy and the
    /// check of what it said.
    static func toastCenter() -> ToastCenter {
        let center = ToastCenter()
        center.schedule = { _, _ in ToastCenter.Cancel {} }
        return center
    }

    @MainActor
    final class Fixture {
        let board = CopyContentsActionTests.privateBoard()
        let toasts = CopyContentsActionTests.toastCenter()
        let notices = NoticeSpy()
        var asked: [WriteQuestion] = []
        var answer = true
        let action: CopyContentsAction

        init() {
            let board = board
            let toasts = toasts
            action = CopyContentsAction(pasteboard: { board }, window: { nil }, toasts: { toasts })
            action.notices = notices
            action.confirm = { [unowned self] question, _ in
                asked.append(question)
                return answer
            }
        }

        isolated deinit { board.releaseGlobally() }

        var toastTitles: [String] { toasts.entries.map(\.title) }
    }

    @Test func aCopySaysSoAndNamesTheFile() async {
        let folder = Folder()
        let fixture = Fixture()
        let path = folder.write("notes.md", Data("hello".utf8))
        #expect(await fixture.action.copy(DiskPath(path)))
        #expect(fixture.board.string(forType: .string) == "hello")
        #expect(fixture.toasts.entries.map(\.title) == ["Copied text"])
        #expect(fixture.toasts.entries.first?.message == "notes.md")
        #expect(fixture.asked.isEmpty)
        // The Info panel's button says it instead.
        #expect(await fixture.action.copy(DiskPath(path), announce: false))
        #expect(fixture.toasts.entries.count == 1)
    }

    @Test func aFileThatUsuallyHoldsASecretIsAskedAboutAndNotCopiedWhenDeclined() async {
        let folder = Folder()
        let fixture = Fixture()
        fixture.board.clearContents()
        fixture.board.setString("before", forType: .string)
        let path = folder.write(".env", Data("TOKEN=abc".utf8))
        fixture.answer = false
        #expect(!(await fixture.action.copy(DiskPath(path))))
        #expect(fixture.asked.map(\.title) == ["\u{201C}.env\u{201D} may hold a password or a key. Copy its text?"])
        #expect(fixture.asked.first?.cancelIsDefault == true)
        #expect(fixture.board.string(forType: .string) == "before")
        fixture.answer = true
        #expect(await fixture.action.copy(DiskPath(path)))
        #expect(fixture.board.string(forType: .string) == "TOKEN=abc")
        #expect(PasteAsFile.isConcealed(types: fixture.board.types?.map(\.rawValue) ?? []))
    }

    // A link copies what it points to, so it is asked about for that file's name as for its own.
    @Test func aLinkToAFileThatUsuallyHoldsASecretIsAskedAbout() async throws {
        let folder = Folder()
        let fixture = Fixture()
        let secret = folder.write("prod.env", Data("TOKEN=abc".utf8))
        let link = "\(folder.path)/settings.txt"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: secret)
        #expect(await fixture.action.copy(DiskPath(link)))
        #expect(
            fixture.asked.map(\.title) == ["\u{201C}settings.txt\u{201D} may hold a password or a key. Copy its text?"])
        #expect(PasteAsFile.isConcealed(types: fixture.board.types?.map(\.rawValue) ?? []))
        // A link named as a secret is one, wherever it leads; a plain link to a plain file is not.
        let plain = folder.write("notes.md", Data("hello".utf8))
        try FileManager.default.createSymbolicLink(atPath: "\(folder.path)/.npmrc", withDestinationPath: plain)
        try FileManager.default.createSymbolicLink(atPath: "\(folder.path)/readme.md", withDestinationPath: plain)
        #expect(await fixture.action.copy("\(folder.path)/.npmrc"))
        #expect(fixture.asked.count == 2)
        #expect(await fixture.action.copy("\(folder.path)/readme.md"))
        #expect(fixture.asked.count == 2)
        #expect(!PasteAsFile.isConcealed(types: fixture.board.types?.map(\.rawValue) ?? []))
    }

    @Test func anImageNamedLikeAKeyIsCopiedWithoutAsking() async {
        let folder = Folder()
        let fixture = Fixture()
        #expect(await fixture.action.copy(DiskPath(folder.write("id_rsa_diagram.png", Self.image(.png)))))
        #expect(fixture.asked.isEmpty)
        #expect(fixture.toastTitles == ["Copied image"])
        #expect(!PasteAsFile.isConcealed(types: fixture.board.types?.map(\.rawValue) ?? []))
    }

    // A Keynote document is named ".key" as a private key is: it holds no text, so nothing is asked of it.
    @Test func aFileNamedLikeAKeyThatHoldsNoTextIsNotAskedAbout() async {
        let folder = Folder()
        let fixture = Fixture()
        let document = Data([0x50, 0x4B, 0x03, 0x04, 0xFF, 0xFE, 0x00, 0x00, 0x9C, 0xC3, 0x28, 0x00, 0x00])
        #expect(!(await fixture.action.copy(DiskPath(folder.write("Talk.key", document)))))
        #expect(fixture.asked.isEmpty)
        // A private key under the same name is asked about, once read.
        #expect(
            await fixture.action.copy(DiskPath(folder.write("server.key", Data("-----BEGIN PRIVATE KEY-----".utf8)))))
        #expect(fixture.asked.count == 1)
    }

    // MARK: Paste as File's reading of the clipboard

    @Test func theMenusTellTextFromItsTypeAndTheReadTellsWhatIsThere() async {
        let board = Self.privateBoard()
        defer { board.releaseGlobally() }
        let clipboard = SystemClipboard(board)
        // Text alone is text for the menus, unread; read, an empty one is nothing.
        board.declareTypes([.string], owner: nil)
        board.setString("", forType: .string)
        #expect(clipboard.choice == .text)
        let empty = await clipboard.read()
        #expect(empty.choice == .nothing && empty.data == nil)
        board.clearContents()
        board.setString("hello", forType: .string)
        #expect(clipboard.kind == .text)
        let text = await clipboard.read()
        #expect(text.choice == .text && text.data == Data("hello".utf8) && !text.concealed)
    }

    @Test func anImageWithOnlyBlankTextBesideItIsPastedAsTheImage() async {
        let board = Self.privateBoard()
        defer { board.releaseGlobally() }
        let png = Self.image(.png)
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setString(" \n", forType: .string)
        board.clearContents()
        #expect(board.writeObjects([item]))
        let clipboard = SystemClipboard(board)
        #expect(clipboard.choice == .image(.png))
        let contents = await clipboard.read()
        #expect(contents.choice == .image(.png) && contents.data == png)
    }

    @Test func whatCantBeCopiedIsAToastAndWhatWentWrongAnAlert() async {
        let folder = Folder()
        let fixture = Fixture()
        #expect(!(await fixture.action.copy(DiskPath(folder.write("empty.txt", Data())))))
        #expect(!(await fixture.action.copy(DiskPath(folder.write("blob", Data([0, 1, 2]))))))
        #expect(fixture.toastTitles == ["The file is empty", "Not an image or text"])
        #expect(fixture.toasts.entries.map(\.message) == ["empty.txt", "blob"])
        #expect(!(await fixture.action.copy(DiskPath(folder.write("fake.png", Data("x".utf8))))))
        #expect(fixture.notices.shown.map(\.title) == ["Couldn\u{2019}t Copy the Image"])
        #expect(fixture.notices.shown.map(\.message) == ["It couldn\u{2019}t be opened as an image."])
    }

    @Test func aSlowReadSaysItIsCopyingUntilItIsDone() async {
        let fixture = Fixture()
        let release = AsyncStream<Void>.makeStream()
        fixture.action.slowDelay = .milliseconds(1)
        fixture.action.read = { _, _ in
            for await _ in release.stream { break }
            return .success(.text("late", rtf: nil))
        }
        let copy = Task { await fixture.action.copy("/Volumes/Slow/notes.txt") }
        while !fixture.toastTitles.contains("Copying\u{2026}") { await Task.yield() }
        release.continuation.yield()
        #expect(await copy.value)
        #expect(fixture.toastTitles == ["Copied text"])
    }

    @Test func theCopyAskedForLastIsTheOneThatLands() async {
        let fixture = Fixture()
        let started = AsyncStream<Void>.makeStream()
        let first = AsyncStream<Void>.makeStream()
        fixture.action.slowDelay = .seconds(60)
        fixture.action.read = { path, _ in
            if path.string.hasSuffix("first.txt") {
                started.continuation.yield()
                for await _ in first.stream { break }
            }
            return .success(.text(NodePath.basename(path.string), rtf: nil))
        }
        let slow = Task { await fixture.action.copy("/a/first.txt") }
        for await _ in started.stream { break }
        #expect(await fixture.action.copy("/a/second.txt"))
        first.continuation.yield()
        #expect(!(await slow.value))
        #expect(fixture.board.string(forType: .string) == "second.txt")
        #expect(fixture.toastTitles == ["Copied text"])
    }

    // Something copied in another app while a slow read runs stays on the clipboard: the copy writes nothing, its
    // "Copying…" ends, and nothing is said, as for a later copy.
    @Test func whatWasCopiedElsewhereDuringASlowReadStays() async {
        let fixture = Fixture()
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        fixture.action.slowDelay = .milliseconds(1)
        fixture.action.read = { _, _ in
            started.continuation.yield()
            for await _ in release.stream { break }
            return .success(.text("late", rtf: nil))
        }
        let copy = Task { await fixture.action.copy("/Volumes/Slow/notes.txt") }
        for await _ in started.stream { break }
        while !fixture.toastTitles.contains("Copying\u{2026}") { await Task.yield() }
        fixture.board.clearContents()
        fixture.board.setString("copied in Safari", forType: .string)
        release.continuation.yield()

        #expect(!(await copy.value))
        #expect(fixture.board.string(forType: .string) == "copied in Safari")
        #expect(fixture.toasts.entries.isEmpty, "\(fixture.toastTitles)")
        #expect(fixture.notices.shown.isEmpty)
        // Asked again, it copies.
        fixture.action.read = { _, _ in .success(.text("again", rtf: nil)) }
        #expect(await fixture.action.copy("/Volumes/Slow/notes.txt"))
        #expect(fixture.board.string(forType: .string) == "again")
    }

    // Two tabs copying onto the one clipboard: the copy asked for last lands, whichever is read first. Read first, it
    // lands and the earlier one, read after, writes nothing over it; read last, the earlier one read first gives way
    // to it.
    @Test func betweenTwoTabsTheCopyAskedForLastLands() async {
        let board = Self.privateBoard()
        defer { board.releaseGlobally() }
        let toasts = CopyContentsActionTests.toastCenter()
        func tab() -> CopyContentsAction {
            let action = CopyContentsAction(pasteboard: { board }, window: { nil }, toasts: { toasts })
            action.notices = NoticeSpy()
            action.slowDelay = .seconds(60)
            return action
        }
        func held(_ action: CopyContentsAction) -> (started: AsyncStream<Void>, release: () -> Void) {
            let started = AsyncStream<Void>.makeStream()
            let gate = AsyncStream<Void>.makeStream()
            action.read = { path, _ in
                started.continuation.yield()
                for await _ in gate.stream { break }
                return .success(.text(NodePath.basename(path.string), rtf: nil))
            }
            return (started.stream, { gate.continuation.yield() })
        }

        // The earlier copy read last.
        let (first, second) = (tab(), tab())
        let firstRead = held(first)
        let earlier = Task { await first.copy("/a/earlier.txt") }
        for await _ in firstRead.started { break }
        second.read = { path, _ in .success(.text(NodePath.basename(path.string), rtf: nil)) }
        #expect(await second.copy("/b/later.txt"))
        firstRead.release()
        #expect(!(await earlier.value))
        #expect(board.string(forType: .string) == "later.txt")

        // The earlier copy read first.
        let (third, fourth) = (tab(), tab())
        let thirdRead = held(third)
        let fourthRead = held(fourth)
        let before = Task { await third.copy("/a/before.txt") }
        for await _ in thirdRead.started { break }
        let after = Task { await fourth.copy("/b/after.txt") }
        for await _ in fourthRead.started { break }
        thirdRead.release()
        #expect(!(await before.value))
        #expect(board.string(forType: .string) == "later.txt")
        fourthRead.release()
        #expect(await after.value)
        #expect(board.string(forType: .string) == "after.txt")
        #expect(toasts.entries.map(\.title) == ["Copied text", "Copied text"])
    }

    // A tab's "Copying…" ends as soon as a later copy is asked for in another window, whose own toasts say what
    // landed: what the first reads won't.
    @Test func aLaterCopyInAnotherWindowEndsTheFirstOnesCopying() async {
        let board = Self.privateBoard()
        defer { board.releaseGlobally() }
        let (firstToasts, secondToasts) = (Self.toastCenter(), Self.toastCenter())
        let first = CopyContentsAction(pasteboard: { board }, window: { nil }, toasts: { firstToasts })
        let second = CopyContentsAction(pasteboard: { board }, window: { nil }, toasts: { secondToasts })
        first.slowDelay = .milliseconds(1)
        let release = AsyncStream<Void>.makeStream()
        first.read = { _, _ in
            for await _ in release.stream { break }
            return .success(.text("early", rtf: nil))
        }
        second.read = { _, _ in .success(.text("later", rtf: nil)) }
        let early = Task { await first.copy("/Volumes/Slow/early.txt") }
        while !firstToasts.entries.map(\.title).contains("Copying\u{2026}") { await Task.yield() }

        #expect(await second.copy("/a/later.txt"))
        #expect(firstToasts.entries.isEmpty, "\(firstToasts.entries.map(\.title))")
        #expect(secondToasts.entries.map(\.title) == ["Copied text"])
        release.continuation.yield()
        #expect(!(await early.value))
        #expect(firstToasts.entries.isEmpty)
        #expect(board.string(forType: .string) == "later")
    }

    // Where a link leads is found as the disk spells it: the file's real path, an accent stored composed kept so.
    @Test func whereALinkLeadsIsSpelledAsTheDiskHasIt() async throws {
        let fixture = Fixture()
        let place = Folder()
        let folder = try #require(realpath(place.path, nil))
        defer { free(folder) }
        let real = String(cString: folder)
        let target = real + "/caf\u{E9}.txt"
        #expect(close(open(target, O_CREAT | O_WRONLY, 0o644)) == 0)
        let link = real + "/link.txt"
        #expect(symlink(real + "/cafe\u{301}.txt", link) == 0)
        #expect(Array(await fixture.action.resolve(DiskPath(link)).string.utf8) == Array(target.utf8))
        // A file that is no link is itself, and so is a path with nothing at it.
        #expect(Array(await fixture.action.resolve(DiskPath(target)).string.utf8) == Array(target.utf8))
        #expect(await fixture.action.resolve(DiskPath(real + "/gone.txt")) == DiskPath(real + "/gone.txt"))
    }

    // The file itself is read by its path's own bytes.
    @Test func readsAFileStoredWithAComposedAccent() throws {
        let folder = Folder()
        let path = folder.path + "/caf\u{E9}.png"
        let png = Self.image(.png)
        let descriptor = open(path, O_CREAT | O_WRONLY, 0o644)
        try #require(descriptor >= 0)
        #expect(png.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) } == png.count)
        close(descriptor)
        guard case .success(.image(let type, let data, _)) = FileContents.readNow(DiskPath(path), guess: .unknown)
        else {
            Issue.record("expected an image")
            return
        }
        #expect(type == UTType.png.identifier)
        #expect(data == png)
    }
}
