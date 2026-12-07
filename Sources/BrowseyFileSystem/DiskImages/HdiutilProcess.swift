import AppKit
import BrowseyFoundation
import Foundation
import os

public enum HdiutilProcess {
    static let hdiutilPath = "/usr/bin/hdiutil"
    static let diskImageMounterPath = "/System/Library/CoreServices/DiskImageMounter.app"

    private final class Collected: @unchecked Sendable {
        var data = Data()
    }

    /// How long a tool told to stop (as Control-C stops it, so it can undo what it began) has before it is killed.
    static let stopGrace: TimeInterval = 5

    /// Runs hdiutil with nothing to read from. Cancelled (Stop), it answers `stopped` at once and the tool is told to
    /// stop, then killed if it hasn't after `stopGrace`: a tool waiting on a share that no longer answers may never
    /// end, and nothing waits for it.
    @Sendable public static func run(_ arguments: [String]) async -> HdiutilResult {
        await run(executable: hdiutilPath, arguments, grace: stopGrace)
    }

    /// `run`, with the tool and the grace a test gives.
    static func run(executable: String, _ arguments: [String], grace: TimeInterval) async -> HdiutilResult {
        let running = RunningTool(grace: grace)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard running.waits(continuation) else { return }
                DispatchQueue.global(qos: .userInitiated).async {
                    let process = Process()
                    process.executableURL = DiskPath(executable).url(isDirectory: false)
                    process.arguments = arguments
                    process.standardInput = FileHandle.nullDevice
                    let out = Pipe()
                    let err = Pipe()
                    process.standardOutput = out
                    process.standardError = err
                    do {
                        guard try running.start(process) else { return }
                    } catch {
                        running.answer(HdiutilResult(ok: false, stdout: "", stderr: String(describing: error)))
                        return
                    }
                    // Both pipes are read at once, so a full one can't stall the tool.
                    let errors = Collected()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global().async {
                        errors.data = err.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    let output = out.fileHandleForReading.readDataToEndOfFile()
                    group.wait()
                    process.waitUntilExit()
                    running.answer(
                        HdiutilResult(
                            ok: process.terminationStatus == 0, stdout: String(decoding: output, as: UTF8.self),
                            stderr: String(decoding: errors.data, as: UTF8.self)))
                }
            }
        } onCancel: {
            running.stop()
        }
    }

    /// One run of the tool: who waits for its answer, which is given once, and the process, which Stop ends. Stop may
    /// come before anyone waits (a task cancelled before the run began, or as it begins): its answer is kept until then,
    /// so the wait that comes after it ends at once rather than never.
    private final class RunningTool: Sendable {
        private struct State {
            var continuation: CheckedContinuation<HdiutilResult, Never>?
            /// The answer given before anyone waited for it.
            var early: HdiutilResult?
            var process: Process?
            var stopped = false
            var answered = false
        }

        private let state = OSAllocatedUnfairLock(uncheckedState: State())
        private let grace: TimeInterval

        init(grace: TimeInterval) {
            self.grace = grace
        }

        /// Whether the run goes on. Answered already (stopped before it began), it is given that answer at once and
        /// starts nothing.
        func waits(_ continuation: CheckedContinuation<HdiutilResult, Never>) -> Bool {
            let early = state.withLockUnchecked { state -> HdiutilResult? in
                if let early = state.early {
                    state.early = nil
                    return early
                }
                state.continuation = continuation
                return nil
            }
            guard let early else { return true }
            continuation.resume(returning: early)
            return false
        }

        /// Starts the process unless Stop came first: whether it started.
        func start(_ process: Process) throws -> Bool {
            try state.withLockUnchecked { state in
                guard !state.stopped else { return false }
                try process.run()
                state.process = process
                return true
            }
        }

        /// The answer, given once: the tool's, or Stop's if Stop came first. With no one waiting yet, it is kept for
        /// the wait to come (`waits`).
        func answer(_ result: HdiutilResult) {
            let continuation = state.withLockUnchecked { state -> CheckedContinuation<HdiutilResult, Never>? in
                guard !state.answered else { return nil }
                state.answered = true
                guard let continuation = state.continuation else {
                    state.early = result
                    return nil
                }
                state.continuation = nil
                return continuation
            }
            continuation?.resume(returning: result)
        }

        /// Stop: the answer is given now; the tool is told to stop as Control-C would, so it can take back what it
        /// began, and killed if it is still there after the grace.
        func stop() {
            let process = state.withLockUnchecked { state -> Process? in
                state.stopped = true
                return state.process
            }
            answer(.stopped)
            guard let process, process.isRunning else { return }
            process.interrupt()
            DispatchQueue.global().asyncAfter(deadline: .now() + grace) { self.killIfStillRunning() }
        }

        private func killIfStillRunning() {
            state.withLockUnchecked { state in
                guard let process = state.process, process.isRunning else { return }
                kill(process.processIdentifier, SIGKILL)
            }
        }
    }

    /// Opens the image with DiskImageMounter.app, which asks for a password or a licence in its own windows.
    @Sendable public static func openWithDiskImageMounter(_ imagePath: String) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        // An image can be a folder (a sparse bundle): the disk says which this one is.
        let image = await BlockingWork.run { DiskPath(imagePath).fileURL() }
        _ = try await NSWorkspace.shared.open(
            [image], withApplicationAt: DiskPath(diskImageMounterPath).url(isDirectory: true),
            configuration: configuration)
    }
}
