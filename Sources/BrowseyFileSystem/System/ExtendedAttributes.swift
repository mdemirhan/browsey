// The names of an item's extended attributes, listed in one call: telling from it that an item has no tags, or no date
// last opened, costs about a third of asking for either (listxattr about 3.5 µs, getxattr 12 to 15 µs, warm, on an
// M-series Mac), and the list is read once for all of them.
import BrowseyFoundation
import Darwin

enum ExtendedAttributes {
    /// The names of the item's attributes (a link itself is listed as it is followed, as `FinderTags` reads); nil when
    /// they can't be listed at once, as when the list is long, which leaves each attribute to be asked for.
    static func names(_ path: DiskPath) -> Set<String>? {
        withUnsafeTemporaryAllocation(byteCount: 1024, alignment: 1) { buffer in
            let length = listxattr(path.string, buffer.baseAddress, buffer.count, 0)
            if length < 0 { return errno == ENOTSUP ? [] : nil }
            let names = UnsafeRawBufferPointer(rebasing: buffer[..<length])
            return Set(names.split(separator: 0).map { String(decoding: $0, as: UTF8.self) })
        }
    }

    /// Whether the item's attributes include `attribute` (its UTF-8 bytes), scanned in place without allocating names:
    /// false when the list was read and doesn't name it (or the disk doesn't support extended attributes), true when
    /// named, nil when the list couldn't be read at once (too long or an error) so the caller should ask directly.
    static func contains(_ attribute: [UInt8], in path: DiskPath) -> Bool? {
        withUnsafeTemporaryAllocation(byteCount: 1024, alignment: 1) { buffer in
            let length = listxattr(path.string, buffer.baseAddress, buffer.count, 0)
            if length < 0 { return errno == ENOTSUP ? false : nil }
            guard length > 0 else { return false }
            let bytes = UnsafeRawBufferPointer(rebasing: buffer[..<length])
            let targetCount = attribute.count
            var start = 0
            while start < length {
                var end = start
                while end < length && bytes[end] != 0 { end += 1 }
                if end - start == targetCount {
                    var matched = true
                    for offset in 0..<targetCount where bytes[start + offset] != attribute[offset] {
                        matched = false
                        break
                    }
                    if matched { return true }
                }
                start = end + 1
            }
            return false
        }
    }
}
