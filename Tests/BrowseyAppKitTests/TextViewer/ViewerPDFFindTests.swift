import AppKit
// A search of a PDF's text that its view leaves behind: it stops when the view goes
import PDFKit
import Testing

@testable import BrowseyAppKit

@MainActor
struct ViewerPDFFindTests {
    /// A PDF of `pages` pages, each with a line of text to find.
    private func document(pages: Int) throws -> PDFDocument {
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        text.string = String(repeating: "A line with a word to look for in it.\n", count: 40)
        let page = text.dataWithPDF(inside: text.bounds)
        let one = try #require(PDFDocument(data: page)?.page(at: 0))
        let document = PDFDocument()
        for index in 0..<pages { document.insert(try #require(one.copy() as? PDFPage), at: index) }
        return document
    }

    // A view put away in the middle of a search takes the search with it: the document doesn't go on looking through
    // its pages for no one.
    @Test func aSearchStopsWhenItsViewGoes() throws {
        let document = try document(pages: 400)
        weak var gone: ViewerPDFView?
        autoreleasepool {
            let view = ViewerPDFView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
            view.document = document
            view.find("look")
            #expect(document.isFinding)
            gone = view
        }

        #expect(gone == nil)
        #expect(!document.isFinding)
    }
}
