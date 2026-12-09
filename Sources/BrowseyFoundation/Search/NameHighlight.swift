import Foundation

/// A stretch of a string, in UTF-16 units: `start` up to, not including, `end`.
public struct HighlightRange: Equatable, Sendable, Codable {
    public var start: Int
    public var end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}

/// What a search matched in names, marked in every view while search results are shown.
public enum NameHighlight {
    private static let ellipsis = UInt16(0x2026)

    /// Where `pattern` matches in `name`; nil when it does not, or matches nothing.
    public static func match(_ pattern: HighlightPattern?, in name: String) -> HighlightRange? {
        guard let found = pattern?.firstMatch(in: name), found.length > 0 else { return nil }
        return HighlightRange(start: found.location, end: found.location + found.length)
    }

    /// Everything `pattern` marks in `name`: each word of a Plain Text search.
    public static func marks(_ pattern: HighlightPattern?, in name: String) -> [HighlightRange] {
        pattern?.marks(in: name) ?? []
    }

    /// Maps `match` (in UTF-16 units of the full name) onto a middle-shortened label whose kept prefix has
    /// `headLength` UTF-16 units followed by `"…"` (1 UTF-16 unit) and whose kept suffix starts at `tailStart`
    /// in the full name. Use this when the exact split offsets are known (avoids ambiguity when the name itself
    /// contains a literal `"…"`).
    public static func mapToSplit(headLength: Int, tailStart: Int, match: HighlightRange) -> [HighlightRange] {
        var ranges: [HighlightRange] = []
        if match.start < headLength {
            ranges.append(HighlightRange(start: match.start, end: min(match.end, headLength)))
        }
        if match.end > headLength, match.start < tailStart {
            ranges.append(HighlightRange(start: headLength, end: headLength + 1))
        }
        if match.end > tailStart {
            let start = max(match.start, tailStart) - tailStart + headLength + 1
            ranges.append(HighlightRange(start: start, end: match.end - tailStart + headLength + 1))
        }
        return merged(ranges)
    }

    /// Maps several `marks` onto a middle-shortened label with known `headLength` and `tailStart` UTF-16 offsets,
    /// merging ranges that meet or overlap.
    public static func mapToSplit(headLength: Int, tailStart: Int, marks: [HighlightRange]) -> [HighlightRange] {
        coalesced(marks.flatMap { mapToSplit(headLength: headLength, tailStart: tailStart, match: $0) })
    }

    /// The match in a name as it shows in a label that may have lost its middle
    /// ("Annual…Report.pdf"). The part before the "…" is the start of the name and the part after it the end. What of
    /// the match is still on show is marked; a match (or part of one) that fell in the missing middle marks the "…", so
    /// it is not lost from sight. Ranges side by side come back as one.
    public static func mapToLabel(name: String, label: String, match: HighlightRange) -> [HighlightRange] {
        let nameUnits = Array(name.utf16)
        let labelUnits = Array(label.utf16)
        if nameUnits == labelUnits { return [match] }
        var at = labelUnits.firstIndex(of: ellipsis)
        while let cut = at {
            let head = labelUnits[..<cut]
            let tail = labelUnits[(cut + 1)...]
            if nameUnits.starts(with: head), nameUnits.reversed().starts(with: tail.reversed()),
                head.count + tail.count <= nameUnits.count
            {
                let tailStart = nameUnits.count - tail.count
                return mapToSplit(headLength: head.count, tailStart: tailStart, match: match)
            }
            at = labelUnits[(cut + 1)...].firstIndex(of: ellipsis)
        }
        return []
    }

    /// Several marks of a name as they show in its label, merged where they meet or overlap.
    public static func mapToLabel(name: String, label: String, marks: [HighlightRange]) -> [HighlightRange] {
        coalesced(marks.flatMap { mapToLabel(name: name, label: label, match: $0) })
    }

    private static func coalesced(_ ranges: [HighlightRange]) -> [HighlightRange] {
        let sorted = ranges.sorted { $0.start < $1.start }
        var result: [HighlightRange] = []
        for range in sorted {
            if let last = result.last, range.start <= last.end {
                result[result.count - 1].end = max(last.end, range.end)
            } else {
                result.append(range)
            }
        }
        return result
    }

    private static func merged(_ ranges: [HighlightRange]) -> [HighlightRange] {
        var result: [HighlightRange] = []
        for range in ranges {
            if let last = result.last, last.end == range.start {
                result[result.count - 1].end = range.end
            } else {
                result.append(range)
            }
        }
        return result
    }

    /// The marks drawn in `text`, whose first unit is at `offset` of the string the ranges count in: each range cut
    /// to the text, in the text's own units. Empty ones, and ones before what was already marked, are left out.
    public static func marks(in text: String, ranges: [HighlightRange], offset: Int = 0) -> [HighlightRange] {
        let length = text.utf16.count
        var at = 0
        var marks: [HighlightRange] = []
        for range in ranges {
            let start = max(at, range.start - offset)
            let end = min(length, range.end - offset)
            if start >= end { continue }
            marks.append(HighlightRange(start: start, end: end))
            at = end
        }
        return marks
    }
}
