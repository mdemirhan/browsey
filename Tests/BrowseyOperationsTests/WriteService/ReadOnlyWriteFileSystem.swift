// The reading file systems of the review's tests, given to a write service: every writing call fails, so a paste
// fails on them
import BrowseyFoundation
import Darwin
import Foundation

@testable import BrowseyOperations

/// A file system that can only be read: each write fails with EROFS.
protocol ReadOnlyWriteFileSystem: WriteServiceFileSystem {}

extension ReadOnlyWriteFileSystem {
    private func refused(_ path: DiskPath) -> NativeError {
        NativeError.errno(EROFS, syscall: "write", path: path.string)
    }

    func renameExclusive(_ from: DiskPath, _ to: DiskPath) throws { throw refused(from) }
    func mkdir(_ path: DiskPath) throws { throw refused(path) }
    func rm(_ path: DiskPath, recursive: Bool, force: Bool) throws { throw refused(path) }
    func rmdir(_ path: DiskPath) throws { throw refused(path) }
    func copyFile(
        _ source: DiskPath, _ destination: DiskPath, stop: StopSignal?, onProgress: (@Sendable (Int64) -> Void)?
    ) throws {
        throw refused(destination)
    }
    func getFlags(_ path: DiskPath) throws -> UInt32 { 0 }
    func setFlags(_ path: DiskPath, _ flags: UInt32) throws { throw refused(path) }
    func chmod(_ path: DiskPath, _ mode: UInt32) throws { throw refused(path) }
    func utimes(_ path: DiskPath, _ atimeMs: Double, _ mtimeMs: Double) throws { throw refused(path) }
    func copyMetadata(_ source: DiskPath, _ destination: DiskPath) throws { throw refused(destination) }
    func copyMetadataToRunInPlace(_ source: DiskPath, _ destination: DiskPath) throws { throw refused(destination) }
    func setAcl(_ path: DiskPath, _ acl: String?) throws { throw refused(path) }
    func trash(_ path: DiskPath) throws -> DiskPath? { throw refused(path) }
    func canModifyFolder(_ path: DiskPath) throws { throw refused(path) }
    func flushToDisk(_ path: DiskPath, wholeDisk: Bool) throws { throw refused(path) }
}

extension MockAnalysisFileSystem: ReadOnlyWriteFileSystem {}
