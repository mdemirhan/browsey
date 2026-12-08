import BrowseyTestSupport
import Foundation
import Testing

/// scripts/with-test-lock.sh's --expect, --why and --may-idle, and scripts/test-lock-watch.sh, each in a repository
/// of its own made for the test, so its lock is no one else's.
@Suite(.timeLimit(.minutes(1))) struct TestLockWatchTests {
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    private struct Outcome {
        let output: String
        let status: Int32
    }

    /// A repository with the lock's scripts in it.
    private struct Checkout {
        let folder: TemporaryDirectory
        var root: String { folder.appending("work").path }
        var lock: String { root + "/.git/browsey-tests.lock" }
        var samples: String { folder.appending("samples").path }

        init(_ folder: TemporaryDirectory) throws {
            self.folder = folder
            let lib = folder.appending("work/scripts/lib")
            try FileManager.default.createDirectory(at: lib, withIntermediateDirectories: true)
            for script in ["scripts/with-test-lock.sh", "scripts/test-lock-watch.sh", "scripts/lib/test-lock.sh"] {
                try FileManager.default.copyItem(
                    atPath: TestLockWatchTests.repositoryRoot.appendingPathComponent(script).path,
                    toPath: folder.appending("work/" + script).path)
            }
            let made = try TestLockWatchTests.run("/usr/bin/git", ["init", "-q", root], in: folder.path)
            #expect(made.status == 0, "\(made.output)")
        }

        func run(_ script: String, _ arguments: [String], environment: [String: String] = [:]) throws -> Outcome {
            try TestLockWatchTests.run(root + "/scripts/" + script, arguments, in: root, environment: environment)
        }

        /// Starts `sleep 60` behind the lock with these options; returns once it holds the lock, with its pid there.
        func hold(_ options: [String] = []) throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: root + "/scripts/with-test-lock.sh")
            process.arguments = options + ["/bin/sleep", "60"]
            process.currentDirectoryURL = URL(fileURLWithPath: root)
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                if let text = try? String(contentsOfFile: lock, encoding: .utf8), text.contains("taken: "),
                    let pid = Self.holderPID(text)
                {
                    return pid
                }
                Thread.sleep(forTimeInterval: 0.05)
            }
            Issue.record("the run never held the lock")
            return -1
        }

        static func holderPID(_ text: String) -> Int32? {
            guard let range = text.range(of: #"\(process (\d+), since"#, options: .regularExpression) else {
                return nil
            }
            return Int32(text[range].filter(\.isNumber))
        }

        /// Stops whatever holds the lock, so no `sleep` outlives the test.
        func release() {
            guard let text = try? String(contentsOfFile: lock, encoding: .utf8), let pid = Self.holderPID(text)
            else { return }
            _ = try? run("test-lock-watch.sh", ["--stop", String(pid), "--samples", samples, "--sample-seconds", "1"])
        }

        func taken() throws -> Int {
            let text = try String(contentsOfFile: lock, encoding: .utf8)
            let line = text.split(separator: "\n").first { $0.hasPrefix("taken: ") }
            return Int(line?.dropFirst("taken: ".count) ?? "") ?? 0
        }
    }

    private static func run(
        _ tool: String, _ arguments: [String], in folder: String, environment: [String: String] = [:]
    ) throws -> Outcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        process.environment = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("GIT_") && !$0.key.hasPrefix("BROWSEY_TEST_")
        }
        .merging(environment) { _, given in given }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Outcome(output: String(data: data, encoding: .utf8) ?? "", status: process.terminationStatus)
    }

    private func withCheckout(_ body: (Checkout) throws -> Void) throws {
        try withTemporaryDirectory(prefix: "browsey-lock-watch") { folder in
            let checkout = try Checkout(folder)
            defer { checkout.release() }
            try body(checkout)
        }
    }

    @Test func aRunSaysWhenItTookTheLockAndWhatItExpects() throws {
        try withCheckout { checkout in
            _ = try checkout.hold(["--expect", "30", "--why", "measuring 2,000 RAWs", "--may-idle", "settles first"])
            let text = try String(contentsOfFile: checkout.lock, encoding: .utf8)
            // The folder as the shell has it (/private/var/...), which Foundation's paths give as /var/....
            let line = String(text.prefix { $0 != "\n" })
            #expect(line.hasPrefix("/bin/sleep 60 in /"))
            #expect(line.contains(checkout.root.replacingOccurrences(of: "/private/", with: "/") + " (process "))
            #expect(try checkout.taken() > 0)
            #expect(text.contains("expects: 30 min: measuring 2,000 RAWs\n"))
            #expect(text.contains("may idle: settles first\n"))
        }
    }

    @Test func anExpectedTimeNeedsAReasonAndWholeMinutes() throws {
        try withCheckout { checkout in
            let noWhy = try checkout.run("with-test-lock.sh", ["--expect", "30", "/usr/bin/true"])
            #expect(noWhy.status == 2)
            #expect(noWhy.output.contains("--expect needs --why"))
            let notMinutes = try checkout.run("with-test-lock.sh", ["--expect", "half", "--why", "x", "/usr/bin/true"])
            #expect(notMinutes.status == 2)
            let whyAlone = try checkout.run("with-test-lock.sh", ["--why", "x", "/usr/bin/true"])
            #expect(whyAlone.status == 2)
            let plain = try checkout.run("with-test-lock.sh", ["/bin/echo", "ran"])
            #expect(plain.status == 0 && plain.output == "ran\n")
        }
    }

    @Test func onceSaysWhetherTheLockIsFreeHeldOrHeldTooLong() throws {
        try withCheckout { checkout in
            #expect(try checkout.run("test-lock-watch.sh", ["--once"]).output == "FREE\n")
            _ = try checkout.hold()
            let taken = try checkout.taken()
            func state(after minutes: Int) throws -> String {
                let output = try checkout.run("test-lock-watch.sh", ["--once", "--now", String(taken + minutes * 60)])
                    .output
                return String(output.prefix { $0 != " " })
            }
            // Any other run than scripts/ci.sh and the release's: 10 minutes.
            #expect(try state(after: 9) == "OK")
            #expect(try state(after: 10) == "LONG")
        }
    }

    @Test func aRunThatSaidItWouldBeLongIsGivenAQuarterMore() throws {
        try withCheckout { checkout in
            _ = try checkout.hold(["--expect", "30", "--why", "a long fuzz"])
            let taken = try checkout.taken()
            let late = try checkout.run("test-lock-watch.sh", ["--once", "--now", String(taken + 37 * 60)]).output
            #expect(late.hasPrefix("OK "))
            #expect(late.contains("[expects 30 min]"))
            let over = try checkout.run("test-lock-watch.sh", ["--once", "--now", String(taken + 38 * 60)]).output
            #expect(over.hasPrefix("LONG "))
        }
    }

    @Test func aRunWithNoCPUIsToldStalledWithItsThreadsSampled() throws {
        try withCheckout { checkout in
            let pid = try checkout.hold()
            let found = try checkout.run(
                "test-lock-watch.sh",
                [
                    "--interval", "0.2", "--stall-seconds", "1", "--for", "20", "--samples", checkout.samples,
                    "--sample-seconds", "1",
                ])
            #expect(found.output.hasPrefix("STALL pid=\(pid) "), "\(found.output)")
            let sampled = try FileManager.default.contentsOfDirectory(atPath: checkout.samples)
            #expect(sampled.count == 1)
            #expect(found.output.contains("sample=\(checkout.samples)/"))
        }
    }

    @Test func aRunThatMayIdleOrIsLetGoOnIsNotToldStalled() throws {
        try withCheckout { checkout in
            _ = try checkout.hold(["--may-idle", "waits for the Mac to settle"])
            let idle = try checkout.run(
                "test-lock-watch.sh", ["--interval", "0.2", "--stall-seconds", "1", "--for", "2"])
            #expect(idle.output == "QUIET\n")
        }
        try withCheckout { checkout in
            let pid = try checkout.hold()
            let ignored = try checkout.run(
                "test-lock-watch.sh",
                ["--interval", "0.2", "--stall-seconds", "1", "--for", "2", "--ignore", String(pid)])
            #expect(ignored.output == "QUIET\n")
        }
    }

    // Under a region that writes numbers with a comma, a run busy at 150% of a core isn't told stalled: `ps` gives
    // its CPU as "150,0" there, which compared as text is less than 2. A `ps` that answers 150% in the locale it is
    // given stands for a busy run, so the test doesn't hang on how busy the Mac lets a loop be.
    @Test func aBusyRunIsNotToldStalledUnderACommaDecimalRegion() throws {
        try withCheckout { checkout in
            _ = try checkout.hold()
            let tools = checkout.folder.appending("tools").path
            try FileManager.default.createDirectory(atPath: tools, withIntermediateDirectories: true)
            let ps = tools + "/ps"
            try """
            #!/bin/sh
            case " $* " in
                *pcpu=*) /usr/bin/printf "%5.1f\\n" 150 ;;
                *) exec /bin/ps "$@" ;;
            esac

            """.write(toFile: ps, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ps)
            let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
            let watched = try checkout.run(
                "test-lock-watch.sh", ["--interval", "0.2", "--stall-seconds", "1", "--for", "3"],
                environment: ["LC_ALL": "de_DE.UTF-8", "LANG": "de_DE.UTF-8", "PATH": tools + ":" + path])
            #expect(watched.output == "QUIET\n", "\(watched.output)")
        }
    }

    @Test func stopEndsOnlyTheRunThatHoldsTheLock() throws {
        try withCheckout { checkout in
            let pid = try checkout.hold()
            let wrong = try checkout.run("test-lock-watch.sh", ["--stop", String(pid + 100_000)])
            #expect(wrong.status == 1)
            #expect(kill(pid, 0) == 0)
            let stopped = try checkout.run(
                "test-lock-watch.sh", ["--stop", String(pid), "--samples", checkout.samples, "--sample-seconds", "1"])
            #expect(stopped.output.hasPrefix("STOPPED pid=\(pid) "), "\(stopped.output)")
            #expect(kill(pid, 0) != 0)
            #expect(try checkout.run("test-lock-watch.sh", ["--once"]).output == "FREE\n")
        }
    }
}
