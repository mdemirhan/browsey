import Foundation

/// "name 2.ext" numbering: Undo of Keep Both and batch rename ("Lisbon 2.jpg"), and New Folder ("untitled folder 2").
public enum NumberedNames {
    public struct Split: Equatable, Sendable {
        public let stem: String
        /// The part after the last dot, or nil.
        public let `extension`: String?
    }

    public struct Numbered: Equatable, Sendable {
        public let name: String
        /// Lengths in UTF-16 units: the stem kept, and the stem before cutting.
        public let keptStemLength: Int
        public let stemLength: Int
    }

    /// A name split into what Rename treats as the name and as the extension: the part after the last
    /// dot. A folder has none, and neither has a name whose only dot starts it (".env").
    public static func splitItemName(_ name: String, isFolder: Bool) -> Split {
        let units = Array(name.utf16)
        guard let dot = units.lastIndex(of: 0x2E), !isFolder, dot > 0, dot != units.count - 1 else {
            return Split(stem: name, extension: nil)
        }
        return Split(
            stem: String(decoding: units[..<dot], as: UTF16.self),
            extension: String(decoding: units[(dot + 1)...], as: UTF16.self))
    }

    /// The name with a number added before its extension: "Lisbon 2.jpg", or "Lisbon 2" for a folder.
    /// When that would make the name too long for the disk, the name before the extension gives up
    /// characters at its end, as Finder's numbered names do.
    public static func addNumberToName(_ name: String, isFolder: Bool, separator: String, number: Int)
        -> Numbered
    {
        let split = splitItemName(name, isFolder: isFolder)
        let tail = "\(separator)\(number)" + (split.extension.map { ".\($0)" } ?? "")
        let room = ItemNames.maxBytes - tail.utf8.count
        var kept = split.stem
        if split.stem.utf8.count > room {
            // Whole characters only: an accent is never cut from its letter.
            kept = ""
            for character in split.stem {
                if kept.utf8.count + character.utf8.count > room {
                    break
                }
                kept.unicodeScalars.append(contentsOf: character.unicodeScalars)
            }
            kept = JSText.trimmingEnd(kept)
            // Nothing would be left: the name stays too long, and is reported as such.
            if kept.isEmpty {
                kept = split.stem
            }
        }
        return Numbered(
            name: kept + tail, keptStemLength: kept.utf16.count, stemLength: split.stem.utf16.count)
    }
}
