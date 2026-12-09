import AppKit
import BrowseyFoundation

/// An item's icon, given to its layer as a picture drawn once at the size it is shown, for the screen's scale and the
/// window's appearance. The system's icons hold many sizes and are drawn on the CPU each time an image view shows one:
/// a folder of the same few kinds drew the same icon hundreds of times on going in. Here one drawing serves every item
/// showing that icon at that size (`IconPictures`). It is drawn again when the screen's scale or the appearance
/// changes, and a new icon (a custom one, the accent's folder) is a new image, so a new drawing.
final class IconPictureView: PassThroughView {
    /// The icon shown, fitted to the view in its own proportions.
    var image: NSImage? {
        didSet {
            guard image !== oldValue else { return }
            if isHidden {
                clearShown()
                return
            }
            refresh()
        }
    }

    /// When true, renders the cached icon at the next standard macOS icon pixel size (`32`, `64`, `128`, `256`, `512`,
    /// `1024`) and scales it cleanly in Core Animation. Views with varying row heights (Previews Rows) share one cached
    /// drawing per icon across rows instead of re-rasterizing per distinct pixel size.
    var quantizeRenderSize = false {
        didSet {
            guard quantizeRenderSize != oldValue else { return }
            layer?.contentsGravity = quantizeRenderSize ? .resizeAspect : .resize
            refresh()
        }
    }

    override var isHidden: Bool {
        didSet {
            if !isHidden, oldValue { refresh() }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contentsGravity = .resize
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { refresh() }

    /// What draws the view where its layer isn't used: a picture of the window taken by drawing its views.
    override func draw(_ dirtyRect: NSRect) {
        guard let image, image.size.width > 0, image.size.height > 0 else { return }
        image.draw(
            in: IconPictures.fitted(image.size, in: bounds.size), from: .zero, operation: .sourceOver, fraction: 1,
            respectFlipped: true, hints: nil)
    }

    override func layout() {
        super.layout()
        refresh()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { refresh() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    /// The drawing given to the layer, for a test.
    var picture: CGImage? { shown?.picture }
    private var shown: IconPictures.Drawn?

    private func clearShown() {
        guard shown != nil || layer?.contents != nil else { return }
        shown = nil
        Self.withoutAnimation { layer?.contents = nil }
    }

    private func refresh() {
        guard let layer, !isHidden else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard let image, bounds.width >= 1, bounds.height >= 1 else {
            clearShown()
            return
        }
        let rawWidth = Int((bounds.width * scale).rounded())
        let rawHeight = Int((bounds.height * scale).rounded())
        let width: Int
        let height: Int
        if quantizeRenderSize {
            let side = Self.quantizedPixelSide(max(rawWidth, rawHeight))
            width = side
            height = side
        } else {
            width = rawWidth
            height = rawHeight
        }
        let wanted = IconPictures.Key(
            image: ObjectIdentifier(image), width: width, height: height,
            appearance: effectiveAppearance.name.rawValue)
        if let shown, shown.key == wanted, shown.image === image { return }
        let drawn = IconPictures.picture(of: image, key: wanted, scale: scale, appearance: effectiveAppearance)
        shown = drawn
        Self.withoutAnimation {
            layer.contents = drawn?.picture
            layer.contentsScale = scale
        }
    }

    private static func quantizedPixelSide(_ pixels: Int) -> Int {
        if pixels <= 32 { return 32 }
        if pixels <= 64 { return 64 }
        if pixels <= 128 { return 128 }
        if pixels <= 256 { return 256 }
        if pixels <= 512 { return 512 }
        return 1024
    }

    private static func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

/// The icons drawn for `IconPictureView`, under a budget of memory on this Mac (`memoryLimit`), the least recently used
/// let go first, and half or all of them when macOS is short of memory. A drawing is found by its image's identity,
/// and used only while that image is still the one it was drawn from.
@MainActor
enum IconPictures {
    struct Key: Hashable {
        var image: ObjectIdentifier
        var width: Int
        var height: Int
        var appearance: String
    }

    struct Drawn {
        var key: Key
        var picture: CGImage
        /// The image drawn, not kept: the icon store keeps its icons as long as it wants them, and a drawing whose image
        /// is gone is no one's (`key.image` may be another's by then).
        weak var image: NSImage?
        var bytes: Int { picture.bytesPerRow * picture.height }
    }

    /// A five-hundred-and-twelfth of the Mac's memory, from 48 to 128 MB: every kind of icon of a large folder at the
    /// largest sizes; 32 pt on a Retina screen is 16 KB.
    nonisolated static let memoryLimit = MemoryBudget.share(
        of: ProcessInfo.processInfo.physicalMemory, divisor: 512, floor: 48 * MemoryBudget.megabyte,
        cap: 128 * MemoryBudget.megabyte)

    /// The drawings kept: the oldest half of their bytes given back when macOS is short of memory, every one when
    /// very short.
    @MainActor
    final class Drawings {
        var cache = CostLimitedCache<Key, Drawn>(costLimit: IconPictures.memoryLimit, freeLimit: 0) { $0.bytes }

        init(pressure: MemoryPressure = .shared) {
            pressure.subscribe(self) { [weak self] level in self?.cache.relieve(level) }
        }
    }

    private static let drawings = Drawings()

    static var count: Int { drawings.cache.count }

    static func picture(of image: NSImage, key: Key, scale: CGFloat, appearance: NSAppearance) -> Drawn? {
        if let kept = drawings.cache.read(key) {
            if kept.image === image { return kept }
            // Its image is gone, and this one took its identity.
            drawings.cache.remove(key)
        }
        guard let picture = draw(image, width: key.width, height: key.height, scale: scale, appearance: appearance)
        else { return nil }
        let drawn = Drawn(key: key, picture: picture, image: image)
        drawings.cache.write(drawn, for: key)
        return drawn
    }

    /// Lets every drawing go, the views showing one keeping theirs: for tests, which start from none.
    static func forget() {
        drawings.cache.removeAll()
    }

    /// A picture of `size` fitted into `room` in its own proportions, in the middle.
    nonisolated static func fitted(_ size: NSSize, in room: NSSize) -> NSRect {
        let fit = min(room.width / size.width, room.height / size.height)
        let drawn = NSSize(width: size.width * fit, height: size.height * fit)
        return NSRect(
            x: (room.width - drawn.width) / 2, y: (room.height - drawn.height) / 2, width: drawn.width,
            height: drawn.height)
    }

    /// The image fitted into `width` × `height` pixels in its own proportions, centred, as an image view scales it.
    private static func draw(
        _ image: NSImage, width: Int, height: Int, scale: CGFloat, appearance: NSAppearance
    ) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let points = NSSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let rect = fitted(image.size, in: points)
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        appearance.performAsCurrentDrawingAppearance {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        }
        return context.makeImage()
    }
}
