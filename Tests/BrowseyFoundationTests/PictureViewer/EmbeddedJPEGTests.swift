// The JPEGs inside a camera's RAW file macOS can't read, found by their own structure: whole ones only, the largest
// first, one nested in another's EXIF too, and in time linear in the file's size however its segments lead
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@Suite struct EmbeddedJPEGTests {
    /// A JPEG's bytes as its structure has them, not a picture: its start, `segments` application segments of
    /// `payload` bytes, a start of scan with `scan` bytes of picture data, and its end.
    private func jpeg(segments: Int = 1, payload: [UInt8] = [UInt8](repeating: 0x41, count: 40), scan: Int = 2000)
        -> [UInt8]
    {
        var bytes: [UInt8] = [0xFF, 0xD8]
        for _ in 0..<segments {
            let length = payload.count + 2
            bytes += [0xFF, 0xE1, UInt8(length >> 8), UInt8(length & 0xFF)] + payload
        }
        // A baseline frame, then the scan's header and its data, with a stuffed FF 00 and a restart in it.
        bytes += [0xFF, 0xC0, 0x00, 0x05, 0x08, 0x00, 0x01]
        bytes += [0xFF, 0xDA, 0x00, 0x04, 0x01, 0x00]
        bytes += [UInt8](repeating: 0x12, count: scan / 2) + [0xFF, 0x00, 0xFF, 0xD3]
        bytes += [UInt8](repeating: 0x34, count: scan / 2)
        return bytes + [0xFF, 0xD9]
    }

    // A whole JPEG among other bytes is found where it is; one cut short or with no picture data isn't.
    @Test func aWholeJPEGIsFoundWhereItIs() {
        let inside = jpeg()
        let data = Data([UInt8](repeating: 0, count: 300) + inside + [UInt8](repeating: 7, count: 100))
        #expect(EmbeddedJPEG.candidates(in: data) == [300..<(300 + inside.count)])
        #expect(EmbeddedJPEG.candidates(in: Data([0, 0] + inside.dropLast(2))).isEmpty, "cut short")
        let noScan: [UInt8] =
            [0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x04, 0, 0] + [UInt8](repeating: 1, count: 2000)
            + [0xFF, 0xD9]
        #expect(EmbeddedJPEG.candidates(in: Data(noScan)).isEmpty, "no picture data")
    }

    // A thumbnail in a preview's EXIF is found too, the preview first, as the largest.
    @Test func aThumbnailInAPreviewsEXIFIsFoundAfterIt() {
        let thumbnail = jpeg(scan: 1200)
        let preview = jpeg(payload: thumbnail, scan: 6000)
        let found = EmbeddedJPEG.candidates(in: Data([9, 9, 9] + preview))
        #expect(found.count == 2)
        #expect(found.first == 3..<(3 + preview.count))
        #expect(found.last?.count == thumbnail.count)
    }

    // A RAW's sensor data stored as a lossless JPEG is no preview.
    @Test func aLosslessFrameIsNoPreview() {
        var lossless = jpeg()
        let frame = lossless.firstIndex(of: 0xC0).map { $0 } ?? 0
        lossless[frame] = 0xC3
        #expect(EmbeddedJPEG.candidates(in: Data(lossless)).isEmpty)
    }

    // A file whose segments each hold a start that leads on through all the segments after it (a comment segment
    // holding FF D8, the next segment's FF FE taken as the start's first marker) is walked once, not once from each
    // start: 60,000 of them take milliseconds, where each walked to the end took seconds.
    @Test func startsThatLeadIntoOneLongChainAreWalkedOnce() {
        let segment: [UInt8] = [0xFF, 0xFE, 0x00, 0x04, 0xFF, 0xD8]
        var bytes: [UInt8] = [0xFF, 0xD8]
        bytes.reserveCapacity(60_000 * segment.count + 2)
        for _ in 0..<60_000 { bytes += segment }
        let data = Data(bytes)
        let measured = CPUTime.measureThread { EmbeddedJPEG.candidates(in: data) }
        #expect(measured.value.isEmpty)
        #expect(measured.seconds < 0.5, "\(measured.seconds) s")
    }
}
