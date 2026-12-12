import Foundation

// Trimmed copies of FolderSizeTypes.swift and DiskPath.swift (only what the two caches use).

public struct FolderSizePartial: OptionSet, Hashable, Sendable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let changed = FolderSizePartial(rawValue: 1)
    public static let noAccess = FolderSizePartial(rawValue: 2)
    public static let readError = FolderSizePartial(rawValue: 4)
}

public struct FolderSizeStats: Equatable, Sendable {
    public var sizeBytes: Int64
    public var diskBytes: Int64
    public var fileCount: Int
    public var folderCount: Int
    public var dev: Int64?
    public var measurement: Int
    public var partial: FolderSizePartial

    public init(
        sizeBytes: Int64, diskBytes: Int64, fileCount: Int, folderCount: Int, dev: Int64?, measurement: Int,
        partial: FolderSizePartial = []
    ) {
        self.sizeBytes = sizeBytes
        self.diskBytes = diskBytes
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.dev = dev
        self.measurement = measurement
        self.partial = partial
    }
}

typealias PathKey = DiskPath

public struct DiskPath: Hashable, Sendable {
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
}

@usableFromInline
enum ExactBytes {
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

    @inlinable
    static func hash(_ text: String, into hasher: inout Hasher) {
        var text = text
        text.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        hasher.combine(0xFF as UInt8)
    }
}
