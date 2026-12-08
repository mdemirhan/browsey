import BrowseyFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Converts one picture with ImageIO: into another format, smaller, without its metadata or its location.
public enum ImageConverter {
    public enum Failure: Error, Equatable, Sendable {
        /// The disk refused: why, in a sentence of its own ("You don’t have permission to read it.").
        case unreadable(String)
        /// Named as an image, and not one ImageIO can open.
        case notAnImage
        /// Smaller than the exact size asked for, which only enlarging could meet.
        case tooSmall(PixelSize)
        /// ImageIO couldn't write it in that format.
        case notWritten
    }

    /// The picture's size turned upright (as its sidecar turns a RAW), and what the sheet notes of it, read from the
    /// file's header (and a gain map's description); nil when it isn't an image ImageIO opens.
    public static func info(ofImageAt path: String) -> ImageInfo? {
        guard let source = openSource(path), let header = header(source, path: path) else { return nil }
        return ImageInfo(
            size: uprightSize(header), hasAlpha: header.properties[kCGImagePropertyHasAlpha] as? Bool ?? false,
            hasGainMap: hasGainMap(source, header.index), frameCount: CGImageSourceGetCount(source))
    }

    /// The infos of many pictures, in order, read on a queue of their own: a slow disk then holds none of Swift's
    /// cooperative threads, which ImageIO's AV1 encoder needs for AVIF.
    public static func infos(_ paths: [String]) async -> [ImageInfo?] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: paths.map(info(ofImageAt:)))
            }
        }
    }

    /// The new file's bytes.
    public static func convert(_ path: String, _ options: ImageConversionOptions) throws(Failure) -> Data {
        guard access(path, R_OK) == 0 else { throw .unreadable(Errno.readReason(of: errno)) }
        guard let source = openSource(path), let header = header(source, path: path) else { throw .notAnImage }
        let upright = uprightSize(header)
        guard let target = ImageConversion.targetSize(upright, options.size) else { throw .tooSmall(upright) }
        let format = options.format
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, format.typeIdentifier as CFString, 1, nil)
        else { throw .notWritten }

        var properties: [CFString: Any] = [:]
        if format.hasQuality {
            properties[kCGImageDestinationLossyCompressionQuality] = min(max(options.quality, 0), 1)
        }
        if !format.keepsTransparency {
            properties[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1)
        }
        let hdr = format.keepsHDR && hasGainMap(source, header.index)
        // AVIF keeps no orientation: an upright copy is written instead, or a portrait photo comes out on its side.
        // An HDR photo is decoded to its full range and its gain map made again, as ImageIO's own carrying of a gain
        // map from one format to another loses an ISO one (HEIC to JPEG).
        // A place named only in the XMP (the caption data's newer fields, which no dictionary of ImageIO's holds) is
        // carried along by a picture written from its file whatever it is told: the location goes with the tags then.
        // A RAW its sidecar turns otherwise than the file does is drawn upright as the sidecar says, as written from
        // its file it would keep the file's turn.
        let redraw =
            target != upright || (format == .avif && header.orientation != 1) || hdr || header.isTurnedBySidecar
            || (options.keepMetadata && options.removeLocation && namesAPlaceInXMPAlone(source, header.index))
            // A TIFF written from a HEIC or an AVIF as it is comes out uncompressed, whatever it is asked: drawn
            // again, it is compressed as every other TIFF is.
            || (format == .tiff && !Self.writesCompressedTIFFAsItIs(source))

        if redraw {
            let image = try picture(source, header, upright: upright, target: target, hdr: hdr)
            properties[kCGImagePropertyOrientation] = 1
            if hdr { properties[kCGImageDestinationEncodeRequest] = kCGImageDestinationEncodeToISOGainmap }
            if format == .tiff { properties[kCGImagePropertyTIFFDictionary] = tiffDictionary([:]) }
            if let metadata = metadata(source, header.index, options, newSize: target) {
                CGImageDestinationAddImageAndMetadata(destination, image, metadata, properties as CFDictionary)
            } else {
                CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            }
        } else if options.keepMetadata {
            // The picture as it is, its metadata, orientation and color profile with it.
            properties.merge(removedLocation(options)) { _, new in new }
            if format == .tiff { properties[kCGImagePropertyTIFFDictionary] = tiffDictionary(header.properties) }
            CGImageDestinationAddImageFromSource(destination, source, header.index, properties as CFDictionary)
        } else {
            // The picture alone, decoded at its size: written from its file, ImageIO carries over every kind of
            // metadata it holds, and keeps some (a TIFF's tags, a PNG's text, the XMP) even when each dictionary is
            // told to go. The decoded picture keeps its color profile and depth; its orientation and resolution are
            // written again.
            let decode = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let image = CGImageSourceCreateImageAtIndex(source, header.index, decode) else { throw .notAnImage }
            properties[kCGImagePropertyOrientation] = header.orientation
            for key in [kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] {
                if let dpi = header.properties[key] { properties[key] = dpi }
            }
            if format == .tiff { properties[kCGImagePropertyTIFFDictionary] = tiffDictionary([:]) }
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination), readsBack(out as Data) else {
            // A picture whose data can't be decoded at all (a PNG cut short) still opens with its size: written as it
            // is, the other encoders fail on it, and JPEG's writes a file with no picture in it and says it did. Which
            // of the two failed is told by decoding the picture, only now that the writing has.
            throw decodes(source, header.index) ? .notWritten : .notAnImage
        }
        return out as Data
    }

    /// Whether a file just written is one ImageIO reads back: its picture made again, not decoded (about a millisecond
    /// for a 45 MP photo, against the hundreds its encoding takes).
    private static func readsBack(_ data: Data) -> Bool {
        guard let written = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(written) > 0
        else { return false }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        return CGImageSourceCreateImageAtIndex(written, CGImageSourceGetPrimaryImageIndex(written), options) != nil
    }

    /// Whether the picture decodes to any pixels: one whose data is cut short gives none, though its header is read.
    /// A whole decode, for after a failure only.
    private static func decodes(_ source: CGImageSource, _ index: Int) -> Bool {
        let options = [kCGImageSourceShouldCache: true, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, index, options)?.dataProvider?.data != nil
    }

    // MARK: Reading

    struct Header {
        var index: Int
        var width: Int
        var height: Int
        /// The EXIF orientation the picture is shown upright by: a RAW's sidecar's, where one turns it, else the file's.
        var orientation: Int
        /// The file's own.
        var fileOrientation: Int
        var properties: [CFString: Any]

        /// A sidecar turns it otherwise than the file does.
        var isTurnedBySidecar: Bool { orientation != fileOrientation }
    }

    private static func openSource(_ path: String) -> CGImageSource? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(DiskPath(path).url(isDirectory: false) as CFURL, options),
            CGImageSourceGetCount(source) > 0,
            let type = CGImageSourceGetType(source) as String?, CopyContents.isImageType(type)
        else { return nil }
        return source
    }

    /// The primary picture's header: the first frame of an animation or the first page of a TIFF. A RAW turned in
    /// Lightroom or Bridge, its turn kept in a sidecar beside it, is turned as the sidecar says in place of its own,
    /// as the app shows it everywhere (`XMPLookup.turn`, the sidecar read again once it changed).
    private static func header(_ source: CGImageSource, path: String) -> Header? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        let own = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let orientation = XMPLookup.turn(ofPicture: path).map(Int.init) ?? own
        return Header(
            index: index, width: width, height: height, orientation: orientation, fileOrientation: own,
            properties: properties)
    }

    /// Orientations 5 to 8 turn the picture a quarter, so its width and height trade places.
    private static func uprightSize(_ header: Header) -> PixelSize {
        (5...8).contains(header.orientation)
            ? PixelSize(width: header.height, height: header.width)
            : PixelSize(width: header.width, height: header.height)
    }

    private static func hasGainMap(_ source: CGImageSource, _ index: Int) -> Bool {
        CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, index, kCGImageAuxiliaryDataTypeISOGainMap) != nil
            || CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, index, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
    }

    // MARK: The picture

    /// The picture upright at exactly `target`. ImageIO scales it as it decodes, keeping its shape, its longest side
    /// at the size asked; when its other side doesn't round as `target`'s does, or `target` is of another shape, it is
    /// drawn at `target` from a copy at least that large each way.
    private static func picture(
        _ source: CGImageSource, _ header: Header, upright: PixelSize, target: PixelSize, hdr: Bool
    ) throws(Failure) -> CGImage {
        func decoded(longestSide: Int) throws(Failure) -> CGImage {
            var options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(longestSide, 1), kCGImageSourceShouldCacheImmediately: true,
            ]
            if hdr { options[kCGImageSourceDecodeRequest] = kCGImageSourceDecodeToHDR }
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, header.index, options as CFDictionary)
            else { throw .notAnImage }
            return image
        }
        // A picture in CMYK or in gray is drawn in its own color space, so it stays what it was: ImageIO's scaled
        // copy of it comes in RGB.
        if !hdr, let own = try inItsOwnSpace(source, header, at: target) { return own }
        if header.isTurnedBySidecar { return try turnedBySidecar(source, header, target: target, hdr: hdr) }
        let longest = upright.longestSide
        func ceiling(_ numerator: Int, _ denominator: Int) -> Int { (numerator + denominator - 1) / denominator }
        // `target`'s side along the picture's longest, and the longest side of the smallest copy each of whose sides
        // is at least `target`'s.
        let along = upright.width >= upright.height ? target.width : target.height
        let covering = min(
            longest,
            max(ceiling(target.width * longest, upright.width), ceiling(target.height * longest, upright.height)))
        var image = try decoded(longestSide: min(along, covering))
        if image.width == target.width, image.height == target.height { return image }
        // The shorter side rounded the other way, or another shape: drawn from a copy at least as large each way.
        if image.width < target.width || image.height < target.height {
            image = try decoded(longestSide: covering)
        }
        if image.width < target.width || image.height < target.height {
            image = try decoded(longestSide: min(covering + 1, longest))
        }
        return try drawn(image, at: target)
    }

    /// A RAW its sidecar turns otherwise than its file does, upright as the sidecar says at exactly `target`: decoded as
    /// it is stored (ImageIO would turn it as the file says), at least as large each way as `target` turned back, then
    /// drawn turned.
    private static func turnedBySidecar(
        _ source: CGImageSource, _ header: Header, target: PixelSize, hdr: Bool
    ) throws(Failure) -> CGImage {
        let stored = PixelSize(width: header.width, height: header.height)
        let wanted =
            (5...8).contains(header.orientation) ? PixelSize(width: target.height, height: target.width) : target
        let longest = stored.longestSide
        func ceiling(_ numerator: Int, _ denominator: Int) -> Int { (numerator + denominator - 1) / denominator }
        let covering = min(
            longest,
            max(ceiling(wanted.width * longest, stored.width), ceiling(wanted.height * longest, stored.height)))
        func decoded(longestSide: Int) throws(Failure) -> CGImage {
            var options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: false,
                kCGImageSourceThumbnailMaxPixelSize: max(longestSide, 1), kCGImageSourceShouldCacheImmediately: true,
            ]
            if hdr { options[kCGImageSourceDecodeRequest] = kCGImageSourceDecodeToHDR }
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, header.index, options as CFDictionary)
            else { throw .notAnImage }
            return image
        }
        var image = try decoded(longestSide: covering)
        if image.width < wanted.width || image.height < wanted.height {
            image = try decoded(longestSide: min(covering + 1, longest))
        }
        return try drawn(image, at: target, orientation: header.orientation)
    }

    /// A picture in CMYK, or in gray with no transparency, upright at `size` in its own color space; nil for any
    /// other, which `picture` scales as ImageIO decodes it. It is decoded whole and drawn turned as its orientation
    /// says, at 8 bits a color.
    private static func inItsOwnSpace(
        _ source: CGImageSource, _ header: Header, at size: PixelSize
    ) throws(Failure) -> CGImage? {
        let model = header.properties[kCGImagePropertyColorModel] as? String
        guard model == kCGImagePropertyColorModelCMYK as String || model == kCGImagePropertyColorModelGray as String
        else { return nil }
        let whole = [kCGImageSourceShouldCache: false] as CFDictionary
        // One of more than 8 bits a color keeps its depth the other way, in RGB.
        guard let image = CGImageSourceCreateImageAtIndex(source, header.index, whole), let space = image.colorSpace,
            image.bitsPerComponent <= 8, space.model == .cmyk || (space.model == .monochrome && isOpaque(image)),
            let context = CGContext(
                data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: turn(context, header.orientation, toFill: size))
        guard let result = context.makeImage() else { throw .notWritten }
        return result
    }

    /// Turns `context`, `size` upright, so that the picture as stored, drawn in the rect returned, comes out upright as
    /// the EXIF `orientation` says. The picture as stored lies on its side for the orientations 5 to 8.
    private static func turn(_ context: CGContext, _ orientation: Int, toFill size: PixelSize) -> CGRect {
        let width = CGFloat(size.width)
        let height = CGFloat(size.height)
        var rect = CGRect(x: 0, y: 0, width: width, height: height)
        let sideways = CGRect(x: 0, y: 0, width: height, height: width)
        switch orientation {
        case 2:
            context.translateBy(x: width, y: 0)
            context.scaleBy(x: -1, y: 1)
        case 3:
            context.translateBy(x: width, y: height)
            context.rotate(by: .pi)
        case 4:
            context.translateBy(x: 0, y: height)
            context.scaleBy(x: 1, y: -1)
        case 5, 8:
            context.translateBy(x: width, y: 0)
            context.rotate(by: .pi / 2)
            rect = sideways
        case 6, 7:
            context.translateBy(x: 0, y: height)
            context.rotate(by: -.pi / 2)
            rect = sideways
        default: break
        }
        if orientation == 5 || orientation == 7 {
            context.translateBy(x: height, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        return rect
    }

    private static func isOpaque(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: true
        default: false
        }
    }

    /// The picture drawn at `size`, whatever its shape, in its own color space when that is RGB (sRGB otherwise), and
    /// turned upright as the EXIF `orientation` says (`size` is upright). One with no transparency is drawn without
    /// any, so it doesn't come out with an alpha channel it never had.
    private static func drawn(_ image: CGImage, at size: PixelSize, orientation: Int = 1) throws(Failure) -> CGImage {
        let deep = image.bitsPerComponent > 8
        let own = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        let space = own ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let alpha = (isOpaque(image) ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue
        let info: UInt32 =
            deep
            ? alpha | CGBitmapInfo.floatComponents.rawValue | CGImageByteOrderInfo.order16Little.rawValue
            : alpha
        guard
            let context = CGContext(
                data: nil, width: size.width, height: size.height, bitsPerComponent: deep ? 16 : 8, bytesPerRow: 0,
                space: space, bitmapInfo: info)
        else { throw .notWritten }
        context.interpolationQuality = .high
        context.draw(image, in: turn(context, orientation, toFill: size))
        guard let result = context.makeImage() else { throw .notWritten }
        return result
    }

    // MARK: Metadata

    /// The tags that say how the source's own pixels are stored, which a picture drawn again doesn't keep: ImageIO
    /// writes its own (a TIFF's compression among them, which `tiffDictionary` asks for).
    private static var storageTags: [String] {
        [
            "tiff:ImageWidth", "tiff:ImageLength", "tiff:TileWidth", "tiff:TileLength", "tiff:Compression",
            "tiff:PhotometricInterpretation", "tiff:BitsPerSample", "tiff:SamplesPerPixel", "tiff:PlanarConfiguration",
            "tiff:YCbCrSubSampling", "tiff:YCbCrPositioning", "exif:ColorSpace",
        ]
    }

    /// Where a picture was taken, as its caption data names it (IPTC, and the XMP that mirrors it): the city, the
    /// state, the country and the place in the city. They go with the GPS position.
    private static var locationNameKeys: [CFString] {
        [
            kCGImagePropertyIPTCCity, kCGImagePropertyIPTCProvinceState,
            kCGImagePropertyIPTCCountryPrimaryLocationName, kCGImagePropertyIPTCCountryPrimaryLocationCode,
            kCGImagePropertyIPTCSubLocation, kCGImagePropertyIPTCContentLocationName,
            kCGImagePropertyIPTCContentLocationCode,
        ]
    }

    /// For a picture written as it is with its metadata: the location to take out of it (null removes a key, in the
    /// caption data and in the XMP that says the same).
    private static func removedLocation(_ options: ImageConversionOptions) -> [CFString: Any] {
        var removed: [CFString: Any] = [:]
        if options.removeLocation {
            removed[kCGImagePropertyGPSDictionary] = kCFNull
            var names: [CFString: Any] = [:]
            for key in locationNameKeys { names[key] = kCFNull }
            removed[kCGImagePropertyIPTCDictionary] = names
        }
        return removed
    }

    /// For a picture drawn again: the source's metadata, now upright and of its new size, and without the location
    /// when it goes. It is read as XMP, which holds every kind ImageIO reads (the camera's, the caption data, a PNG's
    /// text, the XMP of its own), as the picture written as it is keeps them; nil when there is none to keep.
    private static func metadata(
        _ source: CGImageSource, _ index: Int, _ options: ImageConversionOptions, newSize: PixelSize
    ) -> CGImageMetadata? {
        guard options.keepMetadata, let read = CGImageSourceCopyMetadataAtIndex(source, index, nil),
            let metadata = CGImageMetadataCreateMutableCopy(read)
        else { return nil }
        var removed = storageTags
        var removedTags: [CGImageMetadataTag] = []
        var rebuiltTags: [CGImageMetadataTag] = []
        if options.removeLocation {
            // The GPS position, the places only the XMP names, the place names where ImageIO keeps the caption
            // data's in the XMP, and any of them inside a tag of the XMP's own (a camera's struct, an array of them).
            CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, tag in
                if isCameraPosition(tag) {
                    removed.append(path as String)
                } else if isPlaceInXMPAlone(tag) {
                    removedTags.append(tag)
                } else if let left = withoutLocation(tag) {
                    if left !== tag { rebuiltTags.append(left) }
                } else {
                    removedTags.append(tag)
                }
                return true
            }
            for key in locationNameKeys {
                guard
                    let tag = CGImageMetadataCopyTagMatchingImageProperty(
                        metadata, kCGImagePropertyIPTCDictionary, key),
                    let prefix = CGImageMetadataTagCopyPrefix(tag), let name = CGImageMetadataTagCopyName(tag)
                else { continue }
                removed.append("\(prefix):\(name)")
            }
        }
        for path in removed { CGImageMetadataRemoveTagWithPath(metadata, nil, path as CFString) }
        for tag in removedTags {
            guard let path = topLevelPath(tag) else { continue }
            CGImageMetadataRemoveTagWithPath(metadata, nil, path)
        }
        for tag in rebuiltTags {
            guard let path = topLevelPath(tag) else { continue }
            CGImageMetadataSetTagWithPath(metadata, nil, path, tag)
        }
        CGImageMetadataSetValueMatchingImageProperty(
            metadata, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFOrientation, 1 as CFNumber)
        if CGImageMetadataCopyTagMatchingImageProperty(
            metadata, kCGImagePropertyExifDictionary, kCGImagePropertyExifPixelXDimension) != nil
        {
            CGImageMetadataSetValueMatchingImageProperty(
                metadata, kCGImagePropertyExifDictionary, kCGImagePropertyExifPixelXDimension,
                newSize.width as CFNumber)
            CGImageMetadataSetValueMatchingImageProperty(
                metadata, kCGImagePropertyExifDictionary, kCGImagePropertyExifPixelYDimension,
                newSize.height as CFNumber)
        }
        return metadata
    }

    /// The caption data's newer fields for a place (IPTC Extension: the place shown, the place the picture was made
    /// in), which are kept in the XMP alone.
    private static let placeNamespace = "http://iptc.org/std/Iptc4xmpExt/2008-02-29/"
    private static let placeNames: Set<String> = ["LocationShown", "LocationCreated"]

    /// Also a position a camera wrote under a name of its own (a drone's "GpsLatitude" and "GpsLongitude"): any tag
    /// outside the camera's standard ones whose name says GPS, latitude or longitude.
    private static func isPlaceInXMPAlone(_ tag: CGImageMetadataTag) -> Bool {
        guard let namespace = CGImageMetadataTagCopyNamespace(tag) as String?,
            let name = CGImageMetadataTagCopyName(tag) as String?
        else { return false }
        if namespace == placeNamespace { return placeNames.contains(name) }
        guard namespace != kCGImageMetadataNamespaceExif as String else { return false }
        let lowered = name.lowercased()
        return lowered.hasPrefix("gps") || lowered.contains("latitude") || lowered.contains("longitude")
    }

    /// One of the camera's standard GPS tags (the EXIF ones, kept in the XMP as `exif:GPS…`).
    private static func isCameraPosition(_ tag: CGImageMetadataTag) -> Bool {
        CGImageMetadataTagCopyNamespace(tag) as String? == kCGImageMetadataNamespaceExif as String
            && (CGImageMetadataTagCopyName(tag) as String?)?.hasPrefix("GPS") == true
    }

    /// The tag with every part of the location inside it taken out, at any depth: a latitude in a struct of a camera's
    /// own, a position in an array of shots. The same tag when it holds none; a tag made again without them when it
    /// held some; nil when it is one itself, or held nothing else. Made again rather than taken out by its path, as
    /// ImageIO's removal of a tag inside another crashes (macOS 27); one that can't be made again goes whole.
    private static func withoutLocation(_ tag: CGImageMetadataTag) -> CGImageMetadataTag? {
        if isCameraPosition(tag) || isPlaceInXMPAlone(tag) { return nil }
        let value: CFTypeRef
        switch CGImageMetadataTagCopyValue(tag) {
        case let fields as [String: Any]:
            var left: [String: Any] = [:]
            var changed = false
            for (name, field) in fields {
                guard let inner = metadataTag(field) else {
                    left[name] = field
                    continue
                }
                let kept = withoutLocation(inner)
                if kept !== inner { changed = true }
                if let kept { left[name] = kept }
            }
            guard changed else { return tag }
            guard !left.isEmpty else { return nil }
            value = left as CFDictionary
        case let items as [Any]:
            var left: [Any] = []
            var changed = false
            for item in items {
                guard let inner = metadataTag(item) else {
                    left.append(item)
                    continue
                }
                let kept = withoutLocation(inner)
                if kept !== inner { changed = true }
                if let kept { left.append(kept) }
            }
            guard changed else { return tag }
            guard !left.isEmpty else { return nil }
            value = left as CFArray
        default:
            return tag
        }
        guard let namespace = CGImageMetadataTagCopyNamespace(tag), let name = CGImageMetadataTagCopyName(tag)
        else { return nil }
        return CGImageMetadataTagCreate(
            namespace, CGImageMetadataTagCopyPrefix(tag), name, CGImageMetadataTagGetType(tag), value)
    }

    /// A struct's field or an array's item, when it is a tag, as ImageIO gives them.
    private static func metadataTag(_ value: Any) -> CGImageMetadataTag? {
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == CGImageMetadataTagGetTypeID() else { return nil }
        return unsafeDowncast(object, to: CGImageMetadataTag.self)
    }

    /// A top-level tag's path, by the prefix the tag itself has: its namespace may be one ImageIO has no prefix of its
    /// own for.
    private static func topLevelPath(_ tag: CGImageMetadataTag) -> CFString? {
        guard let prefix = CGImageMetadataTagCopyPrefix(tag), let name = CGImageMetadataTagCopyName(tag)
        else { return nil }
        return "\(prefix):\(name)" as CFString
    }

    /// Whether the picture's XMP names a place in one of those fields, or holds any part of the location inside a tag
    /// of its own: a picture written as it is would carry it along, as only the GPS and the caption data's
    /// dictionaries are told to go.
    private static func namesAPlaceInXMPAlone(_ source: CGImageSource, _ index: Int) -> Bool {
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, index, nil) else { return false }
        var found = false
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { _, tag in
            found = !isCameraPosition(tag) && withoutLocation(tag) !== tag
            return !found
        }
        return found
    }

    /// Whether ImageIO compresses a TIFF it writes from this file as it is: it does from the kinds it has long
    /// written TIFFs from.
    private static func writesCompressedTIFFAsItIs(_ source: CGImageSource) -> Bool {
        guard let type = CGImageSourceGetType(source) as String? else { return false }
        return ["public.jpeg", "public.png", "public.tiff", "com.compuserve.gif"].contains(type)
    }

    /// A TIFF's own dictionary, compressed with LZW: uncompressed, a photo is about 3 bytes a pixel.
    private static func tiffDictionary(_ properties: [CFString: Any]) -> [CFString: Any] {
        var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        tiff[kCGImagePropertyTIFFCompression] = 5
        return tiff
    }
}
