// Files the Viewer's window tests write: PDFs, a picture and a sound
import AppKit
import CoreText
import Foundation
import Testing

/// A PDF of one US Letter page with a grey box and no text, as a scan's page has none.
func writeBlankPDF(to url: URL) throws {
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    context.setFillColor(gray: 0.5, alpha: 1)
    context.fill(CGRect(x: 72, y: 72, width: 468, height: 648))
    context.endPDFPage()
    context.closePDF()
}

/// A PDF of `pages` US Letter pages, each with its number.
func writePDF(pages: Int, to url: URL) throws {
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
    for page in 1...pages {
        context.beginPDFPage(nil)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: "Page \(page)", attributes: [.font: NSFont.systemFont(ofSize: 48)]))
        context.textPosition = CGPoint(x: 72, y: 700)
        CTLineDraw(line, context)
        context.endPDFPage()
    }
    context.closePDF()
}

/// A PNG of `width` by `height` pixels.
func writePNG(width: Int, height: Int, to url: URL) throws {
    let rep = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    try #require(rep.representation(using: .png, properties: [:])).write(to: url)
}

/// `seconds` of a quiet tone as a WAV: 8 kHz, one channel, 16 bits.
func writeWAV(seconds: Int, to url: URL) throws {
    let rate = 8000
    let samples = rate * seconds
    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    data.append(contentsOf: Array("RIFF".utf8))
    append(UInt32(36 + samples * 2))
    data.append(contentsOf: Array("WAVEfmt ".utf8))
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(rate))
    append(UInt32(rate * 2))
    append(UInt16(2))
    append(UInt16(16))
    data.append(contentsOf: Array("data".utf8))
    append(UInt32(samples * 2))
    for index in 0..<samples { append(Int16(sin(Double(index) * 0.3) * 300)) }
    try data.write(to: url)
}
