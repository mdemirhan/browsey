// The Viewer's filmstrip's look: read part by part, its size held to its range, its captions set by their commands
import Foundation
import Testing

@testable import BrowseyFoundation

struct FilmstripLookTests {
    // A place of 64 points with no captions at first; a size out of its range, 48 to 128, is held to it, in whole points.
    @Test func startsAsTheStripWasAndHoldsItsSize() {
        #expect(FilmstripLook.first == FilmstripLook(size: 64, caption: .none))
        #expect(FilmstripLook(size: 20).size == 48)
        #expect(FilmstripLook(size: 400).size == 128)
        #expect(FilmstripLook(size: 160).size == 128)
        #expect(AppPreferenceLimits.clampFilmstripSize(96.4) == 96)
        #expect(FilmstripLook(size: 96, caption: .oneLine).summary == "96 pt, names on one line")
        #expect(FilmstripLook(caption: .twoLines).summary == "64 pt, names on two lines")
        #expect(FilmstripLook.first.summary == "64 pt, no names")
    }

    // Each part read on its own: one the file doesn't have, or doesn't know, is the fallback's.
    @Test func isReadPartByPart() throws {
        func read(_ text: String) throws -> FilmstripLook {
            try JSONDecoder().decode(FilmstripLook.self, from: Data(text.utf8))
        }
        #expect(try read(#"{"size": 112, "caption": "twoLines"}"#) == FilmstripLook(size: 112, caption: .twoLines))
        // Below, the one line of the first build to have names, is one line.
        #expect(try read(#"{"caption": "under"}"#) == FilmstripLook(caption: .oneLine))
        // On Top, offered for a day, is no more: the captions as they first are.
        #expect(try read(#"{"size": 112, "caption": "over"}"#) == FilmstripLook(size: 112))
        #expect(try read(#"{"size": 1000}"#) == FilmstripLook(size: 128))
        // A strip of 160 points, kept before the strip stopped at 128, is 128.
        #expect(try read(#"{"size": 160}"#) == FilmstripLook(size: 128))
        #expect(try read(#"{"caption": "sideways"}"#) == .first)
        let fallback = FilmstripLook(size: 80, caption: .oneLine)
        #expect(
            FilmstripLook.sanitize(.object(["size": .number(120)]), fallback)
                == FilmstripLook(size: 120, caption: .oneLine))
        #expect(FilmstripLook.sanitize(.string("big"), fallback) == fallback)
        #expect(FilmstripLook.sanitize(nil, fallback) == fallback)
    }

    // Its captions' commands set them; any other leaves them.
    @Test func itsCommandsSetItsCaptions() {
        var look = FilmstripLook.first
        FilmstripLook.apply(.filmstripCaptionsOneLine, to: &look)
        #expect(look.caption == .oneLine)
        FilmstripLook.apply(.previewCaptionsOver, to: &look)
        #expect(look.caption == .oneLine)
        FilmstripLook.apply(.filmstripCaptionNone, to: &look)
        #expect(look == .first)
    }

    // The Viewer view's options head its own captions by what they are under, then list the filmstrip's; a preview
    // view's have Captions and no filmstrip. View ▸ Captions' heading names whose they are.
    @Test func theViewersOptionsListTheFilmstripsCaptions() {
        let viewer = PreviewOptionGroup.all(viewer: true).map(\.heading)
        #expect(viewer == ["Several Shown", nil, "Filmstrip", "Background", "Sidecar Files"])
        let preview = PreviewOptionGroup.all(viewer: false).map(\.heading)
        #expect(preview == ["Captions", nil, "Background", "Sidecar Files"])
        #expect(PreviewOptionGroup.captionsHeading(for: .viewer) == "Several Shown")
        #expect(PreviewOptionGroup.captionsHeading(for: .previewRows) == "Preview Rows")
        #expect(PreviewOptionGroup.captionsHeading(for: .icons) == "Preview Grid")
    }
}
