// The Viewer's player: mute carried from one file to the next
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct ViewerMediaViewTests {
    // Muted with the player's controls, the next file starts muted, past a file that doesn't play between them;
    // sound turned back on carries over the same way. A new Viewer starts with sound.
    @Test func muteCarriesToTheNextFile() {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let first = folder.appendingPathComponent("clip 1.mov")
        let second = folder.appendingPathComponent("clip 2.mov")
        let view = ViewerMediaView()
        view.show(first)
        #expect(view.player?.isMuted == false)
        view.player?.isMuted = true
        view.show(second)
        #expect(view.player?.isMuted == true)
        view.show(nil)
        view.show(first)
        #expect(view.player?.isMuted == true)
        view.player?.isMuted = false
        view.show(second)
        #expect(view.player?.isMuted == false)
        let another = ViewerMediaView()
        another.show(first)
        #expect(another.player?.isMuted == false)
    }

    // The pane keeps its viewer for its next Viewer view: putting it away unmutes, so the next one opens with sound.
    @Test func leavingTheViewerForgetsMute() {
        let viewer = TextViewerController(settings: TextViewerSettings(), opensForEditing: false)
        _ = viewer.view
        let clip = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("clip.mov")
        viewer.mediaView.show(clip)
        viewer.mediaView.player?.isMuted = true
        viewer.putAway()
        #expect(viewer.mediaView.player == nil)
        viewer.mediaView.show(clip)
        #expect(viewer.mediaView.player?.isMuted == false)
    }
}
