import BrowseyTestSupport
import CoreGraphics
import Testing

@testable import BrowseyFoundation

/// What the Previews of CSV, JSON and SVG read from a text.
struct DelimitedTextTests {
    @Test func readsFieldsQuotesAndLineEnds() throws {
        let text = "name,note\r\nAda,\"says \"\"hi\"\", then, goes\"\nBob,\"two\nlines\"\rCy,\n"
        let table = try #require(DelimitedText.parse(text))
        #expect(table.separator == ",")
        #expect(
            table.rows == [
                ["name", "note"], ["Ada", "says \"hi\", then, goes"], ["Bob", "two\nlines"], ["Cy", ""],
            ])
        #expect(table.columnCount == 2)
    }

    @Test func aLastLineWithoutItsEndIsARowAndAnEmptyLineWithinIsOne() throws {
        #expect(try #require(DelimitedText.parse("a,b\n\nc,d")).rows == [["a", "b"], [""], ["c", "d"]])
        // A quoted empty field alone on the last line is a row.
        #expect(try #require(DelimitedText.parse("a\n\"\"")).rows == [["a"], [""]])
        #expect(try #require(DelimitedText.parse("")).rows == [])
    }

    @Test func rowsOfAnyLengthAndTheLongestGivesTheColumns() throws {
        let table = try #require(DelimitedText.parse("a\nb,c,d\ne,f"))
        #expect(table.columnCount == 3)
        #expect(table.rows[2] == ["e", "f"])
    }

    @Test func aStrayQuoteIsKeptAsItIs() throws {
        // A quote inside a field not begun with one, and what follows a closing quote, stay with the field.
        let table = try #require(DelimitedText.parse("5\" disk,\"a\"b,c\n"))
        #expect(table.rows == [["5\" disk", "ab", "c"]])
    }

    @Test func theSeparatorIsToldFromTheFirstLines() {
        #expect(DelimitedText.separator(of: "a;b;c\n1,5;2,5;3") == ";")
        #expect(DelimitedText.separator(of: "a\tb\n1\t2") == "\t")
        #expect(DelimitedText.separator(of: "a|b|c\n1|2|3") == "|")
        #expect(DelimitedText.separator(of: "\"x;y\",b\n1,2") == ",")
        #expect(DelimitedText.separator(of: "just one column") == ",")
        #expect(try! #require(DelimitedText.parse("a\tb\n1\t2", separator: nil)).rows == [["a", "b"], ["1", "2"]])
        // A separator asked for is used, whatever the text holds more of.
        #expect(try! #require(DelimitedText.parse("a,b|c", separator: "|")).rows == [["a,b", "c"]])
    }

    // Only the start of a text tells its separator: a file of one long line, or whose quote is never closed, isn't
    // looked through whole first. Telling the separator of 21 MB on one line took 3 s.
    @Test func theSeparatorIsToldFromTheStartOfALongLine() {
        let line = String(repeating: "ab;", count: 7_000_000)
        let unclosed = "\"open;" + line
        let (separators, seconds) = CPUTime.measureThread {
            (DelimitedText.separator(of: line), DelimitedText.separator(of: unclosed))
        }
        #expect(separators.0 == ";")
        #expect(separators.1 == ",")
        #expect(seconds < 0.1)
        // What is past the start isn't looked at.
        let late = String(repeating: "x", count: DelimitedText.scanned) + "\t\t\t"
        #expect(DelimitedText.separator(of: late) == ",")
    }

    @Test func aByteOrderMarkIsNoPartOfTheFirstField() throws {
        #expect(try #require(DelimitedText.parse("\u{FEFF}id,name\n1,x")).rows.first == ["id", "name"])
    }

    @Test func stopsWhenCancelled() {
        let text = String(repeating: "a,b\n", count: 10_000)
        #expect(DelimitedText.parse(text, isCancelled: { true }) == nil)
        #expect(DelimitedText.parse(text)?.rows.count == 10_000)
    }
}

struct JSONOutlineTests {
    private func root(_ text: String, lines: Bool = false) throws -> JSONTreeNode {
        let result = try #require(JSONOutline.parse(text, lines: lines))
        return try result.get()
    }

    private func failure(_ text: String) throws -> JSONOutline.Failure {
        let result = try #require(JSONOutline.parse(text))
        guard case .failure(let failure) = result else {
            Issue.record("read as JSON: \(text)")
            throw CancellationError()
        }
        return failure
    }

    @Test func keepsTheOrderOfNamesAndNumbersAsWritten() throws {
        let node = try root(#"{"zeta": 1.10, "alpha": [true, null, "x"], "mid": {"deep": 1e3}}"#)
        #expect(node.value == .object)
        #expect(node.children.map(\.name) == ["zeta", "alpha", "mid"])
        #expect(node.children[0].value == .number("1.10"))
        let array = node.children[1]
        #expect(array.children.map(\.value) == [.bool(true), .null, .string("x")])
        #expect(array.children.map(\.index) == [0, 1, 2])
        #expect(node.children[2].children[0].value == .number("1e3"))
        #expect(node.count == 8)
    }

    @Test func readsEscapes() throws {
        let node = try root(#"["a\"b\\c\n\té😀/"]"#)
        #expect(node.children[0].value == .string("a\"b\\c\n\té😀/"))
    }

    @Test func readsWhatJSONCAndJSON5Allow() throws {
        let text = """
            // settings
            {
              /* the name */ name: 'Browsey', // a comment
              "list": [1, 2, 3,],
              hex: 0x1F, half: .5, big: +Infinity,
            }
            """
        let node = try root(text)
        #expect(node.children.map(\.name) == ["name", "list", "hex", "half", "big"])
        #expect(node.children[0].value == .string("Browsey"))
        #expect(node.children[1].children.count == 3)
        #expect(node.children[2].value == .number("0x1F"))
        #expect(node.children[3].value == .number(".5"))
        #expect(node.children[4].value == .number("+Infinity"))
    }

    @Test func jsonLinesAreAnArrayOfTheLines() throws {
        let node = try root("{\"a\": 1}\n\n[2]\n\"three\"\n", lines: true)
        #expect(node.value == .array)
        #expect(node.children.count == 3)
        #expect(node.children[2].value == .string("three"))
        let result = try #require(JSONOutline.parse("{\"a\": 1} {\"b\": 2}\n", lines: true))
        guard case .failure(let failure) = result else {
            Issue.record("two values on a line")
            return
        }
        #expect(failure.line == 1)
    }

    @Test func saysWhereItIsntJSON() throws {
        let missing = try failure("{\n  \"a\": 1\n  \"b\": 2\n}")
        #expect(missing.line == 3)
        #expect(missing.column == 3)
        #expect(missing.message == "Expected “,” or “}”.")
        #expect(try failure("[1, 2").message == "Expected “]” to end the array.")
        #expect(try failure("{\"a\": nope}").message == "“nope” isn’t a value.")
        #expect(try failure("").message == "The file holds no value.")
        #expect(try failure("1 2").message == "Expected the end after the value.")
        #expect(try failure("\"open").message == "A string isn’t ended by its quote.")
    }

    @Test func tooDeepIsAnErrorNotACrash() throws {
        let deep = String(repeating: "[", count: 100_000) + String(repeating: "]", count: 100_000)
        #expect(try failure(deep).message.contains("nested more than"))
        let fine = String(repeating: "[", count: 200) + String(repeating: "]", count: 200)
        #expect(try root(fine).count == 200)
    }

    @Test func copiesAsJSONText() throws {
        let node = try root(#"{"a": [1, {"b": "x\"y"}], "e": {}, "f": []}"#)
        #expect(
            JSONOutline.text(of: node) == """
                {
                  "a": [
                    1,
                    {
                      "b": "x\\"y"
                    }
                  ],
                  "e": {},
                  "f": []
                }
                """)
        #expect(JSONOutline.quoted("tab\there\u{01}") == #""tab\there\u0001""#)
    }

    // Rows selected in the tree: one value alone, a string as its text; several as JSON with their names, wrapped in
    // what they are all in, a row within one selected left out, as its JSON holds it.
    @Test func copiesTheRowsSelectedAsJSONWithTheirNames() throws {
        let lines = try root(
            """
            {"ts": "t9", "client": {"ip": "1.2"}, "trace": "a"}
            {"ts": "t10", "path": "/checkout", "status": 200, "client": {"ip": "3.4"}}
            """, lines: true)
        let nine = lines.children[0]
        let ten = lines.children[1]
        func copy(_ nodes: [JSONTreeNode]) -> String? {
            JSONOutline.text(ofSelected: Set(nodes.map(ObjectIdentifier.init)), in: lines)
        }
        #expect(copy([]) == nil)
        #expect(copy([ten.children[1]]) == "/checkout")
        #expect(copy([ten.children[2]]) == "200")
        // In the tree's order, whatever order they were given in.
        #expect(
            copy([ten.children[3], ten.children[1], ten.children[2]]) == """
                {
                  "path": "/checkout",
                  "status": 200,
                  "client": {
                    "ip": "3.4"
                  }
                }
                """)
        // An item and rows within it: the item alone, as its JSON holds them.
        #expect(copy([ten, ten.children[0], ten.children[1]]) == JSONOutline.text(of: ten))
        // Items of the array of lines: the array's brackets.
        #expect(
            copy([nine.children[1].children[0], nine, ten]) == """
                [
                  {
                    "ts": "t9",
                    "client": {
                      "ip": "1.2"
                    },
                    "trace": "a"
                  },
                  {
                    "ts": "t10",
                    "path": "/checkout",
                    "status": 200,
                    "client": {
                      "ip": "3.4"
                    }
                  }
                ]
                """)
        // Rows of different objects: one after another, each with its name, nothing around them.
        #expect(
            copy([nine.children[2], ten.children[0]]) == """
                "trace": "a",
                "ts": "t10"
                """)
    }

    @Test func stopsWhenCancelled() {
        let text = "[" + Array(repeating: "1", count: 10_000).joined(separator: ",") + "]"
        #expect(JSONOutline.parse(text, isCancelled: { true }) == nil)
    }
}

struct SVGSizeTests {
    @Test func theSizeAnSVGGivesItself() {
        #expect(SVGSize.of(#"<svg width="120" height="40" viewBox="0 0 12 4">"#) == CGSize(width: 120, height: 40))
        #expect(
            SVGSize.of(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 12">"#)
                == CGSize(width: 24, height: 12))
        #expect(SVGSize.of(#"<svg width='3in' height='72pt'>"#) == CGSize(width: 288, height: 96))
        // One side and the box's proportions.
        #expect(SVGSize.of(#"<svg width="100" viewBox="0,0,50,25">"#) == CGSize(width: 100, height: 50))
        // Percent is the room it is drawn in: the box goes instead.
        #expect(SVGSize.of(#"<svg width="100%" height="100%" viewBox="0 0 8 8">"#) == CGSize(width: 8, height: 8))
        #expect(SVGSize.of(#"<?xml version="1.0"?><!-- c --><svg>"#) == nil)
        #expect(SVGSize.of("not a drawing") == nil)
    }
}
