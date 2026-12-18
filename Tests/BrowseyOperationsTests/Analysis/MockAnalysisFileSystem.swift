// The items in memory (MockIdentityFileSystem), with the hooks the tests replace calls with, and the volume's case
// answer.
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import os

@testable import BrowseyOperations

final class MockAnalysisFileSystem: AnalysisFileSystem, @unchecked Sendable {
    typealias Seed = MockIdentityFileSystem.Seed

    let base: MockIdentityFileSystem
    private let calls = OSAllocatedUnfairLock(initialState: 0)

    var realpathOverrides: [DiskPath: DiskPath] = [:]
    var lstatImpl: ((String) throws -> WriteServiceStats)?
    var readdirImpl: ((String) throws -> [String])?
    var realpathImpl: ((String) throws -> String)?
    /// Replaces the volume's case answer.
    var isCaseSensitiveImpl: ((String) throws -> Bool?)?
    /// false: the file system has no case answer at all, so the review looks for itself.
    var answersCase = true

    /// The macOS default; tests of case-sensitive volumes set this to true.
    var caseSensitive: Bool {
        get { base.caseSensitive }
        set { base.caseSensitive = newValue }
    }

    /// How many times `lstat` was called.
    var lstatCount: Int { calls.withLock { $0 } }

    /// Items made in order; a path given twice keeps its first place and its last seed.
    init(_ seed: [(String, Seed)] = []) {
        var merged: [(String, Seed)] = []
        for (path, node) in seed {
            if let index = merged.firstIndex(where: { $0.0 == path }) {
                merged[index].1 = node
            } else {
                merged.append((path, node))
            }
        }
        base = MockIdentityFileSystem(merged)
    }

    func addFile(_ path: String, size: Int64) {
        base.add(path, .file(size: size))
    }

    func setRealpath(_ path: String, _ realPath: String) {
        realpathOverrides[DiskPath(path)] = DiskPath(realPath)
    }

    func lstat(_ path: DiskPath) throws -> WriteServiceStats {
        calls.withLock { $0 += 1 }
        if let lstatImpl {
            return try lstatImpl(path.string)
        }
        return try base.lstat(path)
    }

    func stat(_ path: DiskPath) throws -> WriteServiceStats { try base.stat(path) }

    func realpath(_ path: DiskPath) throws -> DiskPath {
        if let realpathImpl {
            return try DiskPath(realpathImpl(path.string))
        }
        return try realpathOverrides[path] ?? base.realpath(path)
    }

    func readdir(_ path: DiskPath) throws -> [String] {
        if let readdirImpl {
            return try readdirImpl(path.string)
        }
        return try base.readdir(path)
    }

    func readlink(_ path: DiskPath) throws -> String { try base.readlink(path) }

    func isCaseSensitive(_ path: DiskPath) throws -> Bool? {
        if let isCaseSensitiveImpl {
            return try isCaseSensitiveImpl(path.string)
        }
        return answersCase ? caseSensitive : nil
    }
}

/// An error with a code, as the disk calls throw them.
func codedError(_ code: ErrorCode, _ message: String? = nil) -> NativeError {
    NativeError(message: message ?? code.name, code: code)
}

extension ErrorCode {
    /// The code's name, which an error made with `codedError` and no message has for its message.
    var name: String {
        switch self {
        case .errno(let errnum): Errno.nameOrUnknown(of: errnum)
        case .noTrash: "ENOTRASH"
        }
    }
}

/// Polls `condition` until it holds or `timeout` passes.
func waitFor(timeout: Duration = .seconds(10), _ condition: () throws -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if (try? condition()) == true {
            return true
        }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return (try? condition()) == true
}
