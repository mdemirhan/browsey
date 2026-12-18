import Foundation

/// A whole path as the disk spells it: equal to another, hashed and ordered by its UTF-8 bytes. It changes nothing in
/// the text: no slash is taken out and no accent respelled. Swift's `==`, `hasPrefix` and hashing on `String` take the
/// composed and decomposed spellings of a name (NFC, NFD) as one, and a disk can keep both as two items, so two paths
/// taken as one act on the wrong file. The rule since 2026-12-18, in place of paths held as `String` and compared byte
/// for byte by hand (how to follow it: `docs/process/paths.md`):
///
/// - Every path the app stores, passes, keys by or compares is a `DiskPath`. A name is a `String`, or a
///   `NameKeys.Exact` where it is a key or compared; a path below a folder (`relativeParentPath`) is a `String`. What
///   else stays text is typed or shown text, a leaf at a system call, or one of the app's own files.
/// - A `DiskPath` is made where a path is born: a listing, `realpath`, `nameOnDisk`, the search walk, the mount table,
///   the decoding of saved state and of the journal, another `DiskPath` (`appending`, `parent`), and a literal for a
///   place the system names ("/", "/Volumes"). It gives up its `string` only at a leaf: a C or POSIX call, text shown
///   or logged, a hand-written encoder, and `NodePath`'s own functions.
/// - A path from anywhere else (typed, picked in a panel, dropped, given at launch or by another app, saved by an
///   earlier version) is respelled as its disk has it once, where it enters (`asOnDisk()`, `itemAsOnDisk()`), and
///   never matched loosely where it is looked up.
/// - A path becomes a `URL`, and a `URL` a path, only at the boundary: `url(isDirectory:)`, which keeps the bytes, and
///   `init?(urlSpelling:)`, the one place a URL's `path` is read (`DiskPath+URL.swift`); `asOnDisk()`,
///   `itemAsOnDisk()`, `namedAsOnDisk()`, `fileURL()` and `home`, which ask the disk
///   (`BrowseyFileSystem/System/DiskPath+Disk.swift`). `URL(fileURLWithPath:)`, `URL(filePath:)`,
///   `standardizedFileURL` and `resolvingSymlinksInPath()` decompose an accent whatever the disk stores, and
///   FileManager's `createDirectory(atPath:)`, `createFile(atPath:)` and `write(toFile:)` make a composed name
///   decomposed: they are for the app's own files only.
/// - Loose on purpose, each saying why where it stands: how a disk folds case and accents when it decides whether a
///   name is taken (`NameKeys`' `placeKey`, `looseKey`, `nameKey`, `destinationPathKey`, `exactDestinationKey`,
///   `namesMatchIgnoringCase`; `UndoPlan.placeKey` and `isInside`), a pasted item found under another spelling of its
///   path (`CopyPasteFingerprint`'s path keys), the mount a told or kept path is on, however its accents are encoded
///   (`NameKeys.pathsMatchIgnoringEncoding`, for `Volume.isMounted(at:)`, `ExplorerWindows.mountedSpelling` and the
///   tree's kept root in `SidebarModel`), the mount that holds a path, ignoring case (`MountTable.mount(holding:in:)`,
///   for `makeDiskHasTrash` and `PreviewDiskCache`), whether a path is in a Trash folder (`Paths`), a changed name
///   against a watched folder's own (`FolderWatches`), and an app's key (`OpenWithMenu`, `OpenWithCatalog`).
///
/// `scripts/ci.sh` fails on what can be read of a break in the sources' text (`scripts/lib/path-conventions.sh`).
///
/// On a disk that respells a name (HFS+), what a write made is found by the name the disk gave it. On FAT and exFAT,
/// reading a folder gives every name decomposed while every call about one item takes the spelling it was made or
/// first looked up by, the only one `rename` (FAT) and `unlink` (exFAT) accept, so whatever reads a folder there asks
/// the disk for each accented name (`browsey_held_name`; `AccentSpellingSourcesTests` and `HeldNamesTests` hold the
/// measured facts).
public struct DiskPath: Hashable, Comparable, Sendable {
    /// The path's text, held as contiguous UTF-8: what a C call and the screen are given.
    public let string: String

    @inlinable
    public init(_ string: String) {
        self.string = ExactBytes.contiguous(string)
    }

    @inlinable
    public static func == (left: DiskPath, right: DiskPath) -> Bool {
        ExactBytes.equal(left.string, right.string)
    }

    @inlinable
    public func hash(into hasher: inout Hasher) {
        ExactBytes.hash(string, into: &hasher)
    }

    /// Byte order, which is the order of the Unicode scalars: a composed "é" comes after "e" with its accent apart.
    @inlinable
    public static func < (left: DiskPath, right: DiskPath) -> Bool {
        ExactBytes.precedes(left.string, right.string)
    }
}

extension DiskPath: Codable {
    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

extension DiskPath: ExpressibleByStringLiteral, ExpressibleByStringInterpolation {
    // Disfavored so that `paths.map(DiskPath.init)` means `init(_:)`: both take a `String`.
    @_disfavoredOverload
    public init(stringLiteral value: String) {
        self.init(value)
    }
}

extension DiskPath: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { string }

    /// The text as Swift writes it, then, when it holds anything beyond ASCII, each such scalar by its number: a
    /// name composed and the same name decomposed print alike as text, and a failed test must tell them apart.
    public var debugDescription: String {
        guard !string.utf8.allSatisfy({ $0 < 0x80 }) else { return string.debugDescription }
        var scalars = ""
        for scalar in string.unicodeScalars {
            if scalar.isASCII {
                scalars.unicodeScalars.append(scalar)
            } else {
                scalars += "\\u{" + String(scalar.value, radix: 16, uppercase: true) + "}"
            }
        }
        return string.debugDescription + " (" + scalars + ")"
    }
}

// MARK: Parts

/// A path's parts, by `NodePath`'s rules; the bytes of every part are kept. They are found by bytes, with no scalar
/// arrays, as a paste of 100,000 items asks for them at each: `name` and `parent` for a path with no slash at the end
/// (and `parent` for an absolute one), cut at its last slash, which gives `NodePath`'s answer; `appending` for a plain
/// folder and name (absolute, no empty, "." or ".." part). Any other path goes through `NodePath`.
extension DiskPath {
    /// The last part: the item's name. "" for "/".
    public var name: String {
        var text = string
        return text.withUTF8 { bytes in
            guard let last = bytes.last, last != Self.slash else { return NodePath.basename(string) }
            let slash = Self.lastSlash(bytes)
            return slash < 0 ? string : Self.text(bytes, from: slash + 1, to: bytes.count)
        }
    }

    /// The folder the path is in. "/" for "/" and for what is at the top of the disk; "." for a name alone.
    public var parent: DiskPath {
        var text = string
        return text.withUTF8 { bytes in
            guard bytes.first == Self.slash, let last = bytes.last, last != Self.slash else {
                return DiskPath(NodePath.dirname(string))
            }
            switch Self.lastSlash(bytes) {
            case 0: return Self.root
            // "//a" is "//"'s, by NodePath's rule for a leading double slash.
            case 1: return DiskPath(NodePath.dirname(string))
            case let slash: return DiskPath(Self.text(bytes, from: 0, to: slash))
            }
        }
    }

    /// The path of `name` in this folder, joined as `NodePath.join` joins: "." and ".." parts and doubled slashes are
    /// taken out of both.
    public func appending(_ name: String) -> DiskPath {
        guard Self.isPlainName(name), isPlainFolder else { return DiskPath(NodePath.join(string, name)) }
        return DiskPath(isRoot ? "/" + name : string + "/" + name)
    }

    /// The name's extension: its last "." and what follows, "" when there is none or the name starts with it
    /// (`NodePath.extname`).
    public var ext: String { NodePath.extname(string) }

    /// The path with its "." and ".." parts and doubled slashes taken out, as `NodePath.resolve` takes them: for a path
    /// a caller named, before it is compared with one the disk gave.
    public var resolved: DiskPath { DiskPath(NodePath.resolve(string)) }

    /// Whether the path starts at the top of the disk: its first byte is "/", whatever follows it (a name may start
    /// with an accent alone, which text would read as one character with the slash).
    public var isAbsolute: Bool { string.utf8.first == Self.slash }

    /// Whether the path is "/", byte for byte: "//" and "" are not.
    public var isRoot: Bool { string.utf8.count == 1 && string.utf8.first == Self.slash }

    /// Whether the path still contains any "." or ".." component.
    public var hasDotSegments: Bool {
        string.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: true).contains {
            $0.elementsEqual(".".utf8) || $0.elementsEqual("..".utf8)
        }
    }

    /// Whether the path is somewhere inside `folder`, part by part: "/a/b" is inside "/a" and "/ab" is not. Every
    /// other absolute path is inside "/"; nothing is inside itself or inside "". The folder is spelled as a listing
    /// spells it, with no slash at its end: "/a/b" is not inside "/a/".
    public func isInside(_ folder: DiskPath) -> Bool {
        var path = string
        var folder = folder.string
        return path.withUTF8 { path in
            folder.withUTF8 { folder in
                let slash = UInt8(ascii: "/")
                guard path.count > folder.count, !folder.isEmpty, path.starts(with: folder) else { return false }
                return path[folder.count] == slash || (folder.count == 1 && folder[0] == slash)
            }
        }
    }

    public func isAtOrInside(_ folder: DiskPath) -> Bool {
        self == folder || isInside(folder)
    }

    private static let slash = UInt8(ascii: "/")
    private static let dot = UInt8(ascii: ".")
    private static let root = DiskPath("/")

    // The loops below index the bytes rather than call the generic collection methods, which a debug build, the
    // tests' with their speed guard, leaves unspecialised and slow.

    /// Where the last slash is; -1 for none.
    private static func lastSlash(_ bytes: UnsafeBufferPointer<UInt8>) -> Int {
        var index = bytes.count - 1
        while index >= 0, bytes[index] != slash { index -= 1 }
        return index
    }

    /// The bytes from `start` up to `end` as text: whole UTF-8, as they are cut at a slash.
    private static func text(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int) -> String {
        String(unsafeUninitializedCapacity: end - start) { buffer in
            guard end > start, let to = buffer.baseAddress, let from = bytes.baseAddress else { return 0 }
            to.initialize(from: from + start, count: end - start)
            return end - start
        }
    }

    /// Whether the `count` bytes at `start` are "." or "..".
    private static func isDots(_ bytes: UnsafeBufferPointer<UInt8>, at start: Int, count: Int) -> Bool {
        bytes[start] == dot && (count == 1 || (count == 2 && bytes[start + 1] == dot))
    }

    /// Whether the path is one `NodePath.join` leaves as it is: absolute, with no empty, "." or ".." part, and no
    /// slash at the end but for "/" itself.
    private var isPlainFolder: Bool {
        var text = string
        return text.withUTF8 { bytes in
            let count = bytes.count
            guard count > 0, bytes[0] == Self.slash else { return false }
            var partStart = 1
            var index = 1
            while index <= count {
                if index == count || bytes[index] == Self.slash {
                    let length = index - partStart
                    if length == 0 && count > 1 { return false }
                    if length > 0 && Self.isDots(bytes, at: partStart, count: length) { return false }
                    partStart = index + 1
                }
                index += 1
            }
            return true
        }
    }

    /// Whether `name` is one part that `NodePath.join` keeps as it is: not empty, no slash, not "." or "..".
    private static func isPlainName(_ name: String) -> Bool {
        var name = name
        return name.withUTF8 { bytes in
            let count = bytes.count
            guard count > 0, !isDots(bytes, at: 0, count: count) else { return false }
            var index = 0
            while index < count {
                if bytes[index] == slash { return false }
                index += 1
            }
            return true
        }
    }
}

// MARK: Exact bytes

/// A string's exact UTF-8, compared and hashed: the one place the two spellings of a name are told apart, for a
/// path (`DiskPath`) and for a name or another text that isn't a path (`NameKeys.Exact`).
@usableFromInline
enum ExactBytes {
    /// The string held as contiguous UTF-8, so its bytes are read with no copy each time: a string that came through
    /// Foundation (`JSONSerialization`, a `URL`) holds UTF-16.
    @inlinable
    static func contiguous(_ text: String) -> String {
        var text = text
        text.makeContiguousUTF8()
        return text
    }

    @inlinable
    static func equal(_ left: String, _ right: String) -> Bool {
        var left = left
        var right = right
        return left.withUTF8 { left in
            right.withUTF8 { right in
                left.count == right.count
                    && (left.isEmpty || memcmp(left.baseAddress, right.baseAddress, left.count) == 0)
            }
        }
    }

    /// Whether `left` comes before `right` byte by byte, a text before any longer one that starts with it.
    @inlinable
    static func precedes(_ left: String, _ right: String) -> Bool {
        var left = left
        var right = right
        return left.withUTF8 { left in
            right.withUTF8 { right in
                let shared = min(left.count, right.count)
                let order = shared == 0 ? 0 : memcmp(left.baseAddress, right.baseAddress, shared)
                return order < 0 || (order == 0 && left.count < right.count)
            }
        }
    }

    /// The bytes, then a byte no UTF-8 holds, so two texts hashed one after the other don't run together.
    @inlinable
    static func hash(_ text: String, into hasher: inout Hasher) {
        var text = text
        text.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        hasher.combine(0xFF as UInt8)
    }
}
