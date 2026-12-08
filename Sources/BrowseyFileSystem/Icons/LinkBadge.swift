import AppKit
import BrowseyFoundation

/// The chain a symbolic link's icon has in place of the arrow an alias has, so the two are told apart at a glance: its
/// original's icon, with a light disc holding a chain at the bottom left, where Finder puts the arrow.
public enum LinkBadge {
    /// `base` with the chain on it, drawn at whatever size it is asked for, so each size of `base` is drawn from its own
    /// picture. The chain is the same on a base of any size: everything in it is in proportion to the icon drawn.
    public static func badged(_ base: NSImage) -> NSImage {
        let image = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            drawBadge(in: rect)
            return true
        }
        image.accessibilityDescription = base.accessibilityDescription
        return image
    }

    /// The disc's place in an icon of `rect` drawn `pixels` wide: the arrow's place on an alias, as macOS draws it,
    /// shadow included. It is a little over a third of an icon drawn 64 pixels wide or less (a list's), and a little
    /// over a quarter of a larger one, as macOS's arrow is (measured against its own icons, 2026-12-08).
    static func discRect(in rect: NSRect, pixels: CGFloat) -> NSRect {
        let side = rect.width * (pixels <= 64 ? 0.36 : 0.27)
        return NSRect(x: rect.minX, y: rect.minY, width: side, height: side)
    }

    /// Whether a link's original folder is drawn as Quick Look draws it, in its tag's color: only one on the startup
    /// disk outside the home folder's Desktop, Documents, Downloads and Library. Quick Look looks inside a folder, which
    /// in those makes macOS ask for permission, and on another disk or a server wakes it or waits on it; a real folder
    /// is drawn from a sample of ours and never asks either. Special folders are drawn as macOS draws them.
    public static func quickLooksAt(_ path: String, homePath: String = DiskPath.home.string) -> Bool {
        guard VolumePaths.volumeRootPath(path) == "/", !IconCacheKey.isDrawnBySystem(path: path) else { return false }
        var home = homePath
        while home.count > 1, home.hasSuffix("/") { home.removeLast() }
        return !["Desktop", "Documents", "Downloads", "Library"].contains { name in
            let folder = home + "/" + name
            return path.utf8.elementsEqual(folder.utf8) || path.utf8.starts(with: (folder + "/").utf8)
        }
    }

    private static func drawBadge(in rect: NSRect) {
        // The handler is given the image's own size, whatever it is drawn at: the context says how many pixels.
        let transform = NSGraphicsContext.current?.cgContext.userSpaceToDeviceSpaceTransform ?? .identity
        let pixels = rect.width * hypot(transform.a, transform.b)
        let place = discRect(in: rect, pixels: pixels)
        let disc = place.insetBy(dx: place.width * 0.02, dy: place.width * 0.02)
        // The shadow is drawn as darker discs under it, not with `NSShadow`, whose blur and offset are in the context's
        // own units and so would differ between a base of 32 points and one of 128.
        NSColor(white: 0, alpha: 0.12).setFill()
        NSBezierPath(
            ovalIn: disc.offsetBy(dx: 0, dy: -place.width * 0.025).insetBy(
                dx: -place.width * 0.02, dy: -place.width * 0.02)
        ).fill()
        NSColor(white: 0, alpha: 0.18).setFill()
        NSBezierPath(ovalIn: disc.offsetBy(dx: 0, dy: -place.width * 0.015)).fill()
        NSColor(white: 0.96, alpha: 1).setFill()
        NSBezierPath(ovalIn: disc).fill()
        // The chain drawn from one size of the symbol into a place in proportion to the disc, so it is the same on any
        // base. A list's icon is a few pixels: there the chain fills more of its disc, to read as boldly as the arrow.
        let configuration = NSImage.SymbolConfiguration(pointSize: 64, weight: .heavy)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(white: 0.1, alpha: 1)]))
        guard
            let chain = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration), chain.size.width > 0, chain.size.height > 0
        else { return }
        let width = place.width * (pixels <= 64 ? 0.62 : 0.54)
        let height = width * chain.size.height / chain.size.width
        chain.draw(in: NSRect(x: disc.midX - width / 2, y: disc.midY - height / 2, width: width, height: height))
    }
}
