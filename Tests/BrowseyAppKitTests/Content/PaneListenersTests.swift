// A pane's listeners: one an owner, none taking another's place, an owner gone heard no more
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct PaneListenersTests {
    @Test func eachOwnerIsToldAndListensInItsOwnPlace() {
        let listeners = PaneListeners()
        let info = NSObject()
        let other = NSObject()
        var heard: [String] = []
        listeners.set({ heard.append("info") }, for: info)
        listeners.set({ heard.append("other") }, for: other)
        // Listening again takes the place of the owner's own, not of the other's.
        listeners.set({ heard.append("info again") }, for: info)
        listeners.tell()
        #expect(heard.sorted() == ["info again", "other"])
    }

    // A listener that listens again as it is told, as one that sets up its own on hearing could: no listener is told
    // twice, and the new one is heard the next time.
    @Test func aListenerCanListenAgainAsItIsTold() {
        let listeners = PaneListeners()
        let owner = NSObject()
        var heard: [String] = []
        listeners.set(
            {
                heard.append("first")
                listeners.set({ heard.append("again") }, for: owner)
            }, for: owner)
        listeners.tell()
        listeners.tell()
        #expect(heard == ["first", "again"])
    }

    @Test func anOwnerGoneIsHeardNoMore() {
        let listeners = PaneListeners()
        var heard = 0
        var owner: NSObject? = NSObject()
        listeners.set({ heard += 1 }, for: owner!)
        listeners.tell()
        owner = nil
        listeners.tell()
        #expect(heard == 1)
    }
}
