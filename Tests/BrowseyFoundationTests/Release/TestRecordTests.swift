// scripts/lib/test-record.sh, the record a release keeps of the tests it ran and skipped
import BrowseyTestSupport
import Foundation
import Testing

@Suite struct TestRecordTests {
    private static let library = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/lib/test-record.sh").path

    /// What `test_record` prints for `arguments`, in `root`.
    private static func record(_ arguments: [String], in root: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", "set -uo pipefail; source \"$0\"; test_record \"$@\"", library] + arguments
        process.currentDirectoryURL = root
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return text
    }

    private static func results(_ cases: [(suite: String, name: String, skipped: Bool)]) -> String {
        // As Swift Testing writes them: a test that ran closes itself, one skipped holds its <skipped />.
        let lines = cases.map { item in
            item.skipped
                ? "    <testcase classname=\"\(item.suite)\" name=\"\(item.name)\" >\n      <skipped />\n    </testcase>"
                : "    <testcase classname=\"\(item.suite)\" name=\"\(item.name)\" time=\"0.01\" />"
        }
        return "<testsuites>\n  <testsuite name=\"All\">\n" + lines.joined(separator: "\n")
            + "\n  </testsuite>\n</testsuites>\n"
    }

    // Each name's tests run and skipped, its processes' results counted together, then each test skipped in every run
    // that had it, by its suite: one skipped by the bundles' run and run by its own (a test of real windows) ran. A name
    // with spaces is one name; a file of results that isn't there is named.
    @Test func eachBundlesTestsAreCountedAndTheSkippedNamed() throws {
        try withTemporaryDirectory(prefix: "browsey-record") { root in
            try Self.results([
                ("App.ListTests", "a()", false), ("App.ListTests", "b()", true), ("App.WindowGUITests", "w()", true),
            ])
            .write(to: root.appending("App-1.xml"), atomically: true, encoding: .utf8)
            try Self.results([("App.TabTests", "c()", false)])
                .write(to: root.appending("App-2.xml"), atomically: true, encoding: .utf8)
            try Self.results([("Ops.DiskTests", "d(kind:)", false)])
                .write(to: root.appending("Ops.xml"), atomically: true, encoding: .utf8)
            try Self.results([("App.WindowGUITests", "w()", false), ("App.ListTests", "b()", true)])
                .write(to: root.appending("GUI.xml"), atomically: true, encoding: .utf8)
            let text = try Self.record(
                ["App=App-1.xml", "App=App-2.xml", "Ops=Ops.xml", "Tests of real windows=GUI.xml", "Other=none.xml"],
                in: root.url)
            #expect(
                text == """
                    App: 2 ran, 2 skipped
                    Ops: 1 ran, 0 skipped
                    Tests of real windows: 1 ran, 1 skipped
                    No results in: none.xml
                    Skipped in every run read:
                      App.ListTests: b()

                    """)
            // Written on one line, a case and its skip are one case skipped.
            try
                ("<testsuites><testsuite name=\"All\">\n"
                + "<testcase classname=\"One.LineTests\" name=\"e()\"><skipped /></testcase>\n"
                + "</testsuite></testsuites>\n").write(to: root.appending("One.xml"), atomically: true, encoding: .utf8)
            let oneLine = try Self.record(["One=One.xml", "Ops=Ops.xml", "Gone=gone.xml"], in: root.url)
            #expect(oneLine.contains("One: 0 ran, 1 skipped") && oneLine.contains("Skipped in every run read:"))
            // Some results missing and none of those read skipped: said of the results read.
            let partly = try Self.record(["Ops=Ops.xml", "Gone=gone.xml"], in: root.url)
            #expect(partly.hasSuffix("No results in: gone.xml\nNo test was skipped in the results read.\n"))
            let none = try Self.record(["Ops=Ops.xml", "Tests of real windows=Ops.xml"], in: root.url)
            #expect(
                none == """
                    Ops: 1 ran, 0 skipped
                    Tests of real windows: 1 ran, 0 skipped
                    No test was skipped.

                    """)
        }
    }
}
