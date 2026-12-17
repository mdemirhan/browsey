// Running hdiutil, and Stop for a run that doesn't end: stand-in tools, never hdiutil itself
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyFileSystem

@Suite struct HdiutilProcessTests {
    /// A stand-in tool at `folder`: a shell script writing its process id to `pid`, then running `body`.
    private static func tool(_ folder: TemporaryDirectory, _ body: String) throws -> (path: String, pid: URL) {
        let pid = folder.appending("pid")
        let path = folder.appending("tool").path
        try "#!/bin/sh\necho $$ > '\(pid.path)'\n\(body)\n".write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return (path, pid)
    }

    /// The tool's process id, once it has written it.
    private static func started(_ pid: URL) async throws -> pid_t {
        for _ in 0..<500 {
            if let text = try? String(contentsOf: pid, encoding: .utf8),
                let id = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
            {
                return id
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CocoaError(.fileReadNoSuchFile)
    }

    /// Whether the process is gone within `seconds`.
    private static func ends(_ id: pid_t, within seconds: Double) async throws -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if kill(id, 0) != 0, errno == ESRCH { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    // A run that ends says what the tool said, as before.
    @Test(.timeLimit(.minutes(1))) func aRunThatEndsSaysWhatTheToolSaid() async throws {
        try await withTemporaryDirectory(prefix: "browsey-hdiutil") { folder in
            let (path, _) = try Self.tool(folder, "echo out; echo err >&2; exit 3")
            let result = await HdiutilProcess.run(executable: path, [], grace: 5)
            #expect(result == HdiutilResult(ok: false, stdout: "out\n", stderr: "err\n"))
            #expect(!result.stopped)
        }
    }

    // Stop answers at once, and the tool is told to stop as Control-C tells it: one that heeds it ends then.
    @Test(.timeLimit(.minutes(1))) func stopAnswersAtOnceAndTheToolIsToldToStop() async throws {
        try await withTemporaryDirectory(prefix: "browsey-hdiutil") { folder in
            let (path, pidFile) = try Self.tool(folder, "i=0; while [ $i -lt 1200 ]; do sleep 0.05; i=$((i + 1)); done")
            let run = Task { await HdiutilProcess.run(executable: path, [], grace: 30) }
            let id = try await Self.started(pidFile)
            let asked = Date()
            run.cancel()
            let result = await run.value
            #expect(result.stopped && !result.ok)
            #expect(Date().timeIntervalSince(asked) < 2)
            // Long before the grace is over: it heeded the interrupt.
            #expect(try await Self.ends(id, within: 5))
        }
    }

    // A tool that doesn't heed it (one waiting on a share that stopped answering, here one that ignores Control-C)
    // is killed once the grace is over; the answer didn't wait for it.
    @Test(.timeLimit(.minutes(1))) func aToolThatDoesntStopIsKilledAfterTheGrace() async throws {
        try await withTemporaryDirectory(prefix: "browsey-hdiutil") { folder in
            let (path, pidFile) = try Self.tool(
                folder, "trap '' INT\ni=0; while [ $i -lt 1200 ]; do sleep 0.05; i=$((i + 1)); done")
            let run = Task { await HdiutilProcess.run(executable: path, [], grace: 0.5) }
            let id = try await Self.started(pidFile)
            run.cancel()
            #expect(await run.value.stopped)
            #expect(try await Self.ends(id, within: 10))
        }
    }

    // Stopped before it began, nothing is started.
    @Test(.timeLimit(.minutes(1))) func aRunStoppedBeforeItBeganStartsNothing() async throws {
        try await withTemporaryDirectory(prefix: "browsey-hdiutil") { folder in
            let (path, pidFile) = try Self.tool(folder, "exit 0")
            let run = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await HdiutilProcess.run(executable: path, [], grace: 5)
            }
            #expect(await run.value == .stopped)
            // A tool started all the same would have written its process id by now: it starts in its own time.
            try await Task.sleep(for: .milliseconds(200))
            #expect(!FileManager.default.fileExists(atPath: pidFile.path))
        }
    }
}
