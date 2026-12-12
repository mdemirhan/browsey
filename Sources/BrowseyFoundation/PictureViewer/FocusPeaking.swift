// Focus peaking: the edges in focus marked over a picture
import Foundation

/// The edges sharp enough to be in focus, marked in a color over the picture: where the light changes steeply from one
/// pixel to the next, as it does only where the picture is sharp. A missed focus has no steep edges, so nothing on its
/// subject is marked, which shows at fit without zooming.
public enum FocusPeaking {
    /// How steep the light's change across a pixel must be to be marked: the Sobel operator's |x| + |y| on the
    /// luminance, 0 to 255, out of 2,040. Tuned by hand on sharp and missed pictures: the edges of a sharp subject
    /// pass it at the screen's size, those of a subject out of focus, and a picture's noise, don't.
    public static let edgeLevel = 180
    /// The mark: a bright green, unlike Exposure Warnings' red and blue, opaque, premultiplied RGBA in memory order.
    public static let mark = UInt32(littleEndian: 0xFF40_FF20)

    /// Replaces `width` by `height` pixels of `rgba` (4 bytes a pixel, its rows `bytesPerRow` apart) with their
    /// marks, in place: `mark` (premultiplied RGBA) on each edge at `level` or steeper, clear elsewhere. The picture's
    /// outermost pixels, which have no neighbors on one side, are never marked; bytes past a row's pixels are left
    /// alone. Returns how many were marked.
    ///
    /// The marks take the picture's place as the filter passes down it: each row's light is read into a ring of three
    /// rows before any of the rows it is compared with are written over, so the marks are those of the picture as it
    /// was, and no second picture's worth of memory is held while they are made.
    @discardableResult
    public static func mark(
        rgba: UnsafeMutableRawBufferPointer, width: Int, height: Int, bytesPerRow: Int, level: Int = edgeLevel
    ) -> Int {
        guard width > 0, height > 0, bytesPerRow >= width * 4,
            rgba.count >= bytesPerRow * (height - 1) + width * 4, let base = rgba.baseAddress
        else { return 0 }
        // Read and written as raw bytes, whatever the memory is bound to; rows may start anywhere, so pixels are written
        // by unaligned stores, never through a bound UInt32.
        let pixels = base
        func clear(row: Int) { memset(pixels + row * bytesPerRow, 0, width * 4) }
        guard width > 2, height > 2 else {
            for row in 0..<height { clear(row: row) }
            return 0
        }
        let threshold = Int32(level)
        var marked = 0
        var ring = [UInt8](repeating: 0, count: width * 3)
        ring.withUnsafeMutableBufferPointer { ring in
            let light = ring.baseAddress!
            // The light of row `row`, (77 R + 150 G + 29 B) / 256, into the ring's slot for it.
            func read(row: Int) {
                let from = pixels + row * bytesPerRow
                let into = light + (row % 3) * width
                for column in 0..<width {
                    let at = column * 4
                    let red = Int32(from.load(fromByteOffset: at, as: UInt8.self))
                    let green = Int32(from.load(fromByteOffset: at + 1, as: UInt8.self))
                    let blue = Int32(from.load(fromByteOffset: at + 2, as: UInt8.self))
                    into[column] = UInt8((77 * red + 150 * green + 29 * blue) >> 8)
                }
            }
            read(row: 0)
            read(row: 1)
            clear(row: 0)
            for row in 1..<(height - 1) {
                read(row: row + 1)
                let above = light + ((row - 1) % 3) * width
                let here = light + (row % 3) * width
                let below = light + ((row + 1) % 3) * width
                let target = pixels + row * bytesPerRow
                target.storeBytes(of: 0, as: UInt32.self)
                for column in 1..<(width - 1) {
                    let left = column - 1
                    let right = column + 1
                    let x =
                        (Int32(above[right]) + 2 * Int32(here[right]) + Int32(below[right]))
                        - (Int32(above[left]) + 2 * Int32(here[left]) + Int32(below[left]))
                    let y =
                        (Int32(below[left]) + 2 * Int32(below[column]) + Int32(below[right]))
                        - (Int32(above[left]) + 2 * Int32(above[column]) + Int32(above[right]))
                    let steep = abs(x) + abs(y) >= threshold
                    target.storeBytes(of: steep ? mark : 0, toByteOffset: column * 4, as: UInt32.self)
                    if steep { marked += 1 }
                }
                target.storeBytes(of: 0, toByteOffset: (width - 1) * 4, as: UInt32.self)
            }
            clear(row: height - 1)
        }
        return marked
    }
}
