import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import BrowseyAppKit

/// What Select Area copies: the part of the file at its own pixels, cut where the file stores it and turned upright.
struct PictureAreaCopyTests {
    /// A picture `width` by `height` whose every pixel has its own color, from its place.
    private func numbered(width: Int, height: Int) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                bytes[index] = UInt8(x * 20)
                bytes[index + 1] = UInt8(y * 30)
                bytes[index + 2] = UInt8((x + y) * 7)
            }
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        return try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    /// Every pixel of `image`, drawn into the same kind of bitmap, so two pictures compare pixel by pixel.
    private func pixels(_ image: CGImage) throws -> [UInt8] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = try #require(context.data)
        return Array(
            UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
    }

    // For each EXIF orientation, the part cut where the file stores it and turned upright is the part of the picture
    // turned upright whole: the same pixels, without the whole being drawn anew.
    @Test func thePartCutWhereStoredIsThePartOfThePictureUpright() throws {
        let stored = try numbered(width: 7, height: 5)
        for orientation in 1...8 {
            let upright = try #require(PictureTurn.turned(stored, orientation: UInt8(orientation)))
            let size = CGSize(width: upright.width, height: upright.height)
            for rect in [
                CGRect(x: 1, y: 1, width: 2, height: 3), CGRect(origin: .zero, size: size),
                CGRect(x: size.width - 1, y: size.height - 1, width: 1, height: 1),
            ] {
                let expected = try #require(upright.cropping(to: rect))
                let cut = PictureAreaGeometry.storedRect(
                    ofUpright: rect, stored: CGSize(width: 7, height: 5), orientation: orientation)
                let part = try #require(stored.cropping(to: cut))
                let turned = try #require(PictureTurn.turned(part, orientation: UInt8(orientation)))
                #expect(turned.width == Int(rect.width) && turned.height == Int(rect.height), "\(orientation) \(rect)")
                #expect(try pixels(turned) == pixels(expected), "\(orientation) \(rect)")
            }
        }
        // An orientation the file shouldn't have is taken as upright.
        let rect = CGRect(x: 1, y: 2, width: 3, height: 1)
        #expect(
            PictureAreaGeometry.storedRect(ofUpright: rect, stored: CGSize(width: 7, height: 5), orientation: 0) == rect
        )
    }

    /// A folder of its own for a test's files, gone at its end.
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "area-copy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// `image` written to `url` as `type`, with `properties`.
    private func write(_ image: CGImage, to url: URL, as type: UTType, _ properties: [CFString: Any] = [:]) throws {
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
    }

    /// A picture `width` by `height`, its left half `left` and its right half `right`, in `space`.
    private func halves(
        width: Int, height: Int, space: CGColorSpace, left: [CGFloat], right: [CGFloat], bits: Int = 8,
        info: UInt32 = CGImageAlphaInfo.noneSkipLast.rawValue
    ) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: bits, bytesPerRow: 0, space: space,
                bitmapInfo: info))
        context.setFillColor(try #require(CGColor(colorSpace: space, components: left)))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(try #require(CGColor(colorSpace: space, components: right)))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return try #require(context.makeImage())
    }

    /// The red and blue of `image` at `x`, `y` from its top left, as sRGB shows it, from 0 to 255.
    private func redAndBlue(_ image: CGImage, x: Int, y: Int) throws -> (red: Int, blue: Int) {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { bytes in
            let context = try #require(
                CGContext(
                    data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        }
        return (Int(pixel[0]), Int(pixel[2]))
    }

    // A JPEG turned by its EXIF orientation (6, a quarter right, as phones save portraits) is copied upright: its
    // stored left half, red, is the picture's top.
    @Test func aPictureTurnedByItsOrientationIsCopiedUpright() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "turned.jpg")
        let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let stored = try halves(width: 400, height: 200, space: srgb, left: [1, 0, 0, 1], right: [0, 0, 1, 1])
        try write(stored, to: url, as: .jpeg, [kCGImagePropertyOrientation: 6])
        let header = try #require(PictureReader.header(url, path: url.path))
        #expect(header.pixelSize == CGSize(width: 200, height: 400))
        let top = try #require(
            PictureAreaCopy.image(
                url, header: header, upright: CGRect(x: 20, y: 20, width: 160, height: 160),
                rotation: PictureRotation(),
                develop: .plain))
        let bottom = try #require(
            PictureAreaCopy.image(
                url, header: header, upright: CGRect(x: 20, y: 220, width: 160, height: 160),
                rotation: PictureRotation(), develop: .plain))
        #expect(top.width == 160 && top.height == 160)
        let red = try redAndBlue(top, x: 80, y: 80)
        let blue = try redAndBlue(bottom, x: 80, y: 80)
        #expect(red.red > 200 && red.blue < 60, "\(red)")
        #expect(blue.blue > 200 && blue.red < 60, "\(blue)")
    }

    // A part of a JPEG turned by its EXIF orientation, made at a share of its pixels (decoded smaller, cut where it is
    // stored, then turned), is the same part upright as at its own pixels: a quarter right (6, its stored left half,
    // red, on top) and a quarter left (8), a part across the two halves at a half and a quarter.
    @Test func aPartOfATurnedJPEGAtAShareIsThePartUpright() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let stored = try halves(width: 800, height: 400, space: srgb, left: [1, 0, 0, 1], right: [0, 0, 1, 1])
        for orientation in [6, 8] {
            let url = folder.appending(path: "turned-\(orientation).jpg")
            try write(stored, to: url, as: .jpeg, [kCGImagePropertyOrientation: orientation])
            let header = try #require(PictureReader.header(url, path: url.path))
            #expect(header.pixelSize == CGSize(width: 400, height: 800))
            // From a quarter of the way down to three quarters: the top half of it one colour, the bottom the other.
            let rect = CGRect(x: 0, y: 200, width: 400, height: 400)
            let full = try #require(PictureReader.part(url, header: header, rect: rect, hdr: false, develop: .plain))
            #expect(full.image.width == 400 && full.image.height == 400)
            let top = try redAndBlue(full.image, x: 200, y: 100)
            let bottom = try redAndBlue(full.image, x: 200, y: 300)
            #expect(abs(top.red - bottom.red) > 150, "\(orientation): \(top) \(bottom)")
            if orientation == 6 { #expect(top.red > 200 && bottom.blue > 200, "\(top) \(bottom)") }
            for share in [0.5, 0.25] as [CGFloat] {
                let part = try #require(
                    PictureReader.part(url, header: header, rect: rect, hdr: false, resolution: share, develop: .plain))
                let side = Int(400 * share)
                #expect(part.image.width == side && part.image.height == side, "\(orientation) at \(share)")
                let partTop = try redAndBlue(part.image, x: side / 2, y: side / 4)
                let partBottom = try redAndBlue(part.image, x: side / 2, y: side * 3 / 4)
                for (made, expected) in [(partTop, top), (partBottom, bottom)] {
                    #expect(
                        abs(made.red - expected.red) < 30 && abs(made.blue - expected.blue) < 30,
                        "\(orientation) at \(share): \(made) against \(expected)")
                }
            }
        }
    }

    // A CMYK JPEG, which a PNG can't hold, and a float TIFF are copied too, in RGB.
    @Test func picturesAPNGCantHoldAsTheyAreAreCopiedInRGB() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let cmyk = try #require(CGColorSpace(name: CGColorSpace.genericCMYK))
        let print = try halves(
            width: 200, height: 100, space: cmyk, left: [0, 1, 1, 0, 1], right: [1, 1, 0, 0, 1],
            info: CGImageAlphaInfo.none.rawValue)
        let cmykURL = folder.appending(path: "print.jpg")
        try write(print, to: cmykURL, as: .jpeg)
        let linear = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
        let float = try halves(
            width: 200, height: 100, space: linear, left: [1, 0, 0, 1], right: [0, 0, 1, 1], bits: 32,
            info: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue)
        let floatURL = folder.appending(path: "float.tiff")
        try write(float, to: floatURL, as: .tiff)
        for url in [cmykURL, floatURL] {
            let header = try #require(PictureReader.header(url, path: url.path), "\(url.lastPathComponent)")
            let part = try #require(
                PictureAreaCopy.image(
                    url, header: header, upright: CGRect(x: 10, y: 10, width: 180, height: 80),
                    rotation: PictureRotation(), develop: .plain),
                "\(url.lastPathComponent)")
            let png = try #require(PictureAreaCopy.clipboardPNG(part), "\(url.lastPathComponent)")
            let read = try #require(
                CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            #expect(read.width == 180 && read.height == 80, "\(url.lastPathComponent)")
            #expect(read.colorSpace?.model == .rgb, "\(url.lastPathComponent)")
            let left = try redAndBlue(read, x: 20, y: 40)
            let right = try redAndBlue(read, x: 160, y: 40)
            // Red on the left and blue on the right, as near as CMYK's inks come to them.
            #expect(left.red > left.blue + 100, "\(url.lastPathComponent) \(left)")
            #expect(right.blue > right.red + 60, "\(url.lastPathComponent) \(right)")
        }
    }

    // An extended-range float picture (as OpenEXR and Radiance files read), which has no 8-bit context in its own
    // space, is drawn in sRGB for its PNG.
    @Test func anExtendedRangePictureIsCopiedInSRGB() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
        let float = try halves(
            width: 64, height: 32, space: space, left: [1, 0, 0, 1], right: [0, 0, 1, 1], bits: 32,
            info: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue)
        #expect(try redAndBlue(float, x: 8, y: 16).red > 200)
        let rgb = try #require(PictureAreaCopy.rgb(float))
        #expect(try redAndBlue(rgb, x: 8, y: 16).red > 200)
        #expect(rgb.bitsPerComponent == 8 && rgb.colorSpace?.model == .rgb)
        let png = try #require(PictureAreaCopy.clipboardPNG(float))
        let read = try #require(
            CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let left = try redAndBlue(read, x: 8, y: 16)
        #expect(read.width == 64 && left.red > 200 && left.blue < 60, "\(left)")
    }

    /// A 16-bit sRGB picture `width` by `height` whose every pixel has its own color, from its place, in values 8 bits
    /// can't hold.
    private func numbered16(width: Int, height: Int) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var samples = [UInt16](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 3
                samples[index] = UInt16(300 * x + 7)
                samples[index + 1] = UInt16(500 * y + 11)
                samples[index + 2] = UInt16(40_000 + 3 * (x + y))
            }
        }
        let data = samples.withUnsafeBytes { Data($0) }
        let provider = try #require(CGDataProvider(data: data as CFData))
        return try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 48, bytesPerRow: width * 6,
                space: space,
                bitmapInfo: CGBitmapInfo(
                    rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    /// The red, green and blue of every pixel of `image` in 16 bits, row by row from the top left.
    private func samples16(_ image: CGImage) throws -> [[UInt16]] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 16,
                bytesPerRow: image.width * 8, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue))
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = try #require(context.data)
        let all = UnsafeBufferPointer(
            start: data.assumingMemoryBound(to: UInt16.self), count: image.width * image.height * 4)
        return (0..<image.width * image.height).map { pixel in (0..<3).map { UInt16(littleEndian: all[pixel * 4 + $0]) }
        }
    }

    // A 16-bit picture is copied in 16 bits whether or not it is turned: by its EXIF orientation, as the Viewer turns
    // it, or both; its pasted PNG keeps them.
    @Test func aSixteenBitPictureTurnedIsCopiedInSixteenBits() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (width, height) = (7, 5)
        let stored = try numbered16(width: width, height: height)
        let storedSamples = try samples16(stored)
        // Upright as stored, and as the file's orientation 6 (a quarter right) turns it.
        for orientation in [1, 6] {
            let url = folder.appending(path: "deep-\(orientation).tiff")
            try write(stored, to: url, as: .tiff, [kCGImagePropertyOrientation: orientation])
            let header = try #require(PictureReader.header(url, path: url.path))
            let upright = header.pixelSize
            // Turned a quarter right more by the Viewer.
            let copied = try #require(
                PictureAreaCopy.image(
                    url, header: header, upright: CGRect(origin: .zero, size: upright),
                    rotation: PictureRotation(quarters: 1), develop: .plain))
            #expect(copied.bitsPerComponent == 16, "\(orientation)")
            // Where each pixel copied comes from in the picture stored: a quarter right once or twice.
            let quarters = orientation == 6 ? 2 : 1
            #expect(copied.width == (quarters == 1 ? height : width), "\(orientation)")
            let copiedSamples = try samples16(copied)
            for yo in 0..<copied.height {
                for xo in 0..<copied.width {
                    let (x, y) = quarters == 1 ? (yo, height - 1 - xo) : (width - 1 - xo, height - 1 - yo)
                    #expect(
                        copiedSamples[yo * copied.width + xo] == storedSamples[y * width + x],
                        "\(orientation) at \(xo),\(yo)")
                }
            }
            let png = try #require(PictureAreaCopy.clipboardPNG(copied))
            let pasted = try #require(
                CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            let pastedSamples = try samples16(pasted)
            #expect(pasted.bitsPerComponent == 16 && pastedSamples == copiedSamples, "\(orientation)")
        }
    }

    // A palette PNG is cut as it is stored, its pixels kept.
    @Test func aPalettePictureIsCopiedAsStored() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let base = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let table: [UInt8] = [255, 0, 0, 0, 0, 255]
        let space = try #require(CGColorSpace(indexedBaseSpace: base, last: 1, colorTable: table))
        var indices = [UInt8](repeating: 0, count: 40 * 20)
        for y in 0..<20 { for x in 20..<40 { indices[y * 40 + x] = 1 } }
        let provider = try #require(CGDataProvider(data: Data(indices) as CFData))
        let palette = try #require(
            CGImage(
                width: 40, height: 20, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 40, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil,
                shouldInterpolate: false, intent: .defaultIntent))
        let url = folder.appending(path: "palette.png")
        try write(palette, to: url, as: .png)
        let read = try #require(
            CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        #expect(read.colorSpace?.model == .indexed)
        let header = try #require(PictureReader.header(url, path: url.path))
        let part = try #require(
            PictureAreaCopy.image(
                url, header: header, upright: CGRect(x: 10, y: 5, width: 20, height: 10), rotation: PictureRotation(),
                develop: .plain))
        #expect(part.width == 20 && part.height == 10 && part.colorSpace?.model == .indexed)
        // Its PNG reads back with its pixels.
        let png = try #require(PictureAreaCopy.clipboardPNG(part))
        let pasted = try #require(
            CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let pastedLeft = try redAndBlue(pasted, x: 2, y: 5)
        let pastedRight = try redAndBlue(pasted, x: 17, y: 5)
        #expect(pastedLeft.red == 255 && pastedRight.blue == 255, "\(pastedLeft) \(pastedRight)")
        let left = try redAndBlue(part, x: 2, y: 5)
        let right = try redAndBlue(part, x: 17, y: 5)
        #expect(left.red == 255 && left.blue == 0 && right.blue == 255 && right.red == 0, "\(left) \(right)")
    }

    // A PNG's part is its own pixels, its colour space kept; turned as the Viewer shows it, the part turns too.
    @Test func aPictureIsCopiedAtItsOwnPixelsInItsOwnColorSpace() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "area-copy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "p.png")
        let whole = try numbered(width: 7, height: 5)
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, whole, nil)
        #expect(CGImageDestinationFinalize(destination))
        let header = try #require(PictureReader.header(url, path: url.path))
        let rect = CGRect(x: 2, y: 1, width: 4, height: 3)
        let part = try #require(
            PictureAreaCopy.image(url, header: header, upright: rect, rotation: PictureRotation(), develop: .plain))
        #expect(part.colorSpace?.name == CGColorSpace.sRGB)
        let wanted = try #require(whole.cropping(to: rect))
        #expect(try pixels(part) == pixels(wanted))
        let turned = try #require(
            PictureAreaCopy.image(
                url, header: header, upright: rect, rotation: PictureRotation(quarters: 1), develop: .plain))
        #expect(turned.width == 3 && turned.height == 4)
        let cropped = try #require(whole.cropping(to: rect))
        let expected = try #require(PictureTurn.turned(cropped, orientation: 6))
        #expect(try pixels(turned) == pixels(expected))
        // Turned right, the part's top left is its bottom left upright, its top right its top left.
        let upright = try pixels(cropped)
        let right = try pixels(turned)
        #expect(Array(right[0..<3]) == Array(upright[(2 * 4) * 4..<(2 * 4) * 4 + 3]))
        #expect(Array(right[(3 - 1) * 4..<(3 - 1) * 4 + 3]) == Array(upright[0..<3]))
        let png = try #require(PictureAreaCopy.png(part))
        let read = try #require(
            CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        #expect(read.width == 4 && read.height == 3)
        #expect(PictureAreaCopy.orientation(PictureRotation(quarters: 3)) == 8)
    }

    // An area of a damaged file: a JPEG cut short gives what it holds, the right size, or nothing; bytes that only
    // bear a picture's name give nothing, and a RAW whose data is cut short its embedded JPEG's part or nothing, never
    // a crash.
    @Test func anAreaOfADamagedFileIsWhatItHoldsOrNothing() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let whole = folder.appending(path: "whole.jpg")
        let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try write(
            try halves(width: 400, height: 300, space: srgb, left: [1, 0, 0, 1], right: [0, 0, 1, 1]), to: whole,
            as: .jpeg)
        let header = try #require(PictureReader.header(whole, path: whole.path))
        let data = try Data(contentsOf: whole)
        let rect = CGRect(x: 20, y: 20, width: 200, height: 100)
        for share in [2, 3, 10] {
            let cut = folder.appending(path: "cut-\(share).jpg")
            try data.prefix(data.count / share).write(to: cut)
            let part = PictureAreaCopy.image(
                cut, header: header, upright: rect, rotation: PictureRotation(quarters: 1), develop: .plain)
            if let part { #expect(part.width == 100 && part.height == 200, "cut to 1/\(share)") }
        }
        let noise = folder.appending(path: "noise.jpg")
        try Data((0..<20_000).map { UInt8(truncatingIfNeeded: ($0 &* 2_654_435_761) >> 7) }).write(to: noise)
        #expect(
            PictureAreaCopy.image(noise, header: header, upright: rect, rotation: PictureRotation(), develop: .plain)
                == nil)
        let dng = folder.appending(path: "cut.dng")
        let raw = try #require(
            TestPictures.dng(width: 600, height: 400, raw: .green, embedded: .red, embeddedWidth: 300))
        try raw.prefix(raw.count / 2).write(to: dng)
        var rawHeader = PictureHeader(pixelSize: CGSize(width: 600, height: 400))
        rawHeader.isRaw = true
        let rawPart = PictureAreaCopy.image(
            dng, header: rawHeader, upright: CGRect(x: 0, y: 0, width: 100, height: 100), rotation: PictureRotation(),
            develop: .plain)
        if let rawPart { #expect(rawPart.width > 0 && rawPart.height > 0) }
    }
}
