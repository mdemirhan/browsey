import BrowseyFoundation
import CoreServices
import Darwin
import Foundation

/// An FSEvents stream on one folder. FSEvents is recursive and the watch is not, so it keeps only the events of the
/// folder itself (told of by its own name) and of its direct children. It is the only thing that tells a folder on
/// screen of a change made outside the app.
public enum FSEventsFolderWatcher {
    /// How long FSEvents may collect events before handing them over: the watches settle on their own.
    static let latencySeconds = 0.25

    /// The streams being started: one at a time for each folder.
    private static let starts = FolderTurns()

    /// Starts watching `path` without blocking the caller: the path is resolved and the stream started off the
    /// main actor (either can stall on a network volume), and the callbacks run on the main actor. Returns at
    /// once a function that stops, also when the stream is not started yet. `onFail` is called as well when
    /// the stream can't be started (the folder isn't there, say). With `disk`, the stream is on that disk and keeps to
    /// `path` on it, which need not be there yet. `onStart` is called once the stream runs: what changes from then
    /// on is told of.
    @MainActor
    public static func watchFolder(
        path: DiskPath, onDisk disk: DiskPath? = nil, onChange: @escaping @MainActor (String?) -> Void,
        onFail: @escaping @MainActor () -> Void, onStart: (@MainActor () -> Void)? = nil
    ) -> @Sendable () -> Void {
        let start = DeferredStart()
        // Finding the folder's real path reads the disk, which may not answer: in the watches' own lane of calls that
        // may block (`BlockingWork.runForWatches`), so folders on a share that stopped hold its threads, not the
        // system's, and the rows' reads from it don't hold up the watches of other folders; and one start at a time
        // for each folder (`starts`), so a folder whose start hangs holds one place, however often its watch is started
        // again. A watch stopped before its turn never starts; one stopped as it starts is stopped as its stream is
        // there, on the worker, so no event of it is told after.
        let opening = Task {
            let opened = await starts.run(path) {
                await BlockingWork.runForWatchesUnlessCancelled { () -> Bool in
                    guard !start.isCancelled,
                        let stop = openStream(path: path, onDisk: disk, onChange: onChange, onFail: onFail)
                    else { return false }
                    start.attach(stop)
                    return true
                }
            }
            guard let opened, !start.isCancelled else { return }
            if opened {
                onStart?()
            } else {
                onFail()
            }
        }
        return {
            start.cancel()
            opening.cancel()
        }
    }

    /// The stop function of a stream being started elsewhere: stopping before it is there stops it on arrival.
    private final class DeferredStart: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var stop: (@Sendable () -> Void)?

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func attach(_ stop: @escaping @Sendable () -> Void) {
            lock.lock()
            let late = cancelled
            if !late { self.stop = stop }
            lock.unlock()
            if late { stop() }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let stop = stop
            self.stop = nil
            lock.unlock()
            stop?()
        }
    }

    /// Starts the stream on the calling thread; nil when the folder can't be watched.
    static func openStream(
        path: DiskPath, onDisk disk: DiskPath? = nil, onChange: @escaping @MainActor (String?) -> Void,
        onFail: @escaping @MainActor () -> Void
    ) -> (@Sendable () -> Void)? {
        // The events carry real paths.
        guard let resolved = realpath((disk ?? path).string, nil) else { return nil }
        let streamRoot = String(cString: resolved)
        free(resolved)
        let root =
            disk.map { resolvedRoot(path: path, onDisk: $0, resolvedDisk: DiskPath(streamRoot)).string } ?? streamRoot
        // Use the caller-visible folder name so `FolderWatches` recognizes events on a symlinked root whose
        // displayed basename differs from its resolved target's basename.
        let context = Context(root: root, rootName: path.name, onChange: onChange, onFail: onFail)
        var streamContext = FSEventStreamContext(
            version: 0, info: Unmanaged.passRetained(context).toOpaque(), retain: nil,
            release: releaseContext, copyDescription: nil)
        // Without `UseCFTypes`, FSEvents hands the callback a raw `char **` array so nested paths outside the
        // watched folder's direct children can be discarded in place without allocating CFArray/CFString/String.
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot)
        guard
            let stream = FSEventStreamCreate(
                kCFAllocatorDefault, eventCallback, &streamContext, [streamRoot] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latencySeconds, flags)
        else {
            Unmanaged.passUnretained(context).release()
            return nil
        }
        FSEventStreamSetDispatchQueue(stream, context.queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        let handle = StreamHandle(stream: stream, context: context)
        return { handle.stop() }
    }

    /// Rewrites `path` onto `resolvedDisk` when `disk` is a component-delimited byte prefix of `path`.
    static func resolvedRoot(path: DiskPath, onDisk disk: DiskPath, resolvedDisk: DiskPath) -> DiskPath {
        let pathBytes = Array(path.string.utf8)
        let diskBytes = Array(disk.string.utf8)
        let slash = UInt8(ascii: "/")
        guard !diskBytes.isEmpty, pathBytes.count >= diskBytes.count,
            pathBytes[..<diskBytes.count].elementsEqual(diskBytes)
        else { return path }
        if pathBytes.count == diskBytes.count { return resolvedDisk }
        let diskEndsWithSlash = diskBytes.last == slash
        guard diskEndsWithSlash || pathBytes[diskBytes.count] == slash else { return path }
        let suffixStart = diskBytes.count
        var combined = Array(resolvedDisk.string.utf8)
        if combined.last == slash && pathBytes[suffixStart] == slash {
            combined.append(contentsOf: pathBytes[(suffixStart + 1)...])
        } else if combined.last != slash && pathBytes[suffixStart] != slash {
            combined.append(slash)
            combined.append(contentsOf: pathBytes[suffixStart...])
        } else {
            combined.append(contentsOf: pathBytes[suffixStart...])
        }
        return DiskPath(String(decoding: combined, as: UTF8.self))
    }

    /// The outcome of classifying one raw NUL-terminated FSEvents path against a watched folder.
    enum EventMatch: Equatable {
        case ignore
        case name(String)
        case rescan
    }

    /// Canonical UTF-8 bytes of a watch root (trailing slashes stripped except for `"/"`).
    static func normalizedRootBytes(_ root: String) -> [UInt8] {
        var bytes = Array(root.utf8)
        let slash = UInt8(ascii: "/")
        while bytes.count > 1 && bytes.last == slash {
            bytes.removeLast()
        }
        return bytes
    }

    /// Classifies one NUL-terminated C path against `rootBytes` without allocating on ignored nested paths.
    /// Never reads past the event string's NUL terminator. Preserves exact UTF-8 byte equality (NFC vs NFD),
    /// matches root itself (with or without trailing slash) as `rootName`, matches direct children (with or without
    /// trailing slashes) as their basename, ignores sibling prefix collisions and nested paths, and falls back to
    /// `.rescan` if a matching direct child's bytes are not valid UTF-8.
    static func matchEventPath(
        _ rawPath: UnsafePointer<CChar>, rootBytes: [UInt8], rootName: String
    ) -> EventMatch {
        let slash = UInt8(ascii: "/")
        guard !rootBytes.isEmpty else { return .ignore }

        if rootBytes.count == 1 && rootBytes[0] == slash {
            guard UInt8(bitPattern: rawPath[0]) == slash else { return .ignore }
            let first = UInt8(bitPattern: rawPath[1])
            if first == 0 { return .name(rootName) }
            if first == slash {
                var tail = 2
                while UInt8(bitPattern: rawPath[tail]) == slash { tail += 1 }
                return UInt8(bitPattern: rawPath[tail]) == 0 ? .name(rootName) : .ignore
            }
            var end = 2
            while true {
                let b = UInt8(bitPattern: rawPath[end])
                if b == 0 { break }
                if b == slash {
                    var tail = end + 1
                    while UInt8(bitPattern: rawPath[tail]) == slash { tail += 1 }
                    if UInt8(bitPattern: rawPath[tail]) != 0 { return .ignore }
                    break
                }
                end += 1
            }
            return decodeChildName(rawPath + 1, length: end - 1)
        }

        // Byte-by-byte prefix compare stopping at NUL or mismatch (never reads past NUL on shorter event strings).
        for index in 0..<rootBytes.count {
            let b = UInt8(bitPattern: rawPath[index])
            if b == 0 || b != rootBytes[index] { return .ignore }
        }
        let boundary = UInt8(bitPattern: rawPath[rootBytes.count])
        if boundary == 0 { return .name(rootName) }
        guard boundary == slash else { return .ignore }

        let start = rootBytes.count + 1
        let firstChildByte = UInt8(bitPattern: rawPath[start])
        if firstChildByte == 0 { return .name(rootName) }
        if firstChildByte == slash {
            var tail = start + 1
            while UInt8(bitPattern: rawPath[tail]) == slash { tail += 1 }
            return UInt8(bitPattern: rawPath[tail]) == 0 ? .name(rootName) : .ignore
        }
        var end = start + 1
        while true {
            let b = UInt8(bitPattern: rawPath[end])
            if b == 0 { break }
            if b == slash {
                var tail = end + 1
                while UInt8(bitPattern: rawPath[tail]) == slash { tail += 1 }
                if UInt8(bitPattern: rawPath[tail]) != 0 { return .ignore }
                break
            }
            end += 1
        }
        return decodeChildName(rawPath + start, length: end - start)
    }

    private static func decodeChildName(_ start: UnsafePointer<CChar>, length: Int) -> EventMatch {
        // Use Swift's stdlib UTF-8 validator instead of Foundation's `String(bytes:encoding:.utf8)`, which strips a
        // leading UTF-8 BOM (U+FEFF) and would corrupt filenames starting with U+FEFF.
        let result = start.withMemoryRebound(to: UInt8.self, capacity: length) { bytes in
            String(validating: UnsafeBufferPointer(start: bytes, count: length), as: UTF8.self)
        }
        guard let decoded = result else { return .rescan }
        return .name(decoded)
    }

    /// Processes one FSEvents callback batch against `rootBytes` and `rootName`.
    static func classifyBatch(
        count: Int, rawPaths: UnsafePointer<UnsafePointer<CChar>>, eventFlags: UnsafePointer<FSEventStreamEventFlags>,
        rootBytes: [UInt8], rootName: String
    ) -> (names: [String?], failed: Bool) {
        var names: [String?] = []
        var failed = false
        // Each name once, as the disk spells it (two names alike but for their accents' encoding are two files): a
        // file written in pieces is many events of one name, each of which would otherwise be handed to the main
        // actor. One whose name isn't known stands for every change of the batch, after which only the folder's
        // own going is looked for.
        var seen = Set<BrowseyFoundation.NameKeys.Exact>()
        var unknown = false
        for index in 0..<count {
            let flags = Int(eventFlags[index])
            // The folder itself was moved, renamed or removed, or its path changed: the watch is over.
            if flags & kFSEventStreamEventFlagRootChanged != 0 {
                failed = true
                continue
            }
            // Events were lost: anything may have changed.
            if flags
                & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
                    | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagEventIdsWrapped) != 0
            {
                unknown = true
                continue
            }
            if unknown { continue }
            switch matchEventPath(rawPaths[index], rootBytes: rootBytes, rootName: rootName) {
            case .ignore:
                break
            case .name(let name):
                if seen.insert(BrowseyFoundation.NameKeys.Exact(name)).inserted { names.append(name) }
            case .rescan:
                unknown = true
            }
        }
        return (unknown ? [nil] : names, failed)
    }

    /// The stream, stopped once.
    private final class StreamHandle: @unchecked Sendable {
        private let lock = NSLock()
        private var stream: FSEventStreamRef?
        private let context: Context

        init(stream: FSEventStreamRef, context: Context) {
            self.stream = stream
            self.context = context
        }

        func stop() {
            lock.lock()
            let stream = stream
            self.stream = nil
            lock.unlock()
            guard let stream else { return }
            context.stop()
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    private final class Context: @unchecked Sendable {
        /// The folder watched, as `realpath` spells it, which is how the events spell it: both are the names the
        /// system holds for the items.
        let rootBytes: [UInt8]
        let rootName: String
        let queue = DispatchQueue(label: "browsey.folder-watch")
        private let onChange: @MainActor (String?) -> Void
        private let onFail: @MainActor () -> Void
        private let lock = NSLock()
        private var stopped = false

        init(
            root: String, rootName: String, onChange: @escaping @MainActor (String?) -> Void,
            onFail: @escaping @MainActor () -> Void
        ) {
            let diskRoot = DiskPath(root)
            self.rootBytes = FSEventsFolderWatcher.normalizedRootBytes(diskRoot.string)
            self.rootName = rootName
            self.onChange = onChange
            self.onFail = onFail
        }

        func stop() {
            lock.lock()
            stopped = true
            lock.unlock()
        }

        var isStopped: Bool {
            lock.lock()
            defer { lock.unlock() }
            return stopped
        }

        /// Hands what happened to the main actor, unless the watch was stopped meanwhile.
        func deliver(names: [String?], failed: Bool) {
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated {
                    for name in names where !isStopped {
                        onChange(name)
                    }
                    if failed && !isStopped {
                        onFail()
                    }
                }
            }
        }
    }

    /// Not made inside `watchFolder`, which would make it main-actor isolated: FSEvents calls it on its queue.
    private static let releaseContext: @convention(c) (UnsafeRawPointer?) -> Void = { info in
        if let info { Unmanaged<Context>.fromOpaque(info).release() }
    }

    private static let eventCallback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
        guard let info, count > 0 else { return }
        let context = Unmanaged<Context>.fromOpaque(info).takeUnretainedValue()
        guard !context.isStopped else { return }
        let rawPaths = eventPaths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
        let (names, failed) = classifyBatch(
            count: count, rawPaths: rawPaths, eventFlags: eventFlags,
            rootBytes: context.rootBytes, rootName: context.rootName)
        if !names.isEmpty || failed {
            context.deliver(names: names, failed: failed)
        }
    }
}
