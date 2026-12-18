import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
// Convert Images' write: a converted copy of each picture beside it, under a free name, and its Undo
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import BrowseyOperations

/// Paths noted from any thread.
private final class Encoded: @unchecked Sendable {
    private let lock = NSLock()
    private var noted: [DiskPath] = []

    var paths: [DiskPath] { lock.withLock { noted } }

    func add(_ path: DiskPath) {
        lock.withLock { noted.append(path) }
    }
}

@MainActor
@Suite(.localOperationHang) struct ConvertImagesOperationTests {
    /// What is in the folder, the test's Trash left out.
    static func names(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0 != ".Trash" }.sorted()
    }

    /// A small PNG at `path`.
    static func picture(_ path: String, width: Int = 40, height: Int = 30) throws {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
        context.setFillColor(red: 0, green: 0.5, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let destination = try #require(
            CGImageDestinationCreateWithURL(
                URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    static func type(_ path: String) -> String? {
        CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil).flatMap { CGImageSourceGetType($0) }
            as String?
    }

    @discardableResult
    static func convert(
        _ t: UndoTest, _ names: [String], _ options: ImageConversionOptions = ImageConversionOptions(format: .heic)
    ) async throws -> WriteOperationEvent {
        try await t.finish(
            t.coordinator.convertImages(paths: names.map { "\(t.root)/\($0)" }, options: options, window: t.window))
    }

    @Test func eachPictureGetsAConvertedCopyBesideItAndKeepsItsOriginal() async throws {
        try await withUndoFolder { root, trashDir in
            try Self.picture("\(root)/a.png")
            try Self.picture("\(root)/b.png")
            let original = try Data(contentsOf: URL(fileURLWithPath: "\(root)/a.png"))
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.convert(t, ["a.png", "b.png"])
            #expect(end.action == .convertImages)
            #expect(end.status == .completed)
            #expect(end.result?.targetPath?.string == root)
            #expect(end.result?.items.map(\.destinationPath) == ["\(root)/a.heic", "\(root)/b.heic"])
            #expect(try Self.names(root) == ["a.heic", "a.png", "b.heic", "b.png"])
            #expect(Self.type("\(root)/a.heic") == UTType.heic.identifier)
            #expect(try Data(contentsOf: URL(fileURLWithPath: "\(root)/a.png")) == original)
            await t.shutDown()
        }
    }

    @Test func aTakenNameGivesTheNextFreeOneAndNothingIsReplaced() async throws {
        try await withUndoFolder { root, trashDir in
            try Self.picture("\(root)/photo.png")
            try UndoDisk.write("\(root)/photo.jpg", "mine")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.convert(t, ["photo.png"], ImageConversionOptions(format: .jpeg))
            #expect(end.result?.items.first?.destinationPath == "\(root)/photo 2.jpg")
            #expect(try String(contentsOfFile: "\(root)/photo.jpg", encoding: .utf8) == "mine")
            // Converted to its own format, a picture is numbered too.
            let same = try await Self.convert(t, ["photo.png"], ImageConversionOptions(format: .png, size: .scale(50)))
            #expect(same.result?.items.first?.destinationPath == "\(root)/photo 2.png")
            await t.shutDown()
        }
    }

    // A picture's own name is numbered whole, whatever it ends in: "Scan 4.png" would read as the next scan.
    @Test func aTakenNameEndingInANumberIsNumberedWholeAndNotCountedOnFrom() async throws {
        try await withUndoFolder { root, trashDir in
            let scans = ["Scan 1.png", "Scan 2.png", "Scan 3.png"]
            for scan in scans { try Self.picture("\(root)/\(scan)") }
            let originals = try scans.map { try Data(contentsOf: URL(fileURLWithPath: "\(root)/\($0)")) }
            let t = UndoTest(root: root, trashDir: trashDir)
            let half = ImageConversionOptions(format: .png, size: .scale(50))
            let together = try await Self.convert(t, scans, half)
            #expect(
                together.result?.items.map(\.destinationPath)
                    == ["\(root)/Scan 1 2.png", "\(root)/Scan 2 2.png", "\(root)/Scan 3 2.png"])
            let again = try await Self.convert(t, ["Scan 3.png"], half)
            #expect(again.result?.items.first?.destinationPath == "\(root)/Scan 3 3.png")
            // In another format whose name is taken, the same.
            try UndoDisk.write("\(root)/Scan 3.jpg", "mine")
            let other = try await Self.convert(t, ["Scan 3.png"], ImageConversionOptions(format: .jpeg))
            #expect(other.result?.items.first?.destinationPath == "\(root)/Scan 3 2.jpg")
            #expect(
                try Self.names(root) == [
                    "Scan 1 2.png", "Scan 1.png", "Scan 2 2.png", "Scan 2.png", "Scan 3 2.jpg", "Scan 3 2.png",
                    "Scan 3 3.png", "Scan 3.jpg", "Scan 3.png",
                ])
            #expect(try scans.map { try Data(contentsOf: URL(fileURLWithPath: "\(root)/\($0)")) } == originals)
            #expect(try String(contentsOfFile: "\(root)/Scan 3.jpg", encoding: .utf8) == "mine")
            await t.shutDown()
        }
    }

    @Test func onePictureThatCantBeConvertedDoesntKeepTheOthersFromIt() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.write("\(root)/broken.png", "not a picture")
            try Self.picture("\(root)/good.png")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.convert(t, ["broken.png", "good.png"])
            #expect(end.status == .partial)
            #expect(end.result?.items.map(\.status) == [.failed, .completed])
            #expect(end.result?.error == ConvertImagesText.notAnImage)
            #expect(try Self.names(root) == ["broken.png", "good.heic", "good.png"])
            await t.shutDown()
        }
    }

    @Test func anExactSizeLargerThanAPictureFailsIt() async throws {
        try await withUndoFolder { root, trashDir in
            try Self.picture("\(root)/small.png", width: 40, height: 30)
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.convert(
                t, ["small.png"],
                ImageConversionOptions(
                    format: .png, size: .custom(width: 50, height: 20, unit: .pixels, proportional: false)))
            #expect(end.status == .failed)
            #expect(end.result?.error == ConvertImagesText.tooSmall(PixelSize(width: 40, height: 30)))
            #expect(try Self.names(root) == ["small.png"])
            await t.shutDown()
        }
    }

    @Test func oneUndoMovesTheNewFilesToTheTrashAndRedoPutsThemBack() async throws {
        try await withUndoFolder { root, trashDir in
            try Self.picture("\(root)/a.png")
            try Self.picture("\(root)/b.png")
            let t = UndoTest(root: root, trashDir: trashDir)
            let before = t.snapshot()
            try await Self.convert(t, ["a.png", "b.png"])
            #expect(t.history.menu().undo == "Convert 2 Images")
            let after = t.snapshot()
            try await t.undo()
            #expect(t.snapshot() == before)
            #expect(t.inTrash().count == 2)
            try await t.undo(.redo)
            #expect(t.snapshot() == after)
            await t.shutDown()
        }
    }

    @Test func picturesInSeveralFoldersAreEachConvertedInTheirOwn() async throws {
        try await withUndoFolder { root, trashDir in
            try FileManager.default.createDirectory(atPath: "\(root)/one", withIntermediateDirectories: false)
            try FileManager.default.createDirectory(atPath: "\(root)/two", withIntermediateDirectories: false)
            try Self.picture("\(root)/one/a.png")
            try Self.picture("\(root)/two/a.png")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await Self.convert(t, ["one/a.png", "two/a.png"])
            #expect(end.result?.targetPath == nil)
            #expect(try Self.names("\(root)/one") == ["a.heic", "a.png"])
            #expect(try Self.names("\(root)/two") == ["a.heic", "a.png"])
            #expect(t.history.menu().undo == "Convert 2 Images")
            await t.shutDown()
        }
    }

    // A folder chosen takes every new image, two of one name numbered, the originals left where they are; it is
    // where the new files are selected, and one Undo takes them all to the Trash.
    @Test func picturesAreSavedInAFolderChosen() async throws {
        try await withUndoFolder { root, trashDir in
            for folder in ["one", "two", "out"] {
                try FileManager.default.createDirectory(atPath: "\(root)/\(folder)", withIntermediateDirectories: false)
            }
            try Self.picture("\(root)/one/a.png")
            try Self.picture("\(root)/two/a.png")
            let t = UndoTest(root: root, trashDir: trashDir)
            let end = try await t.finish(
                t.coordinator.convertImages(
                    paths: ["\(root)/one/a.png", "\(root)/two/a.png"], options: ImageConversionOptions(format: .heic),
                    destination: "\(root)/out", window: t.window))
            #expect(end.status == .completed)
            #expect(end.result?.targetPath?.string.hasSuffix("/out") == true)
            #expect(try Self.names("\(root)/out") == ["a 2.heic", "a.heic"])
            #expect(try Self.names("\(root)/one") == ["a.png"])
            #expect(try Self.names("\(root)/two") == ["a.png"])
            #expect(Self.type("\(root)/out/a.heic") == "public.heic")
            try await t.undo()
            #expect(try Self.names("\(root)/out").isEmpty)
            await t.shutDown()
        }
    }

    // A folder chosen that takes no new file is refused before anything starts; one in the Trash too.
    @Test func aFolderChosenThatTakesNoFileIsRefusedFirst() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.canModifyFolderImpl = { path in
            if path == "/Volumes/Card/out" { throw NativeError.errno(EACCES, syscall: "access", path: path) }
        }
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let encoded = Encoded()
        await #expect(throws: WriteCoordinatorError.self) {
            try await coordinator.convertImages(
                paths: ["/Users/demo/a.png"], options: ImageConversionOptions(), destination: "/Volumes/Card/out",
                window: window,
                encode: { path, _ in
                    encoded.add(path)
                    return Data([1, 2, 3])
                })
        }
        #expect(encoded.paths.isEmpty && fileSystem.calls.writeNewFile.isEmpty)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func nothingIsMadeInTheTrash() async throws {
        try await withUndoFolder { root, trashDir in
            let trash = "\(root)/.Trash"
            try Self.picture("\(trash)/old.png")
            let t = UndoTest(root: root, trashDir: trashDir)
            await #expect(throws: (any Error).self) {
                try await t.coordinator.convertImages(
                    paths: ["\(trash)/old.png"], options: ImageConversionOptions(), window: t.window)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: trash) == ["old.png"])
            await t.shutDown()
        }
    }

    @Test func aFileThatCantBeGivenItsNameIsRemoved() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.renameExclusiveImpl = { from, _ in
            throw NativeError.errno(EEXIST, syscall: "rename", path: from)
        }
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        _ = try await coordinator.convertImages(
            paths: ["/Users/demo/a.png"], options: ImageConversionOptions(), window: window,
            encode: { _, _ in Data([1, 2, 3]) })
        let end = await window.ended("write-op-1")
        #expect(end.status == .failed)
        #expect(end.result?.error == "An item named \u{201C}a.jpg\u{201D} already exists.")
        let partial = fileSystem.calls.writeNewFile.first
        #expect(partial?.hasPrefix("/Users/demo/.") == true)
        #expect(partial != nil && fileSystem.calls.rm.map(\.0) == [partial!])
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // A folder that takes no new file says so before any picture in it is encoded.
    @Test func aFolderThatTakesNoNewFileIsFoundBeforeEncoding() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.canModifyFolderImpl = { path in
            if path == "/Users/demo/locked" { throw NativeError.errno(EACCES, syscall: "access", path: path) }
        }
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let encoded = Encoded()
        _ = try await coordinator.convertImages(
            paths: ["/Users/demo/locked/a.png", "/Users/demo/open/b.png"], options: ImageConversionOptions(),
            window: window,
            encode: { path, _ in
                encoded.add(path)
                return Data([1, 2, 3])
            })
        let end = await window.ended("write-op-1")
        #expect(end.status == .partial)
        #expect(encoded.paths == ["/Users/demo/open/b.png"])
        let items = end.result?.items ?? []
        #expect(items.map(\.status) == [.failed, .completed])
        #expect(items.first?.error?.isEmpty == false)
        #expect(items.last?.destinationPath == "/Users/demo/open/b.jpg")
        #expect(fileSystem.calls.writeNewFile.allSatisfy { $0.hasPrefix("/Users/demo/open/.") })
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // A name taken between the look and the rename gives the next free one, as an archive's does.
    @Test func aNameTakenMeanwhileGivesTheNextFreeOne() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let taken = Encoded()
        fileSystem.lstatImpl = { path in
            if taken.paths.contains(path) { return Stats.file() }
            throw OperationError("missing")
        }
        fileSystem.renameExclusiveImpl = { from, to in
            // Something else made "a.jpg" first.
            if to == "/Users/demo/a.jpg" {
                taken.add(to)
                throw NativeError.errno(EEXIST, syscall: "rename", path: from, dest: to)
            }
        }
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        _ = try await coordinator.convertImages(
            paths: ["/Users/demo/a.png"], options: ImageConversionOptions(), window: window,
            encode: { _, _ in Data([1, 2, 3]) })
        let end = await window.ended("write-op-1")
        #expect(end.status == .completed)
        #expect(end.result?.items.first?.destinationPath == "/Users/demo/a 2.jpg")
        #expect(fileSystem.calls.renameExclusive.map(\.1) == ["/Users/demo/a.jpg", "/Users/demo/a 2.jpg"])
        // The file filled under a hidden name is the one renamed, and nothing is removed.
        #expect(Set(fileSystem.calls.renameExclusive.map(\.0)) == Set(fileSystem.calls.writeNewFile))
        #expect(fileSystem.calls.rm.isEmpty)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func stoppingLeavesTheRestNotStarted() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let gate = DispatchSemaphore(value: 0)
        let handle = try await coordinator.convertImages(
            paths: ["/Users/demo/a.png", "/Users/demo/b.png", "/Users/demo/c.png"], options: ImageConversionOptions(),
            window: window,
            encode: { _, _ in
                gate.wait()
                return Data([1])
            })
        _ = coordinator.cancel(handle.operationId, window: window)
        gate.signal()
        gate.signal()
        gate.signal()
        let end = await window.ended(handle.operationId)
        #expect(end.status == .cancelled)
        #expect(end.result?.items.filter { $0.status == .completed }.count ?? 0 <= 1)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Stop pressed while the only picture, or the last, is being encoded: nothing is written, and the run is told as
    // stopped, not as done. The pictures before it, encoded beside it, are made first.
    @Test(arguments: [1, 3]) func stoppingWhileTheLastPictureIsEncodedWritesNothingOfIt(count: Int) async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let paths = (0..<count).map { "/Users/demo/\($0).png" }
        let last = paths[count - 1]
        let encoding = DispatchSemaphore(value: 0)
        let gate = DispatchSemaphore(value: 0)
        let handle = try await coordinator.convertImages(
            paths: paths.map(DiskPath.init), options: ImageConversionOptions(), window: window,
            encode: { path, _ in
                if path == DiskPath(last) {
                    // Once the pictures before it have their names.
                    try NativeTestFiles.waitUntil { fileSystem.calls.renameExclusive.count == count - 1 }
                    encoding.signal()
                    gate.wait()
                }
                return Data([1])
            })
        await BlockingWork.run { encoding.wait() }
        _ = coordinator.cancel(handle.operationId, window: window)
        gate.signal()
        let end = await window.ended(handle.operationId)
        // Stopped with nothing made, or with the pictures before it made.
        #expect(end.status == (count == 1 ? .cancelled : .partial))
        let items = try #require(end.result?.items)
        #expect(items.filter { $0.status == .completed }.count == count - 1)
        #expect(items.last?.sourcePath == DiskPath(last))
        #expect(items.last?.status != .completed)
        #expect(items.last?.destinationPath == nil)
        #expect(fileSystem.calls.writeNewFile.count == count - 1)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Four pictures are encoded at once, two when the new files are AVIF, whose encoder already works on several
    // threads: never more, and as many as that while enough are left.
    @Test(arguments: [(ImageFormat.jpeg, 4), (.heic, 4), (.png, 4), (.tiff, 4), (.avif, 2)])
    func picturesAreEncodedFourAtOnceAndAVIFTwo(format: ImageFormat, most: Int) async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let inFlight = InFlight()
        let paths = (0..<10).map { "/Users/demo/\($0).png" }
        let handle = try await coordinator.convertImages(
            paths: paths.map(DiskPath.init), options: ImageConversionOptions(format: format), window: window,
            encode: { path, _ in
                inFlight.enter()
                defer { inFlight.leave() }
                // The first pictures are held until as many as may be are encoded at once: the most at once is then
                // reached whatever the Mac is doing, and never passed.
                if let place = paths.firstIndex(of: path.string), place < most {
                    try NativeTestFiles.waitUntil { inFlight.most >= most }
                }
                return Data([1])
            })
        let end = await window.ended(handle.operationId)
        #expect(end.status == .completed)
        #expect(inFlight.most == most)
        #expect(WriteCoordinator.picturesAtOnce(format) == most)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // A camera's RAW is encoded with no other RAW beside it: macOS's RAW decoder crashed the app with several read at
    // once, and a RAW's rendering takes near a gigabyte while it runs.
    @Test func rawsAreEncodedOneAtATime() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let raws = InFlight()
        let paths = ["a.arw", "b.dng", "c.nef", "d.cr2", "e.arw", "f.dng"].map { "/Users/demo/\($0)" }
        let handle = try await coordinator.convertImages(
            paths: paths.map(DiskPath.init), options: ImageConversionOptions(format: .jpeg), window: window,
            encode: { _, _ in
                raws.enter()
                defer { raws.leave() }
                // Time for another to begin beside it, were it let: a RAW encoded alone passes whatever this is.
                usleep(20_000)
                return Data([1])
            })
        let end = await window.ended(handle.operationId)
        #expect(end.status == .completed)
        #expect(raws.most == 1)
        #expect(end.result?.items.map(\.sourcePath?.string) == paths.map(Optional.some))
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Beside a RAW, pictures of other kinds are encoded as before, and everything is placed in the selection's order.
    @Test func otherPicturesAreEncodedBesideARaw() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let raws = InFlight()
        let others = InFlight()
        let paths = ["a.arw", "b.png", "c.png", "d.arw", "e.png", "f.arw"].map { "/Users/demo/\($0)" }
        let handle = try await coordinator.convertImages(
            paths: paths.map(DiskPath.init), options: ImageConversionOptions(format: .jpeg), window: window,
            encode: { path, _ in
                if WriteCoordinator.isRaw(path) {
                    raws.enter()
                    defer { raws.leave() }
                    // The first RAW is held until a picture after it is encoded beside it.
                    if path == DiskPath(paths[0]) { try NativeTestFiles.waitUntil { others.most >= 1 } }
                    return Data([1])
                }
                others.enter()
                defer { others.leave() }
                return Data([1])
            })
        let end = await window.ended(handle.operationId)
        #expect(end.status == .completed)
        #expect(raws.most == 1)
        #expect(others.most >= 1)
        let made = paths.map { NodePath.dirname($0) + "/" + NodePath.basename($0).split(separator: ".")[0] + ".jpg" }
        #expect(end.result?.items.map(\.destinationPath?.string) == made.map(Optional.some))
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Whichever picture is encoded first, each is placed in the selection's order: the results, the names taken and
    // the progress go as one at a time would have them. Here the first is the slowest.
    @Test func theSelectionsOrderIsKeptWhicheverIsEncodedFirst() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let paths = (0..<7).map { "/Users/demo/\($0).png" }
        let handle = try await coordinator.convertImages(
            paths: paths.map(DiskPath.init), options: ImageConversionOptions(format: .jpeg), window: window,
            encode: { path, _ in
                // The earlier in the selection, the longer it takes.
                let place = paths.firstIndex(of: path.string) ?? 0
                usleep(UInt32((paths.count - place) * 15_000))
                return Data([1])
            })
        let end = await window.ended(handle.operationId)
        let made = paths.map { $0.replacingOccurrences(of: ".png", with: ".jpg") }
        #expect(end.status == .completed)
        let items = try #require(end.result?.items)
        #expect(items.map(\.sourcePath?.string) == paths.map(Optional.some))
        #expect(items.map(\.destinationPath?.string) == made.map(Optional.some))
        #expect(fileSystem.calls.renameExclusive.map(\.1) == made)
        #expect(fileSystem.calls.writeNewFile.count == paths.count)
        // Progress never goes back, and counts each picture made.
        let counts = window.progress.filter { $0.operationId == handle.operationId }.map(\.completedItemCount)
        #expect(counts == counts.sorted())
        #expect(end.completedItemCount == paths.count)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Pictures of one name in several formats, all to HEIC: numbered in the selection's order, as one at a time
    // would, though the first takes longest; one Undo takes them all to the Trash.
    @Test func namesThatCollideAreNumberedInTheSelectionsOrder() async throws {
        try await withUndoFolder { root, trashDir in
            let names = ["a.png", "a.jpg", "a.tiff", "a.gif"]
            for name in names { try Self.picture("\(root)/\(name)") }
            let t = UndoTest(root: root, trashDir: trashDir)
            let first = "\(root)/a.png"
            let othersEncoded = InFlight()
            let end = try await t.finish(
                t.coordinator.convertImages(
                    paths: names.map { "\(root)/\($0)" }, options: ImageConversionOptions(format: .heic),
                    window: t.window,
                    encode: { path, options in
                        // The first is encoded last, once the three after it are.
                        if path == DiskPath(first) {
                            try NativeTestFiles.waitUntil { othersEncoded.most >= names.count - 1 }
                            return try ImageConverter.convert(path, options)
                        }
                        let data = try ImageConverter.convert(path, options)
                        othersEncoded.enter()
                        return data
                    }))
            #expect(end.status == .completed)
            #expect(
                end.result?.items.map(\.destinationPath)
                    == ["\(root)/a.heic", "\(root)/a 2.heic", "\(root)/a 3.heic", "\(root)/a 4.heic"])
            #expect(t.history.menu().undo == "Convert 4 Images")
            try await t.undo()
            #expect(try Self.names(root) == names.sorted())
            await t.shutDown()
        }
    }

    // A picture that fails among others encoded beside it keeps none of them from being made, and is told in its
    // place.
    @Test func aPictureThatFailsAmongOthersEncodedBesideItKeepsNoneFromIt() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let paths = (0..<6).map { "/Users/demo/\($0).png" }
        let failing = paths[2]
        let handle = try await coordinator.convertImages(
            paths: paths.map(DiskPath.init), options: ImageConversionOptions(format: .jpeg), window: window,
            encode: { path, _ in
                usleep(10_000)
                if path == DiskPath(failing) { throw ImageConverter.Failure.notAnImage }
                return Data([1])
            })
        let end = await window.ended(handle.operationId)
        #expect(end.status == .partial)
        #expect(
            end.result?.items.map(\.status) == [.completed, .completed, .failed, .completed, .completed, .completed])
        #expect(end.result?.error == ConvertImagesText.notAnImage)
        #expect(end.result?.items[2].destinationPath == nil)
        #expect(fileSystem.calls.writeNewFile.count == 5)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // Stop pressed while four pictures are encoded: those already made stay, those being encoded write nothing and
    // are told as not reached, as one at a time tells its one, and those not begun aren't begun.
    @Test func stoppingWhileSeveralAreEncodedWritesNothingOfThemAndBeginsNoMore() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()
        let paths = (0..<8).map { "/Users/demo/\($0).png" }
        let quick = Set(paths.prefix(2))
        let begun = Encoded()
        let started = DispatchSemaphore(value: 0)
        let gate = DispatchSemaphore(value: 0)
        let handle = try await coordinator.convertImages(
            paths: paths.map(DiskPath.init), options: ImageConversionOptions(format: .jpeg), window: window,
            encode: { path, _ in
                begun.add(path)
                // The first two are made at once; the next four wait for the gate.
                guard !quick.contains(path.string) else { return Data([1]) }
                started.signal()
                gate.wait()
                return Data([1])
            })
        // The first two made, and four more being encoded.
        await BlockingWork.run {
            for _ in 0..<4 { started.wait() }
            try? NativeTestFiles.waitUntil { fileSystem.calls.renameExclusive.count == 2 }
        }
        _ = coordinator.cancel(handle.operationId, window: window)
        for _ in 0..<4 { gate.signal() }
        let end = await window.ended(handle.operationId)
        #expect(end.status == .partial)
        let items = try #require(end.result?.items)
        #expect(items.map(\.sourcePath?.string) == paths.map(Optional.some))
        #expect(items.map(\.status) == [.completed, .completed] + Array(repeating: .cancelled, count: 6))
        #expect(Set(begun.paths) == Set(paths.prefix(6).map(DiskPath.init)))
        #expect(fileSystem.calls.writeNewFile.count == 2)
        #expect(end.result?.error == LocalWriteResults.stoppedMessage(2, ConvertImagesText.stoppedDone))
        await coordinator.shutDown(maxWaitMs: 0)
    }
}

/// How many encodings run at once, and the most there were.
private final class InFlight: @unchecked Sendable {
    private let lock = NSLock()
    private var now = 0
    private var highest = 0

    var most: Int { lock.withLock { highest } }

    func enter() {
        lock.withLock {
            now += 1
            highest = max(highest, now)
        }
    }

    func leave() {
        lock.withLock { now -= 1 }
    }
}
