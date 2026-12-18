// scripts/lib/path-conventions.sh, the checks scripts/ci.sh makes that a path in Sources/ is held as the disk spells
// it (docs/process/paths.md), over sources and an allow-list made for each test. The check for a path read back from a
// URL and the one for a file URL made from text have their own tests, in PathReadbackCheckTests.
import BrowseyTestSupport
import Foundation
import Testing

@Suite struct PathConventionCheckTests {
    private static let library = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/lib/path-conventions.sh").path

    /// One check: its function in the library, what it calls a line it finds, the ways such a line is written, and the
    /// lines it passes. Those include what it can't see, which pass although they break the rule, so that the limit is
    /// on record.
    struct Check: CustomTestStringConvertible, Sendable {
        let function: String
        let what: String
        let found: [String]
        let passed: [String]
        var testDescription: String { function }
    }

    static let checks = [
        Check(
            function: "path_strings", what: "a path held as a String",
            found: [
                "let path: String",
                "var folderPath: String?",
                "func open(_ paths: [String]) {",
                "    _ itemPath: String, kind: Int,",
                "case clicked(path: String)",
                "var pending: [(path: String, size: Int)] = []",
                "let read = { (path: String) in stat(path) }",
                "func parentPath(of item: DiskPath) -> String {",
                "var pathString: String",
                "func open(pathToOpen: String) {",
                "func fill(_ path: inout String) {",
                "var paths = [String]()",
                "func pathsOf<T>(_ items: [T]) async throws -> [String] {",
            ],
            passed: [
                "let path: DiskPath", "var paths: [DiskPath] = []", "let name: String", "let pathCount: Int",
                "send(path: String(cString: raw))", "func parentPath(_ name: (DiskPath) -> String) -> DiskPath {",
                "log(\"path: String\")", "let count = 1  // path: String",
                // Can't see: a path under another name, its type left to inference, a closure's unnamed parameter, a
                // variadic one, a dictionary's values, and a declaration broken before its type.
                "let folder: String", "let pathText = entry.path.string", "let isInside: (String) -> Bool",
                "func open(paths: String...) {", "let movedPaths: [DiskPath: String]", "let path:", "    String",
            ]),
        Check(
            function: "path_string_keys", what: "paths kept by String",
            found: [
                "var seenPaths: Set<String> = []",
                "let sizesByPath: [String: Int]",
                "private var pathsLeft = Set<String>()",
                "func pathsToKeep() -> Set<String> {",
                "    _ iconsByPath: [String: NSImage],",
            ],
            passed: [
                "var seenPaths: Set<DiskPath> = []", "let sizesByPath: [DiskPath: Int]", "let xattrs: [String: Data]",
                // Can't see: one named otherwise, its type left to inference, and a function not named as paths.
                "var folders: Set<String> = []", "var seen = Set(paths.map(\\.string))", "func keys() -> Set<String> {",
            ]),
        Check(
            function: "path_creators", what: "FileManager makes an item by its path",
            found: [
                "try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)",
                "FileManager.default.createFile(atPath: path, contents: data)",
                "try text.write(toFile: path, atomically: true, encoding: .utf8)",
                "try data.write(toFile: path)",
                "let made = \"\"\".write(toFile: path)",
                "let raw = #\"a\"#; try text.write(toFile: path)",
            ],
            passed: [
                "let made = mkdir(path.string, 0o755)", "try data.write(to: path.url(isDirectory: false))",
                "try data.write(", "    to: url)", "log(\"write(toFile: x)\")", "log(#\"write(toFile: x)\"#)",
                // Can't see: whose item it is, and FileManager's other calls that take a path.
                "try FileManager.default.copyItem(atPath: source, toPath: target)",
                "try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)",
            ]),
        Check(
            function: "path_string_compares", what: "paths compared by their text",
            found: [
                "if item.path.string == other.string {",
                "guard folder.string != shown.string else { return }",
                "let isHome = path.string.hasPrefix(home.string)",
                "if text == entry.path.string {",
                "let same = left?.string == right?.string",
                "if a.string == nilled {",
                "let first = text == paths[0].string",
                "let made = text == f(x, y).string",
                "if p.string == n",
                "if p.string == \"\\(folder)/a\" {",
                "if p.string == \"/\" + name {",
                "if \"\\(a)\" == b.string {",
                "let made = p.string == try f()",
                "let boxed = p.string == Box<T>.of(x).string",
                "let waited = p.string == await g()",
                "let shut = \"\\(\")\")\"; let same = a.string == b.string",
            ],
            passed: [
                "if item.path == other {", "if path.string == \"/\" {", "if folder?.string != nil {",
                "if \"/\" == path.string {", "if nil != folder?.string {", "if kind == .string {",
                "if path.isInside(root) {", "log(\"a.string == b.string\")", "let count = 1  // a.string == b.string",
                "let shown = \"\\(a ? \"x\" : \"y\")\"  // c.string == d.string",
                // Can't see: two `String` paths, what follows `.string`, an operand in parentheses, `starts(with:)`,
                // and a comparison broken over lines.
                "if a == b {", "let isRoot = path.string.utf8.count == 1", "if (path.string) == text {",
                "let inside = path.string.starts(with: root.string)", "let same = left.string", "    == right",
            ]),
    ]

    /// Runs `function` over `sources` (each file's lines, by its name under Sources/) with `allowed` as the lines of
    /// its allow-list: what it printed, and whether it passed.
    private static func check(_ function: String, _ sources: [String: [String]], allowed: [String]) throws -> (
        output: String, passed: Bool
    ) {
        try withTemporaryDirectory(prefix: "browsey-path-conventions") { root in
            for (name, lines) in sources {
                let file = root.appending("Sources/" + name)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            }
            try (allowed.joined(separator: "\n") + "\n").write(
                to: root.appending("allowed.txt"), atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            // As scripts/ci.sh runs it: a command that fails anywhere in a pipeline fails the pipeline.
            process.arguments = ["-c", "set -uo pipefail; source \"$0\"; \(function) Sources allowed.txt", library]
            process.currentDirectoryURL = root.url
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (output, process.terminationStatus == 0)
        }
    }

    private static func trimmed(_ line: String) -> String { line.trimmingCharacters(in: .whitespaces) }

    @Test(arguments: checks)
    func eachWayALineIsWrittenIsFoundWithItsPlaceAndTheRule(_ check: Check) throws {
        let result = try Self.check(check.function, ["BrowseyAppKit/Pane.swift": check.found], allowed: ["# none yet"])
        #expect(!result.passed)
        for (index, line) in check.found.enumerated() {
            #expect(
                result.output.contains(
                    "Sources/BrowseyAppKit/Pane.swift:\(index + 1): \(check.what): \(Self.trimmed(line))\n"),
                "\(line)")
        }
        #expect(result.output.contains("(docs/process/paths.md)"))
        #expect(result.output.contains("add the line to allowed.txt with its reason"))
        // The rule first: scripts/ci.sh shows only a failed step's first lines.
        let rule = try #require(result.output.range(of: "(docs/process/paths.md)"))
        let firstLine = try #require(result.output.range(of: "Sources/BrowseyAppKit/Pane.swift:1:"))
        #expect(rule.lowerBound < firstLine.lowerBound)
    }

    @Test(arguments: checks)
    func anAllowListLineNotInItsFormFails(_ check: Check) throws {
        let result = try Self.check(
            check.function, ["BrowseyAppKit/Pane.swift": ["let unrelated = 1"]],
            allowed: ["# Its reason.", "Sources/BrowseyAppKit/Pane.swift:let unrelated = 1"])
        #expect(!result.passed)
        #expect(result.output.contains("allowed.txt: Sources/BrowseyAppKit/Pane.swift:let unrelated = 1"))
    }

    @Test func aFileManagerCallWrappedAfterItsParenthesisIsFound() throws {
        let lines = [
            "func f() throws {", "    try FileManager.default.createDirectory(",
            "        atPath: folder, withIntermediateDirectories: true)", "}",
        ]
        let result = try Self.check("path_creators", ["BrowseyAppKit/Pane.swift": lines], allowed: [])
        #expect(!result.passed)
        #expect(
            result.output.contains(
                "Sources/BrowseyAppKit/Pane.swift:2: FileManager makes an item by its path: "
                    + "try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)\n"))
        let listed = try Self.check(
            "path_creators", ["BrowseyAppKit/Pane.swift": lines],
            allowed: [
                "Sources/BrowseyAppKit/Pane.swift: "
                    + "try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)"
            ])
        #expect(listed.passed, "\(listed.output)")
        // A comment after the `(` is no matter; a next line that isn't the call's path is not joined, so a second
        // call on it is found once, on its own line.
        let other = try Self.check(
            "path_creators",
            [
                "BrowseyAppKit/Pane.swift": [
                    "try FileManager.default.createDirectory(  // why",
                    "    atPath: folder, withIntermediateDirectories: true)",
                    "try data.write(", "    to: url); try text.write(toFile: path)",
                ]
            ], allowed: [])
        #expect(
            other.output.contains(
                "Sources/BrowseyAppKit/Pane.swift:1: FileManager makes an item by its path: "
                    + "try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)\n"))
        #expect(
            other.output.contains(
                "Sources/BrowseyAppKit/Pane.swift:4: FileManager makes an item by its path: "
                    + "to: url); try text.write(toFile: path)\n"))
        #expect(!other.output.contains("Pane.swift:3:"))
    }

    // A line is known by its file and its text: it may move, and a second one in the file is a new one.
    @Test(arguments: checks)
    func aListedLinePassesWhereverItIsAndCoversOnlyItself(_ check: Check) throws {
        let line = Self.trimmed(check.found[0])
        let allowed = ["# Its reason.", "Sources/BrowseyFileSystem/Reader.swift: \(line)"]
        let moved = try Self.check(
            check.function, ["BrowseyFileSystem/Reader.swift": ["import Foundation", "", "        " + line]],
            allowed: allowed)
        #expect(moved.passed, "\(moved.output)")
        #expect(moved.output.isEmpty)
        let twice = try Self.check(
            check.function, ["BrowseyFileSystem/Reader.swift": [line, "", line]], allowed: allowed)
        #expect(!twice.passed)
        #expect(twice.output.contains("Sources/BrowseyFileSystem/Reader.swift:3: \(check.what): "))
        #expect(!twice.output.contains("Reader.swift:1:"))
    }

    @Test(arguments: checks)
    func aListedLineThatIsGoneFails(_ check: Check) throws {
        let line = Self.trimmed(check.found[0])
        let result = try Self.check(
            check.function, ["BrowseyFileSystem/Reader.swift": ["let unrelated = 1"]],
            allowed: ["Sources/BrowseyFileSystem/Reader.swift: \(line)"])
        #expect(!result.passed)
        #expect(
            result.output.contains(
                "allowed.txt: Sources/BrowseyFileSystem/Reader.swift no longer has this line: \(line)"))
        #expect(result.output.contains("Take a line that is gone out of allowed.txt"))
    }

    @Test(arguments: checks)
    func aCommentIsNotLookedAt(_ check: Check) throws {
        let comments = check.found.flatMap { ["// " + Self.trimmed($0), "    /// `\(Self.trimmed($0))`"] }
        let result = try Self.check(check.function, ["BrowseyAppKit/Pane.swift": comments], allowed: [])
        #expect(result.passed, "\(result.output)")
        #expect(result.output.isEmpty)
    }

    @Test(arguments: checks)
    func whatItPassesAndWhatItCannotSee(_ check: Check) throws {
        let result = try Self.check(check.function, ["BrowseyAppKit/Pane.swift": check.passed], allowed: [])
        #expect(result.passed, "\(result.output)")
        #expect(result.output.isEmpty)
    }
}
