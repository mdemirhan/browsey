import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyFileSystem

/// Gives every path an image of its own and remembers what it was asked for.
private final class RecordingSource: IconSource, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [DiskPath] = []
    private let answer: @Sendable (DiskPath) -> NSImage?

    init(answer: @escaping @Sendable (DiskPath) -> NSImage? = { _ in NSImage(size: NSSize(width: 2, height: 2)) }) {
        self.answer = answer
    }

    var paths: [DiskPath] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func icon(atPath path: DiskPath) -> NSImage? {
        lock.lock()
        recorded.append(path)
        lock.unlock()
        return answer(path)
    }
}

/// Holds its first answer until let go, and draws a new image each time it is asked.
private final class HeldSource: IconSource, @unchecked Sendable {
    private let lock = NSLock()
    private let gate = DispatchSemaphore(value: 0)
    private var drawn: [NSImage] = []

    var images: [NSImage] {
        lock.lock()
        defer { lock.unlock() }
        return drawn
    }

    func letFirstAnswer() { gate.signal() }

    func icon(atPath path: DiskPath) -> NSImage? {
        let image = NSImage(size: NSSize(width: 2, height: 2))
        lock.lock()
        drawn.append(image)
        let first = drawn.count == 1
        lock.unlock()
        if first { gate.wait() }
        return image
    }
}

/// Tells a folder drawn as Quick Look draws it from an item drawn as the workspace does.
private final class FolderRecordingSource: IconSource, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedItems: [DiskPath] = []
    private var recordedFolders: [DiskPath] = []

    var items: [DiskPath] { lock.withLock { recordedItems } }
    var folders: [DiskPath] { lock.withLock { recordedFolders } }

    func icon(atPath path: DiskPath) -> NSImage? {
        lock.withLock { recordedItems.append(path) }
        return NSImage(size: NSSize(width: 32, height: 32))
    }

    func folderIcon(atPath path: DiskPath) async -> NSImage? {
        lock.withLock { recordedFolders.append(path) }
        return NSImage(size: NSSize(width: 32, height: 32))
    }
}

/// Draws a type's icon at once, as the workspace does, and remembers which extensions it drew.
private final class TypeIconSource: IconSource, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedTypes: [String] = []
    private var recordedPaths: [DiskPath] = []

    var types: [String] { lock.withLock { recordedTypes } }
    var paths: [DiskPath] { lock.withLock { recordedPaths } }

    func icon(atPath path: DiskPath) -> NSImage? {
        lock.withLock { recordedPaths.append(path) }
        return NSImage(size: NSSize(width: 2, height: 2))
    }

    func typeIcon(forExtension fileExtension: String) -> NSImage? {
        lock.withLock { recordedTypes.append(fileExtension) }
        return NSImage(size: NSSize(width: 2, height: 2))
    }
}

@MainActor
private func fetch(_ store: FileIconStore, _ request: IconRequest, deferLoad: Bool = false) async -> NSImage? {
    await withCheckedContinuation { continuation in
        store.load(request, deferLoad: deferLoad) { continuation.resume(returning: $0) }
    }
}

@MainActor
private func makeStore(source: RecordingSource, samples: TemporaryDirectory) -> FileIconStore {
    FileIconStore(source: source, samples: IconSamples(root: samples.appending("samples")), pressure: MemoryPressure())
}

private func entry(
    _ path: String, extension fileExtension: String = "", kind: IconEntryKind = .file, executable: Bool? = nil
)
    -> IconEntry
{
    IconEntry(
        path: DiskPath(path), name: (path as NSString).lastPathComponent, extension: fileExtension, kind: kind,
        isExecutable: executable)
}

@MainActor @Suite struct FileIconStoreTests {
    @Test func anIconIsMissingUntilItArrivesAndNoneWhenMacOSHasNone() async throws {
        try await withTemporaryDirectory { directory in
            let store = makeStore(source: RecordingSource { _ in nil }, samples: directory)
            let request = IconRequest(entry: entry("/a/pending-folder", kind: .directory))
            guard case .missing = store.lookup(request) else {
                Issue.record("known before it was asked for")
                return
            }

            let image = await fetch(store, request)
            #expect(image == nil)
            guard case .none = store.lookup(request) else {
                Issue.record("not remembered as having none")
                return
            }
        }
    }

    // A file's icon by its extension comes from its type off the main thread without reading the file, and once
    // cached is returned synchronously on lookup and load; an icon that depends on the item itself is still read by path.
    @Test func aFilesTypeIconLoadsOffThreadWithoutReadingTheFile() async throws {
        try await withTemporaryDirectory { directory in
            let source = TypeIconSource()
            let store = FileIconStore(
                source: source, samples: IconSamples(root: directory.appending("samples")), pressure: MemoryPressure())
            let photo = IconRequest(entry: entry("/Volumes/Slow/photo.JPG", extension: "JPG"))
            guard case .missing = store.lookup(photo) else {
                Issue.record("unseen extension lookup blocked on the main thread")
                return
            }
            #expect(source.types.isEmpty)
            let first = try #require(await fetch(store, photo))
            guard case .image(let cached) = store.lookup(photo) else {
                Issue.record("not cached after off-thread load")
                return
            }
            #expect(cached === first)
            var answered: NSImage?
            store.load(IconRequest(entry: entry("/Volumes/Slow/other.jpg", extension: "jpg"))) { answered = $0 }
            #expect(answered === first)
            #expect(source.types == ["jpg"])
            #expect(source.paths.isEmpty)

            let app = IconRequest(entry: entry("/Applications/Mail.app", kind: .bundle))
            guard case .missing = store.lookup(app) else {
                Issue.record("an app's own icon drawn at once")
                return
            }
            #expect(await fetch(store, app) != nil)
            #expect(source.paths == ["/Applications/Mail.app"])
        }
    }

    @Test func asksForAnIconOnceAndReusesIt() async throws {
        try await withTemporaryDirectory { directory in
            let source = RecordingSource()
            let store = makeStore(source: source, samples: directory)
            let request = IconRequest(entry: entry("/usr/bin/icon-once"))
            #expect(request.cacheKey == "path:/usr/bin/icon-once")

            let first = await fetch(store, request)
            let second = await fetch(store, request)
            #expect(first != nil)
            #expect(first === second)
            #expect(source.paths == ["/usr/bin/icon-once"])
        }
    }

    @Test func overlappingRequestsForTheSameIconShareOneFetch() async throws {
        try await withTemporaryDirectory { directory in
            let source = RecordingSource()
            let store = makeStore(source: source, samples: directory)
            let request = IconRequest(entry: entry("/a/shared.txt", extension: "txt"))
            async let first = fetch(store, request)
            async let second = fetch(store, request)
            let images = await [first, second]
            #expect(images[0] === images[1])
            #expect(source.paths.count == 1)
        }
    }

    // An icon forgotten while it is being drawn (a custom icon set) is drawn again for the next request: the drawing
    // from before neither answers it nor comes back into the cache.
    @Test func anIconForgottenWhileItIsDrawnIsDrawnAgain() async throws {
        try await withTemporaryDirectory { directory in
            let source = HeldSource()
            let store = FileIconStore(
                source: source, samples: IconSamples(root: directory.appending("samples")), pressure: MemoryPressure())
            let request = IconRequest(entry: entry("/a/custom-icon"))
            store.load(request) { _ in }
            await pollUntil { source.images.count == 1 }
            store.forget(request)
            async let next = fetch(store, request)
            await pollUntil { source.images.count == 2 }
            source.letFirstAnswer()
            let image = await next
            #expect(source.images.count == 2)
            #expect(image === source.images.last)
            try? await Task.sleep(for: .milliseconds(50))
            guard case .image(let cached) = store.lookup(request) else {
                Issue.record("not cached")
                return
            }
            #expect(cached === source.images.last)
        }
    }

    @Test func executablesWithoutAnExtensionShareAnIconAndSoDoTheOtherFiles() async throws {
        try await withTemporaryDirectory { directory in
            let source = RecordingSource()
            let store = makeStore(source: source, samples: directory)
            let samples = IconSamples(root: directory.appending("samples"))
            let entries = [
                entry("/usr/bin/ls", executable: true), entry("/usr/bin/zip", executable: true),
                entry("/usr/bin/hosts", executable: false), entry("/usr/bin/Makefile", executable: false),
                entry("/a/one.txt", extension: "txt"), entry("/a/two.txt", extension: "txt"),
            ]
            var images: [NSImage?] = []
            for item in entries {
                images.append(await fetch(store, IconRequest(entry: item)))
            }
            // Six files, three icons: asked for by kind, not by each file.
            let executablePath = try samples.path(for: .executable)
            let documentPath = try samples.path(for: .file)
            #expect(source.paths == [executablePath, documentPath, "/a/one.txt"])
            #expect(images.allSatisfy { $0 != nil })
            #expect(images[0] === images[1])
            #expect(images[2] === images[3])
            #expect(images[4] === images[5])
        }
    }

    @Test func thePlainFolderTaggedFolderAndDocumentIconsAreReadyBeforeAnyItemAsksForThem() async throws {
        try await withTemporaryDirectory { directory in
            let source = RecordingSource()
            let store = makeStore(source: source, samples: directory)
            let samples = IconSamples(root: directory.appending("samples"))
            let preloaded = 3 + FinderTagColor.allCases.count * 2

            store.preloadGenericIcons()
            store.preloadGenericIcons()
            await pollUntil { store.cachedCount == preloaded }

            // Each once: the plain folders, the document, and a folder of each tag color, holding something or not.
            var expected: Set<DiskPath> = [
                try samples.path(for: .folder), try samples.path(for: .emptyFolder), try samples.path(for: .file),
            ]
            for color in FinderTagColor.allCases {
                expected.insert(try samples.path(forTint: color))
                expected.insert(try samples.path(forTint: color, isEmpty: true))
            }
            #expect(Set(source.paths) == expected)
            #expect(source.paths.count == preloaded)
            // Drawn from the first look, with nothing more asked for.
            let lookups = [
                entry("/a/folder", kind: .directory), entry("/a/Makefile", executable: false),
                IconEntry(path: "/a/red", kind: .directory, tagColor: .red),
                IconEntry(path: "/a/gray", kind: .directory, tagColor: .gray, isEmptyFolder: true),
            ]
            for item in lookups {
                guard case .image = store.lookup(IconRequest(entry: item)) else {
                    Issue.record("no icon for \(item.path)")
                    return
                }
            }
            #expect(source.paths.count == preloaded)
        }
    }

    @Test func doesNothingWhenTheIconsCannotBeMade() async throws {
        try await withTemporaryDirectory { directory in
            // The samples cannot be made: their folder would have to be inside a file.
            let blocker = directory.appending("blocker")
            try Data().write(to: blocker)
            let source = RecordingSource()
            let store = FileIconStore(
                source: source, samples: IconSamples(root: blocker.appendingPathComponent("samples")),
                pressure: MemoryPressure())

            store.preloadGenericIcons()
            await pollUntil { store.cachedCount == 3 + FinderTagColor.allCases.count * 2 }
            #expect(source.paths.isEmpty)
            guard case .none = store.lookup(IconRequest.generic(.folder)) else {
                Issue.record("a failure should read as no icon")
                return
            }
        }
    }

    @Test func asksForEachSymlinkByPathSinceMacOSDrawsItAsWhatItPointsTo() async throws {
        try await withTemporaryDirectory { directory in
            let source = RecordingSource()
            let store = makeStore(source: source, samples: directory)
            for item in [
                entry("/a/link-one.txt", extension: "txt", kind: .symlinkFile),
                entry("/a/link-two.txt", extension: "txt", kind: .symlinkFile),
                entry("/a/link-to-folder", kind: .symlinkDirectory),
            ] {
                #expect(await fetch(store, IconRequest(entry: item)) != nil)
            }
            #expect(source.paths == ["/a/link-one.txt", "/a/link-two.txt", "/a/link-to-folder"])
        }
    }

    // A symbolic link is drawn as its original is, with the chain on it (`LinkBadge`) where an alias has the arrow: a
    // folder as Quick Look draws it, in its tag's color, and a file as macOS does; the original is asked for, not the
    // link, which macOS would draw with the arrow and Quick Look as a document.
    @Test func aSymlinkIsDrawnAsItsOriginalWithTheChain() async throws {
        try await withTemporaryDirectory { directory in
            let source = FolderRecordingSource()
            let store = FileIconStore(
                source: source, samples: IconSamples(root: directory.appending("samples")), pressure: MemoryPressure())
            try FileManager.default.createDirectory(
                at: directory.appending("Folder"), withIntermediateDirectories: true)
            try "x".write(to: directory.appending("note.txt"), atomically: true, encoding: .utf8)
            let folder = try #require(Links.original(of: DiskPath(directory.appending("Folder").path)))
            let file = try #require(Links.original(of: DiskPath(directory.appending("note.txt").path)))
            let folderLink = directory.appending("Folder link").path
            let fileLink = directory.appending("note link.txt").path
            try FileManager.default.createSymbolicLink(atPath: folderLink, withDestinationPath: folder.string)
            try FileManager.default.createSymbolicLink(atPath: fileLink, withDestinationPath: file.string)

            let folderIcon = try #require(
                await fetch(store, IconRequest(entry: entry(folderLink, kind: .symlinkDirectory))))
            #expect(source.folders == [folder] && source.items.isEmpty)
            #expect(folderIcon.size == NSSize(width: 32, height: 32))
            #expect(
                await fetch(store, IconRequest(entry: entry(fileLink, extension: "txt", kind: .symlinkFile))) != nil)
            #expect(source.items == [file])

            #expect(IconRequest(entry: entry(folderLink, kind: .symlinkDirectory)).isSymlink)
            #expect(IconRequest(entry: entry(fileLink, extension: "txt", kind: .symlinkFile)).isSymlink)
            #expect(!IconRequest(entry: entry(folderLink, kind: .aliasDirectory)).isSymlink)
            #expect(!IconRequest(entry: entry(folderLink, kind: .directory)).isSymlink)
        }
    }

    // A link whose original went since it was listed is drawn as macOS draws it, as a link that leads nowhere is
    // listed: no chain over the arrow macOS draws on it.
    @Test func aLinkThatLeadsNowhereKeepsMacOSsIcon() async throws {
        try await withTemporaryDirectory { directory in
            let drawn = NSImage(size: NSSize(width: 32, height: 32))
            let source = RecordingSource { _ in drawn }
            let store = makeStore(source: source, samples: directory)
            let link = directory.appending("gone link").path
            try FileManager.default.createSymbolicLink(
                atPath: link, withDestinationPath: directory.appending("gone").path)
            let image = await fetch(store, IconRequest(entry: entry(link, kind: .symlinkFile)))
            #expect(image === drawn)
            #expect(source.paths == [DiskPath(link)])
        }
    }

    // Quick Look draws a link's original folder only where it looks inside without macOS asking for permission or a
    // disk being woken: on the startup disk, outside the home folder's Desktop, Documents, Downloads and Library.
    @Test func quickLookDrawsOnlyAnOriginalItMayLookInside() {
        let home = "/Users/someone"
        #expect(LinkBadge.quickLooksAt("/Users/someone/Projects/App", homePath: DiskPath(home)))
        #expect(LinkBadge.quickLooksAt("/opt/work", homePath: DiskPath(home)))
        #expect(LinkBadge.quickLooksAt("/Users/someone/Documentary", homePath: DiskPath(home)))
        for path in [
            "/Users/someone/Documents/Work", "/Users/someone/Desktop", "/Users/someone/Downloads/Inbox",
            "/Users/someone/Library/Group Containers/x", "/Volumes/NAS/Projects", "/Volumes/USB", "/Applications",
        ] {
            #expect(!LinkBadge.quickLooksAt(DiskPath(path), homePath: DiskPath(home)), "\(path)")
        }
    }

    // The chain's disc is where macOS puts an alias's arrow, as big: a little over a third of a list's icon, a little
    // over a quarter of a larger one, at its bottom left.
    @Test func theChainIsTheSizeOfTheAliasArrow() {
        let icon = NSRect(x: 0, y: 0, width: 32, height: 32)
        #expect(LinkBadge.discRect(in: icon, pixels: 32) == NSRect(x: 0, y: 0, width: 32 * 0.36, height: 32 * 0.36))
        #expect(LinkBadge.discRect(in: icon, pixels: 64).width == 32 * 0.36)
        #expect(LinkBadge.discRect(in: icon, pixels: 128) == NSRect(x: 0, y: 0, width: 32 * 0.27, height: 32 * 0.27))
    }

    @Test func waitsBeforeAskingWhenDeferredSoItemsPassedQuicklyAreNeverAskedFor() async throws {
        try await withTemporaryDirectory { directory in
            let source = RecordingSource()
            // The wait, at once, as a sleep taken back throws.
            let asked = OSAllocatedUnfairLock(initialState: [Duration]())
            let store = FileIconStore(
                source: source, samples: IconSamples(root: directory.appending("samples")),
                sleep: { delay in
                    asked.withLock { $0.append(delay) }
                    try Task.checkCancellation()
                }, pressure: MemoryPressure())

            // The selection moves on before the delay is up: each earlier request is taken back.
            var handle: LoadHandle?
            for name in ["passed-1", "passed-2", "passed-3"] {
                handle?.cancel()
                handle = store.load(IconRequest(entry: entry("/usr/bin/\(name)")), deferLoad: true) { _ in
                    Issue.record("a request that was taken back answered")
                }
            }
            handle?.cancel()
            let landed = await fetch(store, IconRequest(entry: entry("/usr/bin/landed")), deferLoad: true)
            #expect(landed != nil)
            #expect(asked.withLock { $0 }.allSatisfy { $0 == FileIconStore.deferredLoadDelay })
            // The requests taken back ran before the one that landed, in turn on the main actor: one wrongly kept
            // would have asked for its icon first.
            #expect(source.paths == ["/usr/bin/landed"])
        }
    }

    @Test func aCancelledLoadDoesNotAnswerButStillFillsTheCache() async throws {
        try await withTemporaryDirectory { directory in
            let source = RecordingSource()
            let store = makeStore(source: source, samples: directory)
            let request = IconRequest(entry: entry("/a/cancelled.txt", extension: "txt"))
            let handle = store.load(request) { _ in Issue.record("answered after cancel") }
            handle.cancel()
            await pollUntil {
                if case .image = store.lookup(request) { return true }
                return false
            }
            guard case .image = store.lookup(request) else {
                Issue.record("not cached")
                return
            }
        }
    }

    // Told macOS is short of memory, the store lets go of its oldest half of icons, the newest kept; when very short,
    // of every icon.
    @Test func memoryPressureLetsGoOfTheOldestHalfOrEveryIcon() async throws {
        try await withTemporaryDirectory { directory in
            let source = TypeIconSource()
            let pressure = MemoryPressure()
            let store = FileIconStore(
                source: source, samples: IconSamples(root: directory.appending("samples")), pressure: pressure)
            let kinds = (0..<8).map { "kind\($0)" }
            for kind in kinds { _ = await fetch(store, IconRequest(entry: entry("/a/file.\(kind)", extension: kind))) }
            #expect(store.cachedCount == 8)

            pressure.tell(.warning)
            #expect(store.cachedCount == 4)
            _ = await fetch(store, IconRequest(entry: entry("/a/file.kind7", extension: "kind7")))
            #expect(source.types == kinds, "the newest let go")
            _ = await fetch(store, IconRequest(entry: entry("/a/file.kind0", extension: "kind0")))
            #expect(source.types.last == "kind0", "the oldest not let go")

            pressure.tell(.critical)
            #expect(store.cachedCount == 0)
        }
    }
}

@Suite struct IconSamplesTests {
    @Test func samplesAreAFolderWithAnItemAnEmptyFolderAPlainFileAndAnExecutable() throws {
        try withTemporaryDirectory { directory in
            let samples = IconSamples(root: directory.appending("browsey-icon-samples"))
            let folder = try samples.path(for: .folder)
            let emptyFolder = try samples.path(for: .emptyFolder)
            let document = try samples.path(for: .file)
            let executable = try samples.path(for: .executable)
            #expect(Set([folder, emptyFolder, document, executable]).count == 4)
            #expect(folder.string.contains("browsey-icon-samples"))

            var isFolder: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: folder.string, isDirectory: &isFolder) && isFolder.boolValue)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.string) == ["item"])
            #expect(try FileManager.default.contentsOfDirectory(atPath: emptyFolder.string).isEmpty)
            let red = try samples.path(forTint: .red)
            let redEmpty = try samples.path(forTint: .red, isEmpty: true)
            #expect(try FileManager.default.contentsOfDirectory(atPath: red.string) == ["item"])
            #expect(try FileManager.default.contentsOfDirectory(atPath: redEmpty.string).isEmpty)
            for (path, mode) in [(document, 0o644), (executable, 0o755)] {
                let attributes = try FileManager.default.attributesOfItem(atPath: path.string)
                #expect(attributes[.size] as? Int == 0)
                #expect(attributes[.posixPermissions] as? Int == mode)
                #expect((path.string as NSString).pathExtension.isEmpty)
            }
            // The same items every time.
            #expect(try samples.path(for: .folder) == folder)
        }
    }

    @Test func aFailureIsNotRemembered() throws {
        try withTemporaryDirectory { directory in
            let blocker = directory.appending("blocker")
            try Data().write(to: blocker)
            let samples = IconSamples(root: blocker.appendingPathComponent("samples"))
            #expect(throws: (any Error).self) { try samples.path(for: .folder) }
            try FileManager.default.removeItem(at: blocker)
            #expect(throws: Never.self) { try samples.path(for: .folder) }
        }
    }

    @Test func theWorkspaceDrawsATypesIconWithoutAFile() {
        #expect(WorkspaceIconSource().typeIcon(forExtension: "jpg").map { $0.size.width > 0 } == true)
        #expect(WorkspaceIconSource().typeIcon(forExtension: "no-such-type-here").map { $0.size.width > 0 } == true)
    }

    @Test @MainActor func theWorkspaceGivesAnItemItsOwnIcon() throws {
        try withTemporaryDirectory { directory in
            let file = directory.appending("a.txt")
            try Data("hi".utf8).write(to: file)
            let icon = WorkspaceIconSource().icon(atPath: DiskPath(file.path))
            #expect(icon != nil)
            #expect(icon.map { $0.size.width > 0 && $0.size.height > 0 } == true)
        }
    }
}
