import CBrowsey
import Foundation
import os

/// What the folder size jobs need of a walker: `getFolderSize` and `cancelFolderSize`.
@MainActor
public protocol FolderSizeNative: AnyObject {
    /// Starts measuring `path` now, and returns what the measurement ends with. `onFinished` is handed the
    /// folders inside it measured so far, as they finish (and, when the walk is stopped or fails, those it
    /// finished before, ahead of the error). A `background` walk runs at a lower priority. A folder of `known` met
    /// inside it is counted with its known size instead of walked; the result says which were (`taken`).
    func getFolderSize(
        _ path: String, background: Bool, known: [KnownFolderSize],
        onFinished: @escaping @MainActor (FinishedFolders) -> Void
    ) -> Task<FolderSizeResult, any Error>

    /// Stops the walk under way.
    func cancelFolderSize()
}

extension FolderSizeNative {
    /// A walk of everything in `path`.
    func getFolderSize(
        _ path: String, background: Bool, onFinished: @escaping @MainActor (FinishedFolders) -> Void
    ) -> Task<FolderSizeResult, any Error> {
        getFolderSize(path, background: background, known: [], onFinished: onFinished)
    }
}

/// The folder size walker: one walk at a time. The folder size jobs start the next walk only once the last has
/// settled. The walk itself is the C walker, on four threads; the folders it finishes reach `onFinished` as they do,
/// not by polling.
@MainActor
public final class NativeFolderSize: FolderSizeNative {
    private var active: FolderWalk?

    public init() {}

    public func getFolderSize(
        _ path: String, background: Bool, known: [KnownFolderSize],
        onFinished: @escaping @MainActor (FinishedFolders) -> Void
    ) -> Task<FolderSizeResult, any Error> {
        assert(active == nil, "a folder size walk started while another was under way")
        guard let walk = FolderWalk(path: path, background: background, known: known) else {
            return Task { throw Self.error(ENOMEM, "folder size", path) }
        }
        active = walk
        return Task { @MainActor in
            defer {
                if active === walk {
                    active = nil
                }
            }
            return try await walk.run(onFinished: onFinished)
        }
    }

    public func cancelFolderSize() {
        active?.cancel()
    }

    /// The error of a walk that failed: the sentence people see, and the system's text for the log.
    nonisolated static func error(_ errnum: Int32, _ syscall: String, _ path: String) -> FolderSizeError {
        let code = Errno.nameOrUnknown(of: errnum)
        let description = Errno.description(of: errnum)
        return FolderSizeError(
            errnum: errnum, message: message(errnum), detail: "\(code): \(description), \(syscall) '\(path)'")
    }

    /// Why the folder couldn't be measured, in words.
    nonisolated static func message(_ errnum: Int32) -> String {
        switch errnum {
        case ENOENT, ENOTDIR: "The folder is no longer there."
        case EACCES, EPERM: "You don\u{2019}t have permission to read this folder."
        default: "The size couldn\u{2019}t be calculated.\(Errno.namedSentence(of: errnum))"
        }
    }
}

/// Tells the consumer the finished list stopped being empty. Called from a worker thread, as often as folders finish:
/// the consumer is woken at most once per `interval`, so it takes folders in batches (but only
/// when there are some) and the workers pay almost nothing for being watched.
private final class FolderWalkNotifier: @unchecked Sendable {
    static let interval: DispatchTimeInterval = .milliseconds(20)

    let continuation: AsyncStream<Void>.Continuation
    private let scheduled = OSAllocatedUnfairLock(initialState: false)

    init(_ continuation: AsyncStream<Void>.Continuation) {
        self.continuation = continuation
    }

    func notify() {
        let schedule = scheduled.withLock { scheduled in
            if scheduled { return false }
            scheduled = true
            return true
        }
        guard schedule else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.interval) { [self] in
            scheduled.withLock { $0 = false }
            continuation.yield()
        }
    }
}

private func notifyFolderWalk(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    Unmanaged<FolderWalkNotifier>.fromOpaque(context).takeUnretainedValue().notify()
}

/// The C walk and what it calls, freed only once nothing holds them: the thread that runs the walk holds them until the
/// run returns, its threads ended, so a walk let go of while it runs (its task cancelled) is freed by that thread then,
/// never under its threads; nothing waits for it.
private final class FolderWalkHandle: @unchecked Sendable {
    let walk: OpaquePointer
    private let notifier: Unmanaged<FolderWalkNotifier>

    init?(
        path: String, background: Bool, known: [KnownFolderSize], continuation: AsyncStream<Void>.Continuation
    ) {
        let notifier = Unmanaged.passRetained(FolderWalkNotifier(continuation))
        let created = browsey_folder_walk_create(path, background ? 1 : 0, notifyFolderWalk, notifier.toOpaque())
        guard let created else {
            notifier.release()
            return nil
        }
        // The walk keeps copies of the paths: these live only for the call.
        let paths = known.map { strdup($0.path) }
        defer {
            for path in paths { free(path) }
        }
        let table = zip(known, paths).map { size, path in
            browsey_known_folder(
                path: UnsafePointer(path),
                stats: browsey_folder_stats(
                    size_bytes: size.totals.sizeBytes, disk_bytes: size.totals.diskBytes,
                    file_count: Int64(size.totals.fileCount), folder_count: Int64(size.totals.folderCount),
                    partial: size.totals.partial.rawValue),
                dev: size.dev)
        }
        guard !paths.contains(nil),
            table.withUnsafeBufferPointer({ browsey_folder_walk_set_known(created, $0.baseAddress, $0.count) == 0 })
        else {
            browsey_folder_walk_destroy(created)
            notifier.release()
            return nil
        }
        walk = created
        self.notifier = notifier
    }

    deinit {
        browsey_folder_walk_destroy(walk)
        notifier.release()
    }

    /// Safe from any thread, before or during the run.
    func cancel() {
        browsey_folder_walk_cancel(walk)
    }
}

/// Whether the C walk's run has returned, its threads ended: only then may its result and what it finished be read.
private final class FolderWalkEnd: Sendable {
    private let ended = OSAllocatedUnfairLock(initialState: false)

    func end() { ended.withLock { $0 = true } }

    var hasEnded: Bool { ended.withLock { $0 } }
}

/// One walk of the C walker.
@MainActor
private final class FolderWalk {
    private let handle: FolderWalkHandle
    private let path: String
    private let background: Bool
    private let known: [KnownFolderSize]
    private let signals: AsyncStream<Void>
    private let signalContinuation: AsyncStream<Void>.Continuation

    init?(path: String, background: Bool, known: [KnownFolderSize]) {
        self.path = path
        self.background = background
        self.known = known
        let (signals, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        self.signals = signals
        signalContinuation = continuation
        guard
            let handle = FolderWalkHandle(
                path: path, background: background, known: known, continuation: continuation)
        else {
            return nil
        }
        self.handle = handle
    }

    private var walk: OpaquePointer { handle.walk }

    /// Safe from any thread, before or during the run.
    func cancel() {
        handle.cancel()
    }

    private func takeFinished() -> [FinishedFolders.Folder] {
        guard let head = browsey_folder_walk_take_finished(walk) else { return [] }
        defer { browsey_finished_folders_free(head) }
        var folders: [FinishedFolders.Folder] = []
        var entry: UnsafeMutablePointer<browsey_finished_folder>? = head
        while let current = entry {
            let stats = current.pointee.stats
            folders.append(
                FinishedFolders.Folder(
                    path: String(cString: current.pointee.path),
                    totals: FolderTotals(
                        sizeBytes: stats.size_bytes, diskBytes: stats.disk_bytes, fileCount: Int(stats.file_count),
                        folderCount: Int(stats.folder_count), partial: FolderSizePartial(rawValue: stats.partial))))
            entry = current.pointee.next
        }
        return folders
    }

    /// Runs the walk. Its task cancelled, the walk is told to stop and this returns at once, cancelled, touching
    /// nothing of the walk again: the thread running it frees it once its threads have ended.
    func run(onFinished: @MainActor (FinishedFolders) -> Void) async throws -> FolderSizeResult {
        let walk = walk
        let finish = signalContinuation
        let end = FolderWalkEnd()
        // The run holds the walk until it returns, so nothing it uses is freed under it.
        let handle = handle
        DispatchQueue.global(qos: background ? .utility : .userInitiated).async {
            browsey_folder_walk_run(handle.walk)
            end.end()
            finish.finish()
        }
        await withTaskCancellationHandler {
            // Ends when the walk does, or at once when the task is cancelled.
            for await _ in signals {
                let dirs = takeFinished()
                if !dirs.isEmpty {
                    onFinished(FinishedFolders(dev: browsey_folder_walk_dev(walk), dirs: dirs))
                }
            }
        } onCancel: {
            handle.cancel()
        }
        // Ended by the task's cancel while the walk still runs: its result isn't read, nor what it finished.
        guard end.hasEnded else { throw FolderSizeError.cancelled }
        let result = browsey_folder_walk_get_result(walk)
        let dev = result.dev
        // Folders finished and not taken yet: every one was finished before the walk stopped, so each is whole
        // even when the walk was cancelled or failed.
        let leftover = takeFinished()
        func handOver() {
            if !leftover.isEmpty {
                onFinished(FinishedFolders(dev: dev, dirs: leftover))
            }
        }
        if result.cancelled != 0 {
            if result.errnum == 0 {
                handOver()
            }
            throw FolderSizeError.cancelled
        }
        if result.errnum != 0 {
            // The folders finished inside a folder moved away or replaced are no longer at their paths.
            if result.errnum != ENOMEM && result.root_changed == 0 {
                handOver()
            }
            var error = NativeFolderSize.error(result.errnum, "folder size", path)
            error.rootChanged = result.root_changed != 0
            throw error
        }
        let taken = known.indices.filter { browsey_folder_walk_known_used(walk, $0) != 0 }.map { known[$0].path }
        return FolderSizeResult(
            total: result.size_bytes, diskTotal: result.disk_bytes, fileCount: Int(result.file_count),
            folderCount: Int(result.folder_count), dev: dev, dirs: leftover,
            partial: FolderSizePartial(rawValue: result.partial), taken: taken)
    }
}
