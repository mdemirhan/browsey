// Reading a picture for the viewer off the main thread: its header, a RAW's embedded JPEG, the picture made at the
// screen's size, and a part of it at its own pixels
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// A picture made ready to draw. Unchecked as a `CGImage` is made off the main thread and only read after.
struct DecodedPicture: @unchecked Sendable {
    let image: CGImage
    /// Made with the light above white a gain map or a ProRAW holds, to show with the display's extra brightness.
    let isHDR: Bool

    /// What it takes in memory.
    var bytes: Int { image.bytesPerRow * image.height }
}

/// What a picture file says of itself, read without decoding it.
struct PictureHeader: Equatable, Sendable {
    /// Its size in pixels, upright as its orientation turns it: what 100% shows.
    var pixelSize: CGSize
    var isRaw = false
    /// ImageIO reads the file; false for a RAW from a camera macOS doesn't know, whose embedded JPEG is found by the
    /// file's own structure.
    var readsInImageIO = true
    /// A RAW an iPhone made as ProRAW, which holds light above white.
    var isProRaw = false
    /// It has a gain map, which holds light above white.
    var hasGainMap = false
    /// Frames of an animation, shown one after another; 1 for a still picture.
    var frames = 1
    var facts = PictureFacts()
    /// Its rating, as its XMP says (its sidecars' and its own); nil for none.
    var rating: XMPRating?
    /// The turn a sidecar gives a RAW, an EXIF orientation 1 to 8, in place of the RAW's own: the size above is turned
    /// by it, and every picture of it made so. Nil where no sidecar turns it.
    var sidecarTurn: UInt8?

    /// A JPEG, HEIC or TIFF still picture, which Auto-Adjust may adjust (`adjusts`).
    var isAdjustablePhoto = false

    /// Whether it has light above white to show where the display can.
    var holdsHDR: Bool { hasGainMap || isProRaw }

    /// Whether Auto-Adjust, on, adjusts this picture that isn't a RAW: a JPEG, HEIC or TIFF, where `auto` covers them, and
    /// not one shown in HDR, which is shown as the camera made it. Shown in HDR is taken from the setting (`showsHDR`),
    /// not the display, so a picture is the same on every display.
    func adjusts(_ auto: AutoAdjustOptions, showsHDR: Bool) -> Bool {
        !isRaw && isAdjustablePhoto && auto.pictures == .rawJPEGAndHEIC && !(showsHDR && hasGainMap)
    }
}

/// Reads pictures for the viewer, each call off the main thread: ImageIO for the header, a RAW's embedded JPEG and a
/// picture decoded at the screen's size; Core Image for a RAW rendered and for a part shown at 100%.
enum PictureReader {
    /// One context for every rendering, as making one is costly; it keeps no images between renderings.
    static let context = CIContext(options: [.cacheIntermediates: false, .name: "viewer"])

    private static var sourceOptions: CFDictionary { [kCGImageSourceShouldCache: false] as CFDictionary }

    /// Whether a file of this extension is a picture the viewer shows: the system is asked once for each extension
    /// (`PreviewFacts.kind`), as Compare and the files made ahead ask for every file of a folder.
    static func isPicture(extension ext: String) -> Bool {
        PreviewFacts.kind(ofExtension: ext) == .picture
    }

    /// Whether the file at `path` is a picture the viewer shows, by its extension.
    static func isPicture(path: DiskPath) -> Bool {
        isPicture(extension: String(path.ext.dropFirst()))
    }

    /// Whether a file of this extension is a camera's RAW file.
    static func isRaw(extension ext: String) -> Bool {
        UTType(filenameExtension: ext)?.conforms(to: .rawImage) == true
    }

    // MARK: The header

    /// The file's header; nil for a file ImageIO can't read, which may still be a RAW with an embedded JPEG
    /// (`unsupportedRawHeader`). `sidecars`: its sidecars as its folder's listing pairs them, where known
    /// (`XMPLookup.summary`).
    static func header(_ url: URL, path: DiskPath, sidecars: [DirectoryEntry]? = nil) -> PictureHeader? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions), CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, sourceOptions) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        // Its sidecars beside it and its own XMP: a few small files, read once for the picture shown.
        let xmp = XMPLookup.summary(ofPicture: path, listed: sidecars)
        let orientation = xmp?.orientation.map(Int.init) ?? properties[kCGImagePropertyOrientation] as? Int ?? 1
        let upright =
            (5...8).contains(orientation)
            ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        var header = PictureHeader(pixelSize: upright)
        header.rating = xmp?.rating
        header.sidecarTurn = xmp?.orientation
        header.facts = facts(properties)
        let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init)
        header.isRaw = type?.conforms(to: .rawImage) == true || isRaw(extension: url.pathExtension)
        if header.isRaw {
            header.isProRaw = header.facts.make?.hasPrefix("Apple") == true
        } else {
            header.hasGainMap = PictureGainMap.has(source, at: 0)
            let animates = type.map { [UTType.gif, .png, .webP].contains(where: $0.conforms) } ?? false
            if animates { header.frames = CGImageSourceGetCount(source) }
            // Not one with transparency (a cutout): its clear parts would be metered as black, and its subject
            // brightened as far as Auto-Adjust goes.
            header.isAdjustablePhoto =
                type.map { [UTType.jpeg, .heic, .heif, .tiff].contains(where: $0.conforms) } ?? false
                && (properties[kCGImagePropertyHasAlpha] as? Bool) != true
        }
        return header
    }

    /// The header of a RAW from a camera ImageIO doesn't know, and the JPEG in it found by the file's structure, which
    /// `embedded` takes rather than reading the file again: its size is that JPEG's, if it has one.
    static func unsupportedRaw(
        _ url: URL, path: DiskPath, sidecars: [DirectoryEntry]? = nil
    ) -> (header: PictureHeader, jpeg: Data)? {
        guard isRaw(extension: url.pathExtension), let jpeg = embeddedJPEGData(url),
            let source = CGImageSourceCreateWithData(jpeg as CFData, sourceOptions),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, sourceOptions) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        let xmp = XMPLookup.summary(ofPicture: path, listed: sidecars)
        let orientation = xmp?.orientation.map(Int.init) ?? properties[kCGImagePropertyOrientation] as? Int ?? 1
        var header = PictureHeader(
            pixelSize: (5...8).contains(orientation)
                ? CGSize(width: height, height: width) : CGSize(width: width, height: height))
        header.rating = xmp?.rating
        header.sidecarTurn = xmp?.orientation
        header.isRaw = true
        header.readsInImageIO = false
        header.facts = facts(properties)
        return (header, jpeg)
    }

    /// The areas the camera focused on, as the file at `url` records them (`FocusAreas`), turned upright as the
    /// picture is drawn: by a sidecar's turn where `header` gives one, else by the file's orientation, with
    /// whether the reader knows where its camera records them. Its header and its maker's notes are read, a few KB,
    /// never its pixels.
    static func focusAreas(_ url: URL, header: PictureHeader) -> FocusReading {
        let sidecarTurn = header.sidecarTurn
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions), CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, sourceOptions) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else {
            // A picture ImageIO doesn't read (an SVG AppKit draws) has no camera to record a point; a RAW from a camera
            // macOS doesn't know may, unread.
            return FocusReading(areas: [], knowsCamera: !header.isRaw)
        }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        func numbers(_ value: Any?) -> [Int]? { (value as? [NSNumber])?.map(\.intValue) }
        let facts = FocusAreas.Facts(
            make: tiff[kCGImagePropertyTIFFMake] as? String, model: tiff[kCGImagePropertyTIFFModel] as? String,
            subjectArea: numbers(exif[kCGImagePropertyExifSubjectArea]),
            subjectLocation: numbers(exif[kCGImagePropertyExifSubjectLocation]),
            storedSize: CGSize(width: width, height: height),
            orientation: sidecarTurn.map(Int.init) ?? properties[kCGImagePropertyOrientation] as? Int ?? 1)
        guard let bytes = FileBytes(url: url) else {
            return FocusReading(areas: FocusAreas.exifAreas(facts), knowsCamera: false)
        }
        var reading = FocusAreas.reading(bytes, facts: facts)
        reading.areas.sort { ($0.target.x, $0.target.y) < ($1.target.x, $1.target.y) }
        return reading
    }

    /// The copy of the picture Scores works on, `PictureScores.scoredSide` pixels on its longest side whatever size it
    /// is shown at, upright as it is drawn: a RAW's embedded JPEG where it has one that large (the same whichever
    /// version is drawn), else `drawn` made smaller, or decoded again at that size where `drawn` is smaller (one of
    /// several shown).
    static func scored(_ url: URL, header: PictureHeader, drawn: CGImage) -> CGImage {
        let side = PictureScores.scoredSide
        // A RAW macOS can't decode draws its embedded JPEG already, found by scanning the file: scored as drawn,
        // rather than the file scanned again.
        if header.isRaw, !header.readsInImageIO { return shrunk(drawn, to: side) }
        // A RAW's embedded JPEG, where it is large enough and framed as the picture drawn (a camera's crop or aspect
        // setting can frame it otherwise, which would put the faces' boxes off over the RAW rendered).
        if header.isRaw, let embedded = embedded(url, header: header, longestSide: side)?.image,
            max(embedded.width, embedded.height) >= side * 2 / 3,
            abs(CGFloat(embedded.width) / CGFloat(embedded.height) - CGFloat(drawn.width) / CGFloat(drawn.height))
                < 0.01 * CGFloat(drawn.width) / CGFloat(drawn.height)
        {
            return shrunk(embedded, to: side)
        }
        // Drawn smaller than the copy (one of several shown, a small pane) and the file larger: decoded again at
        // the copy's size, where ImageIO decodes a smaller picture without the whole (a JPEG, a HEIF); a PNG or a
        // TIFF would be decoded whole, so the picture drawn is scored as it is.
        let fileSide = Int(max(header.pixelSize.width, header.pixelSize.height))
        let drawnSide = max(drawn.width, drawn.height)
        if !header.isRaw, drawnSide < min(side, fileSide), decodesSmall(url),
            let decoded = rendered(url, header: header, longestSide: side, hdr: false, develop: .plain)?.image
        {
            return shrunk(decoded, to: side)
        }
        return shrunk(drawn, to: side)
    }

    /// Whether ImageIO decodes the file at `url` at a smaller size without decoding it whole: a JPEG, a HEIF.
    private static func decodesSmall(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .jpeg) || type.conforms(to: .heif) || type.conforms(to: .heic)
    }

    /// `image` no larger than `side` on its longest side, in 8 bits of sRGB: as it is where it is that small already.
    static func shrunk(_ image: CGImage, to side: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > side else { return image }
        let scale = CGFloat(side) / CGFloat(longest)
        let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    /// What the EXIF and TIFF fields say of how it was taken.
    static func facts(_ properties: [CFString: Any]) -> PictureFacts {
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let aux = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]
        func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
        // Trimmed, and nil where it is empty, as the Info panel reads it: a camera that writes the field empty or
        // blank names its lens only in EXIF's auxiliary dictionary.
        func text(_ value: Any?) -> String? {
            let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return text?.isEmpty == false ? text : nil
        }
        let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.intValue
        return PictureFacts(
            make: tiff[kCGImagePropertyTIFFMake] as? String, model: tiff[kCGImagePropertyTIFFModel] as? String,
            lens: text(exif[kCGImagePropertyExifLensModel]) ?? text(aux[kCGImagePropertyExifAuxLensModel]),
            exposureTime: number(exif[kCGImagePropertyExifExposureTime]),
            fNumber: number(exif[kCGImagePropertyExifFNumber]), iso: iso,
            focalLength: number(exif[kCGImagePropertyExifFocalLength]),
            focalLength35: number(exif[kCGImagePropertyExifFocalLenIn35mmFilm]),
            taken: exif[kCGImagePropertyExifDateTimeOriginal] as? String)
    }

    // MARK: The embedded JPEG

    /// A RAW's embedded JPEG, the camera's own picture of it, no larger than `longestSide`: ImageIO gives the preview
    /// the file holds without rendering the RAW, and nil for a RAW that holds none, which is then rendered as any RAW
    /// is, one at a time (`PictureVersions.lacksEmbedded`). Read from the file's own structure for a camera ImageIO
    /// doesn't know, or `found` there already with its header (`unsupportedRaw`).
    static func embedded(_ url: URL, header: PictureHeader, longestSide: Int, found: Data? = nil) -> DecodedPicture? {
        // A sidecar's turn takes the place of the file's own: the picture is taken as it is kept, and turned.
        let turn = header.sidecarTurn
        func turned(_ image: CGImage) -> DecodedPicture? {
            guard let turn else { return DecodedPicture(image: image, isHDR: false) }
            return PictureTurn.turned(image, orientation: turn).map { DecodedPicture(image: $0, isHDR: false) }
        }
        func options(always: Bool, side: Int) -> CFDictionary {
            [
                kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
                kCGImageSourceCreateThumbnailFromImageAlways: always,
                kCGImageSourceCreateThumbnailWithTransform: turn == nil,
                kCGImageSourceThumbnailMaxPixelSize: max(1, side), kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary
        }
        if header.readsInImageIO {
            // Only the preview the file holds. Both keys that make a thumbnail from the image itself are said to be
            // off: with `Always` left out, ImageIO decodes the sensor's data of a RAW that holds no preview (54 to 70
            // ms for one of 24 megapixels), outside the turn RAWs take to be rendered. And it is asked a pixel smaller
            // than the RAW at most: asked at the RAW's own size or more, ImageIO decodes that data whatever the keys
            // say, where a preview the RAW's size is only made a pixel smaller.
            let own = Int(max(header.pixelSize.width, header.pixelSize.height))
            let side = own > 1 ? min(longestSide, own - 1) : longestSide
            guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
                let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options(always: false, side: side))
            else { return nil }
            return turned(image)
        }
        // A camera ImageIO doesn't know: the JPEG found in it is the picture, decoded at the size asked.
        guard let jpeg = found ?? embeddedJPEGData(url),
            let source = CGImageSourceCreateWithData(jpeg as CFData, sourceOptions)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options(always: true, side: longestSide)).flatMap(turned)
    }

    /// The largest JPEG in the file that ImageIO reads, found by its structure (`EmbeddedJPEG`), and copied out of it.
    /// The file is mapped only where the system takes that to be safe: on a card or a server, one pulled out or gone
    /// while it is scanned would end the app as a page of it is reached, so there it is read whole instead.
    private static func embeddedJPEGData(_ url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        for range in EmbeddedJPEG.candidates(in: data) {
            let jpeg = data.subdata(in: range)
            if let source = CGImageSourceCreateWithData(jpeg as CFData, sourceOptions),
                CGImageSourceGetStatus(source) == .statusComplete, CGImageSourceGetCount(source) > 0
            {
                return jpeg
            }
        }
        return nil
    }

    // MARK: The picture

    /// Core Image's RAW filter for the file, turned as a sidecar says where one does; nil for a camera macOS doesn't
    /// know.
    static func rawFilter(_ url: URL, header: PictureHeader) -> CIRAWFilter? {
        guard header.isRaw, header.readsInImageIO, let filter = CIRAWFilter(imageURL: url) else { return nil }
        if let turn = header.sidecarTurn, let orientation = CGImagePropertyOrientation(rawValue: UInt32(turn)) {
            filter.orientation = orientation
        }
        guard let extent = filter.outputImage?.extent, !extent.isEmpty, !extent.isInfinite else { return nil }
        return filter
    }

    /// The picture whole, no larger than `longestSide`: a RAW rendered by Core Image from its data with what `develop`
    /// applies, any other decoded by ImageIO at that size; nil for a RAW macOS can't render. `hdr`: with the light
    /// above white it holds, for a display that shows it.
    static func rendered(
        _ url: URL, header: PictureHeader, longestSide: Int, hdr: Bool, develop: RawDevelop
    ) -> DecodedPicture? {
        if header.isRaw {
            guard let filter = screenFilter(url, header: header, longestSide: longestSide) else { return nil }
            return render(filter, part: nil, hdr: hdr && header.isProRaw, develop: develop)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, longestSide), kCGImageSourceShouldCacheImmediately: true,
        ]
        let wantsHDR = hdr && header.hasGainMap
        if wantsHDR { options[kCGImageSourceDecodeRequest] = kCGImageSourceDecodeToHDR }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            // A kind ImageIO reads only as a whole (a vector picture): AppKit draws it at the size.
            return drawnByAppKit(url, longestSide: longestSide)
        }
        return DecodedPicture(image: image, isHDR: wantsHDR && image.contentHeadroom > 1)
    }

    /// A picture only AppKit draws (an SVG, an EPS), drawn at `longestSide`.
    private static func drawnByAppKit(_ url: URL, longestSide: Int) -> DecodedPicture? {
        guard let image = NSImage(contentsOf: url), image.isValid, image.size.width > 0, image.size.height > 0 else {
            return nil
        }
        let scale = CGFloat(longestSide) / max(image.size.width, image.size.height)
        var rect = CGRect(
            origin: .zero, size: CGSize(width: image.size.width * scale, height: image.size.height * scale))
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil).map {
            DecodedPicture(image: $0, isHDR: false)
        }
    }

    /// A RAW's filter set to render it no larger than `longestSide`; nil for a RAW macOS can't render.
    private static func screenFilter(_ url: URL, header: PictureHeader, longestSide: Int) -> CIRAWFilter? {
        guard let filter = rawFilter(url, header: header), let native = filter.outputImage?.extent.size else {
            return nil
        }
        filter.scaleFactor = Float(min(1, CGFloat(longestSide) / max(native.width, native.height, 1)))
        return filter
    }

    /// A RAW rendered at the screen's size, no larger than `longestSide`: with `edits`, the edits found saved for it
    /// (`RawDevelop.savedEdits`), where there are some, else Auto-Adjust where `auto` (the app's choices, nil with it
    /// off), else as macOS renders it; with what was applied, kept with the file's pictures so its part at 100% and its
    /// whole are rendered the same way. Auto-adjusted, the exposure is metered first and set in the RAW filter, then the
    /// picture is rendered in half floats so the adjustment doesn't band, then analyzed and adjusted; the picture before
    /// the adjustment is never shown.
    ///
    /// The exposure is metered on the embedded JPEG, where its faces are found too, as rendering a RAW costs its whole
    /// decode each time (about 0.35 s), and a picture already decoded costs 10 to 30 ms to meter; the camera's JPEG
    /// reads about 0.19 EV brighter than macOS renders the RAW, which is taken off (`embeddedBrighter`). The RAW
    /// rendered is metered again: where it asks for more than `rawDisagrees` beyond what the JPEG gave (a camera that
    /// underexposes the RAW to keep its highlights, a preview with another app's edits), it is rendered again with the
    /// RAW's own reading. With no JPEG to meter (none, too small, framed otherwise), the RAW is rendered, metered, and
    /// rendered again where the exposure changes. A ProRAW shown in HDR is adjusted in color and tone only: the meter
    /// reads standard range, and would take its light above white for highlights to bring down.
    static func developed(
        _ url: URL, header: PictureHeader, longestSide: Int, hdr: Bool, edits: FoundEdits?, auto: AutoAdjustOptions?
    ) -> (picture: DecodedPicture?, develop: RawDevelop) {
        guard edits == nil, let auto else {
            let develop = RawDevelop(edits: edits, auto: nil)
            return (rendered(url, header: header, longestSide: longestSide, hdr: hdr, develop: develop), develop)
        }
        guard let filter = screenFilter(url, header: header, longestSide: longestSide) else { return (nil, .plain) }
        let wantsHDR = hdr && header.isProRaw
        if wantsHDR { filter.extendedDynamicRangeAmount = 1 }
        let base = filter.exposure
        func renderedAt(_ ev: Float) -> CIImage? {
            filter.exposure = base + ev
            return filter.outputImage.flatMap { halfFloats($0, hdr: wantsHDR) }.map { CIImage(cgImage: $0) }
        }
        var reading = ExposureReading.notAdjusted
        var kept: CIImage?
        if auto.exposure != .off, !wantsHDR {
            let shape = filter.outputImage.map { $0.extent.width / max($0.extent.height, 1) } ?? 0
            let jpeg = embedded(url, header: header, longestSide: meterFacesSide).map(\.image).flatMap {
                image -> CGImage? in
                guard max(image.width, image.height) >= meterFacesSide * 3 / 5 else { return nil }
                let own = CGFloat(image.width) / CGFloat(image.height)
                return abs(own - shape) < 0.01 * shape ? image : nil
            }
            var faces: [PictureFace] = []
            var brightest: Float?
            func read(_ frame: MeterFrame) -> ExposureReading {
                if brightest == nil, ExposureMeter.needsBrightest(frame, options: auto) {
                    brightest = brightestPastWhite(url, header: header)
                }
                return ExposureMeter.reading(of: frame, faces: faces, options: auto, brightest: brightest)
            }
            if let jpeg, let frame = meterFrame(CIImage(cgImage: jpeg), divide: embeddedBrighter) {
                if auto.exposure == .faces { faces = FaceFinder.boxes(in: jpeg) }
                reading = read(frame)
                kept = renderedAt(reading.ev)
                // The RAW as rendered, its exposure taken back out, metered as the JPEG was: by its middle tones,
                // as a highlight the rendering clipped, taken back out, would read darker than it is and let the
                // RAW's own reading raise it further (with Compensation, faces let to whiten the background).
                if let shown = kept, let own = meterFrame(shown, divide: reading.ev),
                    abs(ExposureMeter.middleTones(own) - ExposureMeter.middleTones(frame)) > rawDisagrees
                {
                    reading = read(own)
                    kept = renderedAt(reading.ev)
                }
            } else if let plain = renderedAt(0), let frame = meterFrame(plain, divide: 0) {
                if auto.exposure == .faces, let small = smallImage(plain, side: meterFacesSide) {
                    faces = FaceFinder.boxes(in: small)
                }
                reading = read(frame)
                kept = reading.ev == 0 ? plain : renderedAt(reading.ev)
            }
        } else {
            kept = renderedAt(0)
        }
        guard let kept else { return (nil, .plain) }
        let develop = RawDevelop(
            edits: nil,
            auto: AutoAdjustment.analyzing(
                kept, exposure: reading, exposureInFilter: true, colorAndTone: auto.colorAndTone))
        // Rendered with the exposure: what is left to apply is the filters.
        return (render(develop.auto?.applyFilters(to: kept) ?? kept, hdr: wantsHDR), develop)
    }

    /// A JPEG, HEIC or TIFF decoded at the screen's size, no larger than `longestSide`, adjusted by Auto-Adjust as `auto`
    /// says: metered (its faces found on it), its exposure applied, then Core Image's adjustment of it, in half floats
    /// so it doesn't band; `decoded`, where it was decoded already. Nil picture where it can't be read. A picture shown
    /// in HDR is never asked for here (`PictureHeader.adjusts`).
    static func adjusted(
        _ url: URL, header: PictureHeader, longestSide: Int, auto: AutoAdjustOptions, decoded: DecodedPicture? = nil
    ) -> (picture: DecodedPicture?, develop: RawDevelop) {
        guard
            let picture = decoded
                ?? rendered(url, header: header, longestSide: longestSide, hdr: false, develop: .plain)
        else { return (nil, .plain) }
        let image = CIImage(cgImage: picture.image)
        var reading = ExposureReading.notAdjusted
        if auto.exposure != .off, let frame = meterFrame(image, divide: 0) {
            var faces: [PictureFace] = []
            if auto.exposure == .faces, let small = smallImage(image, side: meterFacesSide) {
                faces = FaceFinder.boxes(in: small)
            }
            // Nothing past white in a JPEG: what is white stays so, and it is never darkened to save it.
            reading = ExposureMeter.reading(of: frame, faces: faces, options: auto, brightest: nil)
        }
        guard reading.ev != 0 || auto.colorAndTone else { return (picture, .plain) }
        let exposed =
            reading.ev == 0 ? image : image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: reading.ev])
        guard let half = halfFloats(exposed, hdr: false) else { return (picture, .plain) }
        let kept = CIImage(cgImage: half)
        guard
            let auto = AutoAdjustment.analyzing(
                kept, exposure: reading, exposureInFilter: false, colorAndTone: auto.colorAndTone)
        else { return (picture, .plain) }
        // Decoded with the exposure applied already: what is left to apply is the filters.
        return (render(auto.applyFilters(to: kept), hdr: false) ?? picture, RawDevelop(edits: nil, auto: auto))
    }

    // MARK: Metering

    /// How much brighter a camera's embedded JPEG reads than macOS renders its RAW: 0.187 EV, the median over the 62
    /// RAWs of the owner's test pictures (docs/records/auto-exposure.md, Part 0).
    static let embeddedBrighter: Float = 0.187
    /// How far the RAW rendered may read from its embedded JPEG's reading before it is rendered again with its own.
    static let rawDisagrees: Float = 0.5
    /// The size faces are looked for at: groups' faces are too small to find on the meter's frame.
    static let meterFacesSide = 1024
    /// The size a picture is metered at.
    static let meterSide: CGFloat = 384

    /// `image` made small and read as linear luminance for the meter, divided by `divide` stops (an exposure applied
    /// taken back out, a JPEG's brightness over its RAW's); nil where it can't be rendered.
    static func meterFrame(_ image: CIImage, divide: Float) -> MeterFrame? {
        let scale = min(1, meterSide / max(image.extent.width, image.extent.height, 1))
        let small = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        let extent = small.extent.integral
        let (width, height) = (Int(extent.width), Int(extent.height))
        guard width > 0, height > 0, let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else {
            return nil
        }
        var pixels = [Float](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes {
            context.render(
                small, toBitmap: $0.baseAddress!, rowBytes: width * 16, bounds: extent, format: .RGBAf,
                colorSpace: linear)
        }
        let factor = Float(pow(2, -Double(divide)))
        var luminance = [Float](repeating: 0, count: width * height)
        for index in luminance.indices {
            let at = index * 4
            let value = 0.2126 * pixels[at] + 0.7152 * pixels[at + 1] + 0.0722 * pixels[at + 2]
            luminance[index] = max(0, value) * factor
        }
        return MeterFrame(luminance: luminance, width: width, height: height)
    }

    /// How far past white the brightest 1% of a RAW goes, rendered small with the light above white it holds: asked
    /// only where the whole frame would be darkened to save highlights, as it costs a rendering of its own.
    private static func brightestPastWhite(_ url: URL, header: PictureHeader) -> Float? {
        guard let filter = screenFilter(url, header: header, longestSide: Int(meterSide)) else { return nil }
        filter.extendedDynamicRangeAmount = 1
        return filter.outputImage.flatMap { meterFrame($0, divide: 0) }?.brightest
    }

    /// `image` drawn no larger than `side`, in 8 bits, for Vision.
    private static func smallImage(_ image: CIImage, side: Int) -> CGImage? {
        let scale = min(1, CGFloat(side) / max(image.extent.width, image.extent.height, 1))
        let small = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        let space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        return context.createCGImage(small, from: small.extent.integral, format: .RGBA8, colorSpace: space)
    }

    /// `image` rendered in half floats, in the space a picture shown is made in.
    private static func halfFloats(_ image: CIImage, hdr: Bool) -> CGImage? {
        let name = hdr ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.displayP3
        guard let space = CGColorSpace(name: name) else { return nil }
        return context.createCGImage(
            image, from: image.extent.integral, format: .RGBAh, colorSpace: space, deferred: false)
    }

    /// The part `rect` of the picture at its own pixels (in its upright pixels, from the top left), for a picture
    /// zoomed past the size it was decoded at, or at `resolution`, a share of them: a RAW rendered from its data with
    /// what `develop` applies, as its picture at the screen's size was, any other decoded and cut (`upright`; a part
    /// of a JPEG of 144 megapixels took 0.1 s and 0.5 GB while it was made).
    static func part(
        _ url: URL, header: PictureHeader, rect: CGRect, hdr: Bool, resolution: CGFloat = 1,
        develop: RawDevelop
    ) -> DecodedPicture? {
        let bounds = CGRect(origin: .zero, size: header.pixelSize)
        let wanted = rect.integral.intersection(bounds)
        guard !wanted.isEmpty else { return nil }
        // Core Image's places are from the bottom left.
        let flipped = CGRect(
            x: wanted.minX, y: bounds.height - wanted.maxY, width: wanted.width, height: wanted.height)
        let resolution = min(max(resolution, 0.01), 1)
        if header.isRaw {
            // The RAW rendered may crop the sensor's edges that ImageIO counts: the part is taken in proportion, of
            // the RAW rendered at the share of its pixels asked for.
            guard let filter = rawFilter(url, header: header) else { return nil }
            if resolution < 1 { filter.scaleFactor = Float(resolution) }
            guard let native = filter.outputImage?.extent else { return nil }
            let (sx, sy) = (native.width / bounds.width, native.height / bounds.height)
            let part = CGRect(
                x: native.minX + flipped.minX * sx, y: native.minY + flipped.minY * sy, width: flipped.width * sx,
                height: flipped.height * sy)
            return render(filter, part: part, hdr: hdr && header.isProRaw, develop: develop)
        }
        let wantsHDR = hdr && header.hasGainMap
        // Auto-adjusted (a JPEG, HEIC or TIFF, never one shown in HDR): the whole read, adjusted, then cut, as an adjustment
        // that looks around each pixel would come out otherwise at the part's edges.
        let auto = wantsHDR ? nil : develop.auto
        if !wantsHDR, auto == nil, let cut = jpegPart(url, upright: wanted, resolution: resolution) { return cut }
        let read =
            wantsHDR
            ? CIImage(contentsOf: url, options: [.applyOrientationProperty: true, .expandToHDR: true])
            : upright(url)
        guard let read else { return nil }
        let image = auto.map { $0.apply(to: read) } ?? read
        let part = image.cropped(to: flipped)
        guard resolution < 1 else { return render(part, hdr: wantsHDR) }
        // Cut first, then made smaller, its edges carried on so none comes out dark: only the part is read.
        let size = CGSize(
            width: max(1, (flipped.width * resolution).rounded()),
            height: max(1, (flipped.height * resolution).rounded()))
        let smaller = part.transformed(by: CGAffineTransform(translationX: -flipped.minX, y: -flipped.minY))
            .clampedToExtent()
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: resolution])
            .cropped(to: CGRect(origin: .zero, size: size))
        return render(smaller, hdr: wantsHDR)
    }

    /// The part `wanted` of a JPEG (in its upright pixels, from the top left) at `resolution`: decoded by ImageIO a
    /// half, a quarter or an eighth as large where the share asked has no more pixels than that, cut where the file
    /// stores it and drawn upright alone in Display P3, then made the size asked by Core Image's Lanczos where it is
    /// larger still. Read whole by Core Image, a part 4500 by 3000 of a JPEG of 147 megapixels took 250 to 380 MB
    /// while it was made, whatever share of it was asked. Nil for a file that isn't a JPEG
    /// ImageIO reads.
    private static func jpegPart(_ url: URL, upright wanted: CGRect, resolution: CGFloat) -> DecodedPicture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
            let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init), type.conforms(to: .jpeg),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, sourceOptions) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        // The largest step ImageIO decodes a JPEG smaller by that still has every pixel of the share asked.
        let factor = [8, 4, 2].first { CGFloat($0) * resolution <= 1 } ?? 1
        var options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if factor > 1 { options[kCGImageSourceSubsampleFactor] = factor }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else { return nil }
        let stored = CGSize(width: width, height: height)
        let inStored = PictureAreaGeometry.storedRect(ofUpright: wanted, stored: stored, orientation: orientation)
        let (sx, sy) = (CGFloat(image.width) / stored.width, CGFloat(image.height) / stored.height)
        let cut = CGRect(
            x: inStored.minX * sx, y: inStored.minY * sy, width: inStored.width * sx, height: inStored.height * sy
        ).integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !cut.isEmpty, let part = image.cropping(to: cut),
            let space = CGColorSpace(name: CGColorSpace.displayP3),
            let drawn = PictureTurn.drawn(part, orientation: UInt8(clamping: orientation), in: space)
        else { return nil }
        let size = CGSize(
            width: max(1, (wanted.width * resolution).rounded()), height: max(1, (wanted.height * resolution).rounded())
        )
        // Decoded at the size asked already: as it is.
        guard drawn.width != Int(size.width) || drawn.height != Int(size.height) else {
            return DecodedPicture(image: drawn, isHDR: false)
        }
        // Made the size asked, its edges carried on so none comes out dark.
        let scale = size.height / CGFloat(drawn.height)
        let aspect = (size.width / CGFloat(drawn.width)) / scale
        let smaller = CIImage(cgImage: drawn).clampedToExtent()
            .applyingFilter(
                "CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: aspect]
            )
            .cropped(to: CGRect(origin: .zero, size: size))
        return render(smaller, hdr: false)
    }

    /// The picture whole at all its pixels, as `part` makes it.
    static func whole(_ url: URL, header: PictureHeader, hdr: Bool, develop: RawDevelop) -> DecodedPicture? {
        part(url, header: header, rect: CGRect(origin: .zero, size: header.pixelSize), hdr: hdr, develop: develop)
    }

    /// A RAW rendered once whole at all its pixels, and its picture at the screen's size, no larger than
    /// `longestSide`, made from that whole rather than by a second rendering, which costs much more
    /// (measurements: `docs/records/whole-pictures.md`).
    /// Nil for a RAW macOS can't render; the whole alone nil where it adds nothing to the picture at the screen's size.
    /// `develop` is applied to both: one that needs the picture analyzed first (Auto-Adjust) is never asked for here,
    /// as its analysis is of the picture at the screen's size.
    static func renderedWithWhole(
        _ url: URL, header: PictureHeader, longestSide: Int, hdr: Bool, develop: RawDevelop
    ) -> (rendered: DecodedPicture, whole: DecodedPicture?)? {
        guard header.isRaw, let filter = rawFilter(url, header: header) else { return nil }
        let wantsHDR = hdr && header.isProRaw
        // Not rendered whole (memory for so many pixels refused): rendered at the screen's size as before, so a RAW
        // macOS renders is never taken for one it doesn't.
        guard let whole = render(filter, part: nil, hdr: wantsHDR, develop: develop) else {
            return rendered(url, header: header, longestSide: longestSide, hdr: hdr, develop: develop).map { ($0, nil) }
        }
        // Made no larger than the screen's size: it is that picture, and no whole is drawn over it.
        guard max(whole.image.width, whole.image.height) > longestSide else { return (whole, nil) }
        // Made smaller it couldn't be: the picture at the screen's size is rendered as before, never the whole in its
        // place, which would be kept with the pictures at many times their size.
        guard let smaller = smaller(whole, longestSide: longestSide) else {
            return rendered(url, header: header, longestSide: longestSide, hdr: hdr, develop: develop).map { ($0, nil) }
        }
        return (smaller, whole)
    }

    /// `picture` made smaller, its longer side `longestSide` pixels, as sharp as Core Image's Lanczos makes it, its
    /// edges carried on so none comes out dark; with the light above white it holds.
    private static func smaller(_ picture: DecodedPicture, longestSide: Int) -> DecodedPicture? {
        let width = CGFloat(picture.image.width)
        let height = CGFloat(picture.image.height)
        let scale = CGFloat(longestSide) / max(width, height)
        let size = CGSize(
            width: max(1, (width * scale).rounded()), height: max(1, (height * scale).rounded()))
        let made = CIImage(cgImage: picture.image).clampedToExtent()
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
            .cropped(to: CGRect(origin: .zero, size: size))
        return render(made, hdr: picture.isHDR)
    }

    /// The picture upright, as Core Image reads it: a JPEG decoded by ImageIO and handed to Core Image, any other kind
    /// read by Core Image itself. For a JPEG as fast as Core Image reading the file, and far faster for one of 50
    /// megapixels saved without chroma subsampling (4:4:4, as exports at the highest quality are), which Core Image
    /// reads slowly from about 47 megapixels up (`docs/records/whole-pictures.md`).
    private static func upright(_ url: URL) -> CIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions),
            let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init), type.conforms(to: .jpeg),
            let image = CGImageSourceCreateImageAtIndex(source, 0, sourceOptions)
        else { return CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, sourceOptions) as? [CFString: Any]
        let orientation =
            (properties?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) ?? .up
        return CIImage(cgImage: image).oriented(orientation)
    }

    /// The RAW `filter` renders, with what `develop` applies, cut to `part` where it is one.
    private static func render(_ filter: CIRAWFilter, part: CGRect?, hdr: Bool, develop: RawDevelop) -> DecodedPicture?
    {
        if hdr { filter.extendedDynamicRangeAmount = 1 }
        develop.prepare(filter)
        guard var output = filter.outputImage else { return nil }
        if !develop.isPlain {
            let native = filter.nativeSize
            output = develop.apply(
                to: output, scale: CGFloat(filter.scaleFactor), longestSide: max(native.width, native.height))
        }
        if let part { output = output.cropped(to: part) }
        return render(output, hdr: hdr)
    }

    private static func render(_ image: CIImage, hdr: Bool) -> DecodedPicture? {
        let extent = image.extent.integral
        guard !extent.isEmpty, !extent.isInfinite else { return nil }
        if hdr, let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3),
            let made = context.createCGImage(image, from: extent, format: .RGBAh, colorSpace: space, deferred: false)
        {
            // Tagged with how far above white it goes, so the display shows it with its extra brightness.
            let headroom = image.contentHeadroom > 1 ? image.contentHeadroom : made.calculatedContentHeadroom
            let tagged = CGImageCreateCopyWithContentHeadroom(headroom, made) ?? made
            return DecodedPicture(image: tagged, isHDR: true)
        }
        let space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        return context.createCGImage(image, from: extent, format: .RGBA8, colorSpace: space, deferred: false).map {
            DecodedPicture(image: $0, isHDR: false)
        }
    }
}

/// What the histogram and the exposure warnings show of a picture shown, made off the main thread from the picture
/// as it is drawn (the embedded JPEG or the RAW rendered).
struct PictureAnalysis: @unchecked Sendable {
    let histogram: PictureHistogram
    /// Red over blown highlights and blue over blocked shadows, clear elsewhere, the picture's shape; nil with
    /// nothing marked, or when not asked for.
    let marks: CGImage?

    /// The longest side the histogram is counted at: enough for its shape, and quick.
    static let histogramSide = 512
    /// The longest side the marks are made at, drawn over the picture whatever its zoom.
    static let marksSide = 2048

    /// The histogram of `image`, and its marks when `withMarks`.
    static func of(_ image: CGImage, withMarks: Bool) -> PictureAnalysis? {
        guard let small = pixels(of: image, longestSide: histogramSide) else { return nil }
        let histogram = small.data.withUnsafeBytes {
            PictureHistogram(rgba: $0, width: small.width, height: small.height, bytesPerRow: small.width * 4)
        }
        guard withMarks, histogram.blown + histogram.blocked > 0,
            let large = pixels(of: image, longestSide: marksSide)
        else { return PictureAnalysis(histogram: histogram, marks: nil) }
        var marks = Data(count: large.width * large.height * 4)
        let marked = marks.withUnsafeMutableBytes { target in
            large.data.withUnsafeBytes { source in
                ExposureMarks.draw(
                    rgba: source, width: large.width, height: large.height, bytesPerRow: large.width * 4, into: target)
            }
        }
        guard marked > 0, let provider = CGDataProvider(data: marks as CFData),
            let image = CGImage(
                width: large.width, height: large.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: large.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return PictureAnalysis(histogram: histogram, marks: nil) }
        return PictureAnalysis(histogram: histogram, marks: image)
    }

    /// The longest side focus peaking's marks are made at, for the picture drawn and for a part at its own pixels: a
    /// screen's width and more, which a part of what shows at 100% fits in.
    static let peakingSide = 4096

    /// Focus peaking's marks of `image`, its shape, made at its own size up to `peakingSide`; nil with nothing marked.
    static func focusMarks(of image: CGImage) -> CGImage? {
        // Bound as the one owner of the pixels, so writing the marks into them copies nothing.
        guard case (var marks, let width, let height)? = pixels(of: image, longestSide: peakingSide) else { return nil }
        // The marks are made in the picture's pixels, in place: one picture's worth of memory, not two.
        let marked = marks.withUnsafeMutableBytes { rgba in
            FocusPeaking.mark(rgba: rgba, width: width, height: height, bytesPerRow: width * 4)
        }
        guard marked > 0, let provider = CGDataProvider(data: marks as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// `image` drawn in 8-bit sRGB, no larger than `longestSide`: what a histogram and the marks read, light above
    /// white counted as white.
    private static func pixels(of image: CGImage, longestSide: Int) -> (data: Data, width: Int, height: Int)? {
        let scale = min(1, Double(longestSide) / Double(max(image.width, image.height, 1)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        var data = Data(count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (data, width, height) : nil
    }
}
