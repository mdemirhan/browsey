import BrowseyFoundation
import BrowseyTestSupport
import CoreServices
import Foundation
import Testing

@testable import BrowseyFileSystem

@Suite struct FSEventsFilterTests {
    private func match(_ eventPath: String, root: String) -> FSEventsFolderWatcher.EventMatch {
        let diskRoot = DiskPath(root)
        let rootBytes = FSEventsFolderWatcher.normalizedRootBytes(diskRoot.string)
        return eventPath.withCString { cPath in
            FSEventsFolderWatcher.matchEventPath(cPath, rootBytes: rootBytes, rootName: diskRoot.name)
        }
    }

    private func matchRaw(_ rawBytes: [UInt8], root: String) -> FSEventsFolderWatcher.EventMatch {
        let diskRoot = DiskPath(root)
        let rootBytes = FSEventsFolderWatcher.normalizedRootBytes(diskRoot.string)
        var nulTerminated = rawBytes
        nulTerminated.append(0)
        return nulTerminated.withUnsafeBufferPointer { buf in
            buf.baseAddress!.withMemoryRebound(to: CChar.self, capacity: nulTerminated.count) { cPath in
                FSEventsFolderWatcher.matchEventPath(cPath, rootBytes: rootBytes, rootName: diskRoot.name)
            }
        }
    }

    @Test func classifiesRootDirectChildrenNestedAndSiblingPrefixCollisions() {
        let root = "/private/tmp/project"

        #expect(match("/private/tmp/project", root: root) == .name("project"))
        #expect(match("/private/tmp/project/", root: root) == .name("project"))
        #expect(match("/private/tmp/project//", root: root) == .name("project"))

        #expect(match("/private/tmp/project/file.txt", root: root) == .name("file.txt"))
        #expect(match("/private/tmp/project/sub/", root: root) == .name("sub"))
        #expect(match("/private/tmp/project/sub//", root: root) == .name("sub"))

        // Nested paths and double slashes after root are ignored.
        #expect(match("/private/tmp/project/sub/deep.txt", root: root) == .ignore)
        #expect(match("/private/tmp/project/a/b/c", root: root) == .ignore)
        #expect(match("/private/tmp/project//file.txt", root: root) == .ignore)

        // Sibling prefixes and shorter strings (never read past NUL) are ignored.
        #expect(match("/private/tmp/project2", root: root) == .ignore)
        #expect(match("/private/tmp/project2/file.txt", root: root) == .ignore)
        #expect(match("/private/tmp/projec", root: root) == .ignore)
        #expect(match("/", root: root) == .ignore)
        #expect(match("", root: root) == .ignore)
    }

    @Test func classifiesFilesystemRootSeparatelyFromChildrenAndNestedPaths() {
        #expect(match("/", root: "/") == .name(""))
        #expect(match("//", root: "/") == .name(""))
        #expect(match("/Applications", root: "/") == .name("Applications"))
        #expect(match("/Applications/", root: "/") == .name("Applications"))
        #expect(match("/Applications/Safari.app", root: "/") == .ignore)
        #expect(match("//Applications", root: "/") == .ignore)
        #expect(match("Applications", root: "/") == .ignore)
        #expect(match("", root: "/") == .ignore)
    }

    @Test func preservesExactUTF8BytesForAccentedRootAndChildren() {
        let composedRoot = "/x/caf\u{E9}"
        let decomposedRoot = "/x/cafe\u{301}"
        let composedFile = "\u{E9}t\u{E9}.txt"
        let decomposedFile = "e\u{301}te\u{301}.txt"

        // Composed root accepts composed root and preserves exact child spelling bytes.
        if case .name(let name) = match(composedRoot + "/" + composedFile, root: composedRoot) {
            #expect(Array(name.utf8) == Array(composedFile.utf8))
        } else {
            Issue.record("expected composed child match")
        }
        if case .name(let name) = match(composedRoot + "/" + decomposedFile, root: composedRoot) {
            #expect(Array(name.utf8) == Array(decomposedFile.utf8))
        } else {
            Issue.record("expected decomposed child match under composed root")
        }

        // Decomposed spelling of the root folder is NOT matched by the composed root, and vice versa.
        #expect(match(decomposedRoot, root: composedRoot) == .ignore)
        #expect(match(decomposedRoot + "/a.txt", root: composedRoot) == .ignore)
        #expect(match(composedRoot, root: decomposedRoot) == .ignore)
        #expect(match(composedRoot + "/a.txt", root: decomposedRoot) == .ignore)
        #expect(match(decomposedRoot + "/a.txt", root: decomposedRoot) == .name("a.txt"))
    }

    @Test func preservesLeadingUTF8BOMInDirectChildNames() {
        let root = "/private/tmp/project"
        let bomName: [UInt8] = [0xEF, 0xBB, 0xBF, UInt8(ascii: "a"), UInt8(ascii: "."), UInt8(ascii: "t")]
        let rawEvent = Array((root + "/").utf8) + bomName
        if case .name(let decoded) = matchRaw(rawEvent, root: root) {
            #expect(Array(decoded.utf8) == bomName)
        } else {
            Issue.record("expected BOM-prefixed direct child to preserve exact bytes")
        }
    }

    @Test func invalidUTF8DirectChildFallsBackToRescanWhileInvalidNestedIsIgnored() {
        let root = "/private/tmp/project"
        let invalidDirect = Array((root + "/").utf8) + [0xFF, 0xFE, UInt8(ascii: "a")]
        let invalidNested = Array((root + "/sub/").utf8) + [0xFF, 0xFE]

        #expect(matchRaw(invalidDirect, root: root) == .rescan)
        #expect(matchRaw(invalidNested, root: root) == .ignore)
    }

    @Test func resolvesOnDiskRootOnlyOnComponentPrefixBoundary() {
        #expect(
            FSEventsFolderWatcher.resolvedRoot(
                path: "/Volumes/Disk/.Trashes/501", onDisk: "/Volumes/Disk", resolvedDisk: "/Volumes/RealDisk")
                == "/Volumes/RealDisk/.Trashes/501")
        #expect(
            FSEventsFolderWatcher.resolvedRoot(
                path: "/Volumes/Disk", onDisk: "/Volumes/Disk", resolvedDisk: "/Volumes/RealDisk")
                == "/Volumes/RealDisk")
        // Sibling prefix must not be rewritten.
        #expect(
            FSEventsFolderWatcher.resolvedRoot(
                path: "/Volumes/Disk2/.Trashes/501", onDisk: "/Volumes/Disk", resolvedDisk: "/Volumes/RealDisk")
                == "/Volumes/Disk2/.Trashes/501")
        #expect(
            FSEventsFolderWatcher.resolvedRoot(
                path: "/Users/demo/.Trash", onDisk: "/", resolvedDisk: "/") == "/Users/demo/.Trash")
    }

    @Test func classifyBatchHandlesMixedEventsLossFlagsAndRootChanged() {
        let root = "/private/tmp/project"
        let rootBytes = FSEventsFolderWatcher.normalizedRootBytes(root)
        let rootName = DiskPath(root).name

        func runBatch(_ items: [([UInt8], FSEventStreamEventFlags)]) -> (names: [String?], failed: Bool) {
            var buffers: [UnsafeMutablePointer<CChar>] = []
            buffers.reserveCapacity(items.count)
            defer { for buf in buffers { buf.deallocate() } }
            for (bytes, _) in items {
                let ptr = UnsafeMutablePointer<CChar>.allocate(capacity: bytes.count + 1)
                for (i, b) in bytes.enumerated() { ptr[i] = CChar(bitPattern: b) }
                ptr[bytes.count] = 0
                buffers.append(ptr)
            }
            let constPtrs = buffers.map { UnsafePointer($0) }
            let flags = items.map(\.1)
            return constPtrs.withUnsafeBufferPointer { pathBuf in
                flags.withUnsafeBufferPointer { flagBuf in
                    FSEventsFolderWatcher.classifyBatch(
                        count: items.count, rawPaths: pathBuf.baseAddress!, eventFlags: flagBuf.baseAddress!,
                        rootBytes: rootBytes, rootName: rootName)
                }
            }
        }

        // 1. All-nested batch produces nothing (no main-actor delivery scheduled).
        let ignored = runBatch([
            (Array("/private/tmp/project/build/a.o".utf8), 0),
            (Array("/private/tmp/project/build/b.o".utf8), 0),
        ])
        #expect(ignored.names.isEmpty && !ignored.failed)

        // 2. Mixed batch keeps direct child + root, ignores nested, records rescan on loss flags even for nested path,
        //    and sets failed on RootChanged while preserving accepted names.
        let invalidDirect = Array((root + "/").utf8) + [0xFF]
        let mixed = runBatch([
            (Array("/private/tmp/project/build/ignored.o".utf8), 0),
            (Array("/private/tmp/project/direct.txt".utf8), 0),
            (
                Array("/private/tmp/project/deep/dropped.o".utf8),
                FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)
            ),
            (invalidDirect, 0),
            (Array("/private/tmp/project".utf8), FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged)),
            (Array("/private/tmp/project/after.txt".utf8), 0),
        ])
        // A change whose name isn't known stands for every change of the batch: one is told, and nothing else.
        #expect(mixed.failed)
        #expect(mixed.names == [nil])

        // 3. Each name once, in the order it first came: a file written in pieces is many events of one name.
        let repeated = runBatch([
            (Array("/private/tmp/project/a.txt".utf8), 0),
            (Array("/private/tmp/project/a.txt".utf8), 0),
            (Array("/private/tmp/project/b.txt".utf8), 0),
            (Array("/private/tmp/project/a.txt".utf8), 0),
        ])
        #expect(repeated.names == ["a.txt", "b.txt"] && !repeated.failed)

        // 4. Two names alike but for their accents' encoding are two files, each told as the disk spells it.
        let composed = Array("/private/tmp/project/caf\u{E9}.txt".utf8)
        let decomposed = Array("/private/tmp/project/cafe\u{301}.txt".utf8)
        let twins = runBatch([(composed, 0), (decomposed, 0), (composed, 0)])
        #expect(
            twins.names.map { $0.map { Array($0.utf8) } } == [
                Array("caf\u{E9}.txt".utf8), Array("cafe\u{301}.txt".utf8),
            ])
    }

    @MainActor
    @Test func symlinkedWatchRootReportsDisplayedRootNameAndDirectChildren() async throws {
        // Unit check: resolved path differs in basename from displayed symlink name.
        let resolvedBytes = FSEventsFolderWatcher.normalizedRootBytes("/private/tmp/real-target")
        let rootResult = "/private/tmp/real-target".withCString { cPath in
            FSEventsFolderWatcher.matchEventPath(cPath, rootBytes: resolvedBytes, rootName: "display-link")
        }
        #expect(rootResult == .name("display-link"))

        // Live FSEvents check through a symlink whose basename differs from its target.
        try await withTemporaryDirectory { directory in
            let target = directory.path + "/real-target"
            let link = directory.path + "/display-link"
            try FileManager.default.createDirectory(atPath: target, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: target)

            @MainActor final class Collector {
                var changes: [FolderChange] = []
            }
            let collector = Collector()
            let watches = FolderWatches(.app(cache: ResponseCache()) { _, change in collector.changes.append(change) })
            watches.watch(windowID: 1, path: DiskPath(link))
            defer { watches.stopAll() }

            let deadline = ContinuousClock.now + .seconds(8)
            var attempt = 0
            var sawChild = false
            while !sawChild && ContinuousClock.now < deadline {
                try "v\(attempt)".write(toFile: target + "/child.txt", atomically: false, encoding: .utf8)
                attempt += 1
                try await Task.sleep(for: .milliseconds(250))
                sawChild = collector.changes.contains {
                    $0.changedPaths?.contains(DiskPath(link + "/child.txt")) == true
                }
            }
            #expect(sawChild)
        }
    }
}
