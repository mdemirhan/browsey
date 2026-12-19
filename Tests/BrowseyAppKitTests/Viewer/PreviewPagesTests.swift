import BrowseyFoundation
import Foundation
import Testing
import WebKit

@testable import BrowseyAppKit

/// The addresses of HTML's and SVG's Preview, and where a link clicked in it leads.
struct PreviewPagesTests {
    @Test func anAddressNamesItsFileAndRelativeOnesResolveBesideIt() throws {
        let path = "/Users/me/My Site/Ünïcode #1/index.html"
        let address = PreviewPages.address(of: DiskPath(path), page: false)
        #expect(address.scheme == PreviewPages.scheme)
        #expect(PreviewPages.path(of: address) == DiskPath(path))
        // A style sheet or a picture named relative to the page is the file beside it, or above it.
        let sheet = try #require(URL(string: "css/site.css", relativeTo: address)?.absoluteURL)
        #expect(PreviewPages.path(of: sheet) == "/Users/me/My Site/Ünïcode #1/css/site.css")
        let up = try #require(URL(string: "../logo.svg", relativeTo: address)?.absoluteURL)
        #expect(PreviewPages.path(of: up) == "/Users/me/My Site/logo.svg")
        // The app's page around a drawing asks for the drawing itself by its name.
        let page = PreviewPages.address(of: "/d/a b.svg", page: true)
        #expect(page.query == "page")
        #expect(PreviewPages.path(of: page) == "/d/a b.svg")
        #expect(PreviewPages.drawingPage(for: "/d/a b.svg", background: "rgb(1, 2, 3)").contains("src=\"a%20b.svg\""))
        #expect(PreviewPages.path(of: URL(string: "https://example.com/a")!) == nil)
        // A web address without its scheme (`//host/path`) isn't a file on this disk.
        let web = try #require(URL(string: "//cdn.example.com/etc/hosts", relativeTo: address)?.absoluteURL)
        #expect(PreviewPages.path(of: web) == nil)
    }

    // A drawing whose name HTML would read as another (`&amp;`, `&copy;` and `&copy` without its `;`) is asked for by
    // its own name.
    @Test func aDrawingIsAskedForByItsNameWhateverItHolds() throws {
        for name in ["a&amp;b.svg", "a&copy;.svg", "a&copy.svg", "R&D.svg"] {
            let path = "/d/\(name)"
            let page = PreviewPages.drawingPage(for: DiskPath(path), background: "rgb(1, 2, 3)")
            let src = try #require(page.firstMatch(of: #/src="([^"]*)"/#)?.output.1)
            #expect(!src.contains("&"))
            let asked = try #require(
                URL(string: String(src), relativeTo: PreviewPages.address(of: DiskPath(path), page: true))?.absoluteURL)
            #expect(PreviewPages.path(of: asked) == DiskPath(path))
        }
    }

    @Test func aLinkLeadsToAFileTheWebOrNowhere() throws {
        let shown = "/Users/me/site/index.html"
        let base = PreviewPages.address(of: DiskPath(shown), page: false)
        func target(_ link: String) -> MarkdownLink? {
            URL(string: link, relativeTo: base).flatMap {
                ViewerWebPreview.target(of: $0.absoluteURL, shown: DiskPath(shown))
            }
        }
        #expect(target("other.html") == .disk(path: "/Users/me/site/other.html", heading: nil))
        #expect(target("notes/guide.md#install") == .disk(path: "/Users/me/site/notes/guide.md", heading: "install"))
        // The page itself, at a place in it or not, is the web view's own to go to.
        #expect(target("#tides") == nil)
        #expect(target("index.html") == nil)
        #expect(target("https://example.com/") == .other(URL(string: "https://example.com/")!))
        #expect(target("mailto:a@example.com") == .other(URL(string: "mailto:a@example.com")!))
        #expect(target("file:///tmp/x.txt") == .disk(path: "/tmp/x.txt", heading: nil))
        #expect(target("javascript:alert(1)") == nil)
        #expect(target("data:text/plain,hi") == nil)
        // `//host/path`, as saved web pages link, is the web page, not a path on this disk.
        #expect(
            target("//en.wikipedia.org/wiki/Swift#History")
                == .other(URL(string: "https://en.wikipedia.org/wiki/Swift#History")!))
    }

    // A read stops as the task it runs for is cancelled, another file shown, rather than running to its end.
    @Test func aReadStopsWhenItsTaskIsCancelled() async throws {
        let started = ReadCancel()
        let task = Task {
            await ViewerRichPreview.read { isCancelled -> Int? in
                started.cancel()
                let deadline = Date().addingTimeInterval(10)
                while !isCancelled() {
                    if Date() > deadline { return 0 }
                }
                return nil
            }
        }
        while !started.isCancelled { try await Task.sleep(for: .milliseconds(5)) }
        let begun = Date()
        task.cancel()
        #expect(await task.value == nil)
        #expect(Date().timeIntervalSince(begun) < 5)
    }

    @Test func whatAPageNamesIsReadFromTheDiskWithinALimit() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "preview-pages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "p { color: red }".write(to: folder.appending(path: "site.css"), atomically: true, encoding: .utf8)
        let read = try #require(PreviewPages.read(DiskPath(folder.appending(path: "site.css").path)))
        #expect(String(decoding: read.0, as: UTF8.self) == "p { color: red }")
        #expect(read.1 == "text/css")
        // A folder, and what isn't there, aren't read.
        #expect(PreviewPages.read(DiskPath(folder.path)) == nil)
        #expect(PreviewPages.read(DiskPath(folder.appending(path: "gone.png").path)) == nil)
    }

    // A page's files are read in the Viewer's own lane, as the page itself is: a page of many files on a share that
    // stopped answering holds that share's few places, never those of the folders' listings, saves and renames.
    @MainActor
    @Test func aPagesFilesAreReadInTheViewersLane() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "preview-lane-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sheet = DiskPath(folder.appending(path: "site.css").path)
        try "p { color: red }".write(toFile: sheet.string, atomically: true, encoding: .utf8)
        // A share of this test's own, every place of it held: no other test reads by it.
        let share = DiskPath("/Volumes/preview-lane-\(UUID().uuidString)")
        let gate = DispatchSemaphore(value: 0)
        let begun = Begun()
        let held = (0..<BlockingWork.viewerLimitPerDisk).map { _ in
            Task {
                await BlockingWork.runForViewerUnlessCancelled(on: share) {
                    begun.add()
                    gate.wait()
                }
            }
        }
        #expect(await waitUntil { begun.count == BlockingWork.viewerLimitPerDisk })
        let pages = PreviewPages()
        pages.shareOf = { _ in share }
        let load = FakeSchemeTask(PreviewPages.address(of: sheet, page: false))
        pages.webView(WKWebView(), start: load)
        #expect(await waitUntil { BlockingWork.viewerWaiting(on: share) == 1 })
        #expect(!load.finished)
        for _ in held { gate.signal() }
        for task in held { _ = await task.value }
        #expect(await waitUntil { load.finished })
        #expect(String(decoding: load.data, as: UTF8.self) == "p { color: red }")
    }
}

/// How many pieces of work began, told from off the main thread.
private final class Begun: @unchecked Sendable {
    private let lock = NSLock()
    private var begun = 0

    func add() { lock.withLock { begun += 1 } }
    var count: Int { lock.withLock { begun } }
}

/// A load the web view asks the page for, and what it was answered.
@MainActor
private final class FakeSchemeTask: NSObject, @MainActor WKURLSchemeTask {
    let request: URLRequest
    private(set) var data = Data()
    private(set) var finished = false

    init(_ url: URL) {
        request = URLRequest(url: url)
    }

    func didReceive(_ response: URLResponse) {}
    func didReceive(_ data: Data) { self.data.append(data) }
    func didFinish() { finished = true }
    func didFailWithError(_ error: any Error) { finished = true }
}
