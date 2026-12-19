import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import UniformTypeIdentifiers

/// The pictures a Markdown file's Preview shows, read from the disk once its text is on screen: a path relative to the
/// file, or a `file:` address.
/// One on the web is never fetched and shows as its text, as does one that can't be read.
struct MarkdownImages: Sendable {
    /// A picture is read at most this many pixels on its longer side: as wide as a pane at full width on a large
    /// screen. Its size in the text is its pixels as points, as a browser shows it, shrunk to fit the pane.
    static let side = 2048
    /// What one file's pictures may take in memory, decoded: those past it show as their text, so a file of a hundred
    /// photos can't take gigabytes.
    static let budget = 256 * 1024 * 1024

    private var images: [URL: NSImage] = [:]
    /// Tried and not read: not there, not a picture, or past the budget.
    private var unread: Set<URL> = []
    private(set) var bytes = 0

    subscript(url: URL) -> NSImage? { images[url] }

    /// The file `url` names, its "." and ".." taken out, by the path its text spells (`DiskPath(urlSpelling:)`); nil
    /// for one that isn't a file's. What the pictures are read and kept by.
    nonisolated static func fileAddress(_ url: URL) -> URL? {
        guard url.isFileURL, let path = DiskPath(urlSpelling: url.absoluteURL), !path.string.isEmpty else { return nil }
        return path.resolved.url(isDirectory: false)
    }

    /// Whether `url` (a `fileAddress`) has been read or found unreadable.
    func tried(_ url: URL) -> Bool { images[url] != nil || unread.contains(url) }

    /// Whether any picture was read: with none, the Preview shows each one named as its text.
    var hasPictures: Bool { !images.isEmpty }

    /// Whether any picture was tried, read or not: with none, a Preview is made as if no picture were read yet.
    var hasTried: Bool { !images.isEmpty || !unread.isEmpty }

    /// Reads `urls`, off the main actor, as long as what is read stays within the budget with `spent` already taken.
    /// A picture that wouldn't fit is told by its size in pixels and not decoded: a file of a hundred photos reads
    /// the ones it shows. Once `cancel` is cancelled (another file shown) no more are read: those read so far are
    /// given.
    nonisolated static func read(_ urls: [URL], spent: Int, cancel: ReadCancel = ReadCancel()) -> MarkdownImages {
        var read = MarkdownImages()
        for url in urls {
            if cancel.isCancelled { break }
            guard let (image, cost) = picture(at: url, room: budget - spent - read.bytes) else {
                read.unread.insert(url)
                continue
            }
            read.images[url] = image
            read.bytes += cost
        }
        return read
    }

    /// What `other` read, added: pictures read meanwhile for the same file.
    mutating func add(_ other: MarkdownImages) {
        images.merge(other.images) { mine, _ in mine }
        unread.formUnion(other.unread)
        bytes += other.bytes
    }

    /// The picture at `url`, upright and its longer side at most `side`, with what it takes in memory decoded, nil
    /// when that is more than `room`; a drawing (SVG, PDF) as the system draws it, which takes next to nothing until
    /// it is drawn. A link is read as the file it leads to. One in iCloud only isn't read, as a read would download
    /// it: the Preview of a file isn't the place to fetch what it shows, as HTML's isn't.
    private nonisolated static func picture(at url: URL, room: Int) -> (NSImage, Int)? {
        let target = QuickLookThumbnailRenderer.linkTarget(of: url)
        let values = try? target.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey])
        guard values?.isRegularFile == true else { return nil }
        var info = stat()
        guard let path = DiskPath(urlSpelling: target)?.string, stat(path, &info) == 0,
            info.st_flags & UInt32(SF_DATALESS) == 0
        else { return nil }
        // Four bytes a pixel, as it is decoded: known from the file's header, before any of it is decoded.
        if let pixels = QuickLookThumbnailRenderer.imagePixels(target, side: side), pixels * 4 > room { return nil }
        if let image = QuickLookThumbnailRenderer.decodedImage(target, side: side) {
            let cost = image.bytesPerRow * image.height
            guard cost <= room else { return nil }
            return (NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)), cost)
        }
        // ImageIO reads no drawing; NSImage does, and draws it at any size. Only these are read whole by it.
        guard let type = values?.contentType, type.conforms(to: .svg) || type.conforms(to: .pdf),
            let image = NSImage(contentsOf: target), image.isValid, image.size.width > 0, image.size.height > 0
        else { return nil }
        return (image, 0)
    }
}

/// A picture in the Preview's text: at its own size, shrunk to fit what is left of the line from where it starts (after
/// a list's bullet), never enlarged, so it follows the pane's width as it is laid out again. It stands on the line's
/// baseline, or, starting a list item, hangs from the top of the bullet's line so the bullet is at its top. It can't be
/// dragged out of the text. TextKit asks its frame where it lays out, so the picture is kept where any thread can read
/// it.
final class MarkdownImageCell: NSTextAttachmentCell {
    private let picture: NSImage
    /// The height above the baseline of the text it hangs beside, or nil to stand on the baseline.
    let hangsFrom: CGFloat?

    init(picture: NSImage, hangsFrom ascent: CGFloat? = nil) {
        self.picture = picture
        hangsFrom = ascent
        super.init(imageCell: picture)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override nonisolated func cellSize() -> NSSize { picture.size }

    override nonisolated func cellFrame(
        for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint,
        characterIndex charIndex: Int
    ) -> NSRect {
        // The position is from where the text starts, inside the padding.
        let room = max(1, lineFrag.width - position.x - 2 * textContainer.lineFragmentPadding - 1)
        let scale = min(1, room / max(picture.size.width, 1))
        let height = picture.size.height * scale
        // Below the baseline by all but the text's height above it: the line's baseline stays the text's.
        let below = hangsFrom.map { min(0, $0 - height) } ?? 0
        return NSRect(x: 0, y: below, width: picture.size.width * scale, height: height)
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        picture.draw(
            in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    override func wantsToTrackMouse() -> Bool { false }
}
