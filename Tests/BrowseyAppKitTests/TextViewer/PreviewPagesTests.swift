import Foundation
import Testing

@testable import BrowseyAppKit

/// The addresses of HTML's and SVG's Preview, and where a link clicked in it leads.
struct PreviewPagesTests {
    @Test func anAddressNamesItsFileAndRelativeOnesResolveBesideIt() throws {
        let path = "/Users/me/My Site/Ünïcode #1/index.html"
        let address = PreviewPages.address(of: path, page: false)
        #expect(address.scheme == PreviewPages.scheme)
        #expect(PreviewPages.path(of: address) == path)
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
    }

    @Test func aLinkLeadsToAFileTheWebOrNowhere() throws {
        let shown = "/Users/me/site/index.html"
        let base = PreviewPages.address(of: shown, page: false)
        func target(_ link: String) -> MarkdownLink? {
            URL(string: link, relativeTo: base).flatMap { ViewerWebPreview.target(of: $0.absoluteURL, shown: shown) }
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
    }

    @Test func whatAPageNamesIsReadFromTheDiskWithinALimit() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "preview-pages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "p { color: red }".write(to: folder.appending(path: "site.css"), atomically: true, encoding: .utf8)
        let read = try #require(PreviewPages.read(folder.appending(path: "site.css").path))
        #expect(String(decoding: read.0, as: UTF8.self) == "p { color: red }")
        #expect(read.1 == "text/css")
        // A folder, and what isn't there, aren't read.
        #expect(PreviewPages.read(folder.path) == nil)
        #expect(PreviewPages.read(folder.appending(path: "gone.png").path) == nil)
    }
}
