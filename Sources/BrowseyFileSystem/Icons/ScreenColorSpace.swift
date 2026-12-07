import CoreGraphics
import Foundation

/// The colour space of the screen a preview is drawn on, which its picture is made in (`PicturePreviewRenderer`), so
/// Core Animation draws it without converting it on the main thread. Each pane asks with its own window's screen's, and
/// the store keeps a picture with the space it was made in: two windows on screens of other spaces each get pictures
/// made for theirs. Two are the same when CoreGraphics takes them as one.
public struct ScreenColorSpace: @unchecked Sendable, Equatable {
    /// CoreGraphics' colour spaces are immutable, so one is handed between threads as it is.
    public let space: CGColorSpace

    public init(_ space: CGColorSpace) {
        self.space = space
    }

    /// sRGB: the space of a picture asked for by no screen.
    public static let sRGB = ScreenColorSpace(CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())

    public static func == (left: ScreenColorSpace, right: ScreenColorSpace) -> Bool {
        CFEqual(left.space, right.space)
    }
}
