// Whether a picture has a gain map, the light above white an HDR photo holds, read without decoding it
import Foundation
import ImageIO

public enum PictureGainMap {
    /// Whether the picture at `index` of `source` has a gain map (ISO's, or Apple's). The file's contents, where ImageIO
    /// lists them (a HEIC), name its auxiliary pictures without decoding any: 7 ms for an iPhone's 12 MP HEIC, against
    /// 50 ms to ask for the gain map itself, which decodes it. Where they don't list one (a JPEG, or a file whose list
    /// leaves it out), the gain map is asked for, which costs next to nothing for a picture without one.
    public static func has(_ source: CGImageSource, at index: Int) -> Bool {
        if let listed = listedAuxiliaryTypes(source, at: index),
            listed.contains(kCGImageAuxiliaryDataTypeISOGainMap as String)
                || listed.contains(kCGImageAuxiliaryDataTypeHDRGainMap as String)
        {
            return true
        }
        return CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, index, kCGImageAuxiliaryDataTypeISOGainMap) != nil
            || CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, index, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
    }

    /// The kinds of auxiliary picture the file's contents list for the picture at `index` (found by its own index where
    /// the list gives one, else by its place); nil where they list none.
    private static func listedAuxiliaryTypes(_ source: CGImageSource, at index: Int) -> [String]? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let properties = CGImageSourceCopyProperties(source, options) as? [CFString: Any],
            let contents = properties[kCGImagePropertyFileContentsDictionary] as? [CFString: Any],
            let images = contents[kCGImagePropertyImages] as? [[CFString: Any]],
            let image = images.first(where: { ($0[kCGImagePropertyImageIndex] as? NSNumber)?.intValue == index })
                ?? (images.indices.contains(index) ? images[index] : nil),
            let auxiliary = image[kCGImagePropertyAuxiliaryData] as? [[CFString: Any]]
        else { return nil }
        return auxiliary.compactMap { $0[kCGImagePropertyAuxiliaryDataType] as? String }
    }
}
