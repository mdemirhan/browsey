import AppKit

/// The chain a symbolic link's icon has in place of the arrow an alias has, so the two are told apart at a glance: its
/// original's icon, with a light disc holding a chain at the bottom left, where Finder puts the arrow.
public enum LinkBadge {
    /// `base` with the chain on it, drawn at whatever size it is asked for, so each size of `base` is drawn from its own
    /// picture.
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

    private static func drawBadge(in rect: NSRect) {
        // The handler is given the image's own size, whatever it is drawn at: the context says how many pixels.
        let transform = NSGraphicsContext.current?.cgContext.userSpaceToDeviceSpaceTransform ?? .identity
        let pixels = rect.width * hypot(transform.a, transform.b)
        let disc = discRect(in: rect, pixels: pixels)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = max(0.5, disc.width * 0.06)
        shadow.shadowOffset = NSSize(width: 0, height: -max(0.5, disc.width * 0.02))
        shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
        shadow.set()
        NSColor(white: 0.96, alpha: 1).setFill()
        NSBezierPath(ovalIn: disc.insetBy(dx: disc.width * 0.02, dy: disc.width * 0.02)).fill()
        NSGraphicsContext.restoreGraphicsState()
        // A list's icon is a few pixels: the chain fills more of its disc there, to read as boldly as the arrow does.
        let configuration = NSImage.SymbolConfiguration(
            pointSize: disc.width * (pixels <= 64 ? 0.56 : 0.48), weight: .heavy
        )
        .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(white: 0.1, alpha: 1)]))
        guard
            let chain = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        else { return }
        let size = chain.size
        chain.draw(
            in: NSRect(
                x: disc.midX - size.width / 2, y: disc.midY - size.height / 2, width: size.width, height: size.height))
    }
}
