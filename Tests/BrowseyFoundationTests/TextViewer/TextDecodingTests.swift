import Foundation
import Testing

@testable import BrowseyFoundation

@Suite struct TextDecodingTests {
    @Test func utf8IsReadAndWrittenBackByteForByte() throws {
        let data = Data("héllo\nwörld\n".utf8)
        let (text, format) = try #require(TextDecoding.decode(data))
        #expect(text == "héllo\nwörld\n")
        #expect(format == TextFormat(encoding: .utf8, hasBOM: false, lineEnding: .lf))
        #expect(TextDecoding.encode(text, as: format) == data)
    }

    @Test func aByteOrderMarkIsKeptAndNotShown() throws {
        let data = Data([0xEF, 0xBB, 0xBF] + Array("a\r\nb".utf8))
        let (text, format) = try #require(TextDecoding.decode(data))
        #expect(text == "a\nb")
        #expect(format.hasBOM && format.lineEnding == .crlf && format.encoding == .utf8)
        #expect(format.encodingName == "UTF-8 with BOM")
        #expect(TextDecoding.encode(text, as: format) == data)
    }

    // The bytes are read where they are, not copied first: a slice of a larger buffer, starting past its first byte,
    // with a mark and without, in UTF-8 and UTF-16, reads as the same bytes on their own do.
    @Test func aSliceIsReadAsItsOwnBytes() throws {
        let marked = Data([0xEF, 0xBB, 0xBF] + Array("héllo\r\nwörld".utf8))
        let wide = Data([0xFF, 0xFE]) + "hi 😀\n".data(using: .utf16LittleEndian)!
        for bytes in [marked, Data("plain\n".utf8), wide] {
            let padded = Data([0x58, 0x59, 0x5A]) + bytes
            let slice = padded.dropFirst(3)
            #expect(slice.startIndex == 3)
            let fromSlice = try #require(TextDecoding.decode(slice))
            let alone = try #require(TextDecoding.decode(Data(bytes)))
            #expect(fromSlice.text == alone.text && fromSlice.format == alone.format)
        }
    }

    @Test func utf16WithItsMarkIsText() throws {
        let data = Data([0xFF, 0xFE]) + "hi\n".data(using: .utf16LittleEndian)!
        let (text, format) = try #require(TextDecoding.decode(data))
        #expect(text == "hi\n")
        #expect(format.encoding == .utf16LittleEndian)
        #expect(TextDecoding.encode(text, as: format) == data)
    }

    @Test func aZeroByteWithoutAMarkIsNotText() {
        #expect(TextDecoding.decode(Data([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0x0D])) == nil)
        #expect(!TextDecoding.looksLikeText(Data([0x41, 0, 0x42])))
    }

    @Test func bytesThatArentUTF8AreReadAsWindowsLatin1() throws {
        let data = Data([0x63, 0x61, 0x66, 0xE9, 0x0A])
        let (text, format) = try #require(TextDecoding.decode(data))
        #expect(text == "café\n")
        #expect(format.encoding == .windowsCP1252)
        #expect(TextDecoding.encode(text, as: format) == data)
    }

    // A file whose first 8 KB read as UTF-8 and whose byte past them doesn't is read whole as Windows Latin 1, as one
    // with that byte at its start is (the owner, 2026-12-07), and is written back as it was.
    @Test func aByteUTF8CantReadPastTheStartReadsTheFileAsWindowsLatin1() throws {
        let data = Data(repeating: 0x61, count: TextDecoding.sniffLength * 2) + Data([0x63, 0x61, 0x66, 0xE9, 0x0A])
        let (text, format) = try #require(TextDecoding.decode(data))
        #expect(text.hasSuffix("café\n") && text.utf8.count == TextDecoding.sniffLength * 2 + 6)
        #expect(format.encoding == .windowsCP1252 && !format.hasBOM)
        #expect(TextDecoding.encode(text, as: format) == data)
    }

    // The fallback takes neither a file whose mark names its encoding nor one with a zero byte, however late.
    @Test func aMarkOrAZeroByteKeepsALateBadByteFromWindowsLatin1() {
        let late = Data(repeating: 0x61, count: TextDecoding.sniffLength * 2)
        #expect(TextDecoding.decode(Data([0xEF, 0xBB, 0xBF]) + late + Data([0xE9, 0x0A])) == nil)
        #expect(TextDecoding.decode(late + Data([0x00, 0xE9, 0x0A])) == nil)
        #expect(TextDecoding.decode(late + Data([0xE9, 0x0A, 0x00])) == nil)
    }

    @Test func aCharacterTheEncodingCantHoldCantBeWritten() {
        #expect(TextDecoding.encode("日本", as: TextFormat(encoding: .windowsCP1252)) == nil)
    }

    @Test func aMultiByteCharacterCutAtTheEndOfTheSampleIsStillText() {
        let data = Data("é".utf8).prefix(1)
        #expect(TextDecoding.looksLikeText(Data("ab".utf8) + data))
    }

    @Test func classicMacLineEndingsAreReadAndWrittenBack() throws {
        let data = Data("a\rb\rc".utf8)
        let (text, format) = try #require(TextDecoding.decode(data))
        #expect(text == "a\nb\nc")
        #expect(format.lineEnding == .cr)
        #expect(TextDecoding.encode(text, as: format) == data)
    }

    @Test func theIndentMostLinesHaveIsFound() {
        #expect(TextDecoding.indentation(of: "a\n\tb\n\tc\n") == .tabs)
        #expect(TextDecoding.indentation(of: "a\n    b\n        c\n    d\n") == .spaces(4))
        #expect(TextDecoding.indentation(of: "a:\n  b: 1\n  c:\n    d: 2\n") == .spaces(2))
        #expect(TextDecoding.indentation(of: "no indent\nat all") == nil)
    }
}
