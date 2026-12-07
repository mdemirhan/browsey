import CoreGraphics
import Foundation
import ImageIO

extension TestPictures {
    /// A picture brighter than white, as an HDR photo is: dark grey, its top left quarter four times as bright as
    /// white, in extended linear Display P3 at 16 bits a colour.
    public static func bright(width: Int, height: Int) -> CGImage? {
        let info =
            CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue
            | CGImageByteOrderInfo.order16Little.rawValue
        guard
            let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 16, bytesPerRow: 0, space: space,
                bitmapInfo: info),
            let dark = CGColor(colorSpace: space, components: [0.2, 0.2, 0.2, 1]),
            let light = CGColor(colorSpace: space, components: [4, 4, 4, 1])
        else { return nil }
        context.setFillColor(dark)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(light)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
        return context.makeImage()
    }

    /// Writes a HEIC of `bright(width:height:)` that holds its light above white as an ISO gain map, as an iPhone's
    /// photos do.
    public static func writeHDRWithGainMap(width: Int, height: Int, to url: URL) throws {
        struct Failure: Error, CustomStringConvertible {
            var description: String
        }
        guard let image = bright(width: width, height: height),
            let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.heic" as CFString, 1, nil)
        else { throw Failure(description: "couldn't make the picture for \(url.path)") }
        CGImageDestinationAddImage(
            destination, image,
            [kCGImageDestinationEncodeRequest: kCGImageDestinationEncodeToISOGainmap] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw Failure(description: "couldn't write \(url.path)")
        }
    }
}
