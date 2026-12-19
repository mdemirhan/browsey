import Foundation
import Testing

@testable import BrowseyFoundation

@Suite struct ViewerSettingsTests {
    private func node(_ json: String) throws -> JSONNode {
        try JSONNode.parse(Data(json.utf8))
    }

    @Test func savedSettingsAreReadBackAndWhatIsntUnderstoodTakesItsDefault() throws {
        let read = ViewerSettings.sanitize(
            try node(
                """
                {"appearance": "dark", "lightTheme": "sand", "darkTheme": "nope", "fontSize": 99, "wrapLines": false}
                """))
        #expect(read.viewerAppearance == .dark)
        #expect(read.lightTheme == "sand")
        #expect(read.darkTheme == ViewerTheme.defaultDarkID)
        #expect(read.fontSize == 13)
        #expect(!read.wrapLines)
        #expect(read.lineNumbers)
        #expect(!read.opensForEditing)
        #expect(ViewerSettings.sanitize(try node(#"{"opensForEditing": true}"#)).opensForEditing)
        #expect(read.opensPreview)
        #expect(!ViewerSettings.sanitize(try node(#"{"opensPreview": false}"#)).opensPreview)
        #expect(ViewerSettings.sanitize(try node(#"{"opensPreview": "no"}"#)).opensPreview)
        #expect(ViewerSettings.sanitize(nil) == .defaults)
    }

    @Test func theThemeFollowsTheAppOnlyWhenAskedTo() {
        var settings = ViewerSettings.defaults
        #expect(settings.theme(appAppearance: .light).id == "paper")
        #expect(settings.theme(appAppearance: .dark).id == "graphite")
        settings.viewerAppearance = .dark
        settings.darkTheme = "midnight"
        #expect(settings.theme(appAppearance: .light).id == "midnight")
        settings.viewerAppearance = .light
        #expect(settings.theme(appAppearance: .dark).id == "paper")
    }

    @Test func everyThemeColorsEveryKind() {
        for theme in ViewerTheme.light + ViewerTheme.dark {
            for kind in SyntaxKind.allCases where kind != .plain {
                #expect(theme.color(for: kind) != theme.text || kind == .strong, "\(theme.id) \(kind)")
            }
        }
    }

    // A Viewer view saved following the other pane, or on its own, reads back as saved. One with no file said nothing
    // was selected, and reads back so.
    @Test func aSavedViewerIsReadBackOrDropped() throws {
        let following = ViewerPreference.sanitize(
            try node(#"{"mode": "following", "path": "/a/b.md", "editing": true, "before": "icons"}"#))
        #expect(following == ViewerPreference(follows: true, path: "/a/b.md", editing: true, before: .icons))
        #expect(following?.follows == true)
        let own = ViewerPreference.sanitize(try node(#"{"mode": "inPlace", "path": "/a/b.md", "preview": false}"#))
        #expect(own == ViewerPreference(path: "/a/b.md", preview: false))
        #expect(own?.follows == false)
        #expect(
            ViewerPreference.sanitize(try node(#"{"mode": "following", "path": null, "before": "list"}"#))
                == ViewerPreference(follows: true, path: nil, before: .list))
        #expect(ViewerPreference.sanitize(try node(#"{"mode": "inPlace"}"#)) == ViewerPreference(path: nil))
        // A path that isn't one, or a mode not known, is no viewer.
        #expect(ViewerPreference.sanitize(try node(#"{"mode": "inPlace", "path": "relative"}"#)) == nil)
        #expect(ViewerPreference.sanitize(try node(#"{"mode": "inPlace", "path": 3}"#)) == nil)
        #expect(ViewerPreference.sanitize(try node(#"{"mode": "sideways", "path": "/a"}"#)) == nil)
    }

    // A file whose top-level folder's name starts with an accent alone is kept: its path starts with a slash, though
    // text reads the slash and the accent as one character.
    @Test func aSavedViewerOnANameStartingWithAnAccentIsKept() throws {
        let read = ViewerPreference.sanitize(try node(#"{"mode": "inPlace", "path": "/\u0301x/b.md"}"#))
        #expect(read == ViewerPreference(path: DiskPath("/\u{301}x/b.md")))
    }
}

/// A tab saved with a viewer reads back with it, one saying nothing is selected too; one saved before the viewer reads
/// as none.
@Suite struct ViewerInSavedTabsTests {
    @Test func aSavedTabsViewersAreReadBack() throws {
        let json = """
            [{"path": "/Users/me", "viewMode": "list", "viewer": {"mode": "inPlace", "path": "/Users/me/a.txt"},
              "secondPane": {"path": "/Users/me", "viewMode": "list",
                             "viewer": {"mode": "following", "path": "/Users/me/b.txt", "editing": true}}},
             {"path": "/Users/me", "viewMode": "list", "viewer": {"mode": "following"}}]
            """
        let tabs = PreferencesSanitizer.openTabs(
            try JSONNode.parse(Data(json.utf8)), includeHidden: false, foldersFirst: true, favoritesExpanded: true,
            locationsExpanded: true)
        try #require(tabs.count == 2)
        #expect(tabs[0].viewer == ViewerPreference(path: "/Users/me/a.txt"))
        #expect(tabs[0].secondPane?.viewer == ViewerPreference(follows: true, path: "/Users/me/b.txt", editing: true))
        // With no file it was saying nothing is selected, and reads back so; with no second pane, on its own.
        #expect(tabs[1].viewer == ViewerPreference(path: nil))
        #expect(tabs[0].activePaneAlone.viewer == tabs[0].viewer)
        // Alone, the second pane's Viewer view has no other pane to follow.
        var second = tabs[0]
        second.activePane = 1
        #expect(second.activePaneAlone.viewer == ViewerPreference(path: "/Users/me/b.txt", editing: true))
    }
}
