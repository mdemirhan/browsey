import BrowseyFoundation
import Darwin
import Foundation

extension NativeFS {
    /// The item's BSD flags, `lstat` `st_flags` (a symlink is not followed). `UF_IMMUTABLE` is Finder's "Locked".
    public static func getFlags(_ path: DiskPath) throws -> UInt32 {
        var info = stat()
        if lstat(path.string, &info) != 0 {
            throw NativeError.errno(errno, syscall: "lstat", path: path)
        }
        return info.st_flags
    }

    /// Sets the item's BSD flags with `lchflags(2)` (a symlink is not followed). Only the owner can change the
    /// user flags (UF_*); the system flags (SF_*) need root.
    public static func setFlags(_ path: DiskPath, _ flags: UInt32) throws {
        if lchflags(path.string, flags) != 0 {
            throw NativeError.errno(errno, syscall: "lchflags", path: path)
        }
    }

    /// The item's access control list as text (`acl_to_text`), nil when it has none. A symlink's own ACL is read,
    /// never its target's.
    public static func getAcl(_ path: DiskPath) throws -> String? {
        guard let acl = acl_get_link_np(path.string, ACL_TYPE_EXTENDED) else {
            // ENOENT from acl_get_link_np also means an item with no ACL: told apart by looking for the item.
            let errnum = errno
            if errnum != ENOENT {
                throw NativeError.errno(errnum, syscall: "acl_get_link_np", path: path)
            }
            var item = stat()
            if lstat(path.string, &item) != 0 {
                throw NativeError.errno(errno, syscall: "lstat", path: path)
            }
            return nil
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        guard let text = acl_to_text(acl, nil) else {
            throw NativeError.errno(errno, syscall: "acl_to_text", path: path)
        }
        defer { acl_free(text) }
        return String(cString: text)
    }

    /// The item's extended attributes by name (its tags, Finder's information), a symlink's own.
    public static func extendedAttributes(_ path: DiskPath) throws -> [String: Data] {
        let options = XATTR_NOFOLLOW
        let size = listxattr(path.string, nil, 0, options)
        if size < 0 {
            throw NativeError.errno(errno, syscall: "listxattr", path: path)
        }
        guard size > 0 else { return [:] }
        // One byte more than listed, never written: the last name always ends in a NUL, as each name is read up to one
        // (`String(cString:)`, `getxattr`), even if the disk's list came back without it.
        var names = [CChar](repeating: 0, count: size + 1)
        let listed = listxattr(path.string, &names, size, options)
        if listed < 0 {
            throw NativeError.errno(errno, syscall: "listxattr", path: path)
        }
        var attributes: [String: Data] = [:]
        try names.withUnsafeBufferPointer { list in
            guard let base = list.baseAddress else { return }
            var start = 0
            while start < listed {
                // The name's own bytes, as the disk listed them: they are what it is asked for by, and what the next
                // one is found after, even where they aren't UTF-8 (an AppleDouble file written elsewhere).
                let raw = base + start
                start += strnlen(raw, listed - start) + 1
                let name = String(cString: raw)
                let length = getxattr(path.string, raw, nil, 0, 0, options)
                if length < 0 {
                    // Taken off since it was listed.
                    if errno == ENOATTR { continue }
                    throw NativeError.errno(errno, syscall: "getxattr", path: path)
                }
                var value = Data(count: length)
                let read = value.withUnsafeMutableBytes {
                    getxattr(path.string, raw, $0.baseAddress, length, 0, options)
                }
                if read < 0 {
                    if errno == ENOATTR { continue }
                    throw NativeError.errno(errno, syscall: "getxattr", path: path)
                }
                attributes[name] = value.prefix(read)
            }
        }
        return attributes
    }

    /// Sets the item's extended attribute `name` to `value`, a symlink's own.
    public static func setExtendedAttribute(_ path: DiskPath, _ name: String, _ value: Data) throws {
        let result = value.withUnsafeBytes {
            setxattr(path.string, name, $0.baseAddress, value.count, 0, XATTR_NOFOLLOW)
        }
        if result != 0 {
            throw NativeError.errno(errno, syscall: "setxattr", path: path)
        }
    }

    /// Gives the item the ACL `text` (text from `getAcl`), or none at all for nil.
    /// A copy of ~/Documents carries its "group:everyone deny delete" entry, which keeps the Trash from taking
    /// it: Undo takes the entry off an item it made, and puts it back once the item is in the Trash.
    public static func setAcl(_ path: DiskPath, _ text: String?) throws {
        let made: acl_t? = if let text { acl_from_text(text) } else { acl_init(0) }
        guard let acl = made else {
            throw NativeError.errno(errno, syscall: text == nil ? "acl_init" : "acl_from_text", path: path)
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        if acl_set_link_np(path.string, ACL_TYPE_EXTENDED, acl) != 0 {
            throw NativeError.errno(errno, syscall: "acl_set_link_np", path: path)
        }
    }
}
