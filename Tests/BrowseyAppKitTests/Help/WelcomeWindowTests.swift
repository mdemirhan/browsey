// The window of the first launch, the guide on the web it points to, and when the app shows it
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct WelcomeWindowTests {
    // Browsey Help opens the guide on the web in the browser, and no window of the app's
    @Test func browseyHelpOpensTheGuideOnTheWeb() {
        let (pages, _) = PageWindowsTests.make()
        var opened: [URL] = []
        pages.openURL = { opened.append($0) }
        pages.openOnlineHelp()
        #expect(opened == [URL(string: "https://browsey.app/")!])
        #expect(pages.helpWindow == nil)
    }

    // Each Help topic has Open in the Guide, which opens that topic's page of the guide; the shortcuts page has it
    // beside Customize…
    @Test func eachHelpTopicOpensItsPageOfTheGuide() throws {
        let (pages, _) = PageWindowsTests.make()
        var opened: [URL] = []
        pages.openURL = { opened.append($0) }
        pages.openHelp(topic: .search)
        let help = try #require(pages.helpWindow)
        help.helpView.layoutSubtreeIfNeeded()
        func guideButton() -> SystemButton? {
            func find(_ view: NSView) -> SystemButton? {
                if let button = view as? SystemButton, button.accessibilityIdentifier() == "help.guide" {
                    return button
                }
                return view.subviews.lazy.compactMap(find).first
            }
            return find(help.helpView)
        }
        #expect(guideButton()?.title == "Open in the Guide")
        guideButton()?.perform()
        #expect(opened == [HelpSite.url(for: .search)])
        pages.openHelp(topic: .shortcuts)
        help.helpView.layoutSubtreeIfNeeded()
        guideButton()?.perform()
        #expect(opened.last == HelpSite.url(for: .shortcuts))
        help.close()
    }

    // 500 wide and not resizable, Esc closes it, and Return is Open the Guide; four things to try, each with the keys
    // its commands have
    @Test func showsFourThingsToTryWithTheirKeys() throws {
        let (pages, _) = PageWindowsTests.make()
        pages.openWelcome()
        let welcome = try #require(pages.welcomeWindow)
        let window = try #require(welcome.window)
        #expect(window.title == "Welcome to Browsey")
        #expect(window.contentRect(forFrameRect: window.frame).width == 500)
        #expect(!window.styleMask.contains(.resizable))
        #expect((window as? PageWindow)?.closesOnEscape == true)
        #expect(welcome.wasPresented)
        #expect(!window.isVisible)
        #expect(welcome.welcomeView.guideButton.keyEquivalent == "\r")
        #expect(welcome.welcomeView.guideButton.title == "Open the Guide")
        let items = welcome.welcomeView.items
        #expect(items.map(\.title) == ["Type to filter", "Two panes", "Cut and paste files", "Look inside"])
        #expect(
            items.map(\.detail) == [
                "Start typing in any folder to narrow it. ⌘F searches every folder inside it.",
                "⌘\\ splits a tab into two panes. ⌃⌥C copies the selected items to the other pane, and ⌃⌥M moves them.",
                "Cut files with ⌘X, then paste them with ⌘V to move them. ⌃⌘C and ⌃⌘X gather files from several folders first. Files paste between Browsey and Finder both ways.",
                "Space shows a file in the pane: photos, code, PDFs and more. ⇧⌘P finds any command by name.",
            ])
        // Every line fits: the window is as high as what it shows.
        welcome.welcomeView.layoutSubtreeIfNeeded()
        let bottom = welcome.welcomeView.subviews.map(\.frame.maxY).max() ?? 0
        #expect(bottom <= welcome.welcomeView.bounds.height)
        // Asked again while open, it is the same window.
        pages.openWelcome()
        #expect(pages.welcomeWindow === welcome)
        welcome.close()
        #expect(pages.welcomeWindow == nil)
    }

    // The keys it names are the ones chosen in Settings
    @Test func namesTheKeysChosenInSettings() throws {
        var preferences = AppPreferences.defaults()
        var bindings = ShortcutCommands.defaultBindings
        bindings[.copyToOtherPane] = ["F7"]
        preferences.shortcutOverrides = ShortcutCommands.overrides(for: bindings)
        let (pages, _) = PageWindowsTests.make(preferences)
        pages.openWelcome()
        let welcome = try #require(pages.welcomeWindow)
        #expect(welcome.welcomeView.items[1].detail.contains("F7 copies the selected items to the other pane"))
        welcome.close()
    }

    // Open the Guide opens the guide and closes the window; Close only closes it
    @Test func openTheGuideOpensItAndCloses() throws {
        let (pages, _) = PageWindowsTests.make()
        var opened: [URL] = []
        pages.openURL = { opened.append($0) }
        pages.openWelcome()
        try #require(pages.welcomeWindow).welcomeView.guideButton.perform()
        #expect(opened == [HelpSite.url])
        #expect(pages.welcomeWindow == nil)

        pages.openWelcome()
        try #require(pages.welcomeWindow).welcomeView.closeButton.perform()
        #expect(opened.count == 1)
        #expect(pages.welcomeWindow == nil)
    }

    // It comes at the first launch only, before the first window has set up the favorites, and never in a run a
    // script drives, which starts from nothing every time
    @Test func comesAtTheFirstLaunchOnly() {
        var preferences = AppPreferences.defaults()
        #expect(!preferences.favoritesInitialized)
        #expect(AppDelegate.showsWelcome(preferences: preferences, arguments: []))
        #expect(!AppDelegate.showsWelcome(preferences: preferences, arguments: ["--automation", "scene.json"]))
        #expect(!AppDelegate.showsWelcome(preferences: preferences, arguments: ["--snapshot", "window.png"]))
        preferences.favoritesInitialized = true
        #expect(!AppDelegate.showsWelcome(preferences: preferences, arguments: []))
    }

    // The note after an update comes when a new minor or major version starts, and not for a patch, at the first
    // launch, which has the Welcome, nor in a run a script drives
    @Test func theUpdateNoteComesAfterAnUpdateOnly() {
        var preferences = AppPreferences.defaults()
        preferences.favoritesInitialized = true
        preferences.lastRunVersion = "3.0.0"
        func note(_ running: String?, _ arguments: [String] = [], firstLaunch: Bool = false) -> String? {
            AppDelegate.updateNote(
                preferences: preferences, arguments: arguments, running: running, firstLaunch: firstLaunch)
        }
        #expect(note("3.1.0") == "3.1.0")
        #expect(note("3.0.0") == nil)
        #expect(note("3.0.1") == nil)
        #expect(note(nil) == nil)
        #expect(note("3.1.0", firstLaunch: true) == nil)
        #expect(note("3.1.0", ["--automation", "scene.json"]) == nil)
        #expect(note("3.1.0", ["--snapshot", "window.png"]) == nil)
        #expect(AppDelegate.runningRelease(info: [BuildInfo.versionKey: "3.1.0+dev.2"]) == "3.1.0")
        #expect(AppDelegate.runningRelease(info: nil) == nil)
    }

    // The note says the version it was updated to; See What’s New (Return) opens that release's notes on the guide's
    // What's New, and Close (Esc) opens nothing
    @Test func theUpdateNoteOpensTheReleasesNotes() {
        let alert = PageWindows.updateNoteAlert("3.1.0")
        #expect(alert.messageText == "Browsey was updated to 3.1.0")
        #expect(alert.buttons.map(\.title) == ["See What’s New", "Close"])
        #expect(alert.buttons[0].keyEquivalent == "\r")
        #expect(alert.buttons[1].keyEquivalent == "\u{1b}")

        let (pages, _) = PageWindowsTests.make()
        var opened: [URL] = []
        pages.openURL = { opened.append($0) }
        pages.updateNoteAnswered(.alertSecondButtonReturn, version: "3.1.0")
        #expect(opened.isEmpty)
        pages.updateNoteAnswered(.alertFirstButtonReturn, version: "3.1.0")
        #expect(opened == [URL(string: "https://browsey.app/whats-new.html#v3.1.0")!])
    }
}
