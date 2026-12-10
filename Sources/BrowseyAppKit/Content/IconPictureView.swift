import AppKit
import BrowseyFoundation
import os

/// An item's icon, given to its layer as a picture drawn once at the size it is shown, for the screen's scale and the
/// window's appearance. The system's icons hold many sizes and are drawn on the CPU each time an image view shows one:
/// a folder of the same few kinds drew the same icon hundreds of times on going in. Here one drawing serves every item
/// showing that icon at that size (`IconPictures`). It is drawn again when the screen's scale or the appearance
/// changes, and a new icon (a custom one, the accent's folder) is a new image, so a new drawing.
final class IconPictureView: PassThroughView {
    /// The icon shown, fitted to the view in its own proportions.
    var image: NSImage? {
        didSet {
            guard !isUpdatingImages, image !== oldValue else { return }
            if isHidden {
                clearShown()
                return
            }
            refresh()
        }
    }

    /// Optional generic stand-in shown while `image` is nil or rasterizing off the main thread.
    var placeholderImage: NSImage? {
        didSet {
            guard !isUpdatingImages, placeholderImage !== oldValue else { return }
            guard image == nil || shown?.image !== image else { return }
            if isHidden {
                clearShown()
                return
            }
            refresh()
        }
    }

    private var isUpdatingImages = false

    /// Atomically updates the target icon and its fallback placeholder in one refresh pass.
    func setImage(_ newImage: NSImage?, placeholder: NSImage? = nil) {
        guard newImage !== image || placeholder !== placeholderImage else { return }
        isUpdatingImages = true
        image = newImage
        placeholderImage = placeholder
        isUpdatingImages = false
        if isHidden {
            clearShown()
            return
        }
        refresh()
    }

    /// When true, cache misses rasterize on a background icon lane while keeping a scaled cached size or generic
    /// placeholder visible, avoiding synchronous IconServices IPC on the main thread during fast scrolls and zooms.
    var drawsOffMainThread = false

    /// When true, renders the cached icon at the next standard macOS icon pixel size (`32`, `64`, `128`, `256`, `512`,
    /// `1024`) and scales it cleanly in Core Animation. Views with varying row heights (Previews Rows) or zoom steps
    /// (Icons) share one cached drawing per icon across sizes instead of re-rasterizing per distinct pixel size.
    var quantizeRenderSize = false {
        didSet {
            guard quantizeRenderSize != oldValue else { return }
            layer?.contentsGravity = quantizeRenderSize ? .resizeAspect : .resize
            refresh()
        }
    }

    override var isHidden: Bool {
        didSet {
            if isHidden {
                cancelPendingDraw()
            } else if oldValue {
                refresh()
            }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.actions = LayerActions.disabled
        layer?.contentsGravity = .resize
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    isolated deinit {
        pendingCancel?()
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { refresh() }

    /// What draws the view where its layer isn't used: a picture of the window taken by drawing its views. Draws an
    /// immutable rasterized `CGImage` from `IconPictures` so snapshot drawing never touches a shared `FileIconStore`
    /// `NSImage` concurrently with an off-thread rasterization lane.
    override func draw(_ dirtyRect: NSRect) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let appearanceName = effectiveAppearance.name.rawValue
        let picture: CGImage?
        if let shownPicture = shown?.picture {
            picture = shownPicture
        } else if let target = image ?? placeholderImage, target.size.width > 0, target.size.height > 0,
            bounds.width >= 1, bounds.height >= 1
        {
            let rawWidth = Int((bounds.width * scale).rounded())
            let rawHeight = Int((bounds.height * scale).rounded())
            let width = quantizeRenderSize ? Self.quantizedPixelSide(max(rawWidth, rawHeight)) : rawWidth
            let height = quantizeRenderSize ? width : rawHeight
            let wanted = IconPictures.Key(
                image: ObjectIdentifier(target), width: width, height: height, appearance: appearanceName)
            picture =
                IconPictures.cachedPicture(of: target, key: wanted)?.picture
                ?? IconPictures.anyCachedPicture(of: target, appearance: appearanceName)?.picture
                ?? IconPictures.picture(of: target, key: wanted, scale: scale, appearance: effectiveAppearance)?.picture
        } else {
            picture = nil
        }
        guard let picture, picture.width > 0, picture.height > 0 else { return }
        let drawSize = NSSize(width: CGFloat(picture.width) / scale, height: CGFloat(picture.height) / scale)
        let rect = IconPictures.fitted(drawSize, in: bounds.size)
        NSImage(cgImage: picture, size: drawSize).draw(
            in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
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
    private var pendingKey: IconPictures.Key?
    private var pendingCancel: (() -> Void)?

    private func cancelPendingDraw() {
        pendingCancel?()
        pendingCancel = nil
        pendingKey = nil
    }

    private func clearShown() {
        cancelPendingDraw()
        guard shown != nil || layer?.contents != nil else { return }
        shown = nil
        layer?.contents = nil
    }

    private var defaultGravity: CALayerContentsGravity {
        quantizeRenderSize ? .resizeAspect : .resize
    }

    private func display(_ drawn: IconPictures.Drawn?, scale: CGFloat, scaledStandIn: Bool = false) {
        guard let layer else { return }
        shown = drawn
        layer.contentsGravity = scaledStandIn ? .resizeAspect : defaultGravity
        layer.contents = drawn?.picture
        layer.contentsScale = scale
    }

    private func refresh() {
        guard let layer, !isHidden else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard let target = image ?? placeholderImage, bounds.width >= 1, bounds.height >= 1 else {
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
        let appearanceName = effectiveAppearance.name.rawValue
        let wanted = IconPictures.Key(
            image: ObjectIdentifier(target), width: width, height: height, appearance: appearanceName)
        if let shown, shown.key == wanted, shown.image === target {
            cancelPendingDraw()
            if image != nil { placeholderImage = nil }
            return
        }
        if let cached = IconPictures.cachedPicture(of: target, key: wanted) {
            cancelPendingDraw()
            display(cached, scale: scale)
            if image != nil { placeholderImage = nil }
            return
        }
        if !drawsOffMainThread {
            cancelPendingDraw()
            let drawn = IconPictures.picture(of: target, key: wanted, scale: scale, appearance: effectiveAppearance)
            display(drawn, scale: scale)
            if image != nil { placeholderImage = nil }
            return
        }
        // Off-thread rasterization: keep a scaled cached drawing of the same icon (e.g., while zooming) or a cached
        // generic placeholder visible instead of flashing blank, and never keep an unrelated cell's icon.
        if let sameImageStandIn = IconPictures.anyCachedPicture(of: target, appearance: appearanceName) {
            display(sameImageStandIn, scale: scale, scaledStandIn: true)
        } else if let placeholder = placeholderImage, placeholder !== target {
            let placeholderKey = IconPictures.Key(
                image: ObjectIdentifier(placeholder), width: width, height: height, appearance: appearanceName)
            if let cachedPlaceholder = IconPictures.cachedPicture(of: placeholder, key: placeholderKey) {
                display(cachedPlaceholder, scale: scale)
            } else if let anyPlaceholder = IconPictures.anyCachedPicture(of: placeholder, appearance: appearanceName) {
                display(anyPlaceholder, scale: scale, scaledStandIn: true)
            } else {
                shown = nil
                layer.contents = nil
            }
        } else {
            shown = nil
            layer.contents = nil
        }

        if pendingKey == wanted { return }
        cancelPendingDraw()
        pendingKey = wanted
        pendingCancel = IconPictures.request(
            of: target, key: wanted, scale: scale, appearance: effectiveAppearance
        ) { [weak self, weak target] drawn in
            guard let self, let target, !self.isHidden, self.pendingKey == wanted else { return }
            self.pendingKey = nil
            self.pendingCancel = nil
            guard (self.image ?? self.placeholderImage) === target else { return }
            self.display(drawn, scale: scale)
            if self.image === target { self.placeholderImage = nil }
        }
    }

    static func quantizedPixelSide(_ pixels: Int) -> Int {
        if pixels <= 32 { return 32 }
        if pixels <= 64 { return 64 }
        if pixels <= 128 { return 128 }
        if pixels <= 256 { return 256 }
        if pixels <= 512 { return 512 }
        return 1024
    }
}

/// Transfers an immutable cached `NSImage` to a per-image-serialized background rasterization lane.
private struct UncheckedImageBox: @unchecked Sendable {
    let image: NSImage
}

/// Transfers an immutable `NSAppearance` to a background rasterization lane so composite and high-contrast
/// appearances draw with the exact appearance object rather than reconstructing from a name.
private struct UncheckedAppearanceBox: @unchecked Sendable {
    let appearance: NSAppearance
}

/// Transfers a rasterized `CGImage` back to the main actor.
private struct UncheckedCGImageBox: @unchecked Sendable {
    let image: CGImage?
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
        var lastKeyByImage = LRUCache<ObjectIdentifier, Key>(capacity: 2048)

        init(pressure: MemoryPressure = .shared) {
            pressure.subscribe(self) { [weak self] level in
                self?.cache.relieve(level)
                self?.lastKeyByImage.keepNewest(level == .critical ? 0 : (self?.lastKeyByImage.count ?? 0) / 2)
            }
        }
    }

    private struct PendingDraw {
        let image: NSImage
        var waiters: [Int: @MainActor (Drawn?) -> Void]
        let cancelled: OSAllocatedUnfairLock<Bool>
    }

    private static let drawings = Drawings()
    private static var pending: [Key: PendingDraw] = [:]
    private static var nextWaiterID = 0
    private static var generation = 0
    /// Four serial lanes sharded by image identity so the same `NSImage` is never rasterized on two threads at once,
    /// while distinct icons rasterize concurrently off the main thread.
    private nonisolated static let lanes: [DispatchQueue] = (0..<4).map {
        DispatchQueue(label: "app.browsey.icon-rasterize.\($0)", qos: .userInitiated)
    }

    private nonisolated static func lane(for imageID: ObjectIdentifier) -> DispatchQueue {
        lanes[abs(imageID.hashValue) % lanes.count]
    }

    static var count: Int { drawings.cache.count }

    static func cachedPicture(of image: NSImage, key: Key) -> Drawn? {
        guard let kept = drawings.cache.read(key) else { return nil }
        if kept.image === image {
            drawings.lastKeyByImage.write(key, for: ObjectIdentifier(image))
            return kept
        }
        // Its image is gone, and this one took its identity.
        drawings.cache.remove(key)
        return nil
    }

    /// Any cached drawing of `image` in `appearance` (at another size) to show scaled while a new size rasterizes.
    static func anyCachedPicture(of image: NSImage, appearance: String) -> Drawn? {
        let id = ObjectIdentifier(image)
        guard let lastKey = drawings.lastKeyByImage.read(id), lastKey.appearance == appearance else { return nil }
        guard let kept = drawings.cache.read(lastKey), kept.image === image else {
            drawings.lastKeyByImage.remove(id)
            return nil
        }
        return kept
    }

    static func picture(of image: NSImage, key: Key, scale: CGFloat, appearance: NSAppearance) -> Drawn? {
        if let kept = cachedPicture(of: image, key: key) { return kept }
        let box = UncheckedImageBox(image: image)
        let appearanceBox = UncheckedAppearanceBox(appearance: appearance)
        let imageSize = image.size
        guard
            let picture = lane(for: ObjectIdentifier(image)).sync(execute: {
                drawOffMainThread(
                    box, size: imageSize, width: key.width, height: key.height, scale: scale,
                    appearance: appearanceBox)
            })
        else { return nil }
        let drawn = Drawn(key: key, picture: picture, image: image)
        record(drawn, for: key, image: image)
        return drawn
    }

    /// Rasterizes `image` into a square `side × side` immutable `CGImage` through the same cache and per-image serial
    /// lane used by off-thread icon rasterization, preventing concurrent `NSImage` access across UI consumers.
    static func rasterizeSync(_ image: NSImage, side: Int, appearance: NSAppearance? = nil) -> CGImage? {
        guard side > 0, image.size.width > 0, image.size.height > 0 else { return nil }
        let effective =
            appearance ?? NSApp?.effectiveAppearance ?? NSAppearance(named: .aqua) ?? NSAppearance.currentDrawing()
        let key = Key(image: ObjectIdentifier(image), width: side, height: side, appearance: effective.name.rawValue)
        return picture(of: image, key: key, scale: 1, appearance: effective)?.picture
    }

    /// Rasterizes `image` at `key`'s pixel dimensions on a background lane, coalescing concurrent views requesting the
    /// same `key`. Cancelling the returned closure detaches the caller and skips rasterization if no waiters remain
    /// before the lane starts the job.
    static func request(
        of image: NSImage, key: Key, scale: CGFloat, appearance: NSAppearance,
        completion: @escaping @MainActor (Drawn?) -> Void
    ) -> () -> Void {
        nextWaiterID += 1
        let waiterID = nextWaiterID
        if var existing = pending[key], existing.image === image {
            existing.waiters[waiterID] = completion
            pending[key] = existing
        } else {
            let cancelled = OSAllocatedUnfairLock(initialState: false)
            pending[key] = PendingDraw(image: image, waiters: [waiterID: completion], cancelled: cancelled)
            let box = UncheckedImageBox(image: image)
            let appearanceBox = UncheckedAppearanceBox(appearance: appearance)
            let imageSize = image.size
            let startGeneration = generation
            lane(for: ObjectIdentifier(image)).async {
                guard !cancelled.withLock({ $0 }) else { return }
                let picture = drawOffMainThread(
                    box, size: imageSize, width: key.width, height: key.height, scale: scale,
                    appearance: appearanceBox)
                let resultBox = UncheckedCGImageBox(image: picture)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        finishPending(key: key, image: box.image, picture: resultBox.image, generation: startGeneration)
                    }
                }
            }
        }
        return {
            MainActor.assumeIsolated {
                guard var current = pending[key], current.image === image else { return }
                current.waiters.removeValue(forKey: waiterID)
                if current.waiters.isEmpty {
                    current.cancelled.withLock { $0 = true }
                    pending.removeValue(forKey: key)
                } else {
                    pending[key] = current
                }
            }
        }
    }

    private static func finishPending(key: Key, image: NSImage, picture: CGImage?, generation startGeneration: Int) {
        guard startGeneration == generation else { return }
        guard let current = pending[key], current.image === image else { return }
        pending.removeValue(forKey: key)
        let drawn: Drawn?
        if let picture {
            let made = Drawn(key: key, picture: picture, image: image)
            record(made, for: key, image: image)
            drawn = made
        } else {
            drawn = nil
        }
        for waiter in current.waiters.values {
            waiter(drawn)
        }
    }

    private static func record(_ drawn: Drawn, for key: Key, image: NSImage) {
        drawings.cache.write(drawn, for: key)
        drawings.lastKeyByImage.write(key, for: ObjectIdentifier(image))
    }

    /// Lets every drawing go, the views showing one keeping theirs: for tests, which start from none.
    static func forget() {
        generation += 1
        for entry in pending.values {
            entry.cancelled.withLock { $0 = true }
        }
        pending.removeAll()
        drawings.cache.removeAll()
        drawings.lastKeyByImage.removeAll()
    }

    /// A picture of `size` fitted into `room` in its own proportions, in the middle.
    nonisolated static func fitted(_ size: NSSize, in room: NSSize) -> NSRect {
        let fit = min(room.width / size.width, room.height / size.height)
        let drawn = NSSize(width: size.width * fit, height: size.height * fit)
        return NSRect(
            x: (room.width - drawn.width) / 2, y: (room.height - drawn.height) / 2, width: drawn.width,
            height: drawn.height)
    }

    private nonisolated static func drawOffMainThread(
        _ box: UncheckedImageBox, size: NSSize, width: Int, height: Int, scale: CGFloat,
        appearance: UncheckedAppearanceBox
    ) -> CGImage? {
        guard size.width > 0, size.height > 0,
            let space = CGColorSpace(name: CGColorSpace.displayP3),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let points = NSSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        let rect = fitted(size, in: points)
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
        appearance.appearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            box.image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        }
        return context.makeImage()
    }
}
