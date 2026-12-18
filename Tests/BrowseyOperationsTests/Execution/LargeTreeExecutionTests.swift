import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyOperations

/// A disk in memory that looks items up by their exact path: the mock scans every item for a name it doesn't
/// have, which is far too slow for this many. It counts how often each item is looked at.
final class LargeFolderFileSystem: WriteServiceFileSystem, @unchecked Sendable {
    private struct Node {
        var isDirectory: Bool
        var ino: UInt64
        var size: Int64
    }

    private let lock = NSLock()
    private var nodes: [DiskPath: Node] = [:]
    private var children: [DiskPath: [String]] = [:]
    private var nextIno: UInt64 = 10
    private var readCounts: [DiskPath: Int] = [:]

    init(fileCount: Int, fileName: (Int) -> String) {
        for folder: DiskPath in ["/", "/source", "/source/project", "/source/project/files"] {
            add(folder, isDirectory: true)
        }
        for index in 0..<fileCount {
            add(DiskPath("/source/project/files/\(fileName(index))"), isDirectory: false, size: 1)
        }
        add("/target", isDirectory: true)
    }

    private func add(_ path: DiskPath, isDirectory: Bool, size: Int64 = 0) {
        nodes[path] = Node(isDirectory: isDirectory, ino: nextIno, size: size)
        nextIno += 1
        if isDirectory {
            children[path] = []
        }
        if !path.isRoot {
            children[path.parent]?.append(path.name)
        }
    }

    private func lookUp(_ path: DiskPath) throws -> Node {
        guard let node = nodes[path] else { throw codedError(.errno(ENOENT), "ENOENT: \(path)") }
        readCounts[path, default: 0] += 1
        return node
    }

    /// How many times an item under `folder` was looked at, at most.
    func mostReads(under folder: String) -> Int {
        withLock { readCounts.filter { $0.key.isInside(DiskPath(folder)) }.values.max() ?? 0 }
    }

    private func create(_ path: DiskPath, isDirectory: Bool, size: Int64 = 0) throws {
        try withLock {
            if nodes[path] != nil {
                throw codedError(.errno(EEXIST), "EEXIST: \(path)")
            }
            _ = try lookUp(path.parent)
            add(path, isDirectory: isDirectory, size: size)
        }
    }

    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    func lstat(_ path: DiskPath) throws -> WriteServiceStats {
        let node = try withLock { try lookUp(path) }
        return WriteServiceStats(
            type: node.isDirectory ? .directory : .file, size: node.size, mode: node.isDirectory ? 0o755 : 0o644,
            mtimeMs: 1_000, ino: node.ino, dev: 1)
    }

    func stat(_ path: DiskPath) throws -> WriteServiceStats { try lstat(path) }

    func realpath(_ path: DiskPath) throws -> DiskPath {
        _ = try withLock { try lookUp(path) }
        return path
    }

    func readdir(_ path: DiskPath) throws -> [String] { withLock { children[path] ?? [] } }
    func readlink(_ path: DiskPath) throws -> String { throw codedError(.errno(EINVAL), "EINVAL: \(path)") }
    func isCaseSensitive(_ path: DiskPath) throws -> Bool? { true }
    func mkdir(_ path: DiskPath) throws { try create(path, isDirectory: true) }
    func rm(_ path: DiskPath, recursive: Bool, force: Bool) throws {}
    func rmdir(_ path: DiskPath) throws {}
    func getFlags(_ path: DiskPath) throws -> UInt32 { 0 }
    func setFlags(_ path: DiskPath, _ flags: UInt32) throws {}
    // Items keep no mode, dates or ACLs here, every folder can be written to, and there is no Trash.
    func chmod(_ path: DiskPath, _ mode: UInt32) throws {}
    func utimes(_ path: DiskPath, _ atimeMs: Double, _ mtimeMs: Double) throws {}
    func copyMetadata(_ source: DiskPath, _ destination: DiskPath) throws {}
    func copyMetadataToRunInPlace(_ source: DiskPath, _ destination: DiskPath) throws {}
    func setAcl(_ path: DiskPath, _ acl: String?) throws {}
    func trash(_ path: DiskPath) throws -> DiskPath? {
        throw noTrashHere()
    }
    func canModifyFolder(_ path: DiskPath) throws {}
    func flushToDisk(_ path: DiskPath, wholeDisk: Bool) throws {}

    func copyFile(
        _ source: DiskPath, _ destination: DiskPath, stop: StopSignal?, onProgress: (@Sendable (Int64) -> Void)?
    ) throws {
        let size = try withLock { try lookUp(source).size }
        try create(destination, isDirectory: false, size: size)
    }

    /// A folder copied is built under a hidden name, then given its own.
    func renameExclusive(_ from: DiskPath, _ to: DiskPath) throws {
        try withLock {
            if nodes[to] != nil {
                throw codedError(.errno(EEXIST), "EEXIST: \(to)")
            }
            func moved(_ path: DiskPath) -> DiskPath? {
                guard path == from || path.isInside(from) else { return nil }
                let rest = path.string.utf8.dropFirst(from.string.utf8.count)
                return DiskPath(to.string + String(decoding: rest, as: UTF8.self))
            }
            for (path, node) in nodes {
                if let target = moved(path) {
                    nodes[path] = nil
                    nodes[target] = node
                }
            }
            for (path, names) in children {
                if let target = moved(path) {
                    children[path] = nil
                    children[target] = names
                }
            }
            children[from.parent]?.removeAll { $0 == from.name }
            children[to.parent]?.append(to.name)
        }
    }
}

/// A folder of 150,000 files, built and reviewed through the write service once for the two tests that need it:
/// LargeTreeAnalysisTests' review and the paste here.
enum LargeFolder {
    static let fileCount = 150_000

    /// Padded, so the files come in the order they were made.
    static func fileName(_ index: Int) -> String {
        let digits = String(index)
        return "file-" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits + ".txt"
    }

    struct Reviewed: Sendable {
        let fileSystem: LargeFolderFileSystem
        /// The review of copying "/source/project" into "/target"; nil when it failed, with why.
        let report: CopyPasteAnalysisReport?
        let error: String?
        /// How many times the review looked at a file, at most.
        let mostReadsOfAFile: Int
    }

    static let reviewed = Task<Reviewed, any Error> {
        let fileSystem = LargeFolderFileSystem(fileCount: fileCount, fileName: fileName)
        let service = WriteService(.init(fileSystem: fileSystem))
        var report: CopyPasteAnalysisReport?
        var error: String?
        do {
            report = try await service.analyze(
                CopyPasteAnalysisRequest(
                    mode: .copy, sourcePaths: ["/source/project"], destinationDirectoryPath: "/target"),
                signal: StopSignal())
        } catch let failure {
            error = errorMessage(failure)
        }
        return Reviewed(
            fileSystem: fileSystem, report: report, error: error,
            mostReadsOfAFile: fileSystem.mostReads(under: "/source/project/files"))
    }
}

/// Copying a folder of 150,000 files.
struct LargeTreeExecutionTests {
    private static let fileCount = LargeFolder.fileCount
    private static func fileName(_ index: Int) -> String { LargeFolder.fileName(index) }

    // The folder is reviewed through the write service, as LargeTreeAnalysisTests' review is, and pasted on the
    // disk it was reviewed on. Only a release runs it.
    @Test(.enabled(if: ReleaseTests.enabled)) func analyzesAndCopiesEveryItem() async throws {
        let reviewed = try await LargeFolder.reviewed.value
        let fileSystem = reviewed.fileSystem
        let report = try #require(reviewed.report, Comment(rawValue: reviewed.error ?? ""))
        #expect(report.summary.totalNodeCount == Self.fileCount + 2)
        let resolvedNodes = try resolveAnalysisWithPolicy(report: report, policy: addMissing, fileSystem: fileSystem)
        let events = await execute(fileSystem, (report, resolvedNodes), operationId: "copy-large")

        let result = events.last?.result
        #expect(result?.status == .completed)
        #expect(result?.items.count == Self.fileCount + 1)
        #expect(result?.items.first?.destinationPath == "/target/project")
        #expect(result?.items.last?.destinationPath == "/target/project/files/\(Self.fileName(Self.fileCount - 1))")
        #expect(try fileSystem.readdir("/target/project/files").count == Self.fileCount)
    }
}
