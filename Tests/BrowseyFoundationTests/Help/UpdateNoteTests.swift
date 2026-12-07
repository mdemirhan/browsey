// The note after an update: which launch shows it, the version it names and the notes it opens
import Foundation
import Testing

@testable import BrowseyFoundation

struct UpdateNoteTests {
    // A version's numbers are its release: a build made after a release is that release, and text that isn't three
    // numbers is no version
    @Test func readsTheReleaseOfAVersion() {
        #expect(UpdateNote.release(of: "3.1.0") == "3.1.0")
        #expect(UpdateNote.release(of: "3.0.0+dev.7") == "3.0.0")
        #expect(UpdateNote.release(of: "4.0.0-beta.1") == "4.0.0")
        #expect(UpdateNote.release(of: "3.01.0") == "3.1.0")
        #expect(UpdateNote.release(of: "3.1") == nil)
        #expect(UpdateNote.release(of: "3.1.0.2") == nil)
        #expect(UpdateNote.release(of: "3..0") == nil)
        #expect(UpdateNote.release(of: "3.x.0") == nil)
        #expect(UpdateNote.release(of: "") == nil)
    }

    // A new minor or major version names itself once; a patch, the same version, an older one and the first launch,
    // which has the Welcome, show nothing
    @Test func comesOnceForANewMinorOrMajorVersion() {
        #expect(UpdateNote.version(running: "3.1.0", lastRun: "3.0.0", firstLaunch: false) == "3.1.0")
        #expect(UpdateNote.version(running: "3.10.0", lastRun: "3.9.4", firstLaunch: false) == "3.10.0")
        #expect(UpdateNote.version(running: "4.0.0", lastRun: "3.12.4", firstLaunch: false) == "4.0.0")
        #expect(UpdateNote.version(running: "3.1.0", lastRun: "3.1.0", firstLaunch: false) == nil)
        #expect(UpdateNote.version(running: "3.0.0", lastRun: "3.1.0", firstLaunch: false) == nil)
        #expect(UpdateNote.version(running: "3.1.0", lastRun: nil, firstLaunch: true) == nil)
        #expect(UpdateNote.version(running: "3.1.0", lastRun: "3.0.0", firstLaunch: true) == nil)
    }

    // A patch says nothing, and one reached straight from an older minor version says what is new since it
    @Test func aPatchSaysNothingUnlessItSkipsAMinorVersion() {
        #expect(UpdateNote.version(running: "3.1.1", lastRun: "3.1.0", firstLaunch: false) == nil)
        #expect(UpdateNote.version(running: "3.1.4", lastRun: "3.1.2", firstLaunch: false) == nil)
        #expect(UpdateNote.version(running: "3.1.2", lastRun: "3.0.0", firstLaunch: false) == "3.1.2")
        #expect(UpdateNote.version(running: "4.0.1", lastRun: "3.9.0", firstLaunch: false) == "4.0.1")
    }

    // A launch after one that noted no version is after 3.0.0, which came before the note, as is one after a version
    // that can't be read; a build made after a release is that release
    @Test func aLaunchAfterOneThatNotedNoVersionIsAfter300() {
        #expect(UpdateNote.version(running: "3.1.0", lastRun: nil, firstLaunch: false) == "3.1.0")
        #expect(UpdateNote.version(running: "3.0.1", lastRun: nil, firstLaunch: false) == nil)
        #expect(UpdateNote.version(running: "3.1.0", lastRun: "unknown", firstLaunch: false) == "3.1.0")
        #expect(UpdateNote.version(running: "unknown", lastRun: "3.0.0", firstLaunch: false) == nil)
        #expect(UpdateNote.version(running: "3.1.0+dev.4", lastRun: "3.1.0", firstLaunch: false) == nil)
    }

    // The notes are the release's on the guide's What's New, whose heading has the id "v" and the version
    @Test func opensTheReleaseOnWhatsNew() {
        #expect(
            UpdateNote.whatsNewURL(for: "3.1.0").absoluteString == "https://browsey.app/whats-new.html#v3.1.0")
        #expect(UpdateNote.title("3.1.0") == "Browsey was updated to 3.1.0")
    }
}
