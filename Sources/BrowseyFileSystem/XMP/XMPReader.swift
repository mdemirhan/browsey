// XMP read from a sidecar's bytes or from inside a picture, by ImageIO, as the properties the app's model reads
import BrowseyFoundation
import Foundation
import ImageIO

public enum XMPReader {
    /// The largest sidecar read. Lightroom's with many masks run to a few megabytes; anything past this isn't one.
    static let largestSidecar = 32 << 20

    /// What the sidecar at `path` says; nil where it can't be read, isn't XMP, or is kept in iCloud only (reading it
    /// would download it). Read off the main thread.
    public static func sidecar(at path: DiskPath) -> XMPFields? {
        sidecarMetadata(at: path).map { XMPFields(properties(of: $0)) }
    }

    /// Every property the sidecar at `path` holds, for All Metadata…; nil where `sidecar(at:)` is.
    public static func sidecarProperties(at path: DiskPath) -> [XMPProperty]? {
        sidecarMetadata(at: path).map(properties(of:))
    }

    /// Every property of the picture's own XMP, from a source already open; nil where it has none.
    public static func embeddedProperties(in source: CGImageSource) -> [XMPProperty]? {
        embeddedMetadata(in: source).flatMap { metadata in
            let all = properties(of: metadata)
            return all.isEmpty ? nil : all
        }
    }

    /// The sidecar at `path` as its develop settings are read: every property, and the apps its history says saved
    /// it, oldest first; nil where `sidecar(at:)` is.
    public static func sidecarDevelopment(at path: DiskPath) -> (properties: [XMPProperty], savedBy: [String])? {
        sidecarMetadata(at: path).map { (properties(of: $0), savedBy($0)) }
    }

    /// The picture's own XMP as its develop settings are read, from a source already open, as `sidecarDevelopment`
    /// reads a sidecar; nil where it has none.
    public static func embeddedDevelopment(in source: CGImageSource) -> (properties: [XMPProperty], savedBy: [String])?
    {
        guard let metadata = embeddedMetadata(in: source) else { return nil }
        let all = properties(of: metadata)
        return all.isEmpty ? nil : (all, savedBy(metadata))
    }

    private static func embeddedMetadata(in source: CGImageSource) -> CGImageMetadata? {
        guard CGImageSourceGetCount(source) > 0 else { return nil }
        return CGImageSourceCopyMetadataAtIndex(source, 0, nil)
    }

    /// The apps a packet's history (`xmpMM:History`) says saved it, oldest first: each event's software agent, where
    /// it names one. Lightroom adds an event each time it saves a sidecar, and keeps the camera's own creator.
    static func savedBy(_ metadata: CGImageMetadata) -> [String] {
        guard let tags = CGImageMetadataCopyTags(metadata) else { return [] }
        let history = (0..<CFArrayGetCount(tags)).lazy.compactMap { index in
            CFArrayGetValueAtIndex(tags, index).map { Unmanaged<CFTypeRef>.fromOpaque($0).takeUnretainedValue() }
        }.compactMap(asTag).first { tag in
            (CGImageMetadataTagCopyNamespace(tag) as String?) == XMPNamespace.mediaManagement
                && (CGImageMetadataTagCopyName(tag) as String?) == "History"
        }
        guard let history else { return [] }
        return items(of: history).compactMap { item in
            // Each event is a structure: its fields by name, each a tag.
            guard let event = asTag(item), CGImageMetadataTagGetType(event) == .structure,
                let value = CGImageMetadataTagCopyValue(event), CFGetTypeID(value) == CFDictionaryGetTypeID(),
                let agent = (unsafeDowncast(value, to: CFDictionary.self) as NSDictionary)["softwareAgent"]
                    as CFTypeRef?
            else { return nil }
            let name = itemText(agent)?.trimmingCharacters(in: .whitespaces) ?? ""
            return name.isEmpty ? nil : name
        }
    }

    private static func sidecarMetadata(at path: DiskPath) -> CGImageMetadata? {
        var info = stat()
        guard stat(path.string, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0,
            (info.st_mode & S_IFMT) == S_IFREG, info.st_size > 0, info.st_size <= largestSidecar
        else { return nil }
        guard let data = FileManager.default.contents(atPath: path.string) else { return nil }
        return CGImageMetadataCreateFromXMPData(data as CFData)
    }

    /// What an XMP packet's bytes say; nil for bytes that aren't XMP.
    public static func fields(xmp data: Data) -> XMPFields? {
        guard let metadata = CGImageMetadataCreateFromXMPData(data as CFData) else { return nil }
        return XMPFields(properties(of: metadata))
    }

    /// What the picture's own XMP says, from a source already open for its header; nil where it has none.
    public static func embedded(in source: CGImageSource) -> XMPFields? {
        guard CGImageSourceGetCount(source) > 0, let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil)
        else { return nil }
        let fields = XMPFields(properties(of: metadata))
        return fields.isEmpty ? nil : fields
    }

    /// The top-level properties of a packet, by namespace and name, as plain strings: a simple value as one, an array
    /// as its items, a language alternative with its default first.
    static func properties(of metadata: CGImageMetadata) -> [XMPProperty] {
        guard let tags = CGImageMetadataCopyTags(metadata) else { return [] }
        let all = (0..<CFArrayGetCount(tags)).compactMap { index in
            CFArrayGetValueAtIndex(tags, index).map { Unmanaged<CFTypeRef>.fromOpaque($0).takeUnretainedValue() }
        }
        return all.compactMap(asTag).compactMap { tag in
            guard let namespace = CGImageMetadataTagCopyNamespace(tag) as String?,
                let name = CGImageMetadataTagCopyName(tag) as String?
            else { return nil }
            let values: [String]
            switch CGImageMetadataTagGetType(tag) {
            case .string, .default:
                values = [text(CGImageMetadataTagCopyValue(tag))].compactMap { $0 }
            case .arrayUnordered, .arrayOrdered:
                values = items(of: tag).compactMap(itemText)
            case .alternateText:
                let all = items(of: tag)
                let preferred =
                    all.filter { language(of: $0) == "x-default" } + all.filter { language(of: $0) != "x-default" }
                values = preferred.compactMap(itemText)
            default:
                // Structures and alternates of other kinds say nothing the app shows.
                return nil
            }
            return XMPProperty(namespace: namespace, name: name, values: values)
        }
    }

    /// The items of an array's value, as they are: tags, or plain strings, which some files' arrays hold. Each is
    /// looked at for its kind: a Swift cast of a Core Foundation array to tags checks nothing, and a string taken for a
    /// tag crashes.
    private static func items(of tag: CGImageMetadataTag) -> [CFTypeRef] {
        guard let value = CGImageMetadataTagCopyValue(tag), CFGetTypeID(value) == CFArrayGetTypeID() else { return [] }
        let array = unsafeDowncast(value, to: CFArray.self)
        return (0..<CFArrayGetCount(array)).compactMap { index in
            CFArrayGetValueAtIndex(array, index).map { Unmanaged<CFTypeRef>.fromOpaque($0).takeUnretainedValue() }
        }
    }

    /// An item's tag, when it is one.
    private static func asTag(_ item: CFTypeRef) -> CGImageMetadataTag? {
        CFGetTypeID(item) == CGImageMetadataTagGetTypeID() ? unsafeDowncast(item, to: CGImageMetadataTag.self) : nil
    }

    /// An item's text: a tag's value, or the item itself.
    private static func itemText(_ item: CFTypeRef) -> String? {
        if let tag = asTag(item) { return text(CGImageMetadataTagCopyValue(tag)) }
        return text(item)
    }

    private static func language(of item: CFTypeRef) -> String? {
        guard let tag = asTag(item), let qualifiers = CGImageMetadataTagCopyQualifiers(tag) else { return nil }
        let lang = (0..<CFArrayGetCount(qualifiers)).lazy.compactMap { index in
            CFArrayGetValueAtIndex(qualifiers, index).map { Unmanaged<CFTypeRef>.fromOpaque($0).takeUnretainedValue() }
        }.compactMap(asTag).first { (CGImageMetadataTagCopyName($0) as String?) == "lang" }
        return lang.flatMap { text(CGImageMetadataTagCopyValue($0)) }
    }

    private static func text(_ value: CFTypeRef?) -> String? {
        guard let value else { return nil }
        let type = CFGetTypeID(value)
        if type == CFStringGetTypeID() { return unsafeDowncast(value, to: CFString.self) as String }
        if type == CFNumberGetTypeID() { return (unsafeDowncast(value, to: CFNumber.self) as NSNumber).stringValue }
        if type == CFBooleanGetTypeID() {
            return CFBooleanGetValue(unsafeDowncast(value, to: CFBoolean.self)) ? "True" : "False"
        }
        return nil
    }
}
