// scripts/lib/review-models.sh, the newest GPT Astra and Gemini Neon the review scripts run, over lists made for each
// test in the shapes `codex debug models` and `agy models` print
import Foundation
import Testing

@Suite struct ReviewModelsTests {
    private static let library = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/lib/review-models.sh").path

    /// What `function effort` prints for `list` on its stdin, what it said on stderr, and how it ended.
    private static func pick(_ function: String, _ effort: String, from list: String) throws -> (
        model: String, said: String, status: Int32
    ) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        // As the review scripts run it.
        process.arguments = ["-c", "set -euo pipefail; source \"$0\"; \(function) \"$1\"", library, effort]
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        input.fileHandleForWriting.write(Data(list.utf8))
        try input.fileHandleForWriting.close()
        let model = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let said = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (
            model.trimmingCharacters(in: .whitespacesAndNewlines), said.trimmingCharacters(in: .whitespacesAndNewlines),
            process.terminationStatus
        )
    }

    /// A list as `codex debug models` prints it: each model's name, whether it is shown, the model to move to when it
    /// is being retired, and its efforts.
    private static func codexList(_ models: [(slug: String, shown: Bool, retiring: Bool, efforts: [String])]) throws
        -> String
    {
        let entries: [[String: Any]] = models.map { model in
            [
                "slug": model.slug, "visibility": model.shown ? "list" : "hide",
                "upgrade": model.retiring ? ["model": "gpt-9-astra"] as [String: Any] : NSNull(),
                "supported_reasoning_levels": model.efforts.map { ["effort": $0, "description": ""] },
            ]
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: ["models": entries]), as: UTF8.self)
    }

    private static let efforts = ["low", "medium", "high", "xhigh"]

    @Test func theNewestShownAstraIsPicked() throws {
        let list = try Self.codexList([
            ("gpt-6.3-astra", true, false, Self.efforts), ("gpt-6.2-astra", true, false, Self.efforts),
            ("gpt-6.2-sol", true, false, Self.efforts), ("gpt-6-astra", true, false, Self.efforts),
        ])
        let result = try Self.pick("newest_astra", "high", from: list)
        #expect(result.model == "gpt-6.3-astra")
        #expect(result.status == 0)
    }

    @Test func versionsAreComparedAsNumbersAPartAtATime() throws {
        let list = try Self.codexList([
            ("gpt-6.9-astra", true, false, Self.efforts), ("gpt-6.10-astra", true, false, Self.efforts),
            ("gpt-10-astra", false, false, Self.efforts), ("gpt-9-astra", true, false, Self.efforts),
        ])
        #expect(try Self.pick("newest_astra", "high", from: list).model == "gpt-9-astra")
        let neon = "gemini-4.9-neon-high\tGemini 4.9 Neon (High)\ngemini-4.10-neon-high\tGemini 4.10 Neon (High)\n"
        #expect(try Self.pick("newest_neon", "high", from: neon).model == "gemini-4.10-neon-high")
    }

    @Test func aHiddenRetiringOrOtherModelIsNeverPicked() throws {
        let list = try Self.codexList([
            ("gpt-6.3-astra", true, false, Self.efforts), ("gpt-7-astra", false, false, Self.efforts),
            ("gpt-6.4-astra", true, true, Self.efforts), ("gpt-8-sol", true, false, Self.efforts),
            ("gpt-6.5-astra-mini", true, false, Self.efforts),
        ])
        #expect(try Self.pick("newest_astra", "high", from: list).model == "gpt-6.3-astra")
    }

    @Test func anEffortTheNewestHasntIsRefusedWithWhatItHas() throws {
        let list = try Self.codexList([
            ("gpt-6.4-astra", true, false, ["high"]), ("gpt-6.3-astra", true, false, Self.efforts),
        ])
        let astra = try Self.pick("newest_astra", "low", from: list)
        #expect(astra.status == 2)
        #expect(astra.model.isEmpty)
        #expect(astra.said == "The newest GPT Astra, gpt-6.4-astra, has no effort \"low\": it has high.")
        let neon = try Self.pick(
            "newest_neon", "medium", from: "gemini-4-neon-medium\tx\ngemini-5-neon-high\tx\ngemini-5-neon-low\tx\n")
        #expect(neon.status == 2)
        #expect(neon.said == "The newest Gemini Neon, 5, has no effort \"medium\": it has high,low.")
    }

    @Test func theNewestNeonIsPickedAtTheEffortAskedFor() throws {
        let list = """
            gemini-4-neon-high\tGemini 4 Neon (High)
            gemini-4-neon-medium\tGemini 4 Neon (Medium)
            gemini-4.5-neon-high\tGemini 4.5 Neon (High)
            gemini-4.5-neon-medium\tGemini 4.5 Neon (Medium)
            gemini-6-carbon-high\tGemini 6 Carbon (High)
            gemini-pro-orchestrator-neon\tOrchestrator (Neon)
            claude-opus-5-5-high\tClaude Opus 5.5 (High)

            """
        #expect(try Self.pick("newest_neon", "medium", from: list).model == "gemini-4.5-neon-medium")
        #expect(
            try Self.pick("newest_neon", "high", from: "Fetching available models...\n" + list).model
                == "gemini-4.5-neon-high")
    }

    @Test func aListWithNoneOfTheKindFallsBack() throws {
        for list in ["", "not json\n", #"{"models": []}"#, #"{"models": [{"slug": "gpt-7-sol"}]}"#, #"{"other": 1}"#] {
            let result = try Self.pick("newest_astra", "high", from: list)
            #expect(result.status == 1, "\(list)")
            #expect(result.model.isEmpty)
        }
        for list in ["", "gemini-4-carbon-high\tGemini 4 Carbon (High)\n", "neon\n"] {
            #expect(try Self.pick("newest_neon", "high", from: list).status == 1, "\(list)")
        }
    }
}
