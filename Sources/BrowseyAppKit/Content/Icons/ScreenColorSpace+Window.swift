import AppKit
import BrowseyFileSystem

extension ScreenColorSpace {
    /// The colour space of the screen `window` is on, which its previews are made in; sRGB for a window on no screen
    /// yet, or none.
    @MainActor
    static func of(_ window: NSWindow?) -> ScreenColorSpace {
        window?.screen?.colorSpace?.cgColorSpace.map(ScreenColorSpace.init) ?? .sRGB
    }
}
