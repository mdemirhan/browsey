import Foundation

/// A CSV, TSV or other text of fields between separators, as the rows and fields of a table: the format as spreadsheets
/// write it (RFC 4180), and leniently where a file strays from it. A field in double quotes may hold the separator, line
/// breaks, and a quote written twice; a quote inside a field not begun with one is a quote, and what follows a field's
/// closing quote up to the separator is kept with it. Lines end in LF, CRLF or CR; the last line's end is no empty row
/// after it, but an empty line within is an empty row.
public struct DelimitedText: Sendable, Equatable {
    public let rows: [[String]]
    /// The character between fields: as asked, or as told from the text.
    public let separator: Character
    /// The fields of the longest row: a shorter row has nothing in its last columns.
    public let columnCount: Int

    /// The separators told from a text, in the order a tie goes by.
    static let candidates: [Character] = [",", "\t", ";", "|"]
    /// How much of a text the separator is told from, at most: ten lines of a wide file, far more than enough.
    static let scanned = 64 * 1024

    /// `text` read as rows of fields between `separator`, or the one its first lines use where nil (`separator(of:)`).
    /// Nil when `isCancelled` says so, which is asked every few thousand rows.
    public static func parse(
        _ text: String, separator: Character? = nil, isCancelled: () -> Bool = { false }
    ) -> DelimitedText? {
        let separator = separator ?? Self.separator(of: text)
        var text = text
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let sep = separator.asciiValue ?? UInt8(ascii: ",")
        let read: ([[String]], Int)? =
            text.utf8.withContiguousStorageIfAvailable { bytes in
                parse(bytes, separator: sep, isCancelled: isCancelled)
            } ?? Array(text.utf8).withUnsafeBufferPointer { parse($0, separator: sep, isCancelled: isCancelled) }
        guard let (rows, columns) = read else { return nil }
        return DelimitedText(rows: rows, separator: separator, columnCount: columns)
    }

    private static let quote = UInt8(ascii: "\"")
    private static let lineFeed = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")

    private static func parse(
        _ bytes: UnsafeBufferPointer<UInt8>, separator: UInt8, isCancelled: () -> Bool
    ) -> ([[String]], Int)? {
        var rows: [[String]] = []
        var row: [String] = []
        var columns = 0
        var field: [UInt8] = []
        var index = 0
        let count = bytes.count
        /// Something of the row being read was read: a line's end ends it as a row, as does the text's end.
        var begun = false
        func endField() {
            row.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
        }
        func endRow() -> Bool {
            endField()
            columns = max(columns, row.count)
            rows.append(row)
            row = []
            begun = false
            return rows.count % 4096 != 0 || !isCancelled()
        }
        while index < count {
            var byte = bytes[index]
            if byte != lineFeed, byte != carriageReturn { begun = true }
            if byte == quote, field.isEmpty {
                // A quoted field: up to the quote not written twice.
                index += 1
                while index < count {
                    byte = bytes[index]
                    if byte == quote {
                        if index + 1 < count, bytes[index + 1] == quote {
                            field.append(quote)
                            index += 2
                            continue
                        }
                        index += 1
                        break
                    }
                    field.append(byte)
                    index += 1
                }
                // Anything after the closing quote, up to the separator or the line's end, is the field's too.
                while index < count {
                    byte = bytes[index]
                    if byte == separator || byte == lineFeed || byte == carriageReturn { break }
                    field.append(byte)
                    index += 1
                }
                continue
            }
            switch byte {
            case separator:
                endField()
                index += 1
            case lineFeed, carriageReturn:
                guard endRow() else { return nil }
                index += byte == carriageReturn && index + 1 < count && bytes[index + 1] == lineFeed ? 2 : 1
            default:
                field.append(byte)
                index += 1
            }
        }
        // The last line, when it has no end.
        if begun, !endRow() { return nil }
        return (rows, columns)
    }

    /// The separator `text` uses: of a comma, a tab, a semicolon (a spreadsheet's CSV where the comma is the decimal
    /// mark) and a bar, the one its first ten lines hold most of outside quotes, where the first line holds it; a comma
    /// where none is there. Only the first `scanned` characters are looked at: a file of one long line, or whose quote
    /// is never closed, would otherwise be looked through whole before it is read.
    public static func separator(of text: String) -> Character {
        var counts: [Character: Int] = [:]
        var firstLine: Set<Character> = []
        var lines = 0
        var quoted = false
        for character in text.prefix(scanned) {
            if character == "\"" {
                quoted.toggle()
            } else if !quoted, character == "\n" || character == "\r" || character == "\r\n" {
                lines += 1
                if lines >= 10 { break }
            } else if !quoted, candidates.contains(character) {
                counts[character, default: 0] += 1
                if lines == 0 { firstLine.insert(character) }
            }
        }
        var best: Character = ","
        var bestCount = 0
        for candidate in candidates where firstLine.contains(candidate) {
            let count = counts[candidate] ?? 0
            if count > bestCount {
                best = candidate
                bestCount = count
            }
        }
        return best
    }
}
