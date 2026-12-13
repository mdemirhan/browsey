import BrowseyFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import os

/// The Previews view's pictures: every picture ImageIO reads (a JPEG, a HEIC, a PNG, a TIFF, a WebP, a GIF's first
/// frame, a camera's RAW, a DNG…) is read by ImageIO, from the picture the file holds of itself when that has nine
/// tenths of the pixels across asked for (a camera's RAW as its camera shows it, a HEIC's own thumbnail at the
/// smallest sizes) and from the image itself otherwise, two at most at once; and kept on disk (`PreviewDiskCache`),
/// which is read before ImageIO is asked. Everything that isn't such a picture (a document, a PDF, a movie, an icon
/// file, a vector drawing) and every file whose data is in iCloud only, which ImageIO would download, are Quick
/// Look's, which has the system's preview of them; and so is a picture ImageIO can't read.
///
/// Measured (`docs/records/previews-quick-look-and-imageio.md`, 2,000 pictures of 24 MP at 640 pixels): ImageIO brought
/// a screen in twice as soon as Quick Look for JPEGs and four times for RAWs on a first visit, and as soon for HEICs,
/// but never sooner than that on a return; Quick Look's own cache held none of 2,000 across a relaunch. Read back from
/// the disk cache, a screen took 40 ms and the folder about a second, after a relaunch too, for about a millisecond a
/// picture written on the first visit.
///
/// Each picture is made in the colour space of the screen it is drawn on (`ScreenColorSpace`), at 8 bits a colour in the
/// order Core Animation takes as it is, where it is made, off the main thread: a picture in Display P3 or Adobe RGB left
/// in its own space was converted by Core Animation on the main thread as each layer drew it, which held a scroll's
/// frames up at the smallest sizes. It is kept on disk in a space of its own, whatever the screen (`keptSpace`), and one
/// read back from the disk cache is drawn in the screen's space too, as the screen may be another.
public struct PicturePreviewRenderer: ThumbnailRendering {
    /// How a picture is read from its file, opened once (`open`): what it holds of itself, large enough, and its image
    /// decoded at a size, turned as a sidecar says where one does (nil: as the file's own orientation says). A test's
    /// counts its calls.
    public struct Reader: Sendable {
        public var open: @Sendable (URL) -> OpenedPicture?
        public var embedded: @Sendable (OpenedPicture, Int, UInt8?) -> CGImage?
        public var decoded: @Sendable (OpenedPicture, Int, UInt8?) -> CGImage?

        public init(
            open: @escaping @Sendable (URL) -> OpenedPicture? = { PicturePreviewRenderer.open($0) },
            embedded: @escaping @Sendable (OpenedPicture, Int, UInt8?) -> CGImage?,
            decoded: @escaping @Sendable (OpenedPicture, Int, UInt8?) -> CGImage?
        ) {
            self.open = open
            self.embedded = embedded
            self.decoded = decoded
        }

        public static let imageIO = Reader(
            embedded: { PicturePreviewRenderer.embedded($0, side: $1, turn: $2) },
            decoded: { PicturePreviewRenderer.decoded($0, side: $1, turn: $2) })
    }

    /// A picture's file opened by ImageIO, and its main picture (a HEIC's primary image, an animation's first frame):
    /// what it holds of itself and its image are read from the one opening, its header parsed once, though the second
    /// waits its turn to be decoded. ImageIO's sources are used from one thread at a time, as each step is.
    public final class OpenedPicture: @unchecked Sendable {
        /// The file opened.
        public let url: URL
        let source: CGImageSource
        let index: Int

        init(url: URL, source: CGImageSource, index: Int) {
            self.url = url
            self.source = source
            self.index = index
        }
    }

    private let quickLook: any ThumbnailRendering
    private let diskCache: PreviewDiskCache?
    private let reader: Reader
    private let inCloudOnly: @Sendable (String) -> Bool
    private let colorSpace: @Sendable () -> CGColorSpace
    private let turn: (@Sendable (String) -> UInt8?)?

    /// `inCloudOnly` tells a file whose data is in iCloud only: a test's stands for one, which can't be made.
    /// `colorSpace` is the one the pictures are made in when no screen's is asked with: sRGB, or a test's. `turn` says
    /// the turn a sidecar gives the picture at a path, which its picture is made with (nil: none).
    public init(
        quickLook: any ThumbnailRendering = QuickLookThumbnailRenderer(), diskCache: PreviewDiskCache? = nil,
        reader: Reader = .imageIO,
        inCloudOnly: @escaping @Sendable (String) -> Bool = { QuickLookThumbnailRenderer.isInCloudOnly($0) },
        colorSpace: @escaping @Sendable () -> CGColorSpace = { ScreenColorSpace.sRGB.space },
        turn: (@Sendable (String) -> UInt8?)? = nil
    ) {
        self.turn = turn
        self.quickLook = quickLook
        self.diskCache = diskCache
        self.reader = reader
        self.inCloudOnly = inCloudOnly
        self.colorSpace = colorSpace
    }

    /// A colour space handed between threads: CoreGraphics' are immutable.
    private struct Space: @unchecked Sendable {
        var space: CGColorSpace
    }

    /// What is found of the file before ImageIO is asked.
    private enum Found: Sendable {
        case quickLook
        case kept(ThumbnailPicture)
        case read(URL, PreviewDiskCache.Source?)
    }

    /// What is found of the file at `path`, turned by `turn`: its picture in the disk cache, else where to read it, or
    /// Quick Look's to make. Blocks: run outside Swift's shared pool.
    private static func found(
        _ path: String, inCloudOnly: @Sendable (String) -> Bool, cache: PreviewDiskCache?, bucket: Int?, turn: UInt8?,
        space: Space
    ) -> Found {
        guard let url = readable(path, inCloudOnly: inCloudOnly) else { return .quickLook }
        guard let cache, let bucket,
            var source = url.withUnsafeFileSystemRepresentation({ $0.map { String(cString: $0) } })
                .flatMap(PreviewDiskCache.source(ofPath:))
        else { return .read(url, nil) }
        source.turn = turn ?? 0
        if let kept = cache.read(source, bucket: bucket),
            let drawn = drawn(kept.image, opaque: kept.isOpaque, in: space.space)
        {
            return .kept(ThumbnailPicture(cgImage: drawn, isOpaque: kept.isOpaque, averageColor: kept.averageColor))
        }
        SlowDiskForTrying.wait(before: path)
        return .read(url, source)
    }

    public func renderThumbnail(path: String, size: Int) async -> ThumbnailPicture? {
        await renderThumbnail(path: path, size: size, shownIn: nil)
    }

    /// The picture made for a screen of `screen`'s colour space, which each pane asks with: one made for a screen of
    /// another space would be converted by Core Animation on the main thread. None asked with: `colorSpace`'s.
    public func renderThumbnail(path: String, size: Int, shownIn screen: ScreenColorSpace?) async -> ThumbnailPicture? {
        await renderThumbnail(path: path, size: size, shownIn: screen, knownTurn: nil)
    }

    /// The same, made with the turn `knownTurn` where one was found already (`.some(nil)`: none), not looked for again.
    func renderThumbnail(
        path: String, size: Int, shownIn screen: ScreenColorSpace?, knownTurn: UInt8??
    ) async -> ThumbnailPicture? {
        let asked = min(max(size, 16), 8192)
        // Made at the disk cache's step, so a picture read back and one made are the same.
        let bucket = PreviewDiskCache.bucket(for: asked)
        let side = bucket ?? asked
        let (cache, reader, inCloudOnly) = (diskCache, self.reader, self.inCloudOnly)
        let space = Space(space: screen?.space ?? colorSpace())
        let turnOf = self.turn
        // The file, and a sidecar that turns it, are read outside Swift's shared pool, as their disk may have stopped
        // answering; not at all when the picture is no longer wanted by its turn.
        guard
            let (found, turn) = await BlockingWork.runUnlessCancelled({ () -> (Found, UInt8?) in
                let turn = knownTurn ?? turnOf?(path)
                return (
                    Self.found(path, inCloudOnly: inCloudOnly, cache: cache, bucket: bucket, turn: turn, space: space),
                    turn
                )
            })
        else { return nil }
        let url: URL
        let source: PreviewDiskCache.Source?
        switch found {
        case .quickLook: return await quickLook.renderThumbnail(path: path, size: size, shownIn: screen)
        case .kept(let picture): return picture
        case .read(let read, let made): (url, source) = (read, made)
        }
        guard !Task.isCancelled else { return nil }
        // What the file holds of itself is read at once; its image, which takes hundreds of megabytes and every core
        // for a while for a large one, two at most at once. Both from the one opening of the file.
        let read =
            await BlockingWork.runUnlessCancelled { () -> (OpenedPicture?, Made?) in
                guard let opened = reader.open(url) else { return (nil, nil) }
                return (opened, reader.embedded(opened, side, turn).flatMap { Self.made($0, shownIn: space.space) })
            } ?? (nil, nil)
        var made = read.1
        if made == nil, let opened = read.0, !Task.isCancelled {
            made = await QuickLookThumbnailRenderer.decodes.run {
                reader.decoded(opened, side, turn).flatMap { Self.made($0, shownIn: space.space) }
            }
        }
        // Quick Look doesn't know a sidecar's turn: a picture ImageIO can't make isn't turned.
        guard let made else {
            guard !Task.isCancelled else { return nil }
            return await quickLook.renderThumbnail(path: path, size: size, shownIn: screen)
        }
        if let cache, let bucket, let source, let target = Self.fileSystemPath(url) {
            cache.write(made.kept, of: source, path: target, bucket: bucket)
        }
        return ThumbnailPicture(cgImage: made.shown, isOpaque: made.kept.isOpaque, averageColor: made.kept.averageColor)
    }

    /// A picture made of a file: as it is kept on disk (`keptSpace`), and as it is shown on the screen it is made for,
    /// drawn from that as a picture read back from the disk is.
    struct Made: @unchecked Sendable {
        var kept: PreviewDiskCache.Picture
        var shown: CGImage
    }

    /// `image` kept for the disk in `keptSpace`, and drawn from that in `screen`, the space of the screen it is shown
    /// on; nil when it can't be drawn.
    static func made(_ image: CGImage, shownIn screen: CGColorSpace) -> Made? {
        guard let kept = kept(image, in: keptSpace(of: image)),
            let shown = drawn(kept.image, opaque: kept.isOpaque, in: screen)
        else { return nil }
        return Made(kept: kept, shown: shown)
    }

    /// The space a picture is kept in on disk, whatever screen it was made for, so a picture made for an sRGB screen
    /// keeps its colours for a wide one: sRGB for a picture in sRGB, whose colours it holds already; Display P3 for any
    /// other, wider ones clipped to it as the screens that show them are. Kept in the screen's space, a picture made
    /// while its window was on an sRGB display came back clipped on a Mac's own P3 screen until the file changed.
    static func keptSpace(of image: CGImage) -> CGColorSpace {
        if let own = image.colorSpace, own.name == CGColorSpace.sRGB { return own }
        return CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
    }

    private static func fileSystemPath(_ url: URL) -> String? {
        url.withUnsafeFileSystemRepresentation { $0.map { String(cString: $0) } }
    }

    /// The picture kept of `image`: drawn in `space`, with its average color where it is opaque.
    static func kept(_ image: CGImage, in space: CGColorSpace) -> PreviewDiskCache.Picture? {
        let opaque = QuickLookThumbnailRenderer.isOpaque(image)
        guard let kept = drawn(image, opaque: opaque, in: space) else { return nil }
        return PreviewDiskCache.Picture(
            image: kept, isOpaque: opaque, averageColor: opaque ? PictureColor.average(of: kept) : nil)
    }

    /// `image` in `space` at 8 bits a color, its bytes in the order Core Animation draws without converting them (blue,
    /// green, red, then alpha, premultiplied, or nothing where it is opaque): as it is when it is so already, drawn
    /// once otherwise, ColorSync matching its colours. A picture of a high dynamic range shows its standard range. Nil
    /// when it can't be drawn.
    static func drawn(_ image: CGImage, opaque: Bool, in space: CGColorSpace) -> CGImage? {
        let alpha: CGImageAlphaInfo = opaque ? .noneSkipFirst : .premultipliedFirst
        let info = alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        if image.bitsPerComponent == 8, image.bitsPerPixel == 32, image.bitmapInfo.rawValue == info,
            let own = image.colorSpace, CFEqual(own, space)
        {
            return image
        }
        guard
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: info)
        else { return nil }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    /// The file's URL, its links followed, when it is a picture ImageIO reads whose data is on this Mac; nil for
    /// anything else.
    static func readable(
        _ path: String,
        inCloudOnly: (String) -> Bool = { QuickLookThumbnailRenderer.isInCloudOnly($0) }
    ) -> URL? {
        guard isPicture(extension: String(NodePath.extname(path).dropFirst())), !inCloudOnly(path) else { return nil }
        return QuickLookThumbnailRenderer.linkTarget(of: DiskPath(path).fileURL())
    }

    /// The picture the file holds of itself (a RAW's own JPEG, a HEIC's or a TIFF's thumbnail), upright, its longer
    /// side at most `side`, when it has at least nine tenths of the pixels across asked for (never more than the image
    /// has); nil when it hasn't one that large, or ImageIO can't read it. Nothing of the image itself is decoded. A
    /// sidecar's `turn` takes the place of the file's own orientation.
    static func embedded(_ url: URL, side: Int, turn: UInt8? = nil) -> CGImage? {
        open(url).flatMap { embedded($0, side: side, turn: turn) }
    }

    /// `embedded` of the file opened.
    static func embedded(_ opened: OpenedPicture, side: Int, turn: UInt8? = nil) -> CGImage? {
        let (source, index) = (opened.source, opened.index)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let longest = max(
            properties?[kCGImagePropertyPixelWidth] as? Int ?? 0, properties?[kCGImagePropertyPixelHeight] as? Int ?? 0)
        let wanted = longest > 0 ? min(side, longest) : side
        // Only the one the file holds is taken. Both keys that make a thumbnail from the image itself are said to be
        // off: left out, ImageIO decodes the image of a file that holds none (a JPEG, a PNG, a RAW without a preview).
        // And it is asked a pixel smaller than the image at most: asked at the image's own size or more, ImageIO
        // decodes the image whatever the keys say (a RAW's sensor's data, outside the turn decodes take), where a
        // picture of its own the image's size is only made a pixel smaller.
        let asked = longest > 1 ? min(side, longest - 1) : side
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: false, kCGImageSourceCreateThumbnailFromImageAlways: false,
            kCGImageSourceCreateThumbnailWithTransform: turn == nil, kCGImageSourceThumbnailMaxPixelSize: asked,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceDecodeRequest: kCGImageSourceDecodeToSDR,
        ]
        guard let own = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
            max(own.width, own.height) * 10 >= wanted * 9
        else { return nil }
        return turn.map { PictureTurn.turned(own, orientation: $0) } ?? own
    }

    /// The picture made from the image itself (a RAW's sensor's data), upright, its longer side at most `side` and
    /// never larger than the image, at its standard range; nil when ImageIO can't read it. A JPEG and a HEIC are
    /// decoded at a fraction of their size where that is enough. A sidecar's `turn` takes the place of the file's own
    /// orientation.
    static func decoded(_ url: URL, side: Int, turn: UInt8? = nil) -> CGImage? {
        open(url).flatMap { decoded($0, side: side, turn: turn) }
    }

    /// `decoded` of the file opened.
    static func decoded(_ opened: OpenedPicture, side: Int, turn: UInt8? = nil) -> CGImage? {
        let (source, index) = (opened.source, opened.index)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: turn == nil,
            kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceDecodeRequest: kCGImageSourceDecodeToSDR,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            return nil
        }
        return turn.map { PictureTurn.turned(image, orientation: $0) } ?? image
    }

    /// The file opened by ImageIO with its main picture; nil for one it can't read.
    public static func open(_ url: URL) -> OpenedPicture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetCount(source) > 0
        else { return nil }
        return OpenedPicture(url: url, source: source, index: CGImageSourceGetPrimaryImageIndex(source))
    }

    /// Whether files of the extension are pictures ImageIO reads, found once per extension: of a kind of image ImageIO
    /// lists, but not an icon file (`.icns`, `.ico`, `.cur`), whose sizes Quick Look draws as the icon they are.
    static func isPicture(extension fileExtension: String) -> Bool {
        let lowered = fileExtension.lowercased()
        guard !lowered.isEmpty else { return false }
        if let known = pictures.withLock({ $0[lowered] }) { return known }
        let picture =
            UTType(filenameExtension: lowered).map { type in
                type.conforms(to: .image) && !icons.contains { type.conforms(to: $0) }
                    && imageIOTypes.contains { type.conforms(to: $0) }
            } ?? false
        pictures.withLock { $0[lowered] = picture }
        return picture
    }

    /// Whether files of the extension are a camera's RAW, found once per extension: asked for every picture bound and
    /// made ready ahead as a view scrolls.
    public static func isRaw(extension fileExtension: String) -> Bool {
        let lowered = fileExtension.lowercased()
        guard !lowered.isEmpty else { return false }
        if let known = raws.withLock({ $0[lowered] }) { return known }
        let raw = UTType(filenameExtension: lowered)?.conforms(to: .rawImage) == true
        raws.withLock { $0[lowered] = raw }
        return raw
    }

    private static let pictures = OSAllocatedUnfairLock(initialState: [String: Bool]())
    private static let raws = OSAllocatedUnfairLock(initialState: [String: Bool]())
    private static let icons: [UTType] = [.icns, .ico] + [UTType("com.microsoft.cur")].compactMap { $0 }
    private static let imageIOTypes: [UTType] = ((CGImageSourceCopyTypeIdentifiers() as? [String]) ?? []).compactMap {
        UTType($0)
    }
}
