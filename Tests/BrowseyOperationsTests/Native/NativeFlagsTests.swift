import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

private typealias Files = NativeTestFiles

struct NativeFlagsTests {
    private let immutable = UInt32(UF_IMMUTABLE)

    private func withFile(_ body: (TemporaryDirectory, String) throws -> Void) throws {
        try withTemporaryDirectory(prefix: "native-fs-flags") { root in
            let path = root.appending("a.txt").path
            try Files.write(path, "content")
            defer { try? NativeFS.setFlags(DiskPath(path), 0) }
            try body(root, path)
        }
    }

    @Test func locksAndUnlocksAnItemTheWayFindersLockedCheckboxDoes() throws {
        try withFile { root, path in
            #expect(try NativeFS.getFlags(DiskPath(path)) == 0)
            try NativeFS.setFlags(DiskPath(path), immutable)
            #expect(try NativeFS.getFlags(DiskPath(path)) == immutable)
            #expect(rename(path, root.appending("b.txt").path) != 0)
            try NativeFS.setFlags(DiskPath(path), 0)
            #expect(try NativeFS.getFlags(DiskPath(path)) == 0)
        }
    }

    @Test func readsASymlinksOwnFlagsNotItsTargets() throws {
        try withFile { root, path in
            try FileManager.default.createSymbolicLink(atPath: root.appending("link").path, withDestinationPath: path)
            try NativeFS.setFlags(DiskPath(path), immutable)
            #expect(try NativeFS.getFlags(DiskPath(root.appending("link").path)) == 0)
        }
    }

    // Each attribute is found after the one before it by its own bytes in the list the disk gives: names of letters
    // of several bytes, and of different lengths, all come back with their values.
    @Test func readsEveryExtendedAttributeWhateverItsNamesLetters() throws {
        try withFile { _, path in
            let written: [String: Data] = [
                "com.example.é": Data("accent".utf8), "com.example.日本語": Data("cjk".utf8),
                "com.example.a": Data("a".utf8), "com.example.🙂x": Data([0, 1, 2]),
            ]
            for (name, value) in written {
                try NativeFS.setExtendedAttribute(DiskPath(path), name, value)
            }
            let read = try NativeFS.extendedAttributes(DiskPath(path))
            #expect(read.filter { $0.key.hasPrefix("com.example.") } == written)
        }
    }

    @Test func namesTheErrnoForAMissingItem() throws {
        try withFile { root, _ in
            let missing = root.appending("missing").path
            let read = #expect(throws: NativeError.self) { try NativeFS.getFlags(DiskPath(missing)) }
            #expect(read?.code == .errno(ENOENT))
            let set = #expect(throws: NativeError.self) { try NativeFS.setFlags(DiskPath(missing), 0) }
            #expect(set?.code == .errno(ENOENT))
        }
    }
}

struct NativeAclTests {
    // The entry a copy of ~/Documents carries, which keeps the Trash from taking it.
    @Test func readsTakesOffAndPutsBackAnItemsAccessControlList() throws {
        try withTemporaryDirectory(prefix: "native-fs-acl") { root in
            let path = root.appending("a.txt").path
            try Files.write(path, "a")
            #expect(try NativeFS.getAcl(DiskPath(path)) == nil)

            let chmod = Process()
            chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
            chmod.arguments = ["+a", "everyone deny delete", path]
            try chmod.run()
            chmod.waitUntilExit()
            #expect(chmod.terminationStatus == 0)

            let text = try #require(try NativeFS.getAcl(DiskPath(path)))
            #expect(text.contains("everyone") && text.contains("deny") && text.contains("delete"))
            try NativeFS.setAcl(DiskPath(path), nil)
            #expect(try NativeFS.getAcl(DiskPath(path)) == nil)
            try NativeFS.setAcl(DiskPath(path), text)
            #expect(try NativeFS.getAcl(DiskPath(path)) == text)
            try NativeFS.setAcl(DiskPath(path), nil)
        }
    }

    @Test func tellsAMissingItemFromOneWithoutAnAcl() throws {
        try withTemporaryDirectory(prefix: "native-fs-acl") { root in
            let missing = root.appending("missing").path
            let read = #expect(throws: NativeError.self) { try NativeFS.getAcl(DiskPath(missing)) }
            #expect(read?.code == .errno(ENOENT))
            let set = #expect(throws: NativeError.self) { try NativeFS.setAcl(DiskPath(missing), nil) }
            #expect(set?.code == .errno(ENOENT))
            #expect(throws: NativeError.self) { try NativeFS.setAcl(DiskPath(root.path), "not an acl") }
        }
    }
}
