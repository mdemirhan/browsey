import Foundation

/// A value of a JSON text, with what it holds, in the order the text has it: the tree JSON's Preview opens and closes.
/// A class, as the outline that shows it holds its items by reference.
public final class JSONTreeNode: Sendable {
    public enum Value: Sendable, Equatable {
        case object
        case array
        case string(String)
        /// As the text writes it, so a number is never shown other than written (`1.10`, `1e3`, a long integer).
        case number(String)
        case bool(Bool)
        case null
    }

    /// Its name in the object it is in; nil in an array, and for the whole.
    public let name: String?
    /// Its place in the array it is in, from 0; nil in an object, and for the whole.
    public let index: Int?
    public let value: Value
    /// What an object or an array holds; none for the rest.
    public let children: [JSONTreeNode]

    /// The node and every node under it.
    public let count: Int

    public init(name: String? = nil, index: Int? = nil, value: Value, children: [JSONTreeNode] = []) {
        self.name = name
        self.index = index
        self.value = value
        self.children = children
        count = children.reduce(1) { $0 + $1.count }
    }

    public var isContainer: Bool { value == .object || value == .array }
}

/// JSON read into a tree (`JSONTreeNode`) for its Preview, keeping the order of an object's names, which the system's reader
/// doesn't. What JSON files with other names often hold is read too: comments (`//` and `/* */`), a comma after the
/// last item, strings in single quotes and names without quotes, as in JSONC and JSON5. JSON Lines is a value on each
/// line that isn't empty, shown as an array of them.
public enum JSONOutline {
    public struct Failure: Error, Equatable, Sendable {
        public let message: String
        /// Where it was found, from 1; the column in characters.
        public let line: Int
        public let column: Int
    }

    /// How deep values may be within each other: deeper is called an error rather than read. The reader goes down by
    /// a list of its own, but what shows and copies the tree goes down into each.
    public static let depthLimit = 256

    /// `text` as its tree, or where and why it isn't JSON. `lines`: JSON Lines. Nil when `isCancelled` says so, which is
    /// asked every few thousand values.
    public static func parse(
        _ text: String, lines: Bool = false, isCancelled: @escaping () -> Bool = { false }
    ) -> Result<JSONTreeNode, Failure>? {
        var text = text
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let bytes = Array(text.utf8)
        var reader = Reader(bytes: bytes, isCancelled: isCancelled)
        do {
            if lines {
                var items: [JSONTreeNode] = []
                while true {
                    reader.skipSpace(lineBreaks: true)
                    guard reader.index < bytes.count else { break }
                    items.append(try reader.value(name: nil, index: items.count, depth: 1))
                    reader.skipSpace(lineBreaks: false)
                    if reader.index < bytes.count, !reader.atLineBreak {
                        throw reader.failure("Expected the end of the line after a value.")
                    }
                }
                return .success(JSONTreeNode(value: .array, children: items))
            }
            reader.skipSpace(lineBreaks: true)
            guard reader.index < bytes.count else { throw reader.failure("The file holds no value.") }
            let root = try reader.value(name: nil, index: nil, depth: 0)
            reader.skipSpace(lineBreaks: true)
            guard reader.index == bytes.count else { throw reader.failure("Expected the end after the value.") }
            return .success(root)
        } catch let failure as Failure {
            return .failure(failure)
        } catch {
            return nil
        }
    }

    /// `node`'s value as JSON text, an object's and an array's over several lines, indented by two spaces: what Copy
    /// puts on the clipboard for it.
    public static func text(of node: JSONTreeNode) -> String {
        var out = ""
        write(node, into: &out, indent: "")
        return out
    }

    /// What Copy puts on the clipboard for the rows `selected` of the tree from `root`, in the tree's order; nil with
    /// none. One value as `text(of:)` writes it, a string as its text. Several each as JSON, with its name where it is
    /// in an object, a row within one also selected left out, as its JSON holds it already: wrapped in the braces or
    /// the brackets of the object or the array they are all in, so they read as JSON again; from different ones, one
    /// after another, a comma between them.
    public static func text(ofSelected selected: Set<ObjectIdentifier>, in root: JSONTreeNode) -> String? {
        // Down the tree by a list of its own, in its order, not into a row selected.
        var rows: [(node: JSONTreeNode, parent: JSONTreeNode?)] = []
        var waiting: [(node: JSONTreeNode, parent: JSONTreeNode?)] = [(root, nil)]
        while let (node, parent) = waiting.popLast() {
            if selected.contains(ObjectIdentifier(node)) {
                rows.append((node, parent))
                continue
            }
            for child in node.children.reversed() { waiting.append((child, node)) }
        }
        guard let first = rows.first else { return nil }
        if rows.count == 1 {
            if case .string(let string) = first.node.value { return string }
            return text(of: first.node)
        }
        let parent = first.parent.flatMap { parent in rows.allSatisfy { $0.parent === parent } ? parent : nil }
        let indent = parent == nil ? "" : "  "
        let members = rows.map { row in
            var out = indent
            if row.parent?.value == .object { out += quoted(row.node.name ?? "") + ": " }
            write(row.node, into: &out, indent: indent)
            return out
        }.joined(separator: ",\n")
        guard let parent else { return members }
        return parent.value == .object ? "{\n\(members)\n}" : "[\n\(members)\n]"
    }

    private static func write(_ node: JSONTreeNode, into out: inout String, indent: String) {
        switch node.value {
        case .string(let string): out += quoted(string)
        case .number(let number): out += number
        case .bool(let value): out += value ? "true" : "false"
        case .null: out += "null"
        case .object, .array:
            let isObject = node.value == .object
            guard !node.children.isEmpty else {
                out += isObject ? "{}" : "[]"
                return
            }
            out += isObject ? "{\n" : "[\n"
            let inner = indent + "  "
            for (place, child) in node.children.enumerated() {
                out += inner
                if isObject { out += quoted(child.name ?? "") + ": " }
                write(child, into: &out, indent: inner)
                out += place < node.children.count - 1 ? ",\n" : "\n"
            }
            out += indent + (isObject ? "}" : "]")
        }
    }

    /// `string` in double quotes, with what JSON escapes escaped.
    public static func quoted(_ string: String) -> String {
        var out = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    private struct Cancelled: Error {}

    private struct Reader {
        let bytes: [UInt8]
        let isCancelled: () -> Bool
        var index = 0
        var read = 0

        init(bytes: [UInt8], isCancelled: @escaping () -> Bool) {
            self.bytes = bytes
            self.isCancelled = isCancelled
        }

        var atLineBreak: Bool { bytes[index] == 0x0A || bytes[index] == 0x0D }

        /// Where the reader is, as a line and a column, with `message`.
        func failure(_ message: String) -> Failure {
            var line = 1
            var column = 1
            for byte in bytes[0..<min(index, bytes.count)] {
                if byte == 0x0A {
                    line += 1
                    column = 1
                } else if byte & 0xC0 != 0x80 {
                    column += 1
                }
            }
            return Failure(message: message, line: line, column: column)
        }

        /// Past spaces and comments; past line breaks too where `lineBreaks`, as JSON Lines' values end at one.
        mutating func skipSpace(lineBreaks: Bool) {
            while index < bytes.count {
                switch bytes[index] {
                case 0x20, 0x09: index += 1
                case 0x0A, 0x0D:
                    guard lineBreaks else { return }
                    index += 1
                case UInt8(ascii: "/") where index + 1 < bytes.count && bytes[index + 1] == UInt8(ascii: "/"):
                    while index < bytes.count, bytes[index] != 0x0A, bytes[index] != 0x0D { index += 1 }
                case UInt8(ascii: "/") where index + 1 < bytes.count && bytes[index + 1] == UInt8(ascii: "*"):
                    index += 2
                    while index + 1 < bytes.count,
                        !(bytes[index] == UInt8(ascii: "*") && bytes[index + 1] == UInt8(ascii: "/"))
                    {
                        index += 1
                    }
                    index = min(bytes.count, index + 2)
                default: return
                }
            }
        }

        /// The value at the reader, and what it holds, read by a list of the objects and arrays open rather than by
        /// going down into each, so nothing deep runs out of the thread's stack. `depth`: how deep it is.
        mutating func value(name: String?, index place: Int?, depth: Int) throws -> JSONTreeNode {
            struct Open {
                let isObject: Bool
                let name: String?
                let index: Int?
                var children: [JSONTreeNode] = []
            }
            var open: [Open] = []
            var name = name
            var place = place
            while true {
                read += 1
                if read % 4096 == 0, isCancelled() { throw Cancelled() }
                guard index < bytes.count else { throw failure("Expected a value.") }
                var finished: JSONTreeNode?
                switch bytes[index] {
                case UInt8(ascii: "{"), UInt8(ascii: "["):
                    guard depth + open.count < JSONOutline.depthLimit else {
                        throw failure("Values are nested more than \(JSONOutline.depthLimit) deep.")
                    }
                    open.append(Open(isObject: bytes[index] == UInt8(ascii: "{"), name: name, index: place))
                    index += 1
                case UInt8(ascii: "\""), UInt8(ascii: "'"):
                    finished = JSONTreeNode(name: name, index: place, value: .string(try string()))
                default:
                    let word = self.word()
                    let value: JSONTreeNode.Value
                    switch word {
                    case "true": value = .bool(true)
                    case "false": value = .bool(false)
                    case "null": value = .null
                    case _ where Self.isNumber(word): value = .number(word)
                    default:
                        index -= word.utf8.count
                        throw failure(word.isEmpty ? "Expected a value." : "“\(word)” isn’t a value.")
                    }
                    finished = JSONTreeNode(name: name, index: place, value: value)
                }
                // Up through the objects and arrays the value ends, to the next value to read.
                while true {
                    if let node = finished {
                        guard let last = open.indices.last else { return node }
                        open[last].children.append(node)
                        skipSpace(lineBreaks: true)
                        let isObject = open[last].isObject
                        guard index < bytes.count else { throw unended(isObject) }
                        if bytes[index] == UInt8(ascii: ",") {
                            index += 1
                        } else if bytes[index] != (isObject ? UInt8(ascii: "}") : UInt8(ascii: "]")) {
                            throw failure(isObject ? "Expected “,” or “}”." : "Expected “,” or “]”.")
                        }
                        finished = nil
                    }
                    skipSpace(lineBreaks: true)
                    let isObject = open[open.count - 1].isObject
                    guard index < bytes.count else { throw unended(isObject) }
                    if bytes[index] == (isObject ? UInt8(ascii: "}") : UInt8(ascii: "]")) {
                        index += 1
                        let ended = open.removeLast()
                        finished = JSONTreeNode(
                            name: ended.name, index: ended.index, value: ended.isObject ? .object : .array,
                            children: ended.children)
                        continue
                    }
                    if isObject {
                        name = try self.name()
                        place = nil
                        skipSpace(lineBreaks: true)
                        guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else {
                            throw failure("Expected “:” after the name.")
                        }
                        index += 1
                        skipSpace(lineBreaks: true)
                    } else {
                        name = nil
                        place = open[open.count - 1].children.count
                    }
                    break
                }
            }
        }

        private func unended(_ isObject: Bool) -> Failure {
            failure(isObject ? "Expected “}” to end the object." : "Expected “]” to end the array.")
        }

        /// An object's name: a string, or a word as JSON5 allows.
        mutating func name() throws -> String {
            guard index < bytes.count else { throw failure("Expected a name.") }
            if bytes[index] == UInt8(ascii: "\"") || bytes[index] == UInt8(ascii: "'") { return try string() }
            let word = self.word()
            guard !word.isEmpty else { throw failure("Expected a name in quotes.") }
            return word
        }

        /// The letters, digits and signs up to what ends a value.
        mutating func word() -> String {
            let start = index
            while index < bytes.count {
                let byte = bytes[index]
                let ends =
                    byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == UInt8(ascii: ",")
                    || byte == UInt8(ascii: ":") || byte == UInt8(ascii: "]") || byte == UInt8(ascii: "}")
                    || byte == UInt8(ascii: "[") || byte == UInt8(ascii: "{") || byte == UInt8(ascii: "\"")
                    || byte == UInt8(ascii: "'") || byte == UInt8(ascii: "/")
                if ends { break }
                index += 1
            }
            return String(decoding: bytes[start..<index], as: UTF8.self)
        }

        /// A number as JSON writes it, or JSON5: a sign, hexadecimal, a point at either end, Infinity, NaN.
        static func isNumber(_ word: String) -> Bool {
            var body = Substring(word)
            if body.first == "-" || body.first == "+" { body = body.dropFirst() }
            if body == "Infinity" || body == "NaN" { return true }
            if body.hasPrefix("0x") || body.hasPrefix("0X") {
                return body.count > 2 && body.dropFirst(2).allSatisfy(\.isHexDigit)
            }
            guard let first = body.first, first.isASCII, first.isNumber || first == "." else { return false }
            return Double(body) != nil
        }

        /// A string in double or single quotes, its escapes read.
        mutating func string() throws -> String {
            let quote = bytes[index]
            index += 1
            var out: [UInt8] = []
            while index < bytes.count {
                let byte = bytes[index]
                if byte == quote {
                    index += 1
                    return String(decoding: out, as: UTF8.self)
                }
                if byte == 0x0A || byte == 0x0D { throw failure("A string ends at the line’s end without its quote.") }
                guard byte == UInt8(ascii: "\\") else {
                    out.append(byte)
                    index += 1
                    continue
                }
                index += 1
                guard index < bytes.count else { break }
                let escaped = bytes[index]
                index += 1
                switch escaped {
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "u"):
                    var scalar = try hex4()
                    // A pair of surrogates is one character.
                    if (0xD800..<0xDC00).contains(scalar), index + 1 < bytes.count, bytes[index] == UInt8(ascii: "\\"),
                        bytes[index + 1] == UInt8(ascii: "u")
                    {
                        let back = index
                        index += 2
                        let low = try hex4()
                        if (0xDC00..<0xE000).contains(low) {
                            scalar = 0x10000 + ((scalar - 0xD800) << 10) + (low - 0xDC00)
                        } else {
                            index = back
                        }
                    }
                    out.append(contentsOf: String(Unicode.Scalar(scalar).map(Character.init) ?? "\u{FFFD}").utf8)
                case 0x0A, 0x0D:
                    // A line continued, as JSON5 allows.
                    if escaped == 0x0D, index < bytes.count, bytes[index] == 0x0A { index += 1 }
                default: out.append(escaped)
                }
            }
            throw failure("A string isn’t ended by its quote.")
        }

        mutating func hex4() throws -> UInt32 {
            guard index + 4 <= bytes.count,
                let value = UInt32(String(decoding: bytes[index..<index + 4], as: UTF8.self), radix: 16)
            else { throw failure("Expected four hexadecimal digits after “\\u”.") }
            index += 4
            return value
        }
    }
}
