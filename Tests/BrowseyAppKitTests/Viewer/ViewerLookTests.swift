// The Viewer's theme follows the app's look
import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct ViewerLookTests {
    // The app's look changed while the viewer is out of its window (the pane showing its folder): its view keeps the
    // look it had until it is back, so the text it edits is drawn in the new theme once it is.
    @Test func aThemeChangedWhileTheViewerIsPutAwayShowsOnceItIsBack() {
        let viewer = ViewerController(settings: ViewerSettings(), opensForEditing: false)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView?.addSubview(viewer.view)
        let light = NSColor(viewer.settings.theme(appAppearance: .light).background)
        let dark = NSColor(viewer.settings.theme(appAppearance: .dark).background)
        #expect(viewer.textView.backgroundColor == light)
        viewer.view.removeFromSuperview()
        window.appearance = NSAppearance(named: .darkAqua)
        viewer.applyLook()  // as the theme's change tells it, out of its window
        window.contentView?.addSubview(viewer.view)
        #expect(viewer.textView.backgroundColor == dark)
        #expect(viewer.currentTheme.appearance == .dark)
    }
}
