import BrowseyFoundation
import Darwin
import Foundation
import os

/// The file operations the store needs, so a test can make one fail or count the writes.
public protocol StateFileSystem: Sendable {
    func exists(_ path: DiskPath) -> Bool
    func createDirectory(_ path: DiskPath) throws
    func read(_ path: DiskPath) throws -> Data
    func write(_ path: DiskPath, _ contents: String) throws
    func rename(_ from: DiskPath, _ to: DiskPath) throws
}

public struct DiskFileSystem: StateFileSystem {
    /// How a file written is written out to its drive; a test fails them.
    var flushCalls = FlushCalls()

    public init() {}

    public func exists(_ path: DiskPath) -> Bool {
        FileManager.default.fileExists(atPath: path.string)
    }

    public func createDirectory(_ path: DiskPath) throws {
        try FileManager.default.createDirectory(atPath: path.string, withIntermediateDirectories: true)
    }

    public func read(_ path: DiskPath) throws -> Data {
        try Data(contentsOf: path.url(isDirectory: false))
    }

    /// Writes `contents` to `path`, and out to its drive before it returns (`FlushCalls.toDrive`): a file then renamed
    /// into place is there whole after a power cut, or the one it replaced is.
    public func write(_ path: DiskPath, _ contents: String) throws {
        let descriptor = Darwin.open(path.string, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o666)
        guard descriptor >= 0 else { throw Self.error(errno) }
        var failure: Int32?
        let bytes = Array(contents.utf8)
        bytes.withUnsafeBytes { buffer in
            var written = 0
            while written < buffer.count {
                let count = Darwin.write(descriptor, buffer.baseAddress! + written, buffer.count - written)
                if count < 0 {
                    if errno == EINTR { continue }
                    failure = errno
                    return
                }
                written += count
            }
        }
        if failure == nil && !FlushCalls.toDrive(descriptor, calls: flushCalls) { failure = errno }
        if close(descriptor) != 0 && failure == nil { failure = errno }
        if let failure { throw Self.error(failure) }
    }

    private static func error(_ errnum: Int32) -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errnum) ?? .EIO) }

    /// POSIX `rename`: replaces the target in one step.
    public func rename(_ from: DiskPath, _ to: DiskPath) throws {
        if Darwin.rename(from.string, to.string) != 0 { throw Self.error(errno) }
    }
}

/// Runs a closure once after a delay; the result cancels it.
public protocol StateTimer: Sendable {
    func schedule(afterMilliseconds delay: Int, _ action: @escaping @Sendable () -> Void) -> @Sendable () -> Void
}

/// The real timer: a one-shot on a background queue.
public struct DispatchStateTimer: StateTimer {
    private let queue = DispatchQueue(label: "browsey.state-timer", qos: .utility)

    public init() {}

    public func schedule(afterMilliseconds delay: Int, _ action: @escaping @Sendable () -> Void)
        -> @Sendable () -> Void
    {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            if !cancelled.withLock({ $0 }) { action() }
        }
        return { cancelled.withLock { $0 = true } }
    }
}
