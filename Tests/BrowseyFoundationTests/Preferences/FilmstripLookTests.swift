// The Viewer's filmstrip's look: read part by part, its size held to its range, its captions set by their commands
import Foundation
import Testing

@testable import BrowseyFoundation

struct FilmstripLookTests {
    // A place of 64 points with no captions at first; a size out of its range is held to it, in whole points.
    @Test func startsAsTheStripWasAndHoldsItsSize() {
        #expect(FilmstripLook.first == FilmstripLook(size: 64, caption: .none))
        #expect(FilmstripLook(size: 20).size == 48)
        #expect(FilmstripLook(size: 400).size == 160)
        #expect(AppPreferenceLimits.clampFilmstripSize(96.4) == 96)
        #expect(FilmstripLook(size: 96, caption: .under).summary == "96 pt, names below")
        #expect(FilmstripLook.first.summary == "64 pt, no names")
    }

    // Each part read on its own: one the file doesn't have, or doesn't know, is the fallback's.
    @Test func isReadPartByPart() throws {
        func read(_ text: String) throws -> FilmstripLook {
            try JSONDecoder().decode(FilmstripLook.self, from: Data(text.utf8))
        }
        #expect(try read(#"{"size": 112, "caption": "over"}"#) == FilmstripLook(size: 112, caption: .over))
        #expect(try read(#"{"size": 1000}"#) == FilmstripLook(size: 160))
        #expect(try read(#"{"caption": "sideways"}"#) == .first)
        let fallback = FilmstripLook(size: 80, caption: .under)
        #expect(
            FilmstripLook.sanitize(.object(["size": .number(120)]), fallback)
                == FilmstripLook(size: 120, caption: .under))
        #expect(FilmstripLook.sanitize(.string("big"), fallback) == fallback)
        #expect(FilmstripLook.sanitize(nil, fallback) == fallback)
    }

    // Its captions' commands set them; any other leaves them.
    @Test func itsCommandsSetItsCaptions() {
        var look = FilmstripLook.first
        FilmstripLook.apply(.filmstripCaptionsUnder, to: &look)
        #expect(look.caption == .under)
        FilmstripLook.apply(.previewCaptionsOver, to: &look)
        #expect(look.caption == .under)
        FilmstripLook.apply(.filmstripCaptionsOver, to: &look)
        #expect(look == FilmstripLook(caption: .over))
    }

    // The Viewer view's options list the filmstrip's captions after its own; a preview view's don't.
    @Test func theViewersOptionsListTheFilmstripsCaptions() {
        let viewer = PreviewOptionGroup.all(viewer: true).map(\.heading)
        #expect(viewer == ["Captions", nil, "Filmstrip Captions", "Background", "Sidecar Files"])
        #expect(!PreviewOptionGroup.all(viewer: false).contains { $0.heading == "Filmstrip Captions" })
    }
}
