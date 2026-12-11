// The demo project's photos for the README: each .jpg in the folder given becomes the picture of that name in the
// folder of photos given second (tools/capture/readme/photos, public-domain pictures: SOURCES.md there says where each
// came from), and its PDF a real photographic contact sheet built from those pictures. Each file keeps its date. Run by
// scripts/readme-screenshots.sh on its copy of the project. A .jpg with no picture of its name stops the run.
// The pictures have no camera details of their own, so each copy is given made-up ones (a camera, a lens, an exposure
// and the time it was taken, a few minutes before its date), for the captions, the viewer's info and Date Taken to
// show.
//
// Extra modes used by scripts/readme-screenshots.sh for individual scenes:
//   --field-guide <out.pdf> <photo.jpg>  a two-page guide, mostly text with the photo small beside it, for the
//                                        Viewer's PDF picture
//   --burst <dest-folder> <src-folder>   copy every .jpg in <src-folder> into <dest-folder> with consecutive-second EXIF
//   --tag <tag-name> <file...>           attach a macOS Finder tag to each given file
//   --place <dest-folder> <src-folder>   copy every .jpg in <src-folder> into <dest-folder> with the camera details,
//                                        and the focus point, its details.json gives it (tools/capture/help/photos)
//   --rating <stars> <picture...>        write an XMP sidecar beside each picture with that rating (-1 is rejected), as
//                                        Lightroom, Capture One and Bridge write one
//   --split [--stacked] [--at <share>] <before.png> <after.png> <out.png> [<first label> <second label>]
//                                        two shots of one window put together: the window as in <after>, its picture
//                                        the left half of <before>'s and the right half of <after>'s (with --stacked,
//                                        the top half and the bottom half), with a divider and the labels ("Before"
//                                        and "After" at first) over each half; --at puts the divider that far across
//                                        (or down) the picture, the middle (0.5) at first
import AppKit
import ImageIO

func contactSheet(from pictures: URL, names: [String]) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let consumer = CGDataConsumer(data: data), let pdf = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return Data() }
    pdf.beginPDFPage(nil)

    // Warm white paper background
    pdf.setFillColor(NSColor(white: 0.985, alpha: 1).cgColor)
    pdf.fill(box)

    let graphics = NSGraphicsContext(cgContext: pdf, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics

    // Header bar
    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
        .foregroundColor: NSColor(white: 0.14, alpha: 1),
    ]
    let subAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 10, weight: .regular),
        .foregroundColor: NSColor(white: 0.45, alpha: 1),
    ]
    ("LIGHTHOUSE" as NSString).draw(at: NSPoint(x: 44, y: 742), withAttributes: titleAttrs)
    let subtitle = "Field Photos · Contact Sheet" as NSString
    let subSize = subtitle.size(withAttributes: subAttrs)
    subtitle.draw(at: NSPoint(x: 612 - 44 - subSize.width, y: 745), withAttributes: subAttrs)

    pdf.setStrokeColor(NSColor(white: 0.84, alpha: 1).cgColor)
    pdf.setLineWidth(0.75)
    pdf.move(to: CGPoint(x: 44, y: 730))
    pdf.addLine(to: CGPoint(x: 568, y: 730))
    pdf.strokePath()

    // 3 columns x 4 rows of real thumbnails from tools/capture/readme/photos
    let cols = 3
    let rows = 4
    let marginX: CGFloat = 44
    let topY: CGFloat = 710
    let gapX: CGFloat = 18
    let gapY: CGFloat = 22
    let cellW: CGFloat = (612 - marginX * 2 - gapX * CGFloat(cols - 1)) / CGFloat(cols)
    let imgH: CGFloat = 114
    let labelH: CGFloat = 18

    let captionStyle = NSMutableParagraphStyle()
    captionStyle.alignment = .center
    captionStyle.lineBreakMode = .byTruncatingTail
    let captionAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 8.5, weight: .medium),
        .foregroundColor: NSColor(white: 0.30, alpha: 1),
        .paragraphStyle: captionStyle,
    ]

    for (idx, name) in names.prefix(cols * rows).enumerated() {
        let col = idx % cols
        let row = idx / cols
        let x = marginX + CGFloat(col) * (cellW + gapX)
        let imgBottomY = topY - CGFloat(row + 1) * imgH - CGFloat(row) * (labelH + gapY)
        let frame = CGRect(x: x, y: imgBottomY, width: cellW, height: imgH)

        // Subtle matte card behind each photo
        pdf.setFillColor(NSColor(white: 0.94, alpha: 1).cgColor)
        pdf.fill(frame)

        let url = pictures.appendingPathComponent(name)
        if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let cg = CGImageSourceCreateThumbnailAtIndex(
                src, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 480,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                ] as CFDictionary)
        {
            let iw = CGFloat(cg.width)
            let ih = CGFloat(cg.height)
            let scale = min(frame.width / iw, frame.height / ih)
            let dw = iw * scale
            let dh = ih * scale
            let dest = CGRect(
                x: frame.midX - dw / 2,
                y: frame.midY - dh / 2,
                width: dw,
                height: dh
            )
            pdf.draw(cg, in: dest)
        }

        pdf.setStrokeColor(NSColor(white: 0.80, alpha: 1).cgColor)
        pdf.setLineWidth(0.5)
        pdf.stroke(frame)

        let stem = (name as NSString).deletingPathExtension as NSString
        stem.draw(in: CGRect(x: x, y: imgBottomY - labelH + 3, width: cellW, height: 13), withAttributes: captionAttrs)
    }

    // Footer
    let footStyle = NSMutableParagraphStyle()
    footStyle.alignment = .center
    let footAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 8.5, weight: .regular),
        .foregroundColor: NSColor(white: 0.55, alpha: 1),
        .paragraphStyle: footStyle,
    ]
    ("Page 1 of 1" as NSString).draw(in: CGRect(x: 44, y: 28, width: 524, height: 14), withAttributes: footAttrs)

    NSGraphicsContext.restoreGraphicsState()
    pdf.endPDFPage()
    pdf.closePDF()
    return data as Data
}

/// The made-up camera details of the `index`th picture, taken at `taken`.
func cameraDetails(_ index: Int, taken: Date) -> [CFString: Any] {
    let cameras = [
        ("FUJIFILM", "X-T5", "XF16-55mmF2.8 R LM WR"), ("SONY", "ILCE-7M4", "FE 24-70mm F2.8 GM II"),
        ("Canon", "Canon EOS R6m2", "RF24-105mm F4 L IS USM"),
        ("NIKON CORPORATION", "NIKON Z 6_3", "NIKKOR Z 24-120mm f/4 S"),
    ]
    let exposures: [(time: Double, fNumber: Double, iso: Int, focal: Double)] = [
        (1.0 / 250, 8, 100, 24), (1.0 / 125, 5.6, 200, 35), (1.0 / 500, 11, 100, 50), (1.0 / 60, 4, 800, 28),
        (1.0 / 1000, 8, 160, 70), (1.0 / 30, 2.8, 1600, 24), (1.0 / 320, 9, 125, 40),
    ]
    let camera = cameras[index % cameras.count]
    let exposure = exposures[index % exposures.count]
    return exifProperties(camera: camera, exposure: exposure, taken: taken)
}

func exifProperties(
    camera: (String, String, String),
    exposure: (time: Double, fNumber: Double, iso: Int, focal: Double),
    taken: Date,
    subjectArea: [Int]? = nil
) -> [CFString: Any] {
    let stamp = DateFormatter()
    stamp.locale = Locale(identifier: "en_US_POSIX")
    stamp.dateFormat = "yyyy:MM:dd HH:mm:ss"
    let when = stamp.string(from: taken)
    var exif: [CFString: Any] = [
        kCGImagePropertyExifExposureTime: exposure.time, kCGImagePropertyExifFNumber: exposure.fNumber,
        kCGImagePropertyExifISOSpeedRatings: [exposure.iso], kCGImagePropertyExifFocalLength: exposure.focal,
        kCGImagePropertyExifLensModel: camera.2, kCGImagePropertyExifDateTimeOriginal: when,
        kCGImagePropertyExifDateTimeDigitized: when, kCGImagePropertyExifExposureProgram: 3,
    ]
    // Where the camera focused, as EXIF's SubjectArea gives it: the middle, width and height of a box in the pixels.
    if let subjectArea { exif[kCGImagePropertyExifSubjectArea] = subjectArea }
    return [
        kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFMake: camera.0, kCGImagePropertyTIFFModel: camera.1,
            kCGImagePropertyTIFFDateTime: when,
        ],
        kCGImagePropertyExifDictionary: exif,
    ]
}

/// The picture in `file`, written with the given EXIF/TIFF properties at high quality.
func withProperties(_ file: URL, properties base: [CFString: Any]) throws -> Data {
    let source = try CGImageSourceCreateWithURL(file as CFURL, nil).orThrow(file)
    let data = NSMutableData()
    let type = try CGImageSourceGetType(source).orThrow(file)
    let destination = try CGImageDestinationCreateWithData(data, type, 1, nil).orThrow(file)
    var properties = base
    properties[kCGImageDestinationLossyCompressionQuality] = 0.95
    CGImageDestinationAddImageFromSource(destination, source, 0, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    return data as Data
}

/// The picture in `file`, with the camera details of the `index`th picture, taken a few minutes before `date`. Written
/// as a JPEG again at a high quality: copied as it was, the details' fractions (1/125 s, f/5.6) came out whole numbers.
func withCameraDetails(_ file: URL, index: Int, date: Date) throws -> Data {
    let taken = date.addingTimeInterval(-Double(7 + index * 3) * 60)
    return try withProperties(file, properties: cameraDetails(index, taken: taken))
}

extension Optional {
    func orThrow(_ file: URL) throws -> Wrapped {
        guard let self else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: file.path]) }
        return self
    }
}

/// What details.json says of a picture of the guide's own: the camera, lens, exposure and focus point it is given.
struct PlacedDetails: Decodable {
    /// The maker, the model and the lens.
    var camera: [String]
    /// The exposure time in seconds, the f-number, the ISO and the focal length in millimetres.
    var exposure: [Double]
    /// Where the camera focused: the middle, width and height of a box in the picture's pixels, as EXIF's SubjectArea.
    var focus: [Int]?
}

/// Copies every .jpg of `source` into `destination` with the details `source`'s details.json gives it, each taken a
/// few minutes after the one before on the morning of 2026-09-28, its date a minute after it was taken.
func place(into destination: URL, from source: URL) throws {
    let details = try JSONDecoder().decode(
        [String: PlacedDetails].self, from: Data(contentsOf: source.appendingPathComponent("details.json")))
    let names = try FileManager.default.contentsOfDirectory(atPath: source.path).filter { $0.hasSuffix(".jpg") }
        .sorted()
    let morning = ISO8601DateFormatter().date(from: "2026-09-28T07:12:00Z") ?? Date()
    for (index, name) in names.enumerated() {
        guard let about = details[name], about.camera.count == 3, about.exposure.count == 4 else {
            throw CocoaError(
                .fileReadCorruptFile, userInfo: [NSFilePathErrorKey: "details.json has nothing of \(name)"])
        }
        let taken = morning.addingTimeInterval(Double(index * 7) * 60)
        let exposure = (
            time: about.exposure[0], fNumber: about.exposure[1], iso: Int(about.exposure[2]), focal: about.exposure[3]
        )
        let data = try withProperties(
            source.appendingPathComponent(name),
            properties: exifProperties(
                camera: (about.camera[0], about.camera[1], about.camera[2]), exposure: exposure, taken: taken,
                subjectArea: about.focus))
        let target = destination.appendingPathComponent(name)
        try data.write(to: target)
        try FileManager.default.setAttributes(
            [.modificationDate: taken.addingTimeInterval(60)], ofItemAtPath: target.path)
    }
}

/// Writes `picture`'s sidecar, of its name with .xmp, rating it `stars` (-1 is rejected), with the picture's date.
func writeRating(_ stars: Int, beside picture: URL) throws {
    let packet = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmp:Rating="\(stars)"/>
        </rdf:RDF></x:xmpmeta>

        """
    let sidecar = picture.deletingPathExtension().appendingPathExtension("xmp")
    try Data(packet.utf8).write(to: sidecar)
    let date = try FileManager.default.attributesOfItem(atPath: picture.path)[.modificationDate]
    try FileManager.default.setAttributes([.modificationDate: date as Any], ofItemAtPath: sidecar.path)
}

/// The picture's rectangle in two shots of one window, in pixels from the top left: where they differ across much of a
/// row and much of a column, which the window around it (the same in both but for a badge or a button) never does.
func pictureRect(_ before: NSBitmapImageRep, _ after: NSBitmapImageRep) -> CGRect? {
    let (width, height) = (after.pixelsWide, after.pixelsHigh)
    guard before.pixelsWide == width, before.pixelsHigh == height else { return nil }
    func differs(_ x: Int, _ y: Int) -> Bool {
        guard let a = before.colorAt(x: x, y: y), let b = after.colorAt(x: x, y: y) else { return false }
        return abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
            + abs(a.blueComponent - b.blueComponent) > 0.02
    }
    // Every fourth pixel is enough to find the edges, at a quarter of the time.
    let step = 4
    var rows: [Int] = []
    for y in stride(from: 0, to: height, by: step) {
        let count = stride(from: 0, to: width, by: step).filter { differs($0, y) }.count
        if Double(count) > Double(width / step) * 0.15 { rows.append(y) }
    }
    var columns: [Int] = []
    for x in stride(from: 0, to: width, by: step) {
        let count = stride(from: 0, to: height, by: step).filter { differs(x, $0) }.count
        if Double(count) > Double(height / step) * 0.15 { columns.append(x) }
    }
    guard let top = rows.first, let bottom = rows.last, let left = columns.first, let right = columns.last else {
        return nil
    }
    return CGRect(x: left, y: top, width: right - left + step, height: bottom - top + step)
}

/// `after` with the left half of its picture taken from `before` (`stacked`, the top half), a divider between the
/// halves with a handle on it, and `labels` over each half, written as a PNG to `out`. `at`: how far across (stacked,
/// down) the picture the divider goes.
func split(
    before beforeFile: URL, after afterFile: URL, to out: URL, labels: (String, String), stacked: Bool, at: Double = 0.5
) throws {
    guard let before = NSBitmapImageRep(data: try Data(contentsOf: beforeFile)),
        let after = NSBitmapImageRep(data: try Data(contentsOf: afterFile))
    else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: afterFile.path]) }
    guard let rect = pictureRect(before, after) else {
        throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: "the two shots show no picture apart"])
    }
    let (width, height) = (after.pixelsWide, after.pixelsHigh)
    guard
        let base = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: base)
    else { throw CocoaError(.fileWriteUnknown) }
    // Drawn in pixels, from the bottom left as AppKit draws.
    let whole = NSRect(x: 0, y: 0, width: width, height: height)
    let picture = NSRect(x: rect.minX, y: CGFloat(height) - rect.maxY, width: rect.width, height: rect.height)
    // Side by side, the before is the picture's left half; stacked, its top half (the higher y, drawn from the bottom).
    let middle = (stacked ? picture.maxY - picture.height * at : picture.minX + picture.width * at).rounded()
    let beforeHalf =
        stacked
        ? NSRect(x: picture.minX, y: middle, width: picture.width, height: picture.maxY - middle)
        : NSRect(x: picture.minX, y: picture.minY, width: middle - picture.minX, height: picture.height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    after.draw(in: whole)
    NSGraphicsContext.saveGraphicsState()
    beforeHalf.clip()
    before.draw(in: whole)
    NSGraphicsContext.restoreGraphicsState()
    // The divider and its round handle, as the guide's own before-and-after draws them.
    let scale = 2.0
    NSColor.white.setFill()
    (stacked
        ? NSRect(x: picture.minX, y: middle - scale, width: picture.width, height: scale * 2)
        : NSRect(x: middle - scale, y: picture.minY, width: scale * 2, height: picture.height)).fill()
    // The handle low on the divider, clear of the subject a photo has in its middle.
    let center =
        stacked
        ? NSPoint(x: picture.minX + picture.width * 0.25, y: middle)
        : NSPoint(x: middle, y: picture.minY + picture.height * 0.25)
    let handle = NSRect(x: center.x - 18 * scale, y: center.y - 18 * scale, width: 36 * scale, height: 36 * scale)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 6 * scale
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSBezierPath(ovalIn: handle).fill()
    NSGraphicsContext.restoreGraphicsState()
    let arrows = NSBezierPath()
    for side in [-1.0, 1.0] {
        // Chevrons pointing along the way the divider moves: left and right, or up and down.
        if stacked {
            let tip = NSPoint(x: handle.midX, y: handle.midY + side * 11 * scale)
            arrows.move(to: NSPoint(x: tip.x - 6 * scale, y: tip.y - side * 6 * scale))
            arrows.line(to: tip)
            arrows.line(to: NSPoint(x: tip.x + 6 * scale, y: tip.y - side * 6 * scale))
        } else {
            let tip = NSPoint(x: handle.midX + side * 11 * scale, y: handle.midY)
            arrows.move(to: NSPoint(x: tip.x - side * 6 * scale, y: tip.y + 6 * scale))
            arrows.line(to: tip)
            arrows.line(to: NSPoint(x: tip.x - side * 6 * scale, y: tip.y - 6 * scale))
        }
    }
    arrows.lineWidth = 2.5 * scale
    arrows.lineCapStyle = .round
    arrows.lineJoinStyle = .round
    NSColor(white: 0.25, alpha: 1).setStroke()
    arrows.stroke()
    // The labels, on dark pills: at the picture's top corners side by side; stacked, at the top left of each half.
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 15 * scale, weight: .semibold), .foregroundColor: NSColor.white,
    ]
    for (text, leftSide) in [(labels.0, true), (labels.1, false)] {
        let string = text as NSString
        let size = string.size(withAttributes: attributes)
        let top = stacked && !leftSide ? middle - 2 * scale : picture.maxY
        let pill = NSRect(
            x: leftSide || stacked
                ? picture.minX + 16 * scale : picture.maxX - 16 * scale - size.width - 24 * scale,
            y: top - 16 * scale - size.height - 12 * scale, width: size.width + 24 * scale,
            height: size.height + 12 * scale)
        NSColor.black.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        string.draw(at: NSPoint(x: pill.minX + 12 * scale, y: pill.minY + 6 * scale), withAttributes: attributes)
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let data = base.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: out)
}

/// A short two-page guide, mostly text with one small photo and its caption, for the Viewer's PDF picture.
func fieldGuide(photo: URL) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let consumer = CGDataConsumer(data: data), let pdf = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return Data() }
    let ink = NSColor(white: 0.12, alpha: 1)
    let grey = NSColor(white: 0.42, alpha: 1)
    let body = NSMutableParagraphStyle()
    body.lineSpacing = 3.5
    body.paragraphSpacing = 9
    let bodyAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont(name: "Georgia", size: 11) ?? NSFont.systemFont(ofSize: 11), .foregroundColor: ink,
        .paragraphStyle: body,
    ]
    let footAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: grey]
    let headAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: ink,
    ]
    func text(_ paragraphs: [String]) -> NSAttributedString {
        NSAttributedString(string: paragraphs.joined(separator: "\n"), attributes: bodyAttrs)
    }
    func page(_ draw: () -> Void) {
        pdf.beginPDFPage(nil)
        pdf.setFillColor(NSColor.white.cgColor)
        pdf.fill(box)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: false)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        pdf.endPDFPage()
    }
    page {
        ("Lighthouse Field Guide" as NSString).draw(
            at: NSPoint(x: 60, y: 718),
            withAttributes: [.font: NSFont.systemFont(ofSize: 24, weight: .bold), .foregroundColor: ink])
        ("Planning a coastal walk, from the first map to the last photo" as NSString).draw(
            at: NSPoint(x: 60, y: 696),
            withAttributes: [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: grey])
        pdf.setStrokeColor(NSColor(white: 0.85, alpha: 1).cgColor)
        pdf.setLineWidth(0.75)
        pdf.move(to: CGPoint(x: 60, y: 684))
        pdf.addLine(to: CGPoint(x: 552, y: 684))
        pdf.strokePath()
        ("Before you go" as NSString).draw(at: NSPoint(x: 60, y: 652), withAttributes: headAttrs)
        text([
            "Most coastal paths are easy to follow but hard to leave. Once you are between the cliffs and the sea, "
                + "the next way out may be an hour ahead, so plan the walk around the tide, the light and the last bus "
                + "rather than the distance alone.",
            "Check the tide table for the day and note the two low tides. Sections that run along the shore are only "
                + "safe for a few hours either side of low water, and the guide marks each of them with a wave symbol.",
            "Pack for wind even on a warm morning. A light shell, a hat and a spare layer weigh little and turn an "
                + "exposed headland from an ordeal into the best part of the day.",
        ]).draw(in: CGRect(x: 60, y: 420, width: 300, height: 222))
        if let src = CGImageSourceCreateWithURL(photo as CFURL, nil),
            let cg = CGImageSourceCreateThumbnailAtIndex(
                src, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 600,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                ] as CFDictionary)
        {
            let width: CGFloat = 168
            let height = width * CGFloat(cg.height) / CGFloat(cg.width)
            let frame = CGRect(x: 384, y: 640 - height, width: width, height: height)
            pdf.draw(cg, in: frame)
            ("The headland at Cape Point, an hour from the car park." as NSString).draw(
                in: CGRect(x: 384, y: frame.minY - 34, width: width, height: 30),
                withAttributes: [.font: NSFont.systemFont(ofSize: 8.5), .foregroundColor: grey])
        }
        ("On the trail" as NSString).draw(at: NSPoint(x: 60, y: 392), withAttributes: headAttrs)
        text([
            "Walk the exposed sections early, before the afternoon wind picks up, and save the sheltered valleys for "
                + "later. Keep to the marked path near the edge: the turf often overhangs the rock, and it gives no "
                + "warning before it goes.",
            "Count the stiles and gates as you pass them. Each one is listed in the route notes, which makes it easy "
                + "to know where you are when the mist comes in and the landmarks disappear.",
            "If the weather turns, every route in this guide has at least one way inland marked in green. None of "
                + "them is long, and most end at a road with a bus stop or a farm with a phone.",
        ]).draw(in: CGRect(x: 60, y: 150, width: 492, height: 232))
        ("1" as NSString).draw(at: NSPoint(x: 302, y: 48), withAttributes: footAttrs)
    }
    page {
        ("Taking photos" as NSString).draw(at: NSPoint(x: 60, y: 718), withAttributes: headAttrs)
        text([
            "The best light on the coast comes in the first and last hour of the day, when the low sun picks out the "
                + "texture of the rock and the sea turns from grey to blue. Midday light is flat, so use those hours "
                + "for walking and keep the camera in the bag.",
            "Shoot more than you think you need. A burst of five frames of a breaking wave costs nothing, and the "
                + "difference between the best and the worst of them is often the whole picture.",
            "Back home, sort the day's photos in one pass: mark the keepers, compare the bursts side by side, and "
                + "move the rest to the Trash before the folder grows into a chore.",
        ]).draw(in: CGRect(x: 60, y: 470, width: 492, height: 238))
        ("2" as NSString).draw(at: NSPoint(x: 302, y: 48), withAttributes: footAttrs)
    }
    pdf.closePDF()
    return data as Data
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--tag" {
    let tagName = args[1]
    for path in args.dropFirst(2) {
        let url = URL(fileURLWithPath: path)
        var existing = (try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
        if !existing.contains(tagName) { existing.append(tagName) }
        try (url as NSURL).setResourceValue(existing, forKey: .tagNamesKey)
    }
} else if args.first == "--clear-tags" {
    for path in args.dropFirst(1) {
        let url = URL(fileURLWithPath: path)
        try (url as NSURL).setResourceValue([] as [String], forKey: .tagNamesKey)
    }
} else if args.first == "--place" {
    try place(into: URL(fileURLWithPath: args[1]), from: URL(fileURLWithPath: args[2]))
} else if args.first == "--rating" {
    guard let stars = Int(args[1]), (-1...5).contains(stars) else { fatalError("--rating takes -1 to 5") }
    for path in args.dropFirst(2) { try writeRating(stars, beside: URL(fileURLWithPath: path)) }
} else if args.first == "--split" {
    var rest = Array(args.dropFirst())
    let stacked = rest.contains("--stacked")
    rest.removeAll { $0 == "--stacked" }
    var at = 0.5
    if let index = rest.firstIndex(of: "--at"), index + 1 < rest.count, let share = Double(rest[index + 1]) {
        at = min(max(share, 0.05), 0.95)
        rest.removeSubrange(index...(index + 1))
    }
    let labels = rest.count >= 5 ? (rest[3], rest[4]) : ("Before", "After")
    try split(
        before: URL(fileURLWithPath: rest[0]), after: URL(fileURLWithPath: rest[1]), to: URL(fileURLWithPath: rest[2]),
        labels: labels, stacked: stacked, at: at)
} else if args.first == "--field-guide" {
    try fieldGuide(photo: URL(fileURLWithPath: args[2])).write(to: URL(fileURLWithPath: args[1]))
} else if args.first == "--burst" {
    let dest = URL(fileURLWithPath: args[1])
    let src = URL(fileURLWithPath: args[2])
    try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
    let names = try FileManager.default.contentsOfDirectory(atPath: src.path)
        .filter { $0.hasSuffix(".jpg") }.sorted()
    let baseDate = ISO8601DateFormatter().date(from: "2026-09-24T18:14:22Z") ?? Date()
    let camera = ("SONY", "ILCE-7M4", "FE 24-70mm F2.8 GM II")
    let shutters = [1.0 / 640, 1.0 / 800, 1.0 / 640, 1.0 / 500]
    for (index, name) in names.enumerated() {
        let taken = baseDate.addingTimeInterval(Double(index))
        let exposure = (time: shutters[index % shutters.count], fNumber: 8.0, iso: 100, focal: 50.0)
        let data = try withProperties(
            src.appendingPathComponent(name),
            properties: exifProperties(camera: camera, exposure: exposure, taken: taken)
        )
        let target = dest.appendingPathComponent(name)
        try data.write(to: target)
        try FileManager.default.setAttributes([.modificationDate: taken], ofItemAtPath: target.path)
    }
} else {
    let folder = URL(fileURLWithPath: args[0])
    let pictures = URL(fileURLWithPath: args[1])
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    func replace(_ name: String, with data: Data?) throws {
        guard let data else { return }
        let file = folder.appendingPathComponent(name)
        let date = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]
        try data.write(to: file)
        try FileManager.default.setAttributes([.modificationDate: date as Any], ofItemAtPath: file.path)
    }
    let jpgs = files.filter { $0.hasSuffix(".jpg") }
    for (index, name) in jpgs.enumerated() {
        let date =
            try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[
                .modificationDate] as? Date ?? Date()
        try replace(name, with: withCameraDetails(pictures.appendingPathComponent(name), index: index, date: date))
    }
    for name in files where name.hasSuffix(".pdf") {
        try replace(name, with: contactSheet(from: pictures, names: jpgs))
    }
}
