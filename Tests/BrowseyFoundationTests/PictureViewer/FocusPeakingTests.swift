// Focus peaking marks the sharp edges of a picture and not the blurred ones
import Foundation
import Testing

@testable import BrowseyFoundation

struct FocusPeakingTests {
    /// A picture `width` by `height` of dark and light stripes `square` pixels wide, its right half blurred by a box
    /// `blur` pixels wide, as a lens out of focus would: RGBA, 4 bytes a pixel.
    private func halfBlurred(width: Int, height: Int, square: Int, blur: Int) -> [UInt8] {
        var light = [Double](repeating: 0, count: width * height)
        for row in 0..<height {
            for column in 0..<width {
                light[row * width + column] = (column / square) % 2 == 0 ? 235 : 20
            }
        }
        var blurred = light
        let half = blur / 2
        for row in 0..<height {
            for column in (width / 2)..<width {
                var sum = 0.0
                var count = 0.0
                for dy in -half...half {
                    for dx in -half...half {
                        let y = min(max(row + dy, 0), height - 1)
                        let x = min(max(column + dx, 0), width - 1)
                        sum += light[y * width + x]
                        count += 1
                    }
                }
                blurred[row * width + column] = sum / count
            }
        }
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for index in 0..<(width * height) {
            let value = UInt8(blurred[index].rounded())
            rgba[index * 4] = value
            rgba[index * 4 + 1] = value
            rgba[index * 4 + 2] = value
        }
        return rgba
    }

    /// The marks as a filter writing into a second picture works them out, the Sobel operator's |x| + |y| on each
    /// inside pixel's light: what the marks made in place must equal, pixel for pixel.
    private func reference(_ rgba: [UInt8], width: Int, height: Int, bytesPerRow: Int) -> [UInt32] {
        var marks = [UInt32](repeating: 0, count: width * height)
        guard width > 2, height > 2 else { return marks }
        func light(_ row: Int, _ column: Int) -> Int {
            let at = row * bytesPerRow + column * 4
            return (77 * Int(rgba[at]) + 150 * Int(rgba[at + 1]) + 29 * Int(rgba[at + 2])) >> 8
        }
        for row in 1..<(height - 1) {
            for column in 1..<(width - 1) {
                let x =
                    (light(row - 1, column + 1) + 2 * light(row, column + 1) + light(row + 1, column + 1))
                    - (light(row - 1, column - 1) + 2 * light(row, column - 1) + light(row + 1, column - 1))
                let y =
                    (light(row + 1, column - 1) + 2 * light(row + 1, column) + light(row + 1, column + 1))
                    - (light(row - 1, column - 1) + 2 * light(row - 1, column) + light(row - 1, column + 1))
                if abs(x) + abs(y) >= FocusPeaking.edgeLevel { marks[row * width + column] = FocusPeaking.mark }
            }
        }
        return marks
    }

    /// The marks made in place of `rgba`, its rows `bytesPerRow` apart, starting `offset` bytes into the memory: how
    /// many, each pixel's, and the bytes past each row's pixels as they are after (those of the last row where `rgba`
    /// has them). Bytes before and after `rgba` in the memory are left alone.
    private func marked(
        _ rgba: [UInt8], width: Int, height: Int, bytesPerRow: Int? = nil, offset: Int = 0
    ) -> (count: Int, marks: [UInt32], padding: [UInt8]) {
        let stride = bytesPerRow ?? width * 4
        let after = [UInt8](repeating: 0xCD, count: 7)
        var memory = [UInt8](repeating: 0xAB, count: offset) + rgba + after
        let count = memory.withUnsafeMutableBytes { all in
            FocusPeaking.mark(
                rgba: UnsafeMutableRawBufferPointer(rebasing: all[offset..<(offset + rgba.count)]), width: width,
                height: height, bytesPerRow: stride)
        }
        var marks: [UInt32] = []
        var padding: [UInt8] = []
        for row in 0..<height {
            let start = offset + row * stride
            for column in 0..<width {
                let at = start + column * 4
                marks.append(
                    UInt32(memory[at]) | UInt32(memory[at + 1]) << 8 | UInt32(memory[at + 2]) << 16
                        | UInt32(memory[at + 3]) << 24)
            }
            padding += memory[(start + width * 4)..<min(start + stride, offset + rgba.count)]
        }
        #expect(memory[0..<offset].allSatisfy { $0 == 0xAB }, "nothing before the picture is written")
        #expect(Array(memory.suffix(after.count)) == after, "nothing after the picture is written")
        return (count, marks, padding)
    }

    private func marks(_ rgba: [UInt8], width: Int, height: Int) -> (count: Int, marks: [UInt32]) {
        let made = marked(rgba, width: width, height: height)
        return (made.count, made.marks)
    }

    // The sharp half's edges are marked, the blurred half's not one, and every other pixel is cleared.
    @Test func onlyTheSharpHalfIsMarked() {
        let (width, height) = (160, 80)
        let picture = halfBlurred(width: width, height: height, square: 20, blur: 15)
        let (count, marks) = marks(picture, width: width, height: height)
        var left = 0
        var right = 0
        for row in 0..<height {
            for column in 0..<width where marks[row * width + column] != 0 {
                #expect(marks[row * width + column] == FocusPeaking.mark)
                if column < width / 2 - 2 { left += 1 } else if column >= width / 2 + 2 { right += 1 }
            }
        }
        #expect(left > 200, "\(left)")
        #expect(right == 0, "\(right)")
        #expect(count == marks.count { $0 == FocusPeaking.mark })
        #expect(marks == reference(picture, width: width, height: height, bytesPerRow: width * 4))
    }

    // Made in place, the marks are those of the picture as it was, pixel for pixel, whatever its size, wherever its
    // rows start and however far apart: each row's light is read before the rows it is compared with are written.
    @Test func marksMadeInPlaceAreThoseOfThePictureAsItWas() {
        var generator = SystemRandomNumberGenerator()
        let sizes = [(1, 1), (2, 2), (3, 3), (4, 3), (3, 7), (5, 5), (17, 9), (64, 48), (131, 77)]
        for (width, height) in sizes {
            for padding in [0, 4, 13] {
                for offset in [0, 1, 3] {
                    let stride = width * 4 + padding
                    // Light that jumps, so many pixels are steep and many aren't. The memory ends with the last row's
                    // pixels, or past its padding.
                    let size = offset == 3 ? stride * (height - 1) + width * 4 : stride * height
                    let rgba = (0..<size).map { _ in UInt8.random(in: 0...255, using: &generator) & 0xF0 }
                    let made = marked(rgba, width: width, height: height, bytesPerRow: stride, offset: offset)
                    let expected = reference(rgba, width: width, height: height, bytesPerRow: stride)
                    #expect(made.marks == expected, "\(width)x\(height), \(padding) padding, at \(offset)")
                    #expect(made.count == expected.count { $0 != 0 })
                    // What lies past each row's pixels is the picture's own and left alone.
                    var before: [UInt8] = []
                    for row in 0..<height {
                        before += rgba[(row * stride + width * 4)..<min((row + 1) * stride, rgba.count)]
                    }
                    #expect(made.padding == before)
                }
            }
        }
        // Sharp stripes and blurred ones, a picture's edges and not noise.
        for blur in [1, 3, 9] {
            let picture = halfBlurred(width: 96, height: 40, square: 7, blur: blur)
            #expect(
                marks(picture, width: 96, height: 40).marks
                    == reference(
                        picture, width: 96, height: 40, bytesPerRow: 96 * 4))
        }
    }

    // A picture of one light, and one too small to have an inside, has nothing marked, and is cleared.
    @Test func aFlatOrTinyPictureHasNothingMarked() {
        let flat = [UInt8](repeating: 128, count: 20 * 20 * 4)
        let (flatCount, flatMarks) = marks(flat, width: 20, height: 20)
        #expect(flatCount == 0 && flatMarks.allSatisfy { $0 == 0 })
        for (width, height) in [(1, 1), (2, 1), (3, 1), (1, 3), (2, 2), (2, 9), (9, 2)] {
            let picture = [UInt8](repeating: 200, count: width * height * 4)
            let (count, cleared) = marks(picture, width: width, height: height)
            #expect(count == 0 && cleared.allSatisfy { $0 == 0 }, "\(width)x\(height)")
        }
    }

    // Memory too small for the picture it is said to hold is left as it is.
    @Test func memoryTooSmallForThePictureIsLeftAlone() {
        var memory = [UInt8](repeating: 9, count: 10 * 10 * 4 - 1)
        let count = memory.withUnsafeMutableBytes {
            FocusPeaking.mark(rgba: $0, width: 10, height: 10, bytesPerRow: 40)
        }
        #expect(count == 0 && memory.allSatisfy { $0 == 9 })
        let narrow = memory.withUnsafeMutableBytes {
            FocusPeaking.mark(rgba: $0, width: 10, height: 2, bytesPerRow: 39)
        }
        #expect(narrow == 0 && memory.allSatisfy { $0 == 9 })
    }
}
