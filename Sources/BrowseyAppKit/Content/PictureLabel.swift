import AppKit
import BrowseyFoundation
import CoreText

/// Resolved concrete color components for label bitmap cache keys, computed inside the active `NSAppearance`.
struct LabelColorStamp: Hashable {
    var count: UInt8
    var c0: UInt
    var c1: UInt
    var c2: UInt
    var c3: UInt
    var spaceHash: Int

    init(_ color: NSColor) {
        let cg = color.cgColor
        let comps = cg.components ?? []
        count = UInt8(min(comps.count, 4))
        c0 = comps.count > 0 ? comps[0].bitPattern : 0
        c1 = comps.count > 1 ? comps[1].bitPattern : 0
        c2 = comps.count > 2 ? comps[2].bitPattern : 0
        c3 = comps.count > 3 ? comps[3].bitPattern : 0
        spaceHash = cg.colorSpace.map { Int(CFHash($0)) } ?? 0
    }
}

/// Complete, byte-exact cache key for a rendered `PictureLabel` bitmap.
struct LabelPictureKey: Hashable {
    enum Kind: UInt8, Hashable {
        case rowText
        case compactName
        case listName
        case iconName
    }

    var kind: Kind
    var width: Int
    var height: Int
    var scaleBits: UInt64
    var appearance: String
    var spaceHash: Int
    var font: NSFont
    var textColor: LabelColorStamp
    var pillColor: LabelColorStamp?
    var alignment: Int
    var firstLineIndentBits: UInt64
    var lines: [NameKeys.Exact]
}

/// Bounded LRU cache of rendered label bitmaps (`CGImage`), sized from physical memory and relieved under
/// `MemoryPressure` so scrolling back or recycling cells across dense folders reuses bitmaps in O(1) without
/// re-rasterizing glyphs.
@MainActor
enum LabelPictures {
    nonisolated static let memoryLimit = MemoryBudget.share(
        of: ProcessInfo.processInfo.physicalMemory, divisor: 512, floor: 24 * MemoryBudget.megabyte,
        cap: 64 * MemoryBudget.megabyte)

    @MainActor
    final class Store {
        var cache = CostLimitedCache<LabelPictureKey, CGImage>(
            costLimit: LabelPictures.memoryLimit, freeLimit: 0
        ) { $0.bytesPerRow * $0.height }

        init(pressure: MemoryPressure = .shared) {
            pressure.subscribe(self) { [weak self] level in self?.cache.relieve(level) }
        }
    }

    private static let store = Store()

    static var count: Int { store.cache.count }

    static func read(_ key: LabelPictureKey) -> CGImage? {
        store.cache.read(key)
    }

    static func write(_ image: CGImage, for key: LabelPictureKey) {
        store.cache.write(image, for: key)
    }

    /// Clears all cached label bitmaps (for tests).
    static func forget() {
        store.cache.removeAll()
    }

    /// Draws a single unmarked line of `text` directly with Core Text into a flipped `CGContext` (where `y` grows
    /// downward), optionally tail-truncating to `maxWidth` and aligning horizontally inside `[minX, minX + maxWidth]`.
    static func drawCoreTextLine(
        _ text: String, in context: CGContext, x: CGFloat, baselineY: CGFloat, maxWidth: CGFloat,
        font: NSFont, color: NSColor, alignment: NSTextAlignment = .left, truncateTail: Bool = false
    ) {
        guard !text.isEmpty, maxWidth > 0 else { return }
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font as CTFont,
            kCTForegroundColorAttributeName: color.cgColor,
        ]
        guard let attrStr = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary) else { return }
        var line = CTLineCreateWithAttributedString(attrStr)
        var lineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if truncateTail, lineWidth > maxWidth + 0.01 {
            if let ellAttr = CFAttributedStringCreate(nil, ShortenedName.ellipsis as CFString, attrs as CFDictionary) {
                let token = CTLineCreateWithAttributedString(ellAttr)
                if let truncated = CTLineCreateTruncatedLine(line, Double(maxWidth), .end, token) {
                    line = truncated
                    lineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                }
            }
        }
        let visibleWidth = max(0, lineWidth - CGFloat(CTLineGetTrailingWhitespaceWidth(line)))
        let drawX: CGFloat
        switch alignment {
        case .center:
            drawX = x + max(0, (maxWidth - visibleWidth) / 2)
        case .right:
            drawX = x + max(0, maxWidth - lineWidth)
        default:
            drawX = x
        }
        context.saveGState()
        context.clip(
            to: CGRect(
                x: x, y: baselineY - font.ascender - 2, width: maxWidth, height: font.ascender - font.descender + 4))
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: drawX, y: baselineY)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

/// A line of text drawn whole into a picture given to the view's layer (`updateLayer`), again only when what it shows,
/// its size, the screen's scale or the appearance changes. A text field coming into sight in a scroll was drawn by AppKit
/// a strip at a time, the part just come into view, so each name of the Compact List was laid out and drawn about five
/// times as it came in; Core Animation shows the strips from the one picture. The Icons view's names (`IconNameLabel`)
/// and the List's text (`RowTextLabel`) are drawn the same way.
///
/// It is a view of its own, not a text field: a text field that draws its own layer is given a label of AppKit's own
/// on screen, which drew the name a second time. AppKit gives the layer the screen's scale, as it does the icons'
/// (`IconPictureView`); the view is placed whole pixels wide and high, so its picture is its size exactly. Automation
/// reads its text as a text field's (`AutomationElements`), and VoiceOver as static text. The other ways tried, with
/// their code and numbers, are in `docs/records/compact-list-names/` and `docs/records/list-and-icons-text/`.
class PictureLabel: NSView {
    var stringValue = "" {
        didSet {
            guard !stringValue.utf8.elementsEqual(oldValue.utf8) else { return }
            cachedTextWidth = nil
            setAccessibilityValue(stringValue)
            needsDisplay = true
        }
    }
    var font: NSFont? {
        didSet {
            guard font != oldValue else { return }
            cachedTextWidth = nil
            needsDisplay = true
        }
    }
    var textColor: NSColor? {
        didSet { if textColor != oldValue { needsDisplay = true } }
    }
    private var cachedTextWidth: CGFloat?

    func invalidateTextWidth() {
        cachedTextWidth = nil
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.actions = LayerActions.disabled
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The height one line of the text takes: the font's own line (ascent, descent and leading).
    var lineHeight: CGFloat {
        guard let font else { return 0 }
        return font.ascender - font.descender + font.leading
    }

    /// Computes the width the text takes on one line; subclasses override this to plug into `textWidth`'s cache.
    func measureTextWidth() -> CGFloat {
        guard let font else { return 0 }
        return (stringValue as NSString).size(withAttributes: [.font: font]).width
    }

    /// The width the text takes on one line, cached until the string, font or subclass state changes.
    var textWidth: CGFloat {
        if let cachedTextWidth { return cachedTextWidth }
        let measured = measureTextWidth()
        cachedTextWidth = measured
        return measured
    }

    override var wantsUpdateLayer: Bool { true }

    /// The scale `view`'s text is drawn and placed for: its window's, or the main screen's before it is in one.
    static func scale(of view: NSView) -> CGFloat {
        view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    override func updateLayer() {
        guard let layer else { return }
        let scale = Self.scale(of: self)
        let drawn = picture(scale: scale)
        layer.contentsScale = scale
        layer.contentsGravity = .resize
        layer.contents = drawn
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { needsDisplay = true }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// `rect` with its edges on whole pixels of a screen of `scale` pixels a point, for a view whose picture is to be its
    /// size exactly: its origin moved to the nearest pixel, its size to the next whole pixel, by under a pixel each.
    static func onWholePixels(_ rect: NSRect, scale: CGFloat) -> NSRect {
        func pixels(_ value: CGFloat, _ rule: FloatingPointRoundingRule) -> CGFloat {
            (value * scale).rounded(rule) / scale
        }
        return NSRect(
            x: pixels(rect.minX, .toNearestOrAwayFromZero), y: pixels(rect.minY, .toNearestOrAwayFromZero),
            width: pixels(rect.width, .up), height: pixels(rect.height, .up))
    }

    /// Subclasses opt into `LabelPictures` caching by returning a complete key (called inside the view's
    /// `effectiveAppearance` so dynamic semantic colors resolve accurately).
    func pictureCacheKey(
        width: Int, height: Int, scale: CGFloat, appearance: String, spaceHash: Int
    ) -> LabelPictureKey? {
        nil
    }

    /// Optional fast path drawing directly into a flipped `CGContext` (avoiding `NSGraphicsContext` setup). Return
    /// `true` if drawn, or `false` to fall back to `draw(bounds)` via `NSGraphicsContext`.
    func drawDirectly(in context: CGContext) -> Bool {
        false
    }

    /// What `draw(_:)` draws over the whole view, as a picture of `scale` pixels a point, in the view's appearance; nil
    /// when the view has no size. The view is to be whole pixels high and wide, so the picture is its size exactly.
    func picture(scale: CGFloat) -> CGImage? {
        let width = Int((bounds.width * scale).rounded(.up))
        let height = Int((bounds.height * scale).rounded(.up))
        guard width > 0, height > 0,
            let space = window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let appearanceName = effectiveAppearance.name.rawValue
        let spaceHash = Int(CFHash(space))
        var result: CGImage?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let cacheKey = pictureCacheKey(
                width: width, height: height, scale: scale, appearance: appearanceName, spaceHash: spaceHash)
            if let cacheKey, let cached = LabelPictures.read(cacheKey) {
                result = cached
                return
            }
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            if !drawDirectly(in: context) {
                NSGraphicsContext.saveGraphicsState()
                defer { NSGraphicsContext.restoreGraphicsState() }
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
                draw(bounds)
            }
            if let image = context.makeImage() {
                if let cacheKey { LabelPictures.write(image, for: cacheKey) }
                result = image
            }
        }
        return result
    }
}
