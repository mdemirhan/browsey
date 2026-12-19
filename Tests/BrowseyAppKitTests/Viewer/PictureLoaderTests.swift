// The viewer's pictures read off the main thread: a RAW's embedded JPEG, then the RAW rendered; the files ahead; the
// work for files left behind taken back; the memory they keep
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyAppKit

/// Holds back work off the main thread until opened.
private final class Gate: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func wait() { semaphore.wait() }
    func open() { semaphore.signal() }
}

/// The paths whose work has begun, told from off the main thread.
private final class Started: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: Set<String> = []

    func add(_ path: String) { lock.withLock { _ = paths.insert(path) } }
    func has(_ path: String) -> Bool { lock.withLock { paths.contains(path) } }
}

/// The renderings begun, in order, and how many ran at once at most.
private final class Order: @unchecked Sendable {
    private let lock = NSLock()
    private var running = 0
    private var most = 0
    private var started: [String] = []

    func begin(_ path: String) {
        lock.withLock {
            running += 1
            most = max(most, running)
            started.append(path)
        }
    }

    func end() { lock.withLock { running -= 1 } }
    var mostAtOnce: Int { lock.withLock { most } }
    var begun: [String] { lock.withLock { started } }
}

/// The priority each step of the work ran at, told from the thread it ran on.
private final class QoSSeen: @unchecked Sendable {
    struct Seen: CustomStringConvertible {
        let step: String
        let path: String
        let qos: qos_class_t
        var description: String { "\(step) \(path) \(qos.rawValue)" }
    }

    private let lock = NSLock()
    private var all: [Seen] = []

    func note(_ step: String, _ path: String) {
        let seen = Seen(step: step, path: path, qos: qos_class_self())
        lock.withLock { all.append(seen) }
    }

    var seen: [Seen] { lock.withLock { all } }
}

/// Work for each path held until the test ends it: what began, in order, what runs now, oldest first, and how many
/// ended, told from off the main thread.
private final class HeldWork: @unchecked Sendable {
    private let lock = NSLock()
    private var gates: [String: DispatchSemaphore] = [:]
    private var started: [String] = []
    private var inWork: [String] = []
    private var most = 0
    private var endedCount = 0

    private func gate(_ path: String) -> DispatchSemaphore {
        lock.withLock {
            if let gate = gates[path] { return gate }
            let gate = DispatchSemaphore(value: 0)
            gates[path] = gate
            return gate
        }
    }

    /// The work for `path`: held until `end(path)`.
    func run(_ path: String) {
        lock.withLock {
            started.append(path)
            inWork.append(path)
            most = max(most, inWork.count)
        }
        gate(path).wait()
        lock.withLock {
            inWork.removeAll { $0 == path }
            endedCount += 1
        }
    }

    /// Lets `path`'s work end, now or as soon as it begins.
    func end(_ path: String) { gate(path).signal() }

    var begun: [String] { lock.withLock { started } }
    var running: [String] { lock.withLock { inWork } }
    var mostAtOnce: Int { lock.withLock { most } }
    var ended: Int { lock.withLock { endedCount } }
}

/// The light each making was asked for, in order, told from off the main thread.
private final class LightsAsked: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [Bool] = []

    /// Notes `hdr`, and gives how many were asked for with it.
    func add(_ hdr: Bool) -> Int {
        lock.withLock {
            asked.append(hdr)
            return asked.count
        }
    }

    var all: [Bool] { lock.withLock { asked } }
}

@MainActor
@Suite struct PictureLoaderTests {
    private static let screen = CGSize(width: 1600, height: 1000)

    private func wants(embedded: Bool = true, rendered: Bool = true) -> PictureWants {
        PictureWants(embedded: embedded, rendered: rendered, room: Self.screen, hdr: false)
    }

    /// Waits until `loader` has made what `done` asks of `path`.
    private func loaded(
        _ loader: PictureLoader, _ path: String, _ done: @escaping (PictureVersions) -> Bool
    ) async -> PictureVersions? {
        let found = await waitUntil(timeout: .seconds(60)) { loader.versions(of: DiskPath(path)).map(done) == true }
        if !found {
            // What was made, and what still waits or runs, to tell a stall from work that never began.
            let kept = loader.versions(of: DiskPath(path))
            Issue.record(
                """
                not made: header \(kept?.headerTried == true), embedded \(kept?.embeddedTried == true), rendered \
                \(kept?.renderTried == true); \(loader.workCount) at work, waiting \(loader.waitingPaths.count)
                """)
        }
        return found ? loader.versions(of: DiskPath(path)) : nil
    }

    private func color(_ picture: DecodedPicture?) -> TestPictures.Color? {
        picture.flatMap { TestPictures.middleColor(of: $0.image) }
    }

    private func near(_ color: TestPictures.Color?, _ expected: TestPictures.Color, within: Double = 0.2) -> Bool {
        guard let color else { return false }
        return abs(color.red - expected.red) < within && abs(color.green - expected.green) < within
            && abs(color.blue - expected.blue) < within
    }

    // A RAW: its header and its embedded JPEG first, at the screen's size, then the RAW rendered from its data, of
    // the RAW's own color.
    @Test func aRawGivesItsEmbeddedJPEGThenItsRenderedPicture() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "shot.dng")
        try TestPictures.writeDNG(
            width: 600, height: 400, raw: .green, embedded: .red, embeddedWidth: 300, to: url)
        let loader = PictureLoader(pressure: MemoryPressure())
        var heard: [PictureVersions] = []
        loader.load(DiskPath(url.path), wants: wants(), ahead: false) { heard.append($0) }
        let made = try #require(await loaded(loader, url.path) { $0.renderTried })
        let header = try #require(made.header)
        #expect(header.isRaw && header.readsInImageIO)
        #expect(header.pixelSize == CGSize(width: 600, height: 400))
        #expect(made.embedded?.image.width == 300)
        #expect(near(color(made.embedded), .red), "\(String(describing: color(made.embedded)))")
        let rendered = try #require(made.rendered)
        #expect(rendered.image.width == 600)
        #expect(color(rendered).map { $0.green > $0.red && $0.green > $0.blue } == true)
        // The embedded JPEG was heard before the RAW was rendered.
        #expect(heard.first { $0.embedded != nil }?.rendered == nil)
        #expect(loader.memoryUsed == made.bytes)
    }

    // Embedded JPEG Only asks for nothing more; RAW Only reads no embedded JPEG.
    @Test func whatIsMadeIsWhatTheSettingAsksFor() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let one = folder.url.appending(path: "one.dng")
        let two = folder.url.appending(path: "two.dng")
        for url in [one, two] {
            try TestPictures.writeDNG(width: 800, height: 600, raw: .green, embedded: .red, embeddedWidth: 400, to: url)
        }
        let loader = PictureLoader(pressure: MemoryPressure())
        loader.load(DiskPath(one.path), wants: wants(rendered: false), ahead: false)
        let embedded = try #require(await loaded(loader, one.path) { $0.embeddedTried })
        // Nothing more to do, the rendering not asked for: a rendering begun would be counted here until it ended.
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(embedded.embedded != nil && loader.versions(of: DiskPath(one.path))?.renderTried == false)
        loader.load(DiskPath(two.path), wants: wants(embedded: false), ahead: false)
        let raw = try #require(await loaded(loader, two.path) { $0.renderTried })
        #expect(raw.rendered != nil && raw.embedded == nil && !raw.embeddedTried)
    }

    // A RAW saved without a preview (a DNG with "Preview: None"): ImageIO is never asked to make its embedded JPEG
    // from the sensor's data, and what asks for that JPEG (Embedded JPEG Only, a file far ahead) is given the RAW
    // rendered in its place, which a viewer opening it waits for.
    @Test func aRawWithNoEmbeddedJPEGIsRenderedInItsPlace() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let shown = folder.url.appending(path: "bare.dng")
        let far = folder.url.appending(path: "far.dng")
        for url in [shown, far] {
            try TestPictures.writeDNG(width: 600, height: 400, raw: .green, embedded: nil, embeddedWidth: 0, to: url)
        }
        let header = try #require(PictureReader.header(shown, path: DiskPath(shown.path)))
        #expect(header.isRaw && header.readsInImageIO)
        #expect(PictureReader.embedded(shown, header: header, longestSide: 1600) == nil)
        #expect(PictureReader.rendered(shown, header: header, longestSide: 1600, hdr: false, develop: .plain) != nil)

        let loader = PictureLoader(pressure: MemoryPressure())
        var heard: [PictureVersions] = []
        loader.load(DiskPath(shown.path), wants: wants(rendered: false), ahead: false) { heard.append($0) }
        let made = try #require(await loaded(loader, shown.path) { $0.renderTried })
        #expect(made.embeddedTried && made.embedded == nil && made.lacksEmbedded)
        let rendered = try #require(made.rendered)
        #expect(color(rendered).map { $0.green > $0.red && $0.green > $0.blue } == true)
        #expect(PictureSlot.canDraw(made, rawFiles: .embeddedOnly))
        // Heard with its embedded JPEG tried and found to be none: nothing to draw yet, the rendering to wait for.
        let first = try #require(heard.first { $0.embeddedTried })
        #expect(first.renderTried || !PictureSlot.canDraw(first, rawFiles: .embeddedOnly))

        var farWants = wants()
        farWants.rendersRaw = false
        loader.load(DiskPath(far.path), wants: farWants, ahead: true)
        let farMade = try #require(await loaded(loader, far.path) { $0.renderTried })
        #expect(farMade.rendered != nil && farMade.embedded == nil)
    }

    // RAWs with no embedded JPEG, asked for theirs, are rendered one at a time as any RAW is, never side by side
    // outside that turn; a slot showing one with Embedded JPEG Only says it is rendering, then draws the RAW, badged so.
    @Test func rawsWithNoEmbeddedJPEGTakeTheirTurnToBeRendered() async throws {
        let order = Order()
        let held = Gate()
        let image = try #require(TestPictures.image(width: 8, height: 8, color: .green))
        let work: PictureLoader.Work = { job in
            var made = job.kept
            switch job.step {
            case .first:
                let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: true)
                made.header = header
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(header, room: job.wants.room)
                if job.wants.embedded { made.embeddedTried = true }
            case .render:
                order.begin(job.path.string)
                if job.path == "/shown.dng" { held.wait() } else { Thread.sleep(forTimeInterval: 0.05) }
                order.end()
                made.rendered = DecodedPicture(image: image, isHDR: false)
                made.renderTried = true
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let pictures = ViewerPictures(loader: loader)
        var settings = ViewerSettings()
        settings.rawFiles.show = .embeddedOnly
        pictures.settings = settings
        pictures.show("/shown.dng", modified: nil, fit: .opening, scale: 1)
        pictures.prepareAhead(["/a.dng", "/b.dng", "/c.dng"], aheadCount: 2)
        #expect(await waitUntil { order.begun.contains("/shown.dng") })
        #expect(pictures.main.isRendering && pictures.main.drawn == nil)
        held.open()
        #expect(await waitUntil { pictures.main.drawn != nil })
        #expect(pictures.main.badge == .raw(.nothing) && !pictures.main.isRendering)
        #expect(await waitUntil { loader.workCount == 0 })
        #expect(order.mostAtOnce == 1 && order.begun.first == "/shown.dng")
        #expect(Set(order.begun) == ["/shown.dng", "/a.dng", "/b.dng", "/c.dng"])
    }

    // A RAW's rendering held past the limit (its disk stopped answering) lets the next RAW's go beside it: a dead share
    // in one window doesn't hold back the RAW another window shows. Before the limit, the next waits its turn.
    @Test func aRenderingHeldPastTheLimitLetsTheNextGo() async throws {
        let order = Order()
        let held = Gate()
        let otherHeaderRead = OSAllocatedUnfairLock(initialState: false)
        let image = try #require(TestPictures.image(width: 8, height: 8, color: .green))
        let work: PictureLoader.Work = { job in
            var made = job.kept
            switch job.step {
            case .first:
                let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: true)
                made.header = header
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(header, room: job.wants.room)
                if job.wants.embedded { made.embeddedTried = true }
                if job.path == "/local/a.dng" { otherHeaderRead.withLock { $0 = true } }
            case .render:
                order.begin(job.path.string)
                if job.path == "/share/stuck.dng" { held.wait() }
                order.end()
                made.rendered = DecodedPicture(image: image, isHDR: false)
                made.renderTried = true
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let timers = TestTimers()
        loader.clock = timers
        loader.rawTurnStuckAfter = .seconds(1)
        var settings = ViewerSettings()
        settings.rawFiles.show = .embeddedOnly
        let one = ViewerPictures(loader: loader)
        one.settings = settings
        one.show("/share/stuck.dng", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { order.begun == ["/share/stuck.dng"] })
        let other = ViewerPictures(loader: loader)
        other.settings = settings
        other.show("/local/a.dng", modified: nil, fit: .opening, scale: 1)
        // Its header read, its rendering waits its turn: the limit is on the test's clock, which hasn't moved.
        #expect(await waitUntil { otherHeaderRead.withLock { $0 } && loader.waitingPaths == ["/local/a.dng"] })
        timers.advance(0.9)
        await drainMainQueue()
        #expect(order.begun == ["/share/stuck.dng"], "waits its turn before the limit")
        timers.advance(0.2)
        #expect(await waitUntil { other.main.drawn != nil })
        #expect(order.mostAtOnce == 2)
        held.open()
        #expect(await waitUntil { loader.workCount == 0 })
    }

    // Renderings held past the limit take no room of the work at once: two of them on a share that stopped don't hold
    // back another window's JPEG.
    @Test func renderingsHeldPastTheLimitDontHoldBackOtherPictures() async throws {
        let order = Order()
        let held = Gate()
        let image = try #require(TestPictures.image(width: 8, height: 8, color: .green))
        let work: PictureLoader.Work = { job in
            var made = job.kept
            switch job.step {
            case .first:
                let isRaw = job.path.string.hasSuffix(".dng")
                let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: isRaw)
                made.header = header
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(header, room: job.wants.room)
                if job.wants.embedded { made.embeddedTried = true }
                if !isRaw {
                    order.begin(job.path.string)
                    order.end()
                    made.rendered = DecodedPicture(image: image, isHDR: false)
                    made.renderTried = true
                }
            case .render:
                order.begin(job.path.string)
                held.wait()
                order.end()
                made.rendered = DecodedPicture(image: image, isHDR: false)
                made.renderTried = true
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        loader.rawTurnStuckAfter = .milliseconds(300)
        var settings = ViewerSettings()
        settings.rawFiles.show = .embeddedOnly
        var viewers: [ViewerPictures] = []
        for path in ["/share/x.dng", "/share/y.dng"] {
            let viewer = ViewerPictures(loader: loader)
            viewer.settings = settings
            viewer.show(DiskPath(path), modified: nil, fit: .opening, scale: 1)
            viewers.append(viewer)
        }
        #expect(await waitUntil { Set(order.begun) == ["/share/x.dng", "/share/y.dng"] })
        let local = ViewerPictures(loader: loader)
        local.settings = settings
        local.show("/local/c.jpg", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { order.begun.contains("/local/c.jpg") })
        held.open()
        held.open()
        #expect(await waitUntil { loader.workCount == 0 })
        #expect(viewers.count == 2)
    }

    // Stepping through pictures on a share that stopped answering: the work begun for each stays, but at most the
    // share's few places of it, so another window's picture of this Mac's disk still begins at once.
    @Test func aShareThatStoppedAnsweringHoldsOnlyItsFewPlaces() async throws {
        let held = HeldWork()
        let image = try #require(TestPictures.image(width: 8, height: 8, color: .green))
        let work: PictureLoader.Work = { job in
            if job.path.string.hasPrefix("/share/") { held.run(job.path.string) }
            var made = job.kept
            let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8))
            made.header = header
            made.headerTried = true
            made.longestSide = PictureLoader.longestSide(header, room: job.wants.room)
            made.rendered = DecodedPicture(image: image, isHDR: false)
            made.renderTried = true
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        loader.shareOf = { $0.string.hasPrefix("/share/") ? "/share" : nil }
        let stepping = ViewerPictures(loader: loader)
        // Each file stepped onto begins while the share has room; the later ones wait for it. (Which wait is decided as
        // each is asked for.)
        let room = BlockingWork.viewerLimitPerDisk + 1
        for index in 1...6 {
            stepping.show(DiskPath("/share/\(index).jpg"), modified: nil, fit: .opening, scale: 1)
            if index <= room { #expect(await waitUntil { held.begun.count == index }) }
        }
        let local = ViewerPictures(loader: loader)
        local.show("/local/c.jpg", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { loader.versions(of: "/local/c.jpg")?.renderTried == true })
        // By then any other work of the share allowed to begin has begun.
        #expect(held.begun.count == room, "\(held.begun)")
        for index in 1...6 { held.end("/share/\(index).jpg") }
        #expect(await waitUntil { loader.workCount == 0 })
    }

    // A picture that isn't a RAW has one picture: Embedded JPEG Only decodes it, shown or far ahead, as the other
    // settings do.
    @Test func aJPEGIsDecodedWhateverTheRawSettingAsks() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let shown = folder.url.appending(path: "shown.jpg")
        let ahead = folder.url.appending(path: "ahead.jpg")
        try TestPictures.writeJPEG(width: 600, height: 400, color: .red, to: shown)
        try TestPictures.writeJPEG(width: 600, height: 400, color: .blue, to: ahead)
        let loader = PictureLoader(pressure: MemoryPressure())
        loader.load(DiskPath(shown.path), wants: wants(rendered: false), ahead: false)
        let made = try #require(await loaded(loader, shown.path) { $0.renderTried })
        #expect(near(color(made.rendered), .red) && made.embedded == nil)
        var far = wants(rendered: false)
        far.rendersRaw = false
        loader.load(DiskPath(ahead.path), wants: far, ahead: true)
        let madeAhead = try #require(await loaded(loader, ahead.path) { $0.renderTried })
        #expect(near(color(madeAhead.rendered), .blue))
    }

    // A picture asked for again with its folder's listing, whose sidecar's time or size is no longer that of the
    // sidecar its header was read with (edited while its folder wasn't shown, nothing heard), is read again: its
    // stars are the sidecar's now. Asked with the same listing, or with none, what is kept stays.
    @Test func aPictureAskedWithItsListingsChangedSidecarsIsReadAgain() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let picture = folder.url.appending(path: "a.jpg")
        let sidecar = folder.url.appending(path: "a.xmp")
        try TestPictures.writeJPEG(width: 300, height: 200, color: .red, to: picture)
        func rate(_ rating: Int) throws {
            try Data(
                """
                <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
                <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmp:Rating="\(rating)"/>
                </rdf:RDF></x:xmpmeta>
                """.utf8
            ).write(to: sidecar)
        }
        func listed(_ modified: Int64) throws -> [DirectoryEntry] {
            let fields: [String: Any] = [
                "path": sidecar.path, "name": "a.xmp", "fileExtension": "xmp", "kind": "file", "isHidden": false,
                "isSymlink": false, "modifiedMs": modified, "sizeBytes": 200,
            ]
            return [try JSONDecoder().decode(DirectoryEntry.self, from: JSONSerialization.data(withJSONObject: fields))]
        }
        try rate(4)
        // The same sidecars listed in another order (another sort, hidden files shown) are the same.
        let other = try listed(7).map { entry -> DirectoryEntry in
            var entry = entry
            entry.path = DiskPath(folder.url.appending(path: "a.pp3").path)
            return entry
        }
        #expect(
            PictureVersions.stamp(of: try listed(1) + other) == PictureVersions.stamp(of: other + (try listed(1))))
        #expect(PictureVersions.stamp(of: try listed(1)) != PictureVersions.stamp(of: try listed(2)))
        let loader = PictureLoader(pressure: MemoryPressure())
        loader.load(DiskPath(picture.path), wants: wants(), ahead: false, sidecars: try listed(1))
        let made = try #require(await loaded(loader, picture.path) { $0.renderTried })
        #expect(made.header?.rating == .stars(4) && made.sidecarsStamp != nil)
        try rate(2)
        // The same listing, or none: kept as it is.
        loader.load(DiskPath(picture.path), wants: wants(), ahead: false, sidecars: try listed(1))
        loader.load(DiskPath(picture.path), wants: wants(), ahead: false)
        #expect(loader.versions(of: DiskPath(picture.path))?.header?.rating == .stars(4))
        // The listing read again, the sidecar's time another.
        loader.load(DiskPath(picture.path), wants: wants(), ahead: false, sidecars: try listed(2))
        let again = try #require(await loaded(loader, picture.path) { $0.renderTried })
        #expect(again.header?.rating == .stars(2), "\(String(describing: again.header?.rating))")
    }

    // The files ahead wait behind the file shown, and a step takes back the work for those left behind.
    @Test func workForFilesLeftBehindIsTakenBack() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        var paths: [DiskPath] = []
        for index in 0..<8 {
            let url = folder.url.appending(path: "\(index).jpg")
            try TestPictures.writeJPEG(width: 400, height: 300, color: .blue, to: url)
            paths.append(DiskPath(url.path))
        }
        let loader = PictureLoader(pressure: MemoryPressure())
        for path in paths { loader.load(path, wants: wants(), ahead: true) }
        // Two at a time: the rest wait.
        #expect(loader.waitingPaths.count == paths.count - PictureLoader.concurrentWork)
        loader.load(paths[7], wants: wants(), ahead: false)
        // The file shown goes before those ahead.
        loader.keep(only: [paths[7], paths[6]], for: ObjectIdentifier(loader))
        #expect(Set(loader.waitingPaths).isSubset(of: [paths[7], paths[6]]))
        #expect(await loaded(loader, paths[7].string) { $0.renderTried } != nil)
        #expect(await waitUntil { loader.workCount == 0 })
        // What began runs to its end and is kept; what was taken back was never made.
        #expect(loader.versions(of: paths[0])?.rendered != nil)
        #expect(loader.versions(of: paths[3]) == nil)
    }

    // Under its budget, the least recently used go first; told memory is short, half goes, or all when very short.
    @Test func thePicturesKeptStayUnderTheirBudget() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let pressure = MemoryPressure()
        // One 400 by 300 picture is 480,000 bytes: the budget holds two.
        let loader = PictureLoader(memoryLimit: 1_000_000, pressure: pressure)
        var paths: [DiskPath] = []
        for index in 0..<3 {
            let url = folder.url.appending(path: "\(index).jpg")
            try TestPictures.writeJPEG(width: 400, height: 300, color: .grey, to: url)
            paths.append(DiskPath(url.path))
            loader.load(DiskPath(url.path), wants: wants(), ahead: false)
            #expect(await loaded(loader, url.path) { $0.renderTried } != nil)
        }
        #expect(loader.memoryUsed <= 1_000_000)
        #expect(loader.versions(of: paths[0]) == nil && loader.versions(of: paths[2]) != nil)
        pressure.tell(.critical)
        #expect(loader.memoryUsed == 0)
        // A file changed on disk is read again.
        loader.load(paths[2], wants: wants(), ahead: false)
        #expect(await loaded(loader, paths[2].string) { $0.renderTried } != nil)
        loader.forget(paths[2])
        #expect(loader.versions(of: paths[2]) == nil)
    }

    // A camera macOS doesn't know: the JPEG in the file is found by its structure; nothing is rendered.
    @Test func aRawMacOSCantReadShowsTheJPEGInIt() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "new.cr3")
        let preview = try #require(TestPictures.image(width: 640, height: 480, color: .red))
        var data = Data((0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 37) })
        data.append(try #require(TestPictures.jpeg(preview)))
        data.append(Data(repeating: 0x5A, count: 4000))
        try data.write(to: url)
        let loader = PictureLoader(pressure: MemoryPressure())
        loader.load(DiskPath(url.path), wants: wants(), ahead: false)
        let made = try #require(await loaded(loader, url.path) { $0.embeddedTried && $0.renderTried })
        #expect(made.header?.isRaw == true && made.header?.readsInImageIO == false)
        #expect(made.header?.pixelSize == CGSize(width: 640, height: 480))
        #expect(near(color(made.embedded), .red))
        #expect(made.rendered == nil)
    }

    // A part of a picture is made at its own pixels, or at a share of them, of the place asked for; the share is the
    // screen's rounded up to a step of a half of a power of two.
    @Test func aPartIsMadeAtTheShareAskedFor() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "p.jpg")
        try TestPictures.writeJPEG(
            width: 1000, height: 600, color: .grey, exif: nil, blackColumns: 500, to: url)
        let header = try #require(PictureReader.header(url, path: DiskPath(url.path)))
        // The right half, grey.
        let rect = CGRect(x: 600, y: 100, width: 300, height: 400)
        let full = try #require(PictureReader.part(url, header: header, rect: rect, hdr: false, develop: .plain))
        #expect(full.image.width == 300 && full.image.height == 400)
        #expect(near(color(full), .grey, within: 0.1), "\(String(describing: color(full)))")
        let half = try #require(
            PictureReader.part(url, header: header, rect: rect, hdr: false, resolution: 0.5, develop: .plain))
        #expect(half.image.width == 150 && half.image.height == 200)
        #expect(near(color(half), .grey, within: 0.1), "\(String(describing: color(half)))")
        // The left half, black: the place is the one asked for.
        let left = PictureReader.part(
            url, header: header, rect: CGRect(x: 100, y: 100, width: 200, height: 200), hdr: false, resolution: 0.5,
            develop: .plain)
        #expect(color(left).map { $0.red < 0.1 && $0.green < 0.1 } == true)

        // A RAW's part, rendered at the share asked for.
        let dng = folder.url.appending(path: "shot.dng")
        try TestPictures.writeDNG(
            width: 600, height: 400, raw: .green, embedded: .red, embeddedWidth: 300, to: dng)
        let raw = try #require(PictureReader.header(dng, path: DiskPath(dng.path)))
        let square = CGRect(x: 200, y: 100, width: 200, height: 200)
        let rawHalf = try #require(
            PictureReader.part(dng, header: raw, rect: square, hdr: false, resolution: 0.5, develop: .plain))
        #expect(abs(rawHalf.image.width - 100) <= 1 && abs(rawHalf.image.height - 100) <= 1)
        #expect(color(rawHalf).map { $0.green > $0.red && $0.green > $0.blue } == true)
        let rawFull = try #require(PictureReader.part(dng, header: raw, rect: square, hdr: false, develop: .plain))
        #expect(abs(rawFull.image.width - 200) <= 1)

        #expect(PictureSlot.partResolution(shown: 1.5) == 1)
        #expect(PictureSlot.partResolution(shown: 1) == 1)
        #expect(abs(PictureSlot.partResolution(shown: 0.6) - 0.7071) < 0.001)
        #expect(PictureSlot.partResolution(shown: 0.5) == 0.5)
        #expect(abs(PictureSlot.partResolution(shown: 0.3) - 0.3536) < 0.001)
    }

    // What is on screen at its own pixels takes nothing from the pictures kept: a large picture looked at never pushes
    // out the pictures made ahead. A part kept of a file stepped away from is counted, and gives way to them.
    @Test func thePartsOnScreenTakeNothingFromThePicturesKept() async throws {
        let image = try #require(TestPictures.image(width: 100, height: 100, color: .red))
        let work: PictureLoader.Work = { job in
            var made = job.kept
            made.headerTried = true
            made.header = PictureHeader(pixelSize: CGSize(width: 100, height: 100))
            made.rendered = DecodedPicture(image: image, isHDR: false)
            made.renderTried = true
            return PictureMade(made)
        }
        let bytes = DecodedPicture(image: image, isHDR: false).bytes
        let loader = PictureLoader(memoryLimit: bytes * 8, pressure: MemoryPressure(), work: work)
        let paths = (0..<6).map { "/\($0).jpg" }
        // The files read ahead and behind: wanted, so their pictures never give way to parts kept for later.
        loader.keep(only: paths.map(DiskPath.init), for: ObjectIdentifier(loader))
        for path in paths { loader.load(DiskPath(path), wants: wants(), ahead: true) }
        #expect(await waitUntil { loader.workCount == 0 })
        #expect(loader.memoryUsed == 6 * bytes)
        let slot = ObjectIdentifier(Started())
        func part(_ bytes: Int, shown: Bool) throws -> HeldPart {
            let picture = try #require(TestPictures.image(width: 1, height: 1, color: .red))
            return HeldPart(image: picture, bytes: bytes, path: "/shown.jpg", shown: shown, whole: nil)
        }
        let onScreen = try part(bytes * 100, shown: true)
        loader.holdParts([onScreen], for: slot)
        #expect(loader.partsShown == bytes * 100 && loader.partsHeld == 0)
        #expect(loader.memoryUsed == 6 * bytes)
        // Kept of a file stepped away from: past what the pictures leave free, it gives way.
        var released = 0
        loader.onPartBehindWanted(by: slot) {
            released += 1
            loader.holdParts([onScreen], for: slot)
        }
        loader.holdParts([onScreen, try part(bytes, shown: false)], for: slot)
        #expect(released == 0 && loader.partsHeld == bytes)
        loader.holdParts([onScreen, try part(bytes * 3, shown: false)], for: slot)
        #expect(released == 1 && loader.partsHeld == 0 && loader.memoryUsed == 6 * bytes)
        loader.forgetSlot(slot)
        #expect(loader.partsShown == 0)
    }

    // Two files whose names differ only in how their accent is stored are two files, each with its own picture: kept,
    // heard of, kept wanted and forgotten apart, never one taken for the other.
    @Test func twoSpellingsOfOneNameHaveTheirOwnPictures() async throws {
        let red = try #require(TestPictures.image(width: 10, height: 10, color: .red))
        let blue = try #require(TestPictures.image(width: 10, height: 10, color: .blue))
        let composed = "/s/\u{E9}t\u{E9}.jpg"
        let decomposed = "/s/e\u{301}te\u{301}.jpg"
        let work: PictureLoader.Work = { job in
            var made = job.kept
            made.headerTried = true
            made.header = PictureHeader(pixelSize: CGSize(width: 10, height: 10))
            let image = job.path.string.unicodeScalars.contains("\u{301}") ? blue : red
            made.rendered = DecodedPicture(image: image, isHDR: false)
            made.renderTried = true
            return PictureMade(made)
        }
        let loader = PictureLoader(memoryLimit: 10_000_000, pressure: MemoryPressure(), work: work)
        var heard: [String: CGImage] = [:]
        loader.load(DiskPath(composed), wants: wants(), ahead: false) { heard["composed"] = $0.rendered?.image }
        loader.load(DiskPath(decomposed), wants: wants(), ahead: false) { heard["decomposed"] = $0.rendered?.image }
        #expect(await waitUntil { loader.workCount == 0 && heard.count == 2 })
        #expect(heard["composed"] === red && heard["decomposed"] === blue)
        #expect(loader.versions(of: DiskPath(composed))?.rendered?.image === red)
        #expect(loader.versions(of: DiskPath(decomposed))?.rendered?.image === blue)
        loader.forget(DiskPath(decomposed))
        #expect(loader.versions(of: DiskPath(decomposed)) == nil && loader.versions(of: DiskPath(composed)) != nil)
        #expect(
            loader.listenerCount(of: DiskPath(composed)) == 1 && loader.listenerCount(of: DiskPath(decomposed)) == 1)
    }

    // A RAW ImageIO refuses is scanned for its JPEG once: the JPEG found for its header is the one shown, without
    // reading the file again (gone here before it is shown).
    @Test func aRawMacOSCantReadIsScannedOnce() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "new.cr3")
        let preview = try #require(TestPictures.image(width: 640, height: 480, color: .red))
        var data = Data((0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 37) })
        data.append(try #require(TestPictures.jpeg(preview)))
        data.append(Data(repeating: 0x5A, count: 4000))
        try data.write(to: url)
        #expect(PictureReader.header(url, path: DiskPath(url.path)) == nil)
        let raw = try #require(PictureReader.unsupportedRaw(url, path: DiskPath(url.path)))
        #expect(raw.header.pixelSize == CGSize(width: 640, height: 480) && !raw.header.readsInImageIO)
        try FileManager.default.removeItem(at: url)
        let shown = PictureReader.embedded(url, header: raw.header, longestSide: 320, found: raw.jpeg)
        #expect(shown?.image.width == 320)
        #expect(near(color(shown), .red))
        #expect(PictureReader.embedded(url, header: raw.header, longestSide: 320) == nil)
    }

    // A RAW's embedded JPEG asked for while the RAW renders: the two run side by side, each from what was kept when it
    // began, and whichever ends last keeps what the other made.
    @Test func twoJobsForOneFileKeepWhatEachMade() async throws {
        let image = try #require(TestPictures.image(width: 8, height: 8, color: .red))
        let picture = DecodedPicture(image: image, isHDR: false)
        let rendering = Gate()
        let work: PictureLoader.Work = { job in
            let step = job.step
            let wants = job.wants
            let kept = job.kept
            var made = kept
            switch step {
            case .first:
                let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: true)
                made.header = header
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(header, room: wants.room)
                if wants.embedded {
                    made.embedded = picture
                    made.embeddedTried = true
                }
            case .render:
                rendering.wait()
                made.rendered = picture
                made.renderTried = true
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let path = "/shot.dng"
        // RAW Only: the header, then the RAW rendered, which is held back.
        loader.load(DiskPath(path), wants: wants(embedded: false), ahead: false)
        #expect(await waitUntil { loader.versions(of: DiskPath(path))?.headerTried == true && loader.workCount == 1 })
        // J: the embedded JPEG, made while the RAW still renders.
        loader.load(DiskPath(path), wants: wants(), ahead: false)
        #expect(await waitUntil { loader.versions(of: DiskPath(path))?.embedded != nil })
        rendering.open()
        #expect(await waitUntil { loader.versions(of: DiskPath(path))?.renderTried == true })
        let kept = try #require(loader.versions(of: DiskPath(path)))
        #expect(kept.embedded != nil && kept.embeddedTried)
        #expect(kept.rendered != nil)
    }

    // Stepping faster than pictures are made: the work begun for files stepped past, which no one waits for any more,
    // doesn't hold back the file shown now, which is made at once. More memory for speed makes three at once.
    @Test func theFileShownIsNotHeldBehindFilesSteppedPast() async throws {
        let held = Gate()
        let started = Started()
        let work: PictureLoader.Work = { job in
            let path = job.path
            let kept = job.kept
            started.add(path.string)
            if path != "/c.jpg" { held.wait() }
            var made = kept
            made.headerTried = true
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        #expect(loader.atOnce == 2)
        for path in ["/a.jpg", "/b.jpg"] {
            let token = loader.load(DiskPath(path), wants: wants(), ahead: false) { _ in }
            #expect(await waitUntil { started.has(path) })
            loader.stopListening(DiskPath(path), token)
        }
        loader.load("/c.jpg", wants: wants(), ahead: false) { _ in }
        #expect(await waitUntil { started.has("/c.jpg") }, "c waited behind a and b")
        held.open()
        held.open()
        #expect(await waitUntil { loader.workCount == 0 })
        loader.use(.more)
        #expect(loader.atOnce == 3)
        loader.use(.standard)
        #expect(loader.atOnce == 2)
    }

    // A picture changed on disk while its first decoding runs: what that made is of the file as it was, and it is
    // made again for the file shown, rather than never.
    @Test func aPictureChangedWhileItIsMadeIsMadeAgain() async throws {
        let held = Gate()
        let calls = Order()
        let image = try #require(TestPictures.image(width: 8, height: 8, color: .red))
        let work: PictureLoader.Work = { job in
            let path = job.path
            let kept = job.kept
            calls.begin(path.string)
            if calls.begun.count == 1 { held.wait() }
            calls.end()
            var made = kept
            made.header = PictureHeader(pixelSize: CGSize(width: 8, height: 8))
            made.headerTried = true
            made.rendered = DecodedPicture(image: image, isHDR: false)
            made.renderTried = true
            made.modified = Date(timeIntervalSince1970: Double(calls.begun.count))
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        var heard: [PictureVersions] = []
        let token = loader.load("/a.jpg", wants: wants(), ahead: false) { heard.append($0) }
        #expect(await waitUntil { calls.begun.count == 1 })
        // Changed on disk meanwhile: the slot forgets it and asks again, as it does for the file shown.
        loader.forget("/a.jpg")
        loader.load("/a.jpg", wants: wants(), ahead: false)
        held.open()
        #expect(await waitUntil { loader.versions(of: "/a.jpg") != nil }, "\(calls.begun.count) begun")
        #expect(calls.begun.count == 2)
        #expect(heard.count == 1 && heard.first?.modified == Date(timeIntervalSince1970: 2))
        loader.stopListening("/a.jpg", token)
    }

    // A picture kept made for a smaller room, asked for in a larger one (several shown, then one of them alone): the
    // one asking hears the smaller at once, to draw until the larger is made, rather than nothing; asked for as
    // changed on disk, it hears nothing of what was kept.
    @Test func aPictureMadeSmallerStandsInUntilTheLargerIsMade() async throws {
        let held = Gate()
        let calls = Order()
        let small = try #require(TestPictures.image(width: 8, height: 6, color: .red))
        let large = try #require(TestPictures.image(width: 16, height: 12, color: .blue))
        let work: PictureLoader.Work = { job in
            calls.begin(job.path.string)
            // The second making, for the larger room, waits until the test has heard what stands in for it.
            if calls.begun.count == 2 { held.wait() }
            calls.end()
            var made = job.kept
            made.header = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000))
            made.headerTried = true
            let longest = PictureDecodeSize.longestSide(of: CGSize(width: 4000, height: 3000), room: job.wants.room)
            made.rendered = DecodedPicture(image: calls.begun.count == 1 ? small : large, isHDR: false)
            made.renderTried = true
            made.longestSide = longest
            made.modified = Date(timeIntervalSince1970: 1)
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let place = PictureWants(embedded: true, rendered: true, room: CGSize(width: 400, height: 300), hdr: false)
        loader.load("/a.jpg", wants: place, ahead: false)
        #expect(await loaded(loader, "/a.jpg") { $0.renderTried } != nil)
        var heard: [PictureVersions] = []
        let token = loader.load("/a.jpg", wants: wants(), ahead: false) { heard.append($0) }
        // Heard at once, before the larger is made: the smaller.
        #expect(heard.count == 1 && heard.first?.rendered?.image === small)
        held.open()
        #expect(await waitUntil { heard.last?.rendered?.image === large }, "\(heard.count) heard")
        loader.stopListening("/a.jpg", token)

        // Changed on disk: nothing of the file as it was is heard.
        var heardChanged: [PictureVersions] = []
        let room = PictureWants(embedded: true, rendered: true, room: CGSize(width: 3200, height: 2000), hdr: false)
        let changed = loader.load("/a.jpg", wants: room, modified: Date(timeIntervalSince1970: 2), ahead: false) {
            heardChanged.append($0)
        }
        #expect(heardChanged.isEmpty)
        loader.stopListening("/a.jpg", changed)
    }

    /// Work that makes `header`'s picture as the loader's own does with the light asked for, noting each `hdr` asked
    /// for, the work for the making `holdAt` (1 for the first) held until `held` opens.
    private func lightWork(
        _ header: PictureHeader, asked: LightsAsked, holdAt: Int = 0, held: Gate = Gate()
    ) -> PictureLoader.Work {
        let picture = TestPictures.image(width: 8, height: 6, color: .red)
        return { job in
            let count = asked.add(job.wants.hdr)
            if count == holdAt { held.wait() }
            var made = job.kept
            made.header = header
            made.headerTried = true
            made.longestSide = PictureDecodeSize.longestSide(of: header.pixelSize, room: job.wants.room)
            made.rendered = picture.map { DecodedPicture(image: $0, isHDR: header.madeHDR(job.wants.hdr)) }
            made.madeHDR = header.madeHDR(job.wants.hdr)
            made.renderTried = true
            return PictureMade(made)
        }
    }

    // A picture with a gain map made for a display without light above white, asked for on one that has it (the window
    // moved to an XDR screen): the one asking hears it at once, to draw meanwhile, and it is made again with the light
    // it holds; asked for back on the first display, it stays as made, as a picture made for a larger room does for a
    // smaller. A picture that holds no light above white is the same on either, and made once.
    @Test func aPictureWithAGainMapIsMadeAgainForTheLightOfTheDisplayItShowsOn() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let asked = LightsAsked()
        let loader = PictureLoader(pressure: MemoryPressure(), work: lightWork(bright, asked: asked))
        func on(hdr: Bool) -> PictureWants {
            PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: hdr)
        }
        loader.load("/bright.heic", wants: on(hdr: false), ahead: false)
        #expect(await loaded(loader, "/bright.heic") { $0.renderTried } != nil)
        #expect(loader.versions(of: "/bright.heic")?.madeHDR == false)

        var heard: [PictureVersions] = []
        let token = loader.load("/bright.heic", wants: on(hdr: true), ahead: false) { heard.append($0) }
        #expect(heard.first?.standsIn == true && heard.first?.madeHDR == false)
        #expect(await waitUntil { heard.last?.madeHDR == true }, "\(heard.count) heard")
        #expect(heard.last?.standsIn == false && heard.last?.rendered?.isHDR == true)
        #expect(asked.all == [false, true])

        // Back on the display without it: kept as made.
        loader.load("/bright.heic", wants: on(hdr: false), ahead: false)
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(asked.all == [false, true])
        #expect(loader.versions(of: "/bright.heic")?.madeHDR == true)
        loader.stopListening("/bright.heic", token)

        let plainAsked = LightsAsked()
        let plain = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000))
        let plainLoader = PictureLoader(pressure: MemoryPressure(), work: lightWork(plain, asked: plainAsked))
        plainLoader.load("/plain.jpg", wants: on(hdr: false), ahead: false)
        #expect(await loaded(plainLoader, "/plain.jpg") { $0.renderTried } != nil)
        var plainHeard: [PictureVersions] = []
        let plainToken = plainLoader.load("/plain.jpg", wants: on(hdr: true), ahead: false) { plainHeard.append($0) }
        #expect(await waitUntil { plainLoader.workCount == 0 })
        await drainMainQueue()
        #expect(plainAsked.all == [false])
        #expect(plainHeard.count == 1 && plainHeard.first?.standsIn == false)
        plainLoader.stopListening("/plain.jpg", plainToken)
    }

    // Asked for with light above white while it is being made without (the window moved as it decoded): what was made
    // is drawn as it ends, and it is made again with the light.
    @Test func aPictureAskedForWithTheOtherLightWhileItIsMadeIsMadeAgain() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let asked = LightsAsked()
        let held = Gate()
        let loader = PictureLoader(
            pressure: MemoryPressure(), work: lightWork(bright, asked: asked, holdAt: 1, held: held))
        var heard: [PictureVersions] = []
        let token = loader.load(
            "/bright.heic", wants: PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: false),
            ahead: false
        ) { heard.append($0) }
        #expect(await waitUntil { asked.all.count == 1 })
        loader.load(
            "/bright.heic", wants: PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: true),
            ahead: false)
        held.open()
        #expect(await waitUntil { heard.last?.madeHDR == true }, "\(heard.map(\.madeHDR))")
        #expect(asked.all == [false, true])
        #expect(heard.contains { $0.standsIn && !$0.madeHDR })
        loader.stopListening("/bright.heic", token)
    }

    // The other way: asked for without light above white while it is made with it (the window moved onto a display
    // without it as it decoded), it is kept as made, once.
    @Test func aPictureAskedForWithoutTheLightWhileItIsMadeWithItIsKept() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let asked = LightsAsked()
        let held = Gate()
        let loader = PictureLoader(
            pressure: MemoryPressure(), work: lightWork(bright, asked: asked, holdAt: 1, held: held))
        var heard: [PictureVersions] = []
        let token = loader.load(
            "/bright.heic", wants: PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: true),
            ahead: false
        ) { heard.append($0) }
        #expect(await waitUntil { asked.all.count == 1 })
        loader.load(
            "/bright.heic", wants: PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: false),
            ahead: false)
        held.open()
        #expect(await waitUntil { heard.last?.madeHDR == true }, "\(asked.all)")
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(asked.all == [true])
        #expect(loader.versions(of: "/bright.heic")?.madeHDR == true)
        loader.stopListening("/bright.heic", token)
    }

    // Show HDR photos in HDR turned off: the picture kept with the light goes, the slot showing it hears nothing (it
    // keeps drawing what it has until another file shows), and asked for again on a display with the light it is made
    // without it. Turned on again, it is made with it once more, as for a window moved onto such a display.
    @Test func turningHDROffLetsGoOfPicturesMadeWithItAndMakesThemWithout() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let asked = LightsAsked()
        let loader = PictureLoader(pressure: MemoryPressure(), work: lightWork(bright, asked: asked))
        let wants = PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: true)
        var heard: [PictureVersions] = []
        let token = loader.load("/bright.heic", wants: wants, ahead: false) { heard.append($0) }
        #expect(await waitUntil { heard.last?.madeHDR == true })
        let heardBefore = heard.count

        loader.showsHDR = false
        #expect(loader.versions(of: "/bright.heic") == nil)
        await drainMainQueue()
        #expect(heard.count == heardBefore)
        #expect(asked.all == [true])

        loader.load("/bright.heic", wants: wants, ahead: false)
        #expect(await waitUntil { heard.count > heardBefore && heard.last?.renderTried == true })
        #expect(heard.last?.madeHDR == false && heard.last?.rendered?.isHDR == false)
        #expect(asked.all == [true, false])

        loader.showsHDR = true
        loader.load("/bright.heic", wants: wants, ahead: false)
        #expect(await waitUntil { heard.last?.madeHDR == true }, "\(heard.map(\.madeHDR))")
        #expect(asked.all == [true, false, true])
        loader.stopListening("/bright.heic", token)
    }

    // Turned off while the file shown is being made with the light: what that work makes is dropped as it ends, and the
    // file is made without the light for the slot waiting for it, which is never handed the picture with it.
    @Test func turningHDROffWhileAPictureIsMadeWithItMakesItWithout() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let asked = LightsAsked()
        let held = Gate()
        let loader = PictureLoader(
            pressure: MemoryPressure(), work: lightWork(bright, asked: asked, holdAt: 1, held: held))
        var heard: [PictureVersions] = []
        let token = loader.load(
            "/bright.heic", wants: PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: true),
            ahead: false
        ) { heard.append($0) }
        #expect(await waitUntil { asked.all.count == 1 })
        loader.showsHDR = false
        held.open()
        #expect(await waitUntil { heard.last?.renderTried == true }, "\(asked.all)")
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(asked.all == [true, false])
        #expect(!heard.contains { $0.madeHDR })
        #expect(loader.versions(of: "/bright.heic")?.madeHDR == false)
        loader.stopListening("/bright.heic", token)
    }

    // The bar's badge says how a photo with HDR is drawn: "HDR" with the display's extra brightness; kept so after
    // Show HDR photos in HDR is turned off, until the photo is shown again, then "HDR · Off"; and "HDR" with a tooltip
    // on a display that can't show it. A photo without HDR has none.
    @Test func theBadgeSaysHowAPhotoWithHDRIsDrawn() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let loader = PictureLoader(pressure: MemoryPressure(), work: lightWork(bright, asked: LightsAsked()))
        let pictures = ViewerPictures(loader: loader)
        var displayShowsHDR = true
        pictures.room = { (Self.screen, displayShowsHDR && loader.showsHDR) }
        pictures.displayShowsHDR = { displayShowsHDR }
        func showAgain() async {
            pictures.show("/other.heic", modified: nil, fit: .opening, scale: 1)
            _ = await waitUntil { pictures.main.path == "/other.heic" && pictures.main.drawn != nil }
            pictures.show("/bright.heic", modified: nil, fit: .opening, scale: 1)
            _ = await waitUntil { pictures.main.path == "/bright.heic" && pictures.main.drawn != nil }
        }
        pictures.show("/bright.heic", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { pictures.main.drawn != nil })
        #expect(pictures.hdrBadge == .shown && pictures.main.drawn?.isHDR == true)

        loader.showsHDR = false
        #expect(pictures.hdrBadge == .shown && pictures.main.drawn?.isHDR == true)
        await showAgain()
        #expect(pictures.hdrBadge == .off && pictures.main.drawn?.isHDR == false)

        // On a display without HDR, the badge says so, with the setting off as well as on.
        displayShowsHDR = false
        #expect(pictures.hdrBadge == .standardDisplay)
        loader.showsHDR = true
        await showAgain()
        #expect(pictures.hdrBadge == .standardDisplay && pictures.main.drawn?.isHDR == false)
        #expect(pictures.badge == nil)
        pictures.clear()
    }

    // Turning HDR on again lets go of nothing: a picture made without it is made again with it as it is asked for on a
    // display that shows it, as for a window moved onto one, and the pictures kept of files without HDR stay.
    @Test func turningHDROnAgainKeepsWhatWasMade() async throws {
        let plain = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000))
        let asked = LightsAsked()
        let loader = PictureLoader(pressure: MemoryPressure(), work: lightWork(plain, asked: asked))
        loader.showsHDR = false
        loader.load(
            "/plain.jpg", wants: PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: true),
            ahead: false)
        #expect(await loaded(loader, "/plain.jpg") { $0.renderTried } != nil)
        loader.showsHDR = true
        #expect(loader.versions(of: "/plain.jpg")?.renderTried == true)
        #expect(asked.all == [false])
    }

    // In Compare the bar names the candidate, so its badge is the candidate's: a plain photo beside an HDR select has
    // none, and an HDR candidate beside a plain select says HDR.
    @Test func inCompareTheBadgeIsTheCandidates() async throws {
        let picture = TestPictures.image(width: 8, height: 6, color: .red)
        let work: PictureLoader.Work = { job in
            let bright = job.path.string.hasSuffix(".heic")
            let header = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: bright)
            var made = job.kept
            made.header = header
            made.headerTried = true
            made.longestSide = PictureDecodeSize.longestSide(of: header.pixelSize, room: job.wants.room)
            made.rendered = picture.map { DecodedPicture(image: $0, isHDR: header.madeHDR(job.wants.hdr)) }
            made.madeHDR = header.madeHDR(job.wants.hdr)
            made.renderTried = true
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let pictures = ViewerPictures(loader: loader)
        pictures.room = { (Self.screen, true) }
        pictures.displayShowsHDR = { true }
        pictures.show("/bright.heic", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { pictures.main.drawn != nil })
        pictures.beginCompare(candidate: "/plain.jpg")
        #expect(await waitUntil { pictures.candidate.drawn != nil })
        #expect(pictures.hdrBadge == nil)

        pictures.show("/plain.jpg", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { pictures.main.path == "/plain.jpg" && pictures.main.drawn != nil })
        pictures.beginCompare(candidate: "/bright.heic")
        #expect(await waitUntil { pictures.candidate.path == "/bright.heic" && pictures.candidate.drawn != nil })
        #expect(pictures.hdrBadge == .shown)
        pictures.clear()
    }

    @Test func theHDRBadgeReadsAfterTheRAWBadge() {
        #expect(PictureHDRBadge.shown.text == "HDR" && PictureHDRBadge.shown.tooltip == nil)
        #expect(PictureHDRBadge.off.text == "HDR · Off")
        #expect(PictureHDRBadge.off.tooltip?.contains("Show HDR photos in HDR") == true)
        #expect(PictureHDRBadge.standardDisplay.text == "HDR")
        #expect(PictureHDRBadge.standardDisplay.tooltip == "This display shows it in standard range.")
    }

    // Two windows showing one photo with a gain map, one on a display with light above white and one on a display
    // without, each asking again as it hears of the picture (as a slot does): it is made with the light once, and
    // shared, never made again for each in turn.
    @Test func twoWindowsOnDisplaysOfEachKindShareThePictureMadeWithTheLight() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let asked = LightsAsked()
        let loader = PictureLoader(pressure: MemoryPressure(), work: lightWork(bright, asked: asked))
        func on(hdr: Bool) -> PictureWants {
            PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: hdr)
        }
        var heard = (xdr: 0, plain: 0)
        let xdr = loader.load("/bright.heic", wants: on(hdr: true), ahead: false) { _ in
            heard.xdr += 1
            loader.load("/bright.heic", wants: on(hdr: true), ahead: false)
        }
        let plain = loader.load("/bright.heic", wants: on(hdr: false), ahead: false) { _ in
            heard.plain += 1
            loader.load("/bright.heic", wants: on(hdr: false), ahead: false)
        }
        #expect(await waitUntil { loader.versions(of: "/bright.heic")?.madeHDR == true })
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(asked.all == [true], "\(asked.all)")
        #expect(heard.xdr < 5 && heard.plain < 5, "\(heard)")
        loader.stopListening("/bright.heic", xdr)
        loader.stopListening("/bright.heic", plain)
    }

    // The loader's own work, on a photo with a gain map: made without its light above white for a display that has
    // none, with it for one that has (decoded to HDR's own colour space), and kept so back on the first.
    // (A photo made here holds no content headroom, which an iPhone's does, so the picture isn't marked to be drawn
    // brighter than white: what was decoded tells.)
    @Test func aPhotoWithAGainMapIsDecodedWithTheLightAskedFor() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.appending("bright.heic")
        try TestPictures.writeHDRWithGainMap(width: 400, height: 300, to: url)
        let loader = PictureLoader(pressure: MemoryPressure())
        func on(hdr: Bool) -> PictureWants {
            PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: hdr)
        }
        loader.load(DiskPath(url.path), wants: on(hdr: false), ahead: false)
        let sdr = try #require(await loaded(loader, url.path) { $0.renderTried })
        try #require(sdr.header?.hasGainMap == true)
        func decodedToHDR(_ versions: PictureVersions?) -> Bool? {
            versions?.rendered?.image.colorSpace.map(CGColorSpaceUsesITUR_2100TF)
        }
        #expect(sdr.madeHDR == false && decodedToHDR(sdr) == false)

        loader.load(DiskPath(url.path), wants: on(hdr: true), ahead: false)
        #expect(await waitUntil(timeout: .seconds(60)) { loader.versions(of: DiskPath(url.path))?.madeHDR == true })
        #expect(decodedToHDR(loader.versions(of: DiskPath(url.path))) == true)

        // Back on a display without it: kept as made, drawn within that display's range.
        loader.load(DiskPath(url.path), wants: on(hdr: false), ahead: false)
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(loader.versions(of: DiskPath(url.path))?.madeHDR == true)
    }

    // A photo with a gain map made with its light above white, its window moved to a display without it: the whole
    // asked for there is made with the light too, as the picture it is drawn over was, not with the display's.
    @Test func aWholeIsMadeWithTheLightOfThePictureItIsDrawnOver() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.appending("bright.heic")
        try TestPictures.writeHDRWithGainMap(width: 400, height: 300, to: url)
        let loader = PictureLoader(pressure: MemoryPressure())
        // A small room, so the whole adds to the picture made for it.
        let room = CGSize(width: 100, height: 75)
        let token = loader.load(
            DiskPath(url.path), wants: PictureWants(embedded: true, rendered: true, room: room, hdr: true), ahead: false
        ) { _ in }
        #expect(await waitUntil(timeout: .seconds(60)) { loader.versions(of: DiskPath(url.path))?.madeHDR == true })

        loader.load(
            DiskPath(url.path),
            wants: PictureWants(
                embedded: true, rendered: true, room: room, hdr: false, whole: true, wholeNow: true),
            ahead: false)
        #expect(await waitUntil(timeout: .seconds(60)) { loader.keptWhole(of: DiskPath(url.path)) != nil })
        let whole = try #require(loader.keptWhole(of: DiskPath(url.path)))
        // Made with the light: in extended linear Display P3, which holds it, marked to be drawn brighter than white.
        #expect(whole.picture.isHDR)
        #expect(whole.picture.image.colorSpace?.name == CGColorSpace.extendedLinearDisplayP3)
        #expect(whole.picture.image.width == 400)
        #expect(loader.versions(of: DiskPath(url.path))?.madeHDR == true)
        loader.stopListening(DiskPath(url.path), token)
    }

    // Two windows on displays of each kind, the one without the light in the larger room: the picture is made again for
    // that room, keeping the light above white it was made with, so the window on the brighter display keeps it.
    @Test func aPictureMadeAgainForALargerRoomKeepsItsLight() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let asked = LightsAsked()
        let loader = PictureLoader(pressure: MemoryPressure(), work: lightWork(bright, asked: asked))
        loader.load(
            "/bright.heic",
            wants: PictureWants(embedded: true, rendered: true, room: CGSize(width: 800, height: 500), hdr: true),
            ahead: false)
        #expect(await loaded(loader, "/bright.heic") { $0.renderTried } != nil)
        loader.load(
            "/bright.heic", wants: PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: false),
            ahead: false)
        #expect(await waitUntil { asked.all.count == 2 && loader.versions(of: "/bright.heic")?.renderTried == true })
        #expect(asked.all == [true, true])
        #expect(loader.versions(of: "/bright.heic")?.madeHDR == true)
        #expect(
            loader.versions(of: "/bright.heic")?.longestSide
                == PictureDecodeSize.longestSide(of: bright.pixelSize, room: Self.screen))
    }

    // The other way: made in a larger room without the light, asked for in a smaller one with it (a smaller display
    // that shows light above white): made again with the light, at the larger size it had, which another window shows.
    @Test func aPictureMadeAgainForTheLightKeepsItsLargerRoom() async throws {
        let bright = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000), hasGainMap: true)
        let asked = LightsAsked()
        let loader = PictureLoader(pressure: MemoryPressure(), work: lightWork(bright, asked: asked))
        loader.load(
            "/bright.heic", wants: PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: false),
            ahead: false)
        #expect(await loaded(loader, "/bright.heic") { $0.renderTried } != nil)
        let larger = try #require(loader.versions(of: "/bright.heic")?.longestSide)
        loader.load(
            "/bright.heic",
            wants: PictureWants(embedded: true, rendered: true, room: CGSize(width: 800, height: 500), hdr: true),
            ahead: false)
        #expect(await waitUntil { asked.all.count == 2 && loader.versions(of: "/bright.heic")?.madeHDR == true })
        #expect(loader.versions(of: "/bright.heic")?.longestSide == larger)
    }

    // A picture no one waits for any more isn't made again once it changed: only the file shown and those listened
    // to are.
    @Test func aPictureChangedWhileItIsMadeAheadIsLeft() async throws {
        let held = Gate()
        let calls = Order()
        let work: PictureLoader.Work = { job in
            let path = job.path
            let kept = job.kept
            calls.begin(path.string)
            held.wait()
            calls.end()
            var made = kept
            made.headerTried = true
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        loader.load("/ahead.jpg", wants: wants(), ahead: true)
        #expect(await waitUntil { calls.begun.count == 1 })
        loader.forget("/ahead.jpg")
        held.open()
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(calls.begun.count == 1 && loader.versions(of: "/ahead.jpg") == nil)
    }

    // A picture kept already that ImageIO can't read: the slot hears of it at once, while it is still being shown,
    // and gives it to Quick Look, clearing itself. It listens no longer: a later picture of that file never takes the
    // place of the one shown after it.
    @Test func aSlotClearedAsItHearsOfAPictureKeptListensNoLonger() async throws {
        let readable = Started()
        let image = try #require(TestPictures.image(width: 8, height: 8, color: .red))
        let work: PictureLoader.Work = { job in
            let path = job.path
            let kept = job.kept
            var made = kept
            made.headerTried = true
            if path != "/bad.jpg" || readable.has("/bad.jpg") {
                made.header = PictureHeader(pixelSize: CGSize(width: 8, height: 8))
                made.rendered = DecodedPicture(image: image, isHDR: false)
                made.renderTried = true
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let pictures = ViewerPictures(loader: loader)
        // As the viewer does: a picture it can't read is Quick Look's, and the slot is cleared.
        pictures.onChange = { [weak pictures] in
            if let pictures, pictures.main.versions.isUnreadable { pictures.clear() }
        }
        pictures.show("/bad.jpg", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { pictures.main.path == nil })
        #expect(loader.listenerCount(of: "/bad.jpg") == 0)
        // Kept now: heard of at once.
        pictures.show("/bad.jpg", modified: nil, fit: .opening, scale: 1)
        #expect(pictures.main.path == nil)
        #expect(loader.listenerCount(of: "/bad.jpg") == 0)

        pictures.show("/good.jpg", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { pictures.main.drawn != nil })
        readable.add("/bad.jpg")
        loader.forget("/bad.jpg")
        loader.load("/bad.jpg", wants: wants(), ahead: true)
        #expect(await waitUntil { loader.versions(of: "/bad.jpg")?.header != nil })
        #expect(pictures.main.path == "/good.jpg" && pictures.main.versions.header != nil)
        #expect(!pictures.main.versions.isUnreadable)
    }

    // Holding → steps faster than pictures are made: each file landed on begins at once while there is room, but the
    // work begun for those stepped past, which runs to its end, never piles up past the room the file shown and those
    // ahead have, and a file stepped past before its work began never has it begun. Each file's work is held until the
    // test ends it, the oldest every second step (a picture takes longer to make than a held key takes to repeat), so
    // what the loader decides doesn't hang on how busy the Mac is.
    @Test func steppingFastDoesntPileUpWorkForFilesSteppedPast() async throws {
        let held = HeldWork()
        let work: PictureLoader.Work = { job in
            held.run(job.path.string)
            var made = job.kept
            made.headerTried = true
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let paths = (0..<40).map { "/\($0).jpg" }
        var token: Int?
        var shown: String?
        var ended = 0
        var seen = 0
        // The work the loader began is all under way, and what was ended is taken in by the loader.
        func settled() async -> Bool {
            await waitUntil {
                held.ended == ended && held.running.count == loader.workCount - loader.waitingPaths.count
            }
        }
        func begunSinceLastLook() -> [String] {
            let begun = held.begun
            defer { seen = begun.count }
            return Array(begun[seen...])
        }
        // Each step takes back the work not begun for those left behind.
        for (step, path) in paths.enumerated() {
            if let shown { loader.stopListening(DiskPath(shown), token) }
            let room = loader.workCount - loader.waitingPaths.count < loader.atOnce + 2
            token = loader.load(DiskPath(path), wants: wants(), ahead: false) { _ in }
            shown = path
            loader.keep(only: [path].map(DiskPath.init), for: ObjectIdentifier(loader))
            #expect(await settled(), "step \(step)")
            let begun = begunSinceLastLook()
            #expect(begun == (room ? [path] : []), "step \(step): \(begun) begun, room \(room)")
            guard step % 2 == 1, let oldest = held.running.first else { continue }
            held.end(oldest)
            ended += 1
            #expect(await settled(), "step \(step), \(oldest) ended")
            let next = begunSinceLastLook()
            #expect(next.allSatisfy { $0 == path }, "step \(step), \(oldest) ended: \(next) begun")
        }
        let last = try #require(paths.last)
        for path in paths { held.end(path) }
        #expect(await waitUntil { loader.versions(of: DiskPath(last)) != nil })
        #expect(await waitUntil { loader.workCount == 0 })
        print(
            "Stepping 40 files, the oldest work ended every second step: \(held.mostAtOnce) at once at most, \(held.begun.count) begun"
        )
        #expect(held.mostAtOnce <= loader.atOnce + 2, "\(held.mostAtOnce) at once")
        #expect(held.begun.count < paths.count, "\(held.begun.count) begun")
        #expect(Set(held.begun).count == held.begun.count, "\(held.begun)")
        #expect(held.begun.last == last)
        loader.stopListening(DiskPath(last), token)
    }

    // A RAW whose rendering waits while another renders, and whose header and embedded JPEG are let go from the
    // budget meanwhile: its rendering reads them again first, and the slot never hears less than it had.
    @Test func aRawLetGoBeforeItsRenderingBeginsIsReadAgain() async throws {
        let held = Gate()
        let renders = Started()
        let image = try #require(TestPictures.image(width: 100, height: 100, color: .red))
        let picture = DecodedPicture(image: image, isHDR: false)
        let work: PictureLoader.Work = { job in
            let step = job.step
            let path = job.path
            let wants = job.wants
            let kept = job.kept
            var made = kept
            switch step {
            case .first:
                if !made.headerTried {
                    let raw = path.string.hasSuffix(".arw")
                    made.header = PictureHeader(pixelSize: CGSize(width: 100, height: 100), isRaw: raw)
                    made.headerTried = true
                    made.longestSide = PictureLoader.longestSide(made.header, room: wants.room)
                    if !raw {
                        made.rendered = picture
                        made.renderTried = true
                    }
                }
                if made.header?.isRaw == true, wants.embedded {
                    made.embedded = picture
                    made.embeddedTried = true
                }
            case .render:
                renders.add(path.string)
                if path == "/y.arw" { held.wait() }
                guard made.header != nil else { return PictureMade(made) }
                made.rendered = picture
                made.renderTried = true
            case .whole:
                break
            }
            return PictureMade(made)
        }
        // Room for three pictures.
        let loader = PictureLoader(memoryLimit: picture.bytes * 3, pressure: MemoryPressure(), work: work)
        let y = loader.load("/y.arw", wants: wants(), ahead: false) { _ in }
        #expect(await waitUntil { renders.has("/y.arw") })
        var heard: [PictureVersions] = []
        let x = loader.load("/x.arw", wants: wants(), ahead: false) { heard.append($0) }
        #expect(await waitUntil { loader.versions(of: "/x.arw")?.embedded != nil })
        // The files ahead, wanted as a viewer's are, fill the budget: x's header and embedded JPEG are let go before its
        // rendering begins.
        let ahead = (0..<4).map { "/\($0).jpg" }
        loader.keep(only: (["/y.arw", "/x.arw"] + ahead).map(DiskPath.init), for: ObjectIdentifier(renders))
        for path in ahead { loader.load(DiskPath(path), wants: wants(), ahead: true) }
        #expect(await waitUntil { loader.versions(of: "/x.arw") == nil })
        held.open()
        #expect(
            await waitUntil { loader.versions(of: "/x.arw")?.renderTried == true },
            "\(String(describing: loader.versions(of: "/x.arw")))")
        let last = try #require(heard.last)
        #expect(last.header?.isRaw == true && last.rendered != nil)
        // Once it had a header, never one without.
        let first = try #require(heard.firstIndex { $0.headerTried })
        #expect(heard[first...].allSatisfy { $0.header != nil })
        loader.stopListening("/y.arw", y)
        loader.stopListening("/x.arw", x)
    }

    // Two viewers share the loader: a step in one takes back only its own work not begun, never the other's.
    @Test func aStepInOneViewerKeepsTheOthersWork() async throws {
        let held = Gate()
        let started = Started()
        let work: PictureLoader.Work = { job in
            let path = job.path
            let kept = job.kept
            started.add(path.string)
            if path.string.hasPrefix("/busy") { held.wait() }
            var made = kept
            made.headerTried = true
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let first = Gate()
        let second = Gate()
        let (one, two) = (ObjectIdentifier(first), ObjectIdentifier(second))
        // The room taken, so what follows waits.
        for path in ["/busy1.jpg", "/busy2.jpg"] { loader.load(DiskPath(path), wants: wants(), ahead: true) }
        #expect(await waitUntil { started.has("/busy1.jpg") && started.has("/busy2.jpg") })
        loader.load("/one-next.jpg", wants: wants(), ahead: true)
        loader.keep(only: ["/one-next.jpg"], for: one)
        loader.load("/two-next.jpg", wants: wants(), ahead: true)
        loader.keep(only: ["/two-next.jpg"], for: two)
        #expect(Set(loader.waitingPaths) == ["/one-next.jpg", "/two-next.jpg"])
        // The first viewer steps on: its own file ahead is taken back, the other's stays.
        loader.keep(only: ["/one-after.jpg"], for: one)
        #expect(loader.waitingPaths == ["/two-next.jpg"])
        // A viewer gone keeps nothing.
        loader.keep(only: [], for: two)
        #expect(loader.waitingPaths.isEmpty)
        held.open()
        held.open()
        #expect(await waitUntil { loader.workCount == 0 })
        withExtendedLifetime((first, second)) {}
    }

    // RAW Only, and a RAW macOS reads but can't render: its embedded JPEG is read then and shown; with none, the slot
    // says it has nothing to show, for Quick Look to show it.
    @Test func rawOnlyShowsTheEmbeddedJPEGOfARawThatDoesntRender() async throws {
        let image = try #require(TestPictures.image(width: 100, height: 100, color: .red))
        let work: PictureLoader.Work = { job in
            let step = job.step
            let path = job.path
            let wants = job.wants
            let kept = job.kept
            var made = kept
            switch step {
            case .first:
                if !made.headerTried {
                    made.header = PictureHeader(pixelSize: CGSize(width: 100, height: 100), isRaw: true)
                    made.headerTried = true
                    made.longestSide = PictureLoader.longestSide(made.header, room: wants.room)
                }
                if wants.embedded, !made.embeddedTried {
                    made.embedded = path == "/none.arw" ? nil : DecodedPicture(image: image, isHDR: false)
                    made.embeddedTried = true
                }
            case .render:
                made.renderTried = true
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let pictures = ViewerPictures(loader: loader)
        var settings = ViewerSettings()
        settings.rawFiles.show = .rawOnly
        pictures.settings = settings
        pictures.show("/shot.arw", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { pictures.main.drawn != nil }, "\(pictures.main.versions)")
        #expect(pictures.main.badge == .unsupported && !pictures.main.cannotShow)
        pictures.show("/none.arw", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { pictures.main.cannotShow })
        #expect(pictures.main.drawn == nil)
    }

    // A slot gone listens no longer.
    @Test func aSlotGoneStopsListening() async throws {
        let work: PictureLoader.Work = { job in
            let kept = job.kept
            var made = kept
            made.headerTried = true
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        do {
            let pictures = ViewerPictures(loader: loader)
            pictures.show("/a.jpg", modified: nil, fit: .opening, scale: 1)
            #expect(loader.listenerCount(of: "/a.jpg") == 1)
        }
        #expect(await waitUntil { loader.listenerCount(of: "/a.jpg") == 0 })
    }

    // RAWs are rendered one at a time, the file shown's first, and a file far ahead asks for its embedded JPEG only:
    // its RAW isn't rendered ahead.
    @Test func rawsAreRenderedOneAtATimeTheFileShownsFirst() async throws {
        let renders = Started()
        let order = Order()
        let work: PictureLoader.Work = { job in
            let step = job.step
            let path = job.path
            let wants = job.wants
            let kept = job.kept
            var made = kept
            switch step {
            case .first:
                let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: true)
                made.header = header
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(header, room: wants.room)
                // A RAW with the camera's JPEG in it, as most are.
                made.embedded = TestPictures.image(width: 8, height: 8, color: .red).map {
                    DecodedPicture(image: $0, isHDR: false)
                }
                made.embeddedTried = true
            case .render:
                order.begin(path.string)
                Thread.sleep(forTimeInterval: 0.05)
                order.end()
                made.renderTried = true
                renders.add(path.string)
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        loader.use(.more)
        loader.load("/shown.arw", wants: wants(), ahead: false) { _ in }
        loader.load("/next.arw", wants: wants(), ahead: true)
        loader.load("/after.arw", wants: wants(), ahead: true)
        var far = wants()
        far.rendersRaw = false
        loader.load("/far.arw", wants: far, ahead: true)
        #expect(await waitUntil { loader.workCount == 0 })
        #expect(order.mostAtOnce == 1)
        #expect(order.begun.first == "/shown.arw")
        #expect(renders.has("/next.arw") && renders.has("/after.arw") && !renders.has("/far.arw"))
        #expect(loader.versions(of: "/far.arw")?.embeddedTried == true)
    }

    // Work for a file stepped past while it ran is kept only in the room the files no viewer wants leave: it never
    // pushes out the pictures of the files wanted, and is kept, for a step back, where there is room.
    @Test func workForAFileSteppedPastPushesOutNoFileWanted() async throws {
        let picture = try #require(TestPictures.image(width: 100, height: 100, color: .green))
        let bytes = picture.bytesPerRow * picture.height
        for (room, keepsStale) in [(3, false), (4, true)] {
            let held = Gate()
            let work: PictureLoader.Work = { job in
                if job.path == "/x.jpg" { held.wait() }
                var made = job.kept
                made.header = PictureHeader(pixelSize: CGSize(width: 100, height: 100))
                made.headerTried = true
                made.longestSide = 100
                made.rendered = DecodedPicture(image: picture, isHDR: false)
                made.renderTried = true
                return PictureMade(made)
            }
            let loader = PictureLoader(memoryLimit: room * bytes, pressure: MemoryPressure(), work: work)
            let viewer = ObjectIdentifier(loader)
            loader.keep(only: ["/x.jpg"], for: viewer)
            loader.load("/x.jpg", wants: wants(), ahead: true)
            #expect(await waitUntil { loader.workCount == 1 })
            let wanted = ["/a.jpg", "/b.jpg", "/c.jpg"]
            loader.keep(only: wanted.map(DiskPath.init), for: viewer)
            for path in wanted { loader.load(DiskPath(path), wants: wants(), ahead: true) }
            #expect(await waitUntil { wanted.allSatisfy { loader.versions(of: DiskPath($0))?.rendered != nil } })
            held.open()
            #expect(await waitUntil { loader.workCount == 0 })
            #expect(wanted.allSatisfy { loader.versions(of: DiskPath($0))?.rendered != nil }, "room for \(room)")
            #expect((loader.versions(of: "/x.jpg") != nil) == keepsStale, "room for \(room)")
            #expect(loader.memoryUsed <= room * bytes)
        }
    }

    // A RAW stepped past whose rendering, ending, has no room among the files no viewer wants keeps what was kept of
    // it before, its embedded JPEG, for a step back: the rendering is let go, not the JPEG with it.
    @Test func aRenderingWithNoRoomLeavesTheEmbeddedJPEGKept() async throws {
        let big = try #require(TestPictures.image(width: 100, height: 100, color: .green))
        let small = try #require(TestPictures.image(width: 10, height: 10, color: .red))
        let bigBytes = big.bytesPerRow * big.height
        let smallBytes = small.bytesPerRow * small.height
        let held = Gate()
        let work: PictureLoader.Work = { job in
            var made = job.kept
            if job.path.string.hasSuffix(".arw") {
                switch job.step {
                case .first:
                    let header = PictureHeader(pixelSize: CGSize(width: 100, height: 100), isRaw: true)
                    made.header = header
                    made.headerTried = true
                    made.longestSide = 100
                    made.embedded = DecodedPicture(image: small, isHDR: false)
                    made.embeddedTried = true
                case .render:
                    held.wait()
                    made.rendered = DecodedPicture(image: big, isHDR: false)
                    made.renderTried = true
                case .whole:
                    break
                }
            } else {
                made.header = PictureHeader(pixelSize: CGSize(width: 100, height: 100))
                made.headerTried = true
                made.longestSide = 100
                made.rendered = DecodedPicture(image: big, isHDR: false)
                made.renderTried = true
            }
            return PictureMade(made)
        }
        // Room for the three files wanted and the RAW's JPEG, not for its rendering too.
        let loader = PictureLoader(
            memoryLimit: 3 * bigBytes + 2 * smallBytes, pressure: MemoryPressure(), work: work)
        let viewer = ObjectIdentifier(loader)
        loader.keep(only: ["/x.arw"], for: viewer)
        loader.load("/x.arw", wants: wants(), ahead: true)
        #expect(await waitUntil { loader.versions(of: "/x.arw")?.embedded != nil && loader.workCount == 1 })
        let wanted = ["/a.jpg", "/b.jpg", "/c.jpg"]
        loader.keep(only: wanted.map(DiskPath.init), for: viewer)
        for path in wanted { loader.load(DiskPath(path), wants: wants(), ahead: true) }
        #expect(await waitUntil { wanted.allSatisfy { loader.versions(of: DiskPath($0))?.rendered != nil } })
        #expect(loader.versions(of: "/x.arw")?.embedded != nil, "kept beside them before its rendering ends")
        held.open()
        #expect(await waitUntil { loader.workCount == 0 })
        #expect(wanted.allSatisfy { loader.versions(of: DiskPath($0))?.rendered != nil })
        #expect(loader.versions(of: "/x.arw")?.embedded != nil, "the JPEG kept for a step back")
        #expect(loader.versions(of: "/x.arw")?.rendered == nil, "the rendering let go")
        #expect(loader.memoryUsed <= 3 * bigBytes + 2 * smallBytes)
    }

    // A RAW's rendering ahead runs at the file shown's priority even when it begins beside other work ahead, as the
    // file shown may come to wait for the one turn it holds; the rest of the work ahead keeps the lower one.
    @Test func aRenderingAheadRunsAtTheFileShownsPriority() async throws {
        let qos = QoSSeen()
        let work: PictureLoader.Work = { job in
            var made = job.kept
            switch job.step {
            case .first:
                qos.note("first", job.path.string)
                let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: true)
                made.header = header
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(header, room: job.wants.room)
                made.embedded = TestPictures.image(width: 8, height: 8, color: .red).map {
                    DecodedPicture(image: $0, isHDR: false)
                }
                made.embeddedTried = true
                // Long enough that the files ahead's first steps run beside the renderings ahead.
                Thread.sleep(forTimeInterval: 0.08)
            case .render:
                qos.note("render", job.path.string)
                Thread.sleep(forTimeInterval: 0.03)
                made.renderTried = true
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        loader.use(.more)
        loader.load("/shown.arw", wants: wants(), ahead: false) { _ in }
        let ahead = (1...6).map { "/ahead\($0).arw" }
        for path in ahead { loader.load(DiskPath(path), wants: wants(), ahead: true) }
        #expect(await waitUntil { loader.workCount == 0 })
        let renders = qos.seen.filter { $0.step == "render" }
        #expect(renders.count == 7)
        #expect(renders.allSatisfy { $0.qos == QOS_CLASS_USER_INITIATED }, "\(renders)")
        // Some first steps ahead began beside others ahead, at the lower priority.
        #expect(qos.seen.contains { $0.step == "first" && $0.qos == QOS_CLASS_UTILITY }, "\(qos.seen)")
    }

    // A RAW shown and left before its rendering began (its viewer closed, or a Viewer view that didn't come up, while
    // another RAW was rendered) holds back no RAW read ahead elsewhere: once no viewer wants it, it is the file shown no
    // longer.
    @Test func aRawLeftBeforeItsRenderingHoldsNoRawAheadBack() async throws {
        let renders = Started()
        let busy = DispatchSemaphore(value: 0)
        let work: PictureLoader.Work = { job in
            var made = job.kept
            switch job.step {
            case .first:
                let read = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: true)
                made.header = read
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(read, room: job.wants.room)
                // A RAW with the camera's JPEG in it, as most are.
                made.embedded = TestPictures.image(width: 8, height: 8, color: .red).map {
                    DecodedPicture(image: $0, isHDR: false)
                }
                made.embeddedTried = true
            case .render:
                if job.path == "/busy.arw" { busy.wait() }
                made.renderTried = true
                renders.add(job.path.string)
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        // The rendering held is held by the test, not stuck: a full run slow enough to take the limit would let the
        // RAW left begin beside it before it is left.
        loader.rawTurnStuckAfter = .seconds(3600)
        // Held for the test, so the two can't share an address.
        let owners = (NSObject(), NSObject())
        defer { withExtendedLifetime(owners) {} }
        let elsewhere = ObjectIdentifier(owners.0)
        // Another viewer's RAW ahead is being rendered, the one rendering at a time.
        loader.keep(only: ["/busy.arw", "/ahead.arw"], for: elsewhere)
        loader.load("/busy.arw", wants: wants(), ahead: true)
        #expect(await waitUntil { loader.versions(of: "/busy.arw")?.headerTried == true })
        // A RAW shown meanwhile, its rendering waiting for that one, is left before it begins.
        let viewer = ObjectIdentifier(owners.1)
        loader.keep(only: ["/left.arw"], for: viewer)
        let token = loader.load("/left.arw", wants: wants(), ahead: false) { _ in }
        #expect(await waitUntil { loader.versions(of: "/left.arw")?.headerTried == true })
        loader.stopListening("/left.arw", token)
        loader.keep(only: [], for: viewer)
        loader.load("/ahead.arw", wants: wants(), ahead: true)
        busy.signal()
        #expect(await waitUntil { renders.has("/ahead.arw") })
        #expect(!renders.has("/left.arw"))
    }

    // Standard makes three files ahead ready and one behind: every RAW ahead is rendered, the one behind has its
    // embedded JPEG only.
    @Test func everyRawAheadIsRenderedAndTheOneBehindIsNot() async throws {
        let renders = Started()
        let work: PictureLoader.Work = { job in
            let step = job.step
            let path = job.path
            let wants = job.wants
            let kept = job.kept
            var made = kept
            switch step {
            case .first:
                let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: true)
                made.header = header
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(header, room: wants.room)
                // A RAW with the camera's JPEG in it, as most are.
                made.embedded = TestPictures.image(width: 8, height: 8, color: .red).map {
                    DecodedPicture(image: $0, isHDR: false)
                }
                made.embeddedTried = true
            case .render:
                made.renderTried = true
                renders.add(path.string)
            case .whole:
                break
            }
            return PictureMade(made)
        }
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let pictures = ViewerPictures(loader: loader)
        var settings = ViewerSettings()
        settings.rawFiles.show = .rawOnly
        pictures.settings = settings
        let ahead = ["/a1.arw", "/a2.arw", "/a3.arw"]
        pictures.prepareAhead(
            (ahead + ["/b1.arw"]).map(DiskPath.init), aheadCount: MemoryForSpeed.standard.filesAhead, memory: .standard)
        #expect(await waitUntil { loader.workCount == 0 && ahead.allSatisfy(renders.has) })
        #expect(!renders.has("/b1.arw") && loader.versions(of: "/b1.arw")?.embeddedTried == true)
    }

    // Work of which only the latest matters: one runs at a time, the last asked for waits in place of the others, and
    // what was asked before a cancel is no longer wanted.
    @Test func latestWorkRunsOneAtATimeAndTheLastAskedFor() async throws {
        let work = LatestWork()
        let first = Gate()
        var ran: [Int] = []
        var taken: [Int] = []
        func ask(_ number: Int, _ gate: Gate? = nil) {
            work.run { isCurrent in
                ran.append(number)
                await PictureWork.run { gate?.wait() }
                if isCurrent() { taken.append(number) }
            }
        }
        ask(1, first)
        for number in 2...5 { ask(number) }
        #expect(work.startedCount == 1)
        first.open()
        #expect(await waitUntil { !work.isBusy })
        // The first, which had begun, and the last asked for; none of those between.
        #expect(ran == [1, 5] && taken == [1, 5])
        let second = Gate()
        ask(6, second)
        ask(7)
        work.cancel()
        second.open()
        #expect(await waitUntil { !work.isBusy })
        // Asked before the cancel: what ran is dropped, and what waited never runs.
        #expect(ran == [1, 5, 6] && taken == [1, 5])
    }

    // The Viewer view's strip: worked out from a list, kept for that list only, every item a place the arrows stop
    // at, folders too, the files among them read ahead and the pictures among those; nothing
    // selected finds the item that took the place of those that went.
    @Test func theStripIsKeptForItsListAndStepsThroughEveryItem() {
        var list = ["a.jpg", "Sub", "notes.txt", "b.dng", "c.png", "Zed.jpg"].map { name in
            ContentModelTests.entry(name, kind: name == "Sub" || name == "Zed.jpg" ? .directory : .file)
        }
        let strip = ViewerStrip(list)
        #expect(strip.count == 6 && strip.items.count == 6)
        #expect(strip.files == ["/f/a.jpg", "/f/notes.txt", "/f/b.dng", "/f/c.png"])
        #expect(strip.pictures == ["/f/a.jpg", "/f/b.dng", "/f/c.png"], "a folder named as a picture is none")
        #expect(strip.isOf(list))
        let copy = list
        #expect(strip.isOf(copy))
        // A list changed, even to one equal to it, is another.
        list[0] = ContentModelTests.entry("a.jpg")
        #expect(!strip.isOf(list))
        #expect(!strip.isOf(Array(copy.reversed())))
        #expect(strip.fileRank(at: 0) == 0 && strip.fileRank(at: 1) == nil && strip.fileRank(at: 2) == 1)
        #expect(strip.item(from: 0, by: 1) == "/f/Sub", "the folder a stop")
        #expect(strip.item(from: 0, by: 2) == "/f/notes.txt")
        #expect(strip.item(from: 4, by: 1) == "/f/Zed.jpg")
        #expect(strip.item(from: 5, by: 1) == nil, "past the end")
        #expect(strip.item(from: 2, by: -1) == "/f/Sub")
        #expect(strip.picture(from: 0, by: 1) == "/f/b.dng", "over the folder and the text")
        #expect(strip.picture(from: 4, by: 1) == nil, "the folder named as a picture passed over")
        #expect(strip.picture(from: 0, by: -1) == nil)
        #expect(strip.endItem(last: true) == "/f/Zed.jpg" && strip.endItem(last: false) == "/f/a.jpg")
        #expect(strip.item(near: nil) == "/f/a.jpg")
        #expect(strip.item(near: 1) == "/f/Sub", "a folder takes the place too")
        #expect(strip.item(near: 9) == "/f/Zed.jpg", "from the end, the one before")
        #expect(strip.item(near: 1, skipping: [DiskPath("/f/Sub")]) == "/f/notes.txt", "one going passed over")
        #expect(strip.item(near: 5, skipping: [DiskPath("/f/Zed.jpg")]) == "/f/c.png")
        #expect(ViewerStrip([ContentModelTests.entry("Sub", kind: .directory)]).item(near: 0) == "/f/Sub")
        #expect(ViewerStrip([]).item(near: 0) == nil)
    }

    // A step through a folder of thousands goes from the item shown, the list told apart without going through it: a
    // thousand steps cost less than working the strip out once.
    @Test func aStepCostsTheSameInAFolderOfThousands() {
        let list = (0..<5_000).map { ContentModelTests.entry("IMG_\($0).\($0 % 3 == 0 ? "dng" : "txt")") }
        let (strip, once) = CPUTime.measureThread { () -> ViewerStrip in
            let strip = ViewerStrip(list)
            _ = strip.pictures
            return strip
        }
        let (found, steps) = CPUTime.measureThread { () -> Int in
            var found = 0
            for step in 0..<1_000 where strip.isOf(list) {
                if (strip.item(from: step, by: 1)?.string ?? "") == list[step + 1].path.string { found += 1 }
                if (strip.picture(from: step * 3, by: 1)?.string ?? "") == list[step * 3 + 3].path.string { found += 1 }
            }
            return found
        }
        #expect(found == 2_000)
        #expect(steps < once, "a thousand steps \(steps) s, once \(once) s")
    }

    // The lens: trimmed, and a blank one in EXIF gives way to the one in EXIF's auxiliary dictionary.
    @Test func aBlankLensGivesWayToTheAuxiliaryOne() {
        let blank = PictureReader.facts([
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifLensModel: "  "] as [CFString: Any],
            kCGImagePropertyExifAuxDictionary: [kCGImagePropertyExifAuxLensModel: " NIKKOR Z 24-70mm f/4 S "]
                as [CFString: Any],
        ])
        #expect(blank.lens == "NIKKOR Z 24-70mm f/4 S")
        let named = PictureReader.facts([
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifLensModel: "XF35mmF1.4 R\n"] as [CFString: Any]
        ])
        #expect(named.lens == "XF35mmF1.4 R")
        let none = PictureReader.facts([
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifLensModel: ""] as [CFString: Any]
        ])
        #expect(none.lens == nil)
    }

    // The histogram and the warnings read the picture as it is drawn.
    @Test func theAnalysisCountsWhatIsBlownAndBlocked() throws {
        let image = try #require(
            TestPictures.image(width: 100, height: 50, color: .grey, blackColumns: 10, whiteColumns: 20))
        let analysis = try #require(PictureAnalysis.of(image, withMarks: true))
        #expect(abs(analysis.histogram.blownShare - 0.2) < 0.02)
        #expect(abs(analysis.histogram.blockedShare - 0.1) < 0.02)
        let marks = try #require(analysis.marks)
        #expect(marks.width == 100 && marks.height == 50)
        #expect(PictureAnalysis.of(image, withMarks: false)?.marks == nil)
    }

    // The sidecars the pane's listing pairs with a picture go with each step of its work, for its header and its saved
    // edits, from the slot showing it and from the files ahead; a picture whose sidecars changed is made again with
    // those of the listing read since.
    @Test func theListingsSidecarsGoWithEachStepOfAPicturesWork() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [String: [[String]?]]())
        let image = try #require(TestPictures.image(width: 8, height: 8, color: .green))
        let work: PictureLoader.Work = { job in
            seen.withLock { $0["\(job.path) \(job.step)", default: []].append(job.sidecars?.map(\.name)) }
            var made = job.kept
            switch job.step {
            case .first:
                let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: true)
                made.header = header
                made.headerTried = true
                made.longestSide = PictureLoader.longestSide(header, room: job.wants.room)
                if job.wants.embedded { made.embeddedTried = true }
            case .render:
                made.rendered = DecodedPicture(image: image, isHDR: false)
                made.renderTried = true
            case .whole:
                break
            }
            return PictureMade(made)
        }
        // The listing's own entries are made by its read; a test spells one as it is kept.
        func sidecar(_ name: String) throws -> DirectoryEntry {
            try JSONDecoder().decode(
                DirectoryEntry.self,
                from: Data(
                    #"{"path":"/\#(name)","name":"\#(name)","fileExtension":"xmp","kind":"file","isHidden":false,"isSymlink":false}"#
                        .utf8))
        }
        let xmp = try sidecar("shown.xmp")
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let pictures = ViewerPictures(loader: loader)
        pictures.listedSidecars = { path in
            switch path {
            case "/shown.dng": [xmp]
            case "/a.dng": []
            default: nil
            }
        }
        var settings = ViewerSettings()
        settings.rawFiles.show = .rawOnly
        pictures.settings = settings
        pictures.show("/shown.dng", modified: nil, fit: .opening, scale: 1)
        pictures.prepareAhead(["/a.dng", "/b.dng"], aheadCount: 2)
        #expect(await waitUntil { loader.workCount == 0 && pictures.main.drawn != nil })
        let asked = seen.withLock { $0 }
        #expect(asked["/shown.dng first"] == [["shown.xmp"]] && asked["/shown.dng render"] == [["shown.xmp"]])
        #expect(asked["/a.dng first"] == [[]] && asked["/b.dng first"] == [nil])
        // Its sidecars changed, as the folder read again found: made again with the listing read since.
        let whole = try sidecar("shown.dng.xmp")
        pictures.listedSidecars = { $0 == "/shown.dng" ? [whole] : nil }
        pictures.sidecarsChanged([DiskPath("/shown.dng")])
        pictures.main.readAgain()
        #expect(await waitUntil { seen.withLock { $0["/shown.dng first"]?.count == 2 } })
        #expect(seen.withLock { $0["/shown.dng first"]?.last } == .some(["shown.dng.xmp"]))
    }

    // A picture asked for again while its work waits, with other sidecars (another pane's listing, or none), has them
    // looked for beside it: which listing is current can't be told.
    @Test func aPictureAskedForWithOtherSidecarsHasThemLookedFor() async throws {
        let held = Gate()
        let seen = OSAllocatedUnfairLock(initialState: [String: [[String]?]]())
        let work: PictureLoader.Work = { job in
            seen.withLock { $0[job.path.string, default: []].append(job.sidecars?.map(\.name)) }
            if job.path.string.hasPrefix("/held") { held.wait() }
            var made = job.kept
            let header = PictureHeader(pixelSize: CGSize(width: 8, height: 8), isRaw: false)
            made.header = header
            made.headerTried = true
            made.embeddedTried = true
            made.renderTried = true
            made.longestSide = PictureLoader.longestSide(header, room: job.wants.room)
            return PictureMade(made)
        }
        let entry = try JSONDecoder().decode(
            DirectoryEntry.self,
            from: Data(
                #"{"path":"/x.xmp","name":"x.xmp","fileExtension":"xmp","kind":"file","isHidden":false,"isSymlink":false}"#
                    .utf8))
        let loader = PictureLoader(pressure: MemoryPressure(), work: work)
        let asked = wants(embedded: false, rendered: false)
        // As many held as are made at once: the next waits.
        for index in 0..<PictureLoader.concurrentWork { loader.load("/held\(index).jpg", wants: asked, ahead: true) }
        #expect(await waitUntil { seen.withLock { $0.count } == PictureLoader.concurrentWork })
        loader.load("/x.jpg", wants: asked, ahead: true, sidecars: [entry])
        loader.load("/x.jpg", wants: asked, ahead: true, sidecars: nil)
        loader.load("/y.jpg", wants: asked, ahead: true, sidecars: [entry])
        loader.load("/y.jpg", wants: asked, ahead: true, sidecars: [entry])
        for _ in 0..<PictureLoader.concurrentWork { held.open() }
        #expect(await waitUntil { loader.workCount == 0 && seen.withLock { $0["/y.jpg"] != nil } })
        #expect(seen.withLock { $0["/x.jpg"] } == [nil])
        #expect(seen.withLock { $0["/y.jpg"] } == [["x.xmp"]])
    }
}
