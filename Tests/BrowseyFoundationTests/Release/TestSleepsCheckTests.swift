// scripts/lib/test-sleeps.sh, the check scripts/ci.sh makes so fixed sleeps right before `#expect` in Tests/ never
// grow silently, over temporary test files and an allow-list made for each case.
import BrowseyTestSupport
import Foundation
import Testing

@Suite struct TestSleepsCheckTests {
    private static let library = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/lib/test-sleeps.sh").path

    private static func check(_ files: [String: [String]], allowed: [String]) throws -> (
        output: String, passed: Bool
    ) {
        try withTemporaryDirectory(prefix: "browsey-test-sleeps") { root in
            for (name, lines) in files {
                let file = root.appending("Tests/" + name)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            }
            try (allowed.joined(separator: "\n") + "\n").write(
                to: root.appending("allowed.txt"), atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = ["-c", "set -uo pipefail; source \"$0\"; test_sleeps Tests allowed.txt", library]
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

    @Test func aNewFixedSleepBeforeExpectFailsWithItsPlace() throws {
        let result = try Self.check(
            [
                "SampleTests.swift": [
                    "func testIt() async throws {",
                    "    try await Task.sleep(for: .milliseconds(50))",
                    "    #expect(true)",
                    "}",
                ]
            ], allowed: ["# none yet"])
        #expect(!result.passed)
        #expect(result.output.contains("Tests/SampleTests.swift:2: new fixed sleep before #expect (1)"))
    }

    @Test func commentsAndBlankLinesBetweenSleepAndExpectStillCount() throws {
        let result = try Self.check(
            [
                "CommentedTests.swift": [
                    "func testIt() async {",
                    "    try? await Task.sleep(for: .milliseconds(25))",
                    "",
                    "    // Give the background work a moment.",
                    "    #expect(true)",
                    "}",
                ]
            ], allowed: [])
        #expect(!result.passed)
        #expect(result.output.contains("Tests/CommentedTests.swift:2: new fixed sleep before #expect (1)"))
    }

    @Test func aSleepInsideAPollingLoopOrNotBeforeExpectPasses() throws {
        let result = try Self.check(
            [
                "LoopTests.swift": [
                    "while !done {",
                    "    Thread.sleep(forTimeInterval: 0.01)",
                    "}",
                    "usleep(50)",
                    "let x = read()",
                    "#expect(x == 1)",
                ]
            ], allowed: [])
        #expect(result.passed, "\(result.output)")
        #expect(result.output.isEmpty)
    }

    @Test func aListedCapAllowsThatCountAndFailsWhenRaisedOrStale() throws {
        let oneSleep = [
            "ListedTests.swift": [
                "try await Task.sleep(for: .milliseconds(10))",
                "#expect(true)",
            ]
        ]
        let exact = try Self.check(oneSleep, allowed: ["Tests/ListedTests.swift\t1"])
        #expect(exact.passed, "\(exact.output)")

        let twoSleeps = [
            "ListedTests.swift": [
                "try await Task.sleep(for: .milliseconds(10))",
                "#expect(true)",
                "Thread.sleep(forTimeInterval: 0.01)",
                "#expect(true)",
            ]
        ]
        let rose = try Self.check(twoSleeps, allowed: ["Tests/ListedTests.swift\t1"])
        #expect(!rose.passed)
        #expect(rose.output.contains("Tests/ListedTests.swift:1: fixed sleeps before #expect rose from 1 to 2"))

        let stale = try Self.check(oneSleep, allowed: ["Tests/ListedTests.swift\t2"])
        #expect(!stale.passed)
        #expect(
            stale.output.contains(
                "allowed.txt: Tests/ListedTests.swift now has 1 fixed sleeps before #expect (cap 2)"))
    }
}
