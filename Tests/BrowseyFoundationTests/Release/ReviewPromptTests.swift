// What the review scripts tell another model: the lines on how to work, then the rules for reporting
// (scripts/lib/review-rules.md), then the brief; a review resumed is reminded of the rules in a line
import Foundation
import Testing

@Suite struct ReviewPromptTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    /// What `script --print-prompt` prints for a brief of one line, with `more` arguments.
    private static func prompt(_ script: String, _ more: [String] = []) throws -> String {
        let brief = FileManager.default.temporaryDirectory.appendingPathComponent("brief-\(UUID().uuidString).md")
        try "THE BRIEF ITSELF\n".write(to: brief, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: brief) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        // From the commit checked out, so no `main` is needed: a clone of one branch has none.
        process.arguments =
            [root.appendingPathComponent(script).path, "--print-prompt", "--brief", brief.path, "--base", "HEAD"] + more
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let said = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "\(script): \(said)")
        return printed
    }

    private static func rules() throws -> String {
        try String(contentsOf: root.appendingPathComponent("scripts/lib/review-rules.md"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // A review begun is told how to work, then how to report, then what to review.
    @Test(arguments: ["scripts/codex-review.sh", "scripts/gemini-review.sh"])
    func aReviewIsToldTheRulesBeforeTheBrief(_ script: String) throws {
        let printed = try Self.prompt(script)
        let rules = try Self.rules()
        let working = try #require(printed.range(of: "Review only: change no file and commit nothing."))
        let reporting = try #require(printed.range(of: rules))
        let brief = try #require(printed.range(of: "THE BRIEF ITSELF"))
        #expect(working.upperBound <= reporting.lowerBound)
        #expect(reporting.upperBound <= brief.lowerBound)
    }

    // An option where its value should be is a value left out: the script stops rather than taking the option for
    // the value, which turned a look at the prompt into a review run.
    @Test(arguments: ["scripts/codex-review.sh", "scripts/gemini-review.sh"])
    func anOptionInPlaceOfAValueStopsTheScript(_ script: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            Self.root.appendingPathComponent(script).path, "--brief", "x", "--effort", "--print-prompt",
        ]
        let errors = Pipe()
        process.standardOutput = Pipe()
        process.standardError = errors
        try process.run()
        let said = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 2)
        #expect(said.contains("--effort needs a value, not --print-prompt"))
    }

    // A review resumed has the rules in its conversation already: it is reminded of them, not given them again.
    @Test(arguments: ["scripts/codex-review.sh", "scripts/gemini-review.sh"])
    func aReviewResumedIsRemindedOfTheRules(_ script: String) throws {
        let printed = try Self.prompt(script, ["--resume", "earlier"])
        #expect(printed.contains("THE BRIEF ITSELF"))
        #expect(printed.replacingOccurrences(of: "\n", with: " ").contains("Report by the same rules as before"))
        #expect(!printed.contains(try Self.rules()))
    }
}
