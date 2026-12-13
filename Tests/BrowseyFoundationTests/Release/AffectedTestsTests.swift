// scripts/lib/affected-tests.sh, the test suites scripts/ci.sh --affected runs for the files a change touched, over a
// small repository made for each test
import BrowseyTestSupport
import Foundation
import Testing

@Suite struct AffectedTestsTests {
    private static let library = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/lib/affected-tests.sh").path

    /// A repository's sources and tests, each file's text by its path. `MainWindow` is named by three of the app
    /// bundle's five test files, more than a quarter of them; `Gadget` by one of five in the foundation bundle and one of
    /// five in the app's, a quarter and less. `TableTests` keeps helpers of its own, nested or private, whose names
    /// other test files say for something else.
    private static let files: [String: String] = [
        "Sources/BrowseyFoundation/Gadget.swift": "public struct Gadget {}\nprotocol Gadgety {}\n",
        "Sources/BrowseyFoundation/Gadget+Parts.swift":
            "// extension SidebarTests {}\nextension BrowseyFoundation.Gadget { func f() {} }\n",
        "Sources/BrowseyAppKit/Sidebar/SidebarView.swift": "@MainActor final class SidebarView: NSView {}\n",
        "Sources/BrowseyAppKit/Windows/MainWindow.swift": "final class MainWindow {}\n",
        "Sources/BrowseyAppKit/Windows/MainWindow+Tabs.swift": "extension MainWindow { func f() {} }\n",
        "Tests/BrowseyFoundationTests/Gadgets/GadgetTests.swift": "@Suite struct GadgetTests { @Test func a() {} }\n",
        "Tests/BrowseyFoundationTests/Other/OtherTests.swift": "struct OtherTests { @Test func a() { _ = Input() } }\n",
        "Tests/BrowseyFoundationTests/Other/MoreOtherTests.swift":
            "struct MoreOtherTests { @Test func a() { _ = \"site/pages\"; _ = Row() } }\n",
        "Tests/BrowseyFoundationTests/Other/TableTests.swift":
            "struct TableTests {\n    struct Input {}\n    @Test func a() {}\n}\nprivate struct Row {}\n",
        "Tests/BrowseyFoundationTests/Paths/PathsTests.swift":
            "// struct NotASuite in a comment\nstruct PathsTests { @Test func a() { _ = Gadget() } }\n",
        "Tests/BrowseyAppKitTests/Windows/Harness.swift":
            "@MainActor @Suite(.serialized, .enabled(if: true)) struct WindowlessTests {}\nfinal class Harness {}\n",
        "Tests/BrowseyAppKitTests/Windows/TabTests.swift":
            "extension WindowlessTests {\n    struct TabTests { @Test func a() { _ = MainWindow(); _ = Gadget() } }\n}\n",
        "Tests/BrowseyAppKitTests/Sidebar/SidebarTests.swift":
            "extension WindowlessTests {\n    struct SidebarTests { @Test func a() { _ = MainWindow() } }\n}\n",
        "Tests/BrowseyAppKitTests/Content/ListTests.swift":
            "struct ListTests { @Test func a() { _ = MainWindow(); _ = Harness() } }\n",
        "Tests/BrowseyAppKitTests/Content/MoreListTests.swift": "extension ListTests { @Test func b() {} }\n",
    ]

    /// What `affected_suites` prints for the changed files, a line each, sorted.
    private static func affected(_ changed: [String]) throws -> [String] {
        try withTemporaryDirectory(prefix: "browsey-affected") { root in
            for (path, text) in files {
                let file = root.appending(path)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try text.write(to: file, atomically: true, encoding: .utf8)
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            // As scripts/ci.sh runs it: a command that fails anywhere in a pipeline fails the pipeline.
            process.arguments = ["-c", "set -uo pipefail; source \"$0\"; affected_suites", library]
            process.currentDirectoryURL = root.url
            let input = Pipe()
            let output = Pipe()
            process.standardInput = input
            process.standardOutput = output
            try process.run()
            input.fileHandleForWriting.write(Data(changed.map { $0 + "\n" }.joined().utf8))
            try input.fileHandleForWriting.close()
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            return text.split(separator: "\n").map(String.init).sorted()
        }
    }

    private static let everything = [
        "BrowseyAppKitTests all", "BrowseyFileSystemTests all", "BrowseyFoundationTests all",
        "BrowseyOperationsTests all",
    ]

    @Test func docsRunNothing() throws {
        #expect(try Self.affected(["docs/process/code.md", "README.md", "Sources/Browsey/main.swift"]).isEmpty)
    }

    // Markdown a script reads (the review scripts' rules for reporting) isn't a doc: it runs what reads it, here, as
    // no test names it, everything.
    @Test func markdownAScriptReadsRunsItsReaders() throws {
        #expect(try Self.affected(["scripts/lib/rules.md"]) == Self.everything)
    }

    // What every test is built with or loads, a module this doesn't know, or a file no test names: everything.
    @Test(arguments: [
        "Package.swift", "Tests/BrowseyTestSupport/Golden.swift", "Sources/CBrowsey/include/x.h",
        "tools/silent-alerts/silent-alerts.c",
    ])
    func whatEveryTestIsBuiltWithRunsEverything(_ file: String) throws {
        #expect(try Self.affected([file]) == Self.everything)
    }

    // A file the tests read, as a page of the guide: the tests that name it or its folder.
    @Test func aFileTheTestsReadRunsTheTestsThatNameIt() throws {
        #expect(try Self.affected(["site/pages/photos.html"]) == ["BrowseyFoundationTests MoreOtherTests"])
    }

    // A test file of the bundle's own that isn't Swift (a resource): that bundle whole.
    @Test func aResourceOfABundleRunsItWhole() throws {
        #expect(try Self.affected(["Tests/BrowseyAppKitTests/Content/picture.png"]) == ["BrowseyAppKitTests all"])
    }

    // The tests of its area; not those that only name MainWindow, which most of the bundle names, nor the harness of
    // the area, which holds no test but holds every windowless suite.
    @Test func aSourceFileRunsItsAreasTests() throws {
        #expect(
            try Self.affected(["Sources/BrowseyAppKit/Sidebar/SidebarView.swift"]) == [
                "BrowseyAppKitTests SidebarTests"
            ])
        #expect(
            try Self.affected(["Sources/BrowseyAppKit/Windows/MainWindow.swift"]) == ["BrowseyAppKitTests TabTests"])
        #expect(
            try Self.affected(["Sources/BrowseyAppKit/Windows/MainWindow+Tabs.swift"]) == [
                "BrowseyAppKitTests TabTests"
            ])
    }

    // In its own bundle and those above it: the test file named after it, and those that name what it declares.
    @Test func aSourceFileRunsTheTestsThatNameWhatItDeclares() throws {
        #expect(
            try Self.affected(["Sources/BrowseyFoundation/Gadget.swift"]) == [
                "BrowseyAppKitTests TabTests", "BrowseyFoundationTests GadgetTests",
                "BrowseyFoundationTests PathsTests",
            ])
    }

    // A file of extensions runs the tests that name the type it extends, named with its module too, not one a comment
    // names (a comment naming a suite would choose it); the area's tests too, as for any source file, and a type most of a bundle names
    // chooses nothing there (MainWindow+Tabs above).
    @Test func aSourceFileRunsTheTestsThatNameWhatItExtends() throws {
        #expect(
            try Self.affected(["Sources/BrowseyFoundation/Gadget+Parts.swift"]) == [
                "BrowseyAppKitTests TabTests", "BrowseyFoundationTests PathsTests",
            ])
    }

    // A test file's own suites, also those of a file that only extends a suite; a file that names a type it declares.
    @Test func aTestFileRunsItsOwnSuites() throws {
        #expect(
            try Self.affected(["Tests/BrowseyAppKitTests/Content/MoreListTests.swift"]) == [
                "BrowseyAppKitTests ListTests"
            ])
        #expect(
            try Self.affected(["Tests/BrowseyFoundationTests/Paths/PathsTests.swift"]) == [
                "BrowseyFoundationTests PathsTests"
            ])
    }

    // A test file's own helpers, nested in its suite or private, choose no other test file: those that say `Input` or
    // `Row` mean types of their own. The helpers' names go into the filter with the suite's, and match no suite there.
    @Test func aTestFilesOwnHelpersChooseNothingElse() throws {
        #expect(
            try Self.affected(["Tests/BrowseyFoundationTests/Other/TableTests.swift"]) == [
                "BrowseyFoundationTests Input", "BrowseyFoundationTests Row", "BrowseyFoundationTests TableTests",
            ])
    }

    // The harness declares the windowless suites' container: through it, all of them run.
    @Test func theHarnessRunsTheSuitesItHolds() throws {
        #expect(
            try Self.affected(["Tests/BrowseyAppKitTests/Windows/Harness.swift"]) == [
                "BrowseyAppKitTests Harness", "BrowseyAppKitTests WindowlessTests",
            ])
    }

    @Test func theFilterRunsTheSuitesWhereverTheyAreNested() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", "source \"$0\"; suite_filter TabTests ListTests", Self.library]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let filter = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(filter == "[./](TabTests|ListTests)/\n")
        let regex = try Regex(filter.trimmingCharacters(in: .newlines))
        #expect("BrowseyAppKitTests.WindowlessTests/TabTests/a()".contains(regex))
        #expect("BrowseyAppKitTests.ListTests/a()".contains(regex))
        #expect(!"BrowseyAppKitTests.WindowlessTests/MoreTabTests/a()".contains(regex))
        #expect(!"BrowseyAppKitTests.ListTestsTwo/a()".contains(regex))
    }
}
