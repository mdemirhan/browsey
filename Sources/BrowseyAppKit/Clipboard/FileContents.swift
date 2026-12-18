import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import ImageIO
import UniformTypeIdentifiers

/// A file's image or text, read for Copy Contents, and how it goes on the system's clipboard.
enum FileContents: Equatable, Sendable {
    /// The file's bytes as they are, under the type ImageIO found them to be, and a PNG copy where one is needed.
    case image(type: String, data: Data, png: Data?)
    /// The text, and the file itself when it is RTF, which keeps its styles.
    case text(String, rtf: Data?)

    var kind: CopyContentsKind {
        switch self {
        case .image: .image
        case .text: .text
        }
    }

    enum Failure: Error, Equatable {
        /// Larger than what is copied of it.
        case tooLarge(CopyContentsKind)
        case empty
        /// A file whose name didn't say, and that is neither.
        case notImageOrText
        /// Named as an image, and not one ImageIO can open.
        case notAnImage
        /// Named as text, and not in an encoding that is read.
        case unknownEncoding
        /// The disk refused: why, in a sentence of its own ("You don’t have permission to read it.").
        case unreadable(String)
    }

    /// What reading a file found: its contents, or a RAW whose PNG copy is still to be made (`rawPNG`).
    enum Read: Sendable {
        case done(Result<FileContents, Failure>)
        case raw(type: String, data: Data)
    }

    /// Reads the file at `path` (a link's target, for a link), off the main thread and out of Swift's shared pool,
    /// as a disk that stopped answering holds the read until it gives up. `guess` is what its name said. A RAW's PNG
    /// copy is made after, in its turn with the RAWs the viewer renders, one at a time, as each takes gigabytes while
    /// it runs (as Copy Selected Area's does).
    nonisolated static func read(_ path: DiskPath, guess: CopyContentsGuess) async -> Result<FileContents, Failure> {
        switch await BlockingWork.run({ readFile(path, guess: guess) }) {
        case .done(let contents):
            return contents
        case .raw(let type, let data):
            let png = await PictureLoader.shared.renderingPart { rawPNG(data, type: type) }
            return raw(type: type, data: data, png: png)
        }
    }

    /// `read`, all of it on the caller's thread: a RAW's PNG copy made at once. `physicalMemory`: the Mac's, which
    /// says how large a RAW is copied as a PNG too.
    nonisolated static func readNow(
        _ path: DiskPath, guess: CopyContentsGuess, physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
    ) -> Result<FileContents, Failure> {
        switch readFile(path, guess: guess, physicalMemory: physicalMemory) {
        case .done(let contents): contents
        case .raw(let type, let data): raw(type: type, data: data, png: rawPNG(data, type: type))
        }
    }

    /// A RAW's bytes with its PNG copy; one whose PNG couldn't be made isn't an image ImageIO opens after all.
    private nonisolated static func raw(type: String, data: Data, png: Data?) -> Result<FileContents, Failure> {
        png.map { .success(.image(type: type, data: data, png: $0)) } ?? .failure(.notAnImage)
    }

    /// The file read, and its image or text found, but a RAW's PNG copy not made yet.
    nonisolated static func readFile(
        _ path: DiskPath, guess: CopyContentsGuess, physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
    ) -> Read {
        var info = stat()
        // path-border
        guard stat(path.string, &info) == 0 else { return .done(.failure(.unreadable(Errno.readReason(of: errno)))) }
        // A package (a Keynote document, an app) or a folder named as a file, or a pipe, holds no image or text.
        guard info.st_mode & S_IFMT == S_IFREG else { return .done(.failure(.notImageOrText)) }
        let size = Int64(info.st_size)
        switch guess {
        case .text where size > CopyContents.textLimit: return .done(.failure(.tooLarge(.text)))
        case .image where size > CopyContents.imageLimit: return .done(.failure(.tooLarge(.image)))
        case .text, .image, .unknown, .other: break
        }
        if size == 0 { return .done(.failure(.empty)) }
        // A name that doesn't say what it holds, with more in it than the text copied: only an image is worth reading
        // whole, so the first bytes are looked at before anything is read or decoded. What is neither is said to be
        // neither, whatever its size: "too large" is for an image or text that would be copied if it were smaller.
        if guess == .unknown || guess == .other, size > CopyContents.textLimit {
            if looksLikeImage(path) {
                if size > CopyContents.imageLimit { return .done(.failure(.tooLarge(.image))) }
            } else {
                return .done(.failure(guess == .other || isBinary(path) ? .notImageOrText : .tooLarge(.text)))
            }
        }
        let data: Data
        do {
            data = try Data(contentsOf: path.url(isDirectory: false))
        } catch {
            return .done(.failure(.unreadable(readReason(error))))
        }
        if data.isEmpty { return .done(.failure(.empty)) }
        let hint = imageType(ofExtension: (path.string as NSString).pathExtension)  // path-border
        switch guess {
        case .image:
            return image(data, typeHint: hint, physicalMemory: physicalMemory) ?? .done(.failure(.notAnImage))
        case .text:
            return .done(text(data, rtf: isRTF(path)).map { .success($0) } ?? .failure(.unknownEncoding))
        case .unknown, .other:
            if let image = image(data, typeHint: hint, physicalMemory: physicalMemory) { return image }
            // The file may have grown since its size was read.
            if Int64(data.count) > CopyContents.textLimit { return .done(.failure(.tooLarge(.text))) }
            if let text = text(data, rtf: false) { return .done(.success(text)) }
            return .done(.failure(.notImageOrText))
        }
    }

    /// Why a read failed, in a sentence: the system's error under Foundation's, or Foundation's own words.
    nonisolated static func readReason(_ error: any Error) -> String {
        let error = error as NSError
        if let posix = error.userInfo[NSUnderlyingErrorKey] as? NSError, posix.domain == NSPOSIXErrorDomain {
            return Errno.readReason(of: Int32(truncatingIfNeeded: posix.code))
        }
        if error.domain == NSPOSIXErrorDomain { return Errno.readReason(of: Int32(truncatingIfNeeded: error.code)) }
        return error.localizedFailureReason ?? error.localizedDescription
    }

    /// The image type a file's extension names, which ImageIO is told to try first: a Sony ARW, read without it, is
    /// taken for a TIFF that has no picture. Nil for an extension that names no image.
    nonisolated static func imageType(ofExtension ext: String) -> String? {
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext), type.conforms(to: .image) else { return nil }
        return type.identifier
    }

    /// Whether the file's first bytes are those of an image ImageIO knows, without reading the file whole.
    private nonisolated static func looksLikeImage(_ path: DiskPath) -> Bool {
        guard let source = CGImageSourceCreateWithURL(path.url(isDirectory: false) as CFURL, nil),
            let type = CGImageSourceGetType(source) as String?
        else { return false }
        return CopyContents.isImageType(type)
    }

    /// Whether the file's first bytes say it isn't text that is copied: a zero byte among them, or the mark of an
    /// encoding that isn't read.
    private nonisolated static func isBinary(_ path: DiskPath) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path.string) else { return false }  // path-border
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4096), !head.isEmpty else { return false }
        if head.starts(with: [0xFF, 0xFE, 0x00, 0x00]) || head.starts(with: [0x00, 0x00, 0xFE, 0xFF]) { return true }
        if head.starts(with: [0xFF, 0xFE]) || head.starts(with: [0xFE, 0xFF]) { return false }
        return head.contains(0)
    }

    private nonisolated static func isRTF(_ path: DiskPath) -> Bool {
        let ext = (path.string as NSString).pathExtension  // path-border
        return UTType(filenameExtension: ext)?.conforms(to: .rtf) ?? false
    }

    /// The image in `data`, read as `typeHint` first where given (the type its file's extension names), with a PNG
    /// copy for any format but PNG and JPEG, as large as the viewer makes a picture whole (`PictureWholeRules`: 50
    /// megapixels and 16,384 pixels on a side, a RAW by the Mac's memory): a larger one is its own bytes alone, as
    /// decoding a 20,000-pixel scan whole for its PNG took 5 GB and 10 s. A RAW within them is handed back to have
    /// its PNG made in its turn (`rawPNG`). Nil when ImageIO can't open it.
    nonisolated static func image(
        _ data: Data, typeHint: String? = nil, physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
    ) -> Read? {
        let options = typeHint.map { [kCGImageSourceTypeIdentifierHint: $0] as CFDictionary }
        guard let source = CGImageSourceCreateWithData(data as CFData, options), CGImageSourceGetCount(source) > 0,
            let type = CGImageSourceGetType(source) as String?, CopyContents.isImageType(type)
        else { return nil }
        let own = Read.done(.success(.image(type: type, data: data, png: nil)))
        guard CopyContents.needsPNGCopy(type) else { return own }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
        let isRaw = UTType(type)?.conforms(to: .rawImage) == true
        guard width > 0, height > 0 else { return nil }
        guard makesPNG(width: width, height: height, isRaw: isRaw, physicalMemory: physicalMemory) else { return own }
        if isRaw { return .raw(type: type, data: data) }
        guard let png = png(source, width: width, height: height) else { return nil }
        return .done(.success(.image(type: type, data: data, png: png)))
    }

    /// Whether a picture of `width` × `height` gets a PNG copy: within the viewer's rules for making one whole.
    nonisolated static func makesPNG(width: Int, height: Int, isRaw: Bool, physicalMemory: UInt64) -> Bool {
        let size = CGSize(width: width, height: height)
        return PictureWholeRules().allowsSize(
            size, isRaw: isRaw, pixels: size.width * size.height, physicalMemory: physicalMemory)
    }

    /// A RAW's PNG copy, rendered from its data at all its pixels: nil when it can't be.
    nonisolated static func rawPNG(_ data: Data, type: String) -> Data? {
        guard
            let source = CGImageSourceCreateWithData(
                data as CFData, [kCGImageSourceTypeIdentifierHint: type] as CFDictionary),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return png(source, width: width, height: height)
    }

    /// The first image of `source`, `width` × `height`, as PNG, at its full size and turned the way its orientation
    /// says.
    private nonisolated static func png(_ source: CGImageSource, width: Int, height: Int) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return out as Data
    }

    /// The text in `data`; an RTF file is read for its text and kept for its styles.
    nonisolated static func text(_ data: Data, rtf: Bool) -> FileContents? {
        if rtf {
            guard
                let styled = try? NSAttributedString(
                    data: data, options: [.documentType: NSAttributedString.DocumentType.rtf],
                    documentAttributes: nil)
            else { return nil }
            return .text(styled.string, rtf: data)
        }
        return CopyContents.decodeText(data).map { .text($0, rtf: nil) }
    }

    /// Puts it on `pasteboard` as one item, its richest type first; `concealed` marks it as private, as password
    /// managers mark what they copy. Off the main thread too, the clipboard opened by its name there.
    nonisolated func write(to pasteboard: NSPasteboard, concealed: Bool) -> PasteboardWrite {
        let item = NSPasteboardItem()
        switch self {
        case .image(let type, let data, let png):
            item.setData(data, forType: NSPasteboard.PasteboardType(type))
            if let png { item.setData(png, forType: .png) }
        case .text(let string, let rtf):
            if let rtf { item.setData(rtf, forType: .rtf) }
            item.setString(string, forType: .string)
        }
        if concealed { item.setData(Data(), forType: NSPasteboard.PasteboardType(PasteAsFile.concealedType)) }
        let emptied = pasteboard.clearContents()
        let wrote = pasteboard.writeObjects([item])
        guard pasteboard.changeCount == emptied else { return .overtaken }
        return wrote ? .written(changeCount: emptied) : .refused
    }
}

/// What came of writing on the system's clipboard.
enum PasteboardWrite: Equatable, Sendable {
    /// It holds what was written, at this change count.
    case written(changeCount: Int)
    /// Something else was copied as it was written, and is what it holds.
    case overtaken
    /// The clipboard refused it.
    case refused
}
