// A RAW rendered with its saved edits or auto-adjusted, the same at every size, and kept apart from the RAW rendered
// plain
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import CoreImage
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import BrowseyAppKit

@MainActor
@Suite struct RawAdjustmentsTests {
    private static let screen = CGSize(width: 1600, height: 1000)
    private static let edits = RawAdjustments(savedEdits: true)
    private static let auto = RawAdjustments(autoAdjust: true)

    private func dng(_ folder: TemporaryDirectory, _ name: String = "shot.dng", gray: Double = 0.2) throws -> URL {
        let url = folder.url.appending(path: name)
        try TestPictures.writeDNG(
            width: 600, height: 400, raw: TestPictures.Color(gray, gray, gray), embedded: .red,
            embeddedWidth: 300, to: url)
        return url
    }

    /// A Lightroom sidecar beside `raw` that brightens it by `stops`.
    private func lightroomSidecar(beside raw: URL, stops: String) throws {
        let packet = """
            <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about="" xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
             xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmlns:xmpMM="http://ns.adobe.com/xap/1.0/mm/"
             xmlns:stEvt="http://ns.adobe.com/xap/1.0/sType/ResourceEvent#" xmp:CreatorTool="Ver.1.02"
             crs:HasSettings="True" crs:Exposure2012="\(stops)"><xmpMM:History><rdf:Seq>
             <rdf:li stEvt:action="saved" stEvt:softwareAgent="Adobe Photoshop Lightroom Classic 13.0.1 (Macintosh)"/>
             </rdf:Seq></xmpMM:History></rdf:Description>
            </rdf:RDF></x:xmpmeta>
            """
        try Data(packet.utf8).write(to: raw.deletingPathExtension().appendingPathExtension("xmp"))
    }

    /// The RAW at `url` rendered at the screen's size as the loader renders it for `adjustments`.
    private func developed(
        _ url: URL, header: PictureHeader, longestSide: Int, adjustments: RawAdjustments,
        auto: AutoAdjustOptions = AutoAdjustOptions()
    ) -> (picture: DecodedPicture?, develop: RawDevelop) {
        PictureReader.developed(
            url, header: header, longestSide: longestSide, hdr: false,
            edits: RawDevelop.savedEdits(ofPicture: DiskPath(url.path), for: adjustments),
            auto: adjustments.autoAdjust ? auto : nil)
    }

    /// Whether `applied` is Auto-Adjust's.
    private func isAuto(_ applied: RawApplied) -> Bool {
        if case .auto = applied { return true }
        return false
    }

    private func header(_ url: URL) throws -> PictureHeader {
        try #require(PictureReader.header(url, path: DiskPath(url.path)))
    }

    private func brightness(_ picture: DecodedPicture?) -> Double? {
        picture.flatMap { brightness($0.image) }
    }

    private func brightness(_ image: CGImage) -> Double? {
        TestPictures.middleColor(of: image).map { ($0.red + $0.green + $0.blue) / 3 }
    }

    // MARK: The renderings

    // Use Saved Edits renders the RAW with the edits beside it, and says so; off, the same file is rendered plain.
    @Test func savedEditsAreRenderedWithTheRaw() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = try dng(folder)
        try lightroomSidecar(beside: url, stops: "+1.50")
        let header = try header(url)
        let plain = developed(
            url, header: header, longestSide: 600, adjustments: .none)
        let edited = developed(
            url, header: header, longestSide: 600, adjustments: Self.edits)
        #expect(plain.develop.applied == .nothing && plain.develop.isPlain)
        #expect(edited.develop.applied == .edits(.lightroom))
        let (before, after) = (try #require(brightness(plain.picture)), try #require(brightness(edited.picture)))
        #expect(after > before + 0.1, "\(before) → \(after)")
    }

    // A DNG's own develop settings, as Lightroom or Camera Raw writes them into it, are its saved edits, of the app it
    // names.
    @Test func aDNGsOwnSettingsAreItsSavedEdits() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "own.dng")
        let packet = """
            <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about="" xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
             xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmlns:xmpMM="http://ns.adobe.com/xap/1.0/mm/"
             xmlns:stEvt="http://ns.adobe.com/xap/1.0/sType/ResourceEvent#" xmp:CreatorTool="Ver.1.02"
             crs:HasSettings="True" crs:Exposure2012="+1.25"><xmpMM:History><rdf:Seq>
             <rdf:li stEvt:action="saved" stEvt:softwareAgent="Adobe Photoshop Camera Raw 16.0 (Macintosh)"/>
             </rdf:Seq></xmpMM:History></rdf:Description>
            </rdf:RDF></x:xmpmeta>
            """
        try TestPictures.writeDNG(
            width: 600, height: 400, raw: TestPictures.Color(0.2, 0.2, 0.2), embedded: .red, embeddedWidth: 300,
            xmp: packet, to: url)
        let found = try #require(RawDevelop.savedEdits(ofPicture: DiskPath(url.path), for: Self.edits))
        #expect(found.edits.exposure == 1.25 && found.source == DiskPath(url.path) && found.edits.app == .cameraRaw)
        #expect(RawDevelop.savedEdits(ofPicture: DiskPath(url.path), for: .none) == nil)
    }

    // The badge names whose edits are applied in the short words photographers use, and its tooltip in full.
    @Test func theBadgeNamesWhoseEditsInShortWords() {
        let apps: [(SavedEdits.App, String, String)] = [
            (.lightroom, "RAW · Edits (LR)", "Lightroom"), (.cameraRaw, "RAW · Edits (ACR)", "Camera Raw"),
            (.captureOne, "RAW · Edits (C1)", "Capture One"),
        ]
        for (app, text, name) in apps {
            #expect(PictureBadge.raw(.edits(app)).text == text)
            #expect(PictureBadge.raw(.edits(app)).tooltip == "Rendered with the edits saved in \(name)")
        }
        #expect(
            PictureBadge.raw(.auto(.notAdjusted, exposureOnly: false)).text == "RAW · Auto"
                && PictureBadge.raw(.nothing).text == "RAW")
        let reading = ExposureReading(metered: 0.66, compensation: 0, source: .faces(2))
        #expect(PictureBadge.adjusted(reading, exposureOnly: false).text == "Auto")
        #expect(
            PictureBadge.raw(.auto(reading, exposureOnly: false)).tooltip
                == "Auto-adjusted, exposure +0.7 EV metered from 2 faces")
    }

    // Saved edits win over Auto-Adjust: a RAW with edits is never auto-adjusted on top of them.
    @Test func savedEditsWinOverAutoAdjust() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = try dng(folder)
        try lightroomSidecar(beside: url, stops: "+1.00")
        let both = developed(
            url, header: try header(url), longestSide: 600,
            adjustments: RawAdjustments(savedEdits: true, autoAdjust: true))
        #expect(both.develop.applied == .edits(.lightroom) && both.develop.auto == nil)
    }

    // Auto-Adjust works the adjustment out once, from the picture at the screen's size, and its part at 100% and its
    // whole are rendered with that same adjustment, so zooming in shows the picture zoomed.
    @Test func autoAdjustIsWorkedOutOnceAndAppliedToPartsAndWholes() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        // Dark enough to be raised: at 0.08 it renders near the meter's target.
        let url = try dng(folder, gray: 0.02)
        let header = try header(url)
        let plain = developed(
            url, header: header, longestSide: 300, adjustments: .none)
        let adjusted = developed(
            url, header: header, longestSide: 300, adjustments: Self.auto)
        #expect(isAuto(adjusted.develop.applied) && adjusted.develop.auto != nil)
        // Metered from the whole frame, which is dark: raised, in the RAW filter.
        let exposure = try #require(adjusted.develop.auto?.exposure)
        #expect(exposure.metered > 0.5 && exposure.source == .wholeFrame, "\(exposure)")
        let screen = try #require(brightness(adjusted.picture))
        #expect(abs(screen - (try #require(brightness(plain.picture)))) > 0.02)
        let part = PictureReader.part(
            url, header: header, rect: CGRect(x: 200, y: 100, width: 200, height: 200), hdr: false,
            develop: adjusted.develop)
        let whole = PictureReader.whole(url, header: header, hdr: false, develop: adjusted.develop)
        #expect(abs((try #require(brightness(part))) - screen) < 0.02)
        #expect(abs((try #require(brightness(whole))) - screen) < 0.02)
        // Rendered whole with its picture at the screen's size, as More does, the edits are in both.
        let both = try #require(
            PictureReader.renderedWithWhole(
                url, header: header, longestSide: 300, hdr: false, develop: adjusted.develop))
        #expect(abs((try #require(brightness(both.rendered))) - screen) < 0.02)
    }

    // Select Area's copy of a RAW is rendered as the pane renders it: what is worked out where no rendering says so is
    // what the loader's rendering applies (its saved edits, or Auto-Adjust's adjustment), and the copy has it.
    @Test func anAreaCopiedOfARawHasThePanesLook() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = try dng(folder)
        let header = try header(url)
        let rect = CGRect(x: 200, y: 100, width: 200, height: 200)
        let plain = try #require(
            PictureAreaCopy.image(url, header: header, upright: rect, rotation: PictureRotation(), develop: .plain))
        // Auto-Adjust, nothing saved: the adjustment found as the loader finds it.
        let auto = RawDevelop.workedOut(
            ofPicture: DiskPath(url.path), header: header, adjustments: Self.auto, longestSide: 300,
            auto: AutoAdjustOptions(), showsHDR: true)
        let loaded = developed(url, header: header, longestSide: 300, adjustments: Self.auto)
        #expect(isAuto(auto.applied))
        let autoCopy = try #require(
            PictureAreaCopy.image(url, header: header, upright: rect, rotation: PictureRotation(), develop: auto))
        let screen = try #require(brightness(loaded.picture))
        let copied = try #require(brightness(autoCopy))
        #expect(abs(copied - screen) < 0.02, "\(copied) vs \(screen)")
        // Saved edits beside it: they are what is worked out, with Auto-Adjust on too, and the copy is brighter.
        try lightroomSidecar(beside: url, stops: "+1.50")
        let both = RawAdjustments(savedEdits: true, autoAdjust: true)
        let edits = RawDevelop.workedOut(
            ofPicture: DiskPath(url.path), header: header, adjustments: both, longestSide: 300,
            auto: AutoAdjustOptions(), showsHDR: true)
        #expect(edits.applied == .edits(.lightroom) && edits.auto == nil)
        let editsCopy = try #require(
            PictureAreaCopy.image(url, header: header, upright: rect, rotation: PictureRotation(), develop: edits))
        let (before, after) = (
            try #require(brightness(plain)),
            try #require(brightness(editsCopy))
        )
        #expect(after > before + 0.1, "\(before) → \(after)")
    }

    // The exposure is metered on the embedded JPEG where it is framed as the RAW; the RAW rendered is metered again,
    // and where it asks for much more (a camera that underexposes its RAW, a preview with another app's edits), it is
    // rendered again with its own reading.
    @Test func aRawIsMeteredAgainWhereItsEmbeddedJPEGDisagrees() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "under.dng")
        try TestPictures.writeDNG(
            width: 1200, height: 800, raw: TestPictures.Color(0.04, 0.04, 0.04),
            embedded: TestPictures.Color(0.6, 0.6, 0.6), embeddedWidth: 900, to: url)
        let header = try header(url)
        let adjusted = developed(url, header: header, longestSide: 600, adjustments: Self.auto)
        let exposure = try #require(adjusted.develop.auto?.exposure)
        // The bright JPEG alone would leave it as it is, or darken it.
        #expect(exposure.metered > 1, "\(exposure)")
    }

    // Don't Adjust Exposure: Core Image's adjustment alone, as before; Also adjust color and tone off: the exposure
    // alone.
    @Test func theExposureAndTheColorAndToneAreEachTheirOwnChoice() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = try dng(folder, gray: 0.02)
        let header = try header(url)
        let noExposure = developed(
            url, header: header, longestSide: 300, adjustments: Self.auto, auto: AutoAdjustOptions(exposure: .off))
        #expect(noExposure.develop.auto?.exposure == ExposureReading.notAdjusted)
        let exposureOnly = developed(
            url, header: header, longestSide: 300, adjustments: Self.auto, auto: AutoAdjustOptions(colorAndTone: false))
        let auto = try #require(exposureOnly.develop.auto)
        #expect(auto.filters.isEmpty && auto.exposure.ev > 0.5)
        #expect(exposureOnly.develop.applied == .auto(auto.exposure, exposureOnly: true))
        // Compensation is added: a third of a stop more.
        let compensated = developed(
            url, header: header, longestSide: 300, adjustments: Self.auto,
            auto: AutoAdjustOptions(compensationThirds: 1, colorAndTone: false))
        let more = try #require(compensated.develop.auto?.exposure)
        #expect(abs(more.ev - auto.exposure.ev - 1.0 / 3) < 0.01, "\(more) vs \(auto.exposure)")
    }

    // A TIFF is adjusted as a JPEG is where Auto-Adjust covers them; a PNG, mostly screenshots and drawings, never.
    @Test func aTIFFIsAdjustedAndAPNGIsNot() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let image = try #require(
            TestPictures.image(width: 600, height: 400, color: TestPictures.Color(0.12, 0.12, 0.12)))
        func write(_ name: String, _ type: UTType) throws -> URL {
            let url = folder.url.appending(path: name)
            let destination = try #require(
                CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
            return url
        }
        let covers = AutoAdjustOptions(colorAndTone: false, pictures: .rawJPEGAndHEIC)
        let tiff = try write("dim.tif", .tiff)
        let tiffHeader = try header(tiff)
        #expect(tiffHeader.isAdjustablePhoto && tiffHeader.adjusts(covers, showsHDR: true))
        #expect(!tiffHeader.adjusts(AutoAdjustOptions(), showsHDR: true), "RAWs alone: the TIFF is left")
        let adjusted = PictureReader.adjusted(tiff, header: tiffHeader, longestSide: 300, auto: covers)
        #expect((adjusted.develop.auto?.exposure.ev ?? 0) > 0.3, "the dim TIFF brightened")
        let png = try header(write("dim.png", .png))
        #expect(!png.isAdjustablePhoto && !png.adjusts(covers, showsHDR: true))
    }

    // A TIFF with transparency (a cutout) is left as it is: its clear half would be metered as black and brighten the
    // subject as far as Auto-Adjust goes.
    @Test func aTIFFWithTransparencyIsNotAdjusted() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.18, green: 0.18, blue: 0.18, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
        let image = try #require(context.makeImage())
        let url = folder.url.appending(path: "cutout.tif")
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let cutout = try header(url)
        #expect(!cutout.isAdjustablePhoto)
        #expect(!cutout.adjusts(AutoAdjustOptions(colorAndTone: false, pictures: .rawJPEGAndHEIC), showsHDR: true))
    }

    // A JPEG is adjusted only where Auto-Adjust covers JPEG and HEIC, and never one with a gain map shown in HDR; its
    // part at 100%, its whole and a copy of an area are adjusted as its picture is.
    @Test func aJPEGIsAdjustedAsItsPictureAtEverySize() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "dim.jpg")
        try TestPictures.writeJPEG(width: 600, height: 400, color: TestPictures.Color(0.12, 0.12, 0.12), to: url)
        let header = try header(url)
        // Core Image's tone curve takes a picture of one color back towards where it was, so its brightness is checked
        // with the exposure alone.
        let covers = AutoAdjustOptions(colorAndTone: false, pictures: .rawJPEGAndHEIC)
        #expect(header.isAdjustablePhoto && header.adjusts(covers, showsHDR: true))
        #expect(!header.adjusts(AutoAdjustOptions(), showsHDR: true))
        var withGainMap = header
        withGainMap.hasGainMap = true
        #expect(!withGainMap.adjusts(covers, showsHDR: true) && withGainMap.adjusts(covers, showsHDR: false))
        let plain = try #require(
            PictureReader.rendered(url, header: header, longestSide: 300, hdr: false, develop: .plain))
        let adjusted = PictureReader.adjusted(url, header: header, longestSide: 300, auto: covers)
        let auto = try #require(adjusted.develop.auto)
        #expect(!auto.exposureInFilter && auto.exposure.ev > 0.3, "\(auto.exposure)")
        let screen = try #require(brightness(adjusted.picture))
        #expect(screen > (try #require(brightness(plain))) + 0.1)
        let rect = CGRect(x: 200, y: 100, width: 200, height: 200)
        let part = PictureReader.part(url, header: header, rect: rect, hdr: false, develop: adjusted.develop)
        let whole = PictureReader.whole(url, header: header, hdr: false, develop: adjusted.develop)
        #expect(abs((try #require(brightness(part))) - screen) < 0.03)
        #expect(abs((try #require(brightness(whole))) - screen) < 0.03)
        let worked = RawDevelop.workedOut(
            ofPicture: DiskPath(url.path), header: header, adjustments: Self.auto, longestSide: 300, auto: covers,
            showsHDR: true)
        let copy = try #require(
            PictureAreaCopy.image(url, header: header, upright: rect, rotation: PictureRotation(), develop: worked))
        #expect(abs((try #require(brightness(copy))) - screen) < 0.03)
        // With color and tone, its part is adjusted as its picture is too.
        let toned = PictureReader.adjusted(
            url, header: header, longestSide: 300, auto: AutoAdjustOptions(pictures: .rawJPEGAndHEIC))
        #expect(toned.develop.auto?.filters.isEmpty == false)
        let tonedPart = PictureReader.part(url, header: header, rect: rect, hdr: false, develop: toned.develop)
        #expect(abs((try #require(brightness(tonedPart))) - (try #require(brightness(toned.picture)))) < 0.03)
    }

    // The meter's frame is read from the top: its first row is the picture's top, as the faces' boxes are given.
    @Test func theMeterReadsAPictureFromItsTop() throws {
        let width = 40
        var pixels = [UInt8](repeating: 255, count: width * width * 4)
        // The bottom half black, the image's own rows from the top.
        for row in (width / 2)..<width {
            for column in 0..<width {
                for channel in 0..<3 { pixels[(row * width + column) * 4 + channel] = 0 }
            }
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let image = try #require(
            CGImage(
                width: width, height: width, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let frame = try #require(PictureReader.meterFrame(CIImage(cgImage: image), divide: 0))
        #expect(frame.luminance[0] > 0.9 && frame.luminance[frame.luminance.count - 1] < 0.05)
    }

    // A part of a RAW with its saved edits is rendered with them, as its picture is.
    @Test func aPartWithSavedEditsMatchesItsPicture() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = try dng(folder)
        try lightroomSidecar(beside: url, stops: "-1.00")
        let header = try header(url)
        let edited = developed(
            url, header: header, longestSide: 300, adjustments: Self.edits)
        let part = PictureReader.part(
            url, header: header, rect: CGRect(x: 100, y: 100, width: 100, height: 100), hdr: false,
            develop: edited.develop)
        #expect(abs((try #require(brightness(part))) - (try #require(brightness(edited.picture)))) < 0.02)
    }

    // Capture One's negative HighlightRecoveryEx darkens highlights (never brightens them), and negative Clarity
    // renders cleanly through band-pass softening without collapsing the image.
    @Test func captureOneHighlightRecoveryDarkensAndNegativeClarityRenders() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = try dng(folder, gray: 0.7)
        let settingsDir = folder.url.appending(path: "CaptureOne/Settings1690")
        try FileManager.default.createDirectory(at: settingsDir, withIntermediateDirectories: true)
        let cos = """
            <?xml version="1.0"?>
            <IMG><VAR Engine="1300">
            <DL><E K="HighlightRecoveryEx" V="0" /><E K="Clarity" V="0" /></DL>
            <AL><E K="HighlightRecoveryEx" V="-80" /><E K="Clarity" V="-40" /></AL>
            </VAR></IMG>
            """
        try Data(cos.utf8).write(to: settingsDir.appending(path: "\(url.lastPathComponent).cos"))
        let header = try header(url)
        let plain = developed(url, header: header, longestSide: 600, adjustments: .none)
        let edited = developed(url, header: header, longestSide: 600, adjustments: Self.edits)
        #expect(edited.develop.applied == .edits(.captureOne))
        let (before, after) = (try #require(brightness(plain.picture)), try #require(brightness(edited.picture)))
        #expect(after < before - 0.02, "\(before) → \(after)")
    }

    // Negative Clarity softens broad mid-scale local contrast while keeping a sharp 1-pixel edge intact.
    @Test func negativeClaritySoftensMidScaleContrastWithoutBlurringSharpEdges() throws {
        // 200x200 image: dark left half (0.2), bright right half (0.8) with a 1-pixel black line at x = 140.
        let size = 200
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let value: UInt8 = x == 140 ? 0 : (x < 100 ? 51 : 204)
                let index = (y * size + x) * 4
                pixels[index] = value
                pixels[index + 1] = value
                pixels[index + 2] = value
                pixels[index + 3] = 255
            }
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let source = CIImage(
            bitmapData: Data(pixels), bytesPerRow: size * 4, size: CGSize(width: size, height: size), format: .RGBA8,
            colorSpace: space)
        var saved = SavedEdits(app: .captureOne)
        saved.clarity = -1
        let develop = RawDevelop(edits: FoundEdits(edits: saved, source: "/a.cos", modified: Date()), auto: nil)
        let rendered = develop.apply(to: source, scale: 1, longestSide: 1000)
        func luma(at x: Int) -> UInt8 {
            var pixel = [UInt8](repeating: 0, count: 4)
            PictureReader.context.render(
                rendered, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: x, y: 100, width: 1, height: 1),
                format: .RGBA8, colorSpace: space)
            return pixel[0]
        }
        // Broad step transition (5 pixels off the step) is softened toward the middle compared to 51 / 204.
        #expect(luma(at: 95) > 51 && luma(at: 105) < 204, "\(luma(at: 95)) / \(luma(at: 105))")
        // The 1-pixel sharp black line stays much darker than a full Gaussian dissolve of the same strength (~147).
        #expect(luma(at: 140) < 100, "1px line luma: \(luma(at: 140))")
    }

    // MARK: The loader

    /// Work that makes a RAW of 4000 × 3000, its embedded JPEG red and each rendering a new picture, counting its steps
    /// and the adjustments each rendering was asked for, told from off the main thread.
    private final class Steps: @unchecked Sendable {
        private let lock = NSLock()
        private var made: [(step: PictureLoader.Step, adjustments: RawAdjustments)] = []
        var all: [(step: PictureLoader.Step, adjustments: RawAdjustments)] { lock.withLock { made } }
        func renders(_ adjustments: RawAdjustments) -> Int {
            all.filter { $0.step == .render && $0.adjustments == adjustments }.count
        }
        var renders: Int { all.filter { $0.step == .render }.count }
        var firsts: Int { all.filter { $0.step == .first }.count }

        var work: PictureLoader.Work {
            { [self] job in
                lock.withLock { made.append((job.step, job.wants.adjustments)) }
                var versions = job.kept
                if !versions.headerTried {
                    var header = PictureHeader(pixelSize: CGSize(width: 4000, height: 3000))
                    header.isRaw = true
                    versions.header = header
                    versions.headerTried = true
                    versions.longestSide = 1600
                    versions.modified = Date(timeIntervalSince1970: 1)
                }
                if job.step == .first, job.wants.embedded, !versions.embeddedTried {
                    versions.embedded = TestPictures.image(width: 8, height: 6, color: .red).map {
                        DecodedPicture(image: $0, isHDR: false)
                    }
                    versions.embeddedTried = true
                }
                if job.step == .render {
                    versions.rendered = TestPictures.image(width: 16, height: 12, color: .blue).map {
                        DecodedPicture(image: $0, isHDR: false)
                    }
                    versions.develop = job.wants.adjustments.isNone ? .plain : RawDevelop(edits: nil, auto: nil)
                    versions.renderTried = true
                }
                return PictureMade(versions)
            }
        }
    }

    private func wants(_ adjustments: RawAdjustments) -> PictureWants {
        PictureWants(embedded: true, rendered: true, room: Self.screen, hdr: false, adjustments: adjustments)
    }

    // A RAW asked for another way is rendered again for it: what no adjustment changes is taken from what was kept
    // (no header or embedded JPEG read again), and nothing rendered the other way is handed out for it, so a file
    // stepped to goes from its embedded JPEG to the RAW rendered as asked, never by way of the RAW rendered otherwise.
    @Test func aRawAskedForAnotherWayIsRenderedAgainFromWhatWasKept() async throws {
        let steps = Steps()
        let loader = PictureLoader(pressure: MemoryPressure(), work: steps.work)
        var plainHeard: [PictureVersions] = []
        let plain = loader.load("/a.dng", wants: wants(.none), ahead: false) { plainHeard.append($0) }
        #expect(await waitUntil { plainHeard.last?.renderTried == true })
        loader.stopListening("/a.dng", plain)
        let before = try #require(plainHeard.last?.rendered?.image)
        var heard: [PictureVersions] = []
        let token = loader.load("/a.dng", wants: wants(Self.edits), ahead: false) { heard.append($0) }
        // Heard at once: the header and the embedded JPEG kept, no rendering.
        #expect(heard.first?.standsIn == false && heard.first?.embedded != nil && heard.first?.rendered == nil)
        #expect(await waitUntil { heard.last?.renderTried == true })
        #expect(heard.allSatisfy { $0.rendered?.image !== before })
        #expect(
            steps.firsts == 1 && steps.renders(RawAdjustments.none) == 1 && steps.renders(Self.edits) == 1,
            "\(steps.all)")
        // Each way keeps its own.
        #expect(loader.versions(of: "/a.dng", adjustments: .none)?.rendered?.image === before)
        #expect(loader.versions(of: "/a.dng", adjustments: Self.edits)?.rendered?.image === heard.last?.rendered?.image)
        loader.stopListening("/a.dng", token)

        // Asked for the first way again: kept, nothing made.
        var again: [PictureVersions] = []
        let back = loader.load("/a.dng", wants: wants(.none), ahead: false) { again.append($0) }
        #expect(again.first?.rendered?.image === before && again.first?.standsIn == false)
        // A rendering begun would be counted until it ended.
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(steps.renders == 2)
        loader.stopListening("/a.dng", back)
    }

    // Two panes asking for one RAW two ways at once each have it rendered once: neither's rendering makes the other's
    // asked for again.
    @Test func twoWaysAtOnceEachRenderOnce() async throws {
        let steps = Steps()
        let loader = PictureLoader(pressure: MemoryPressure(), work: steps.work)
        var first: [PictureVersions] = []
        var second: [PictureVersions] = []
        let one = loader.load("/a.dng", wants: wants(.none), ahead: false) { first.append($0) }
        let two = loader.load("/a.dng", wants: wants(Self.auto), ahead: false) { second.append($0) }
        #expect(await waitUntil { first.last?.renderTried == true && second.last?.renderTried == true })
        #expect(await waitUntil { loader.workCount == 0 })
        await drainMainQueue()
        #expect(steps.renders(RawAdjustments.none) == 1 && steps.renders(Self.auto) == 1, "\(steps.all)")
        #expect(first.last?.rendered?.image !== second.last?.rendered?.image)
        loader.stopListening("/a.dng", one)
        loader.stopListening("/a.dng", two)
    }

    // How Auto-Adjust works changed: what was made with Auto-Adjust goes, and is made again as asked; what was made
    // without it stays.
    @Test func autoAdjustChangedLetsGoOfWhatWasMadeWithIt() async throws {
        let steps = Steps()
        let loader = PictureLoader(pressure: MemoryPressure(), work: steps.work)
        loader.load("/a.dng", wants: wants(.none), ahead: false)
        loader.load("/a.dng", wants: wants(Self.auto), ahead: false)
        #expect(
            await waitUntil {
                loader.versions(of: "/a.dng")?.renderTried == true
                    && loader.versions(of: "/a.dng", adjustments: Self.auto)?.renderTried == true
            })
        loader.autoAdjust = AutoAdjustOptions(exposure: .faces)
        #expect(loader.versions(of: "/a.dng")?.rendered != nil)
        #expect(loader.versions(of: "/a.dng", adjustments: Self.auto)?.rendered == nil)
        // The same again changes nothing.
        loader.autoAdjust = AutoAdjustOptions(exposure: .faces)
        #expect(loader.versions(of: "/a.dng")?.rendered != nil)
    }

    // Show HDR photos in HDR turned on, with Auto-Adjust adjusting JPEGs and HEICs: what it made goes, as a picture
    // with a gain map is adjusted no more.
    @Test func showHDRTurnedOnLetsGoOfWhatAutoAdjustMade() async throws {
        let steps = Steps()
        let loader = PictureLoader(pressure: MemoryPressure(), work: steps.work)
        loader.autoAdjust = AutoAdjustOptions(pictures: .rawJPEGAndHEIC)
        loader.showsHDR = false
        loader.load("/a.dng", wants: wants(Self.auto), ahead: false)
        #expect(await waitUntil { loader.versions(of: "/a.dng", adjustments: Self.auto)?.renderTried == true })
        loader.showsHDR = true
        #expect(loader.versions(of: "/a.dng", adjustments: Self.auto)?.rendered == nil)
    }

    // A file changed on disk, or its sidecars, is forgotten every way it was asked for; moved, every way goes with it.
    @Test func aFileForgottenOrMovedIsSoEveryWay() async throws {
        let steps = Steps()
        let loader = PictureLoader(pressure: MemoryPressure(), work: steps.work)
        loader.load("/a.dng", wants: wants(.none), ahead: false)
        loader.load("/a.dng", wants: wants(Self.edits), ahead: false)
        #expect(
            await waitUntil {
                loader.versions(of: "/a.dng")?.renderTried == true
                    && loader.versions(of: "/a.dng", adjustments: Self.edits)?.renderTried == true
            })
        loader.move("/a.dng", to: "/b.dng")
        #expect(loader.versions(of: "/a.dng") == nil && loader.versions(of: "/a.dng", adjustments: Self.edits) == nil)
        #expect(loader.versions(of: "/b.dng")?.rendered != nil)
        #expect(loader.versions(of: "/b.dng", adjustments: Self.edits)?.rendered != nil)
        loader.forget("/b.dng")
        #expect(loader.versions(of: "/b.dng") == nil && loader.versions(of: "/b.dng", adjustments: Self.edits) == nil)
    }

    // What a viewer wants is kept the way it asks for it: work waiting for a file asked for another way is taken back.
    @Test func whatAViewerWantsIsKeptTheWayItAsks() async throws {
        let held = Held()
        let steps = Steps()
        let inner = steps.work
        let loader = PictureLoader(pressure: MemoryPressure()) { job in
            held.wait()
            return inner(job)
        }
        let viewer = ObjectIdentifier(self as AnyObject)
        // Two running, held, so the third waits.
        loader.load("/busy.dng", wants: wants(RawAdjustments.none), ahead: false)
        loader.load("/b.dng", wants: wants(RawAdjustments.none), ahead: true)
        loader.load("/a.dng", wants: wants(Self.edits), ahead: true)
        #expect(loader.waitingPaths == ["/a.dng"], "\(loader.waitingPaths)")
        loader.keep(only: ["/busy.dng", "/a.dng", "/b.dng"], adjustments: Self.edits, for: viewer)
        #expect(loader.waitingPaths == ["/a.dng"])
        loader.keep(only: ["/busy.dng", "/a.dng", "/b.dng"], adjustments: RawAdjustments.none, for: viewer)
        #expect(loader.waitingPaths.isEmpty)
        held.release()
        loader.keep(only: [], for: viewer)
    }

    // Made again for a larger room one way, the file's pictures kept the other ways stay; its saved edits changed, only
    // the ways that apply them go.
    @Test func aLargerRoomOrNewEditsForgetOnlyTheWaysTheyTouch() async throws {
        let steps = Steps()
        let loader = PictureLoader(pressure: MemoryPressure(), work: steps.work)
        let small = PictureWants(
            embedded: true, rendered: true, room: CGSize(width: 400, height: 300), hdr: false,
            adjustments: RawAdjustments.none)
        loader.load("/a.dng", wants: small, ahead: false)
        loader.load("/a.dng", wants: wants(Self.edits), ahead: false)
        loader.load("/a.dng", wants: wants(Self.auto), ahead: false)
        #expect(
            await waitUntil {
                [RawAdjustments.none, Self.edits, Self.auto].allSatisfy {
                    loader.versions(of: "/a.dng", adjustments: $0)?.renderTried == true
                }
            })
        let edited = loader.versions(of: "/a.dng", adjustments: Self.edits)?.rendered?.image
        // The plain one asked for a larger room: only it is made again.
        loader.load("/a.dng", wants: wants(RawAdjustments.none), ahead: false)
        #expect(loader.versions(of: "/a.dng", adjustments: Self.edits)?.rendered?.image === edited)
        loader.forgetSavedEdits(of: "/a.dng")
        #expect(loader.versions(of: "/a.dng", adjustments: Self.edits) == nil)
        #expect(loader.versions(of: "/a.dng", adjustments: Self.auto)?.rendered != nil)
    }

    // Work waiting for a way of asking that a slot still listens for isn't lost when that way is forgotten (edits
    // found changed in another pane): it is asked for again from the start and made once the work before it ends.
    @Test func waitingWorkAListenerNeedsSurvivesAForget() async throws {
        let held = Held()
        let steps = Steps()
        let inner = steps.work
        let loader = PictureLoader(pressure: MemoryPressure()) { job in
            if job.path.string.hasPrefix("/busy") { held.wait() }
            return inner(job)
        }
        var busy: [Int?] = []
        for path in ["/busy1.dng", "/busy2.dng"] {
            busy.append(loader.load(DiskPath(path), wants: wants(RawAdjustments.none), ahead: false) { _ in })
        }
        var heard: [PictureVersions] = []
        let token = loader.load("/a.dng", wants: wants(Self.edits), ahead: false) { heard.append($0) }
        #expect(loader.waitingPaths.contains("/a.dng"), "\(loader.waitingPaths)")
        loader.forgetSavedEdits(of: "/a.dng")
        #expect(loader.waitingPaths.contains("/a.dng"), "\(loader.waitingPaths)")
        held.release()
        #expect(await waitUntil { heard.last?.renderTried == true })
        loader.stopListening("/a.dng", token)
        for (path, token) in zip(["/busy1.dng", "/busy2.dng"], busy) { loader.stopListening(DiskPath(path), token) }
    }

    // J while the RAW rendered plain stands in for it rendered with its edits: the embedded JPEG the loader read
    // meanwhile is drawn at once, though the slot let it pass while the picture stood in (shown under RAW Only, so it
    // had none of its own), not the picture standing in until the rendering ends.
    @Test func jDuringTheWaitDrawsTheEmbeddedJPEGReadMeanwhile() async throws {
        let held = Held()
        let steps = Steps()
        let inner = steps.work
        let loader = PictureLoader(pressure: MemoryPressure()) { job in
            if job.step == .render, !job.wants.adjustments.isNone { held.wait() }
            return inner(job)
        }
        defer { held.release() }
        let pictures = ViewerPictures(loader: loader)
        // A room the work's renderings are made for, so none is made again for a larger one.
        pictures.room = { (CGSize(width: 800, height: 600), false) }
        let slot = pictures.main
        var settings = ViewerSettings()
        settings.rawFiles.show = .rawOnly
        pictures.settings = settings
        pictures.show("/a.dng", modified: nil, fit: .opening, scale: 1)
        #expect(await waitUntil { slot.badge == .raw(.nothing) && !slot.isRendering })
        let plain = try #require(slot.drawn?.image)
        #expect(slot.versions.embedded == nil)
        // Its embedded JPEG wanted from now on, then Use Saved Edits on: the plain RAW stands in while the embedded
        // JPEG is read and the rendering waits.
        settings.rawFiles.show = .embeddedThenRaw
        pictures.settings = settings
        settings.rawFiles.savedEdits = true
        pictures.settings = settings
        #expect(slot.isRendering && slot.drawn?.image === plain)
        #expect(await waitUntil { loader.versions(of: "/a.dng", adjustments: Self.edits)?.embedded != nil })
        #expect(slot.drawn?.image === plain)
        slot.switchRaw()
        #expect(slot.badge == .embedded && !slot.isRendering)
        let embedded = try #require(loader.versions(of: "/a.dng", adjustments: Self.edits)?.embedded?.image)
        #expect(slot.drawn?.image === embedded)
        // J back: the RAW only as rendered for Use Saved Edits (this work finds no edits, so it applies nothing).
        held.release()
        #expect(await waitUntil { loader.versions(of: "/a.dng", adjustments: Self.edits)?.renderTried == true })
        slot.switchRaw()
        #expect(await waitUntil { slot.badge == .raw(.nothing) && !slot.isRendering })
        let rendered = try #require(loader.versions(of: "/a.dng", adjustments: Self.edits)?.rendered?.image)
        #expect(slot.drawn?.image === rendered && rendered !== plain)
    }

    /// Holds the work back until released, from off the main thread.
    private final class Held: @unchecked Sendable {
        private let lock = NSLock()
        private let semaphore = DispatchSemaphore(value: 0)
        private var released = false

        func wait() {
            guard !lock.withLock({ released }) else { return }
            semaphore.wait()
            semaphore.signal()
        }

        func release() {
            lock.withLock { released = true }
            semaphore.signal()
        }
    }
}
