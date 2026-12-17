import BrowseyTestSupport
import Foundation
import Testing

/// scripts/land.sh squashes a branch as it lands, in a scratch repository: main checked out in it, the branch in a
/// worktree beside it.
@Suite struct LandScriptTests {
    private static let script = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("scripts/land.sh").path

    /// Runs a tool in the folder; its output and errors, and whether it succeeded.
    @discardableResult
    private static func run(_ tool: String, _ arguments: [String], in folder: String) throws -> (
        output: String, succeeded: Bool
    ) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        // Git's own variables, set when this runs inside a git hook, would point it at the real repository.
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment["GIT_AUTHOR_NAME"] = "Test"
        environment["GIT_AUTHOR_EMAIL"] = "test@example.com"
        environment["GIT_COMMITTER_NAME"] = "Test"
        environment["GIT_COMMITTER_EMAIL"] = "test@example.com"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(data: data, encoding: .utf8) ?? "", process.terminationStatus == 0)
    }

    private struct Repository {
        /// Where main is checked out.
        let main: String
        /// The worktree of the branch `work`.
        let branch: String
        let root: String

        @discardableResult
        func git(_ arguments: String..., in folder: String? = nil) throws -> String {
            let result = try LandScriptTests.run(
                "/usr/bin/git", ["-c", "commit.gpgsign=false"] + arguments, in: folder ?? branch)
            #expect(result.succeeded, "git \(arguments.joined(separator: " ")): \(result.output)")
            return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// Writes `file` and commits it on the branch; the commit's id.
        @discardableResult
        func commit(_ file: String, _ text: String, in folder: String? = nil) throws -> String {
            let place = folder ?? branch
            try text.write(toFile: place + "/" + file, atomically: true, encoding: .utf8)
            try git("add", file, in: place)
            try git("commit", "-qm", "\(file): \(text)", in: place)
            return try git("rev-parse", "HEAD", in: place)
        }

        func message(_ name: String, _ text: String) throws -> String {
            let path = root + "/" + name
            try text.write(toFile: path, atomically: true, encoding: .utf8)
            return path
        }

        func land(_ arguments: [String]) throws -> (output: String, succeeded: Bool) {
            try LandScriptTests.run("/bin/bash", [LandScriptTests.script] + arguments, in: branch)
        }

        func subjects() throws -> [String] {
            try git("log", "--format=%s", "main..HEAD").split(separator: "\n").map(String.init)
        }
    }

    private func withRepository(_ body: (Repository) throws -> Void) throws {
        try withTemporaryDirectory(prefix: "browsey-land") { root in
            let main = root.path + "/repo"
            try FileManager.default.createDirectory(atPath: main, withIntermediateDirectories: false)
            _ = try Self.run("/usr/bin/git", ["init", "-q", "-b", "main"], in: main)
            let repository = Repository(main: main, branch: root.path + "/work", root: root.path)
            try repository.commit("base.txt", "base", in: main)
            try repository.git("worktree", "add", "-q", "-b", "work", repository.branch, "main", in: main)
            try body(repository)
        }
    }

    @Test func everyCommitSinceMainBecomesOneWithTheSameTree() throws {
        try withRepository { repository in
            try repository.commit("a.txt", "one")
            try repository.commit("b.txt", "two")
            try repository.commit("a.txt", "three")
            let tree = try repository.git("rev-parse", "HEAD^{tree}")
            let message = try repository.message("one.txt", "All of it\n\nThe detail.\n")
            let result = try repository.land(["--one", message, "--no-build"])
            #expect(result.succeeded, "\(result.output)")
            #expect(try repository.subjects() == ["All of it"])
            #expect(try repository.git("rev-parse", "HEAD^{tree}") == tree)
            // main stays where it was without --land.
            #expect(try repository.git("rev-list", "--count", "main") == "1")
        }
    }

    @Test func eachGroupBecomesOneCommitInTheOrderGiven() throws {
        try withRepository { repository in
            let first = try repository.commit("a.txt", "one")
            let second = try repository.commit("b.txt", "two")
            let fix = try repository.commit("a.txt", "one, fixed")
            let tree = try repository.git("rev-parse", "HEAD^{tree}")
            let change = try repository.message("change.txt", "The change\n")
            let other = try repository.message("other.txt", "The other change\n")
            // The fix named before the commit it fixes: taken in the branch's order all the same.
            let result = try repository.land([
                "--group", change, fix, first, "--group", other, second, "--no-build",
            ])
            #expect(result.succeeded, "\(result.output)")
            #expect(try repository.subjects() == ["The other change", "The change"])
            #expect(try repository.git("rev-parse", "HEAD^{tree}") == tree)
            #expect(try repository.git("show", "HEAD~1:a.txt") == "one, fixed")
        }
    }

    @Test func aCommitLeftOutOrNamedTwiceStopsAndTheBranchIsAsItWas() throws {
        try withRepository { repository in
            let first = try repository.commit("a.txt", "one")
            let second = try repository.commit("b.txt", "two")
            let before = try repository.git("rev-parse", "HEAD")
            let message = try repository.message("m.txt", "Some\n")
            let leftOut = try repository.land(["--group", message, first, "--no-build"])
            #expect(!leftOut.succeeded)
            #expect(leftOut.output.contains("in 0 groups"))
            let twice = try repository.land([
                "--group", message, first, second, "--group", message, second, "--no-build",
            ])
            #expect(!twice.succeeded)
            #expect(try repository.git("rev-parse", "HEAD") == before)
        }
    }

    @Test func aBranchNotOnMainsTipStops() throws {
        try withRepository { repository in
            try repository.commit("a.txt", "one")
            try repository.commit("main.txt", "moved on", in: repository.main)
            let message = try repository.message("m.txt", "Some\n")
            let result = try repository.land(["--one", message, "--no-build"])
            #expect(!result.succeeded)
            #expect(result.output.contains("rebase it on main"))
        }
    }

    @Test func landMovesMainToTheSquashedBranch() throws {
        try withRepository { repository in
            try repository.commit("a.txt", "one")
            try repository.commit("b.txt", "two")
            let message = try repository.message("m.txt", "The change\n")
            let result = try repository.land(["--one", message, "--no-build", "--land"])
            #expect(result.succeeded, "\(result.output)")
            #expect(try repository.git("rev-parse", "main") == repository.git("rev-parse", "HEAD"))
            #expect(try repository.git("log", "--format=%s", "-1", "main") == "The change")
            #expect(FileManager.default.fileExists(atPath: repository.main + "/b.txt"))
        }
    }
}
