import BrowseyFoundation
import Foundation

public enum SearchResults {
    // MARK: - Items

    /// A result from its path, a folder's written with a slash at its end ("/Users/demo/Photos/"), as tests write
    /// them. A folder is a package as a listing tells (`ItemNames.isPackageFolder`), from its name alone: by the list,
    /// or for another extension by whether its type is a package (`isPackageType`, given the extension). The folder
    /// isn't looked at, so one known only by its bundle bit is a folder here.
    public static func item(
        rootPath: DiskPath, outputPath: String, isPackageType: (String) -> Bool = SystemPackages.isPackageType
    ) -> SearchResultItem {
        let units = Array(outputPath.utf16)
        let isFolder = units.count > 1 && units.last == slash
        let entryPath = DiskPath(isFolder ? String(decoding: units.dropLast(), as: UTF16.self) : outputPath)
        let name = entryPath.name
        return item(
            rootPath: rootPath, path: entryPath, name: name, parentPath: entryPath.parent,
            isFolder: isFolder, isHidden: name.hasPrefix("."), isPackageType: isPackageType)
    }

    /// A result the search's own walk found: its path, name and folder as the walk spelled them, and whether it is a
    /// folder and hidden.
    public static func item(
        rootPath: DiskPath, path: DiskPath, name: String, parentPath: DiskPath, isFolder: Bool, isHidden: Bool,
        isPackageType: (String) -> Bool = SystemPackages.isPackageType
    ) -> SearchResultItem {
        let relativeParentPath = relative(from: rootPath, to: parentPath)
        let fileExtension = extensionOf(name)
        let kind: EntryKind
        if !isFolder {
            kind = .file
        } else {
            // Packages (.app and the like) are folders on disk but single items to the user.
            kind = ItemNames.isPackageFolder(named: name) { isPackageType(fileExtension) } ? .bundle : .directory
        }
        return SearchResultItem(
            path: path, name: name, fileExtension: fileExtension, kind: kind, isHidden: isHidden, isSymlink: false,
            parentPath: parentPath, relativeParentPath: relativeParentPath.isEmpty ? "." : relativeParentPath)
    }

    private static let slash = UInt16(UInt8(ascii: "/"))

    /// The extension of `name`, from its last dot, lowercased; "" when the name has no dot or only one at its start.
    /// An ASCII extension, nearly every one, is lowered from the name's bytes, with no copy of the name: once each item
    /// a search passes asks for it (`kind:`, `ext:`), it cost more than reading the item.
    static func extensionOf(_ name: String) -> String {
        var name = name
        let fast = name.withUTF8 { bytes -> String? in
            // From the end to the last dot: whether the extension is ASCII, and has a capital to lower.
            var index = bytes.count - 1
            var capitals = false
            while index >= 0 {
                let byte = bytes[index]
                if byte == UInt8(ascii: ".") { break }
                if byte >= 0x80 { return nil }
                if byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z") { capitals = true }
                index -= 1
            }
            // No dot, or only one that starts the name: no extension. One of dots alone has nothing after its last.
            if index <= 0 { return "" }
            let ext = UnsafeBufferPointer(rebasing: bytes[(index + 1)...])
            guard capitals else { return String(decoding: ext, as: UTF8.self) }
            return String(unsafeUninitializedCapacity: ext.count) { buffer in
                for offset in 0..<ext.count {
                    let byte = ext[offset]
                    buffer[offset] = byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z") ? byte | 0x20 : byte
                }
                return ext.count
            }
        }
        if let fast { return fast }
        return extensionOfAny(name)
    }

    /// `extensionOf` for any name, by its UTF-16 units.
    static func extensionOfAny(_ name: String) -> String {
        let units = Array(name.utf16)
        let dot = UInt16(UInt8(ascii: "."))
        guard let last = units.lastIndex(of: dot) else { return "" }
        // A name that is all dots, or whose only dot starts it, has no extension.
        let onlyDots = !units.contains { $0 != dot }
        let startsAtOnlyDot = last == 0
        if onlyDots && units.count <= 2 || startsAtOnlyDot { return "" }
        let ext = Array(units[(last + 1)...])
        return jsLowercased(String(decoding: ext, as: UTF16.self))
    }

    /// `to` as seen from `from`, both absolute and normalized: ".." for each folder to go up, then the rest of `to`.
    /// Cut at the slash's byte, so a name that starts with a combining mark stays a part of its own.
    static func relative(from: DiskPath, to: DiskPath) -> String {
        if from == to { return "" }
        let slash = UInt8(ascii: "/")
        let fromParts = from.string.utf8.split(separator: slash, omittingEmptySubsequences: true)
        let toParts = to.string.utf8.split(separator: slash, omittingEmptySubsequences: true)
        var common = 0
        while common < fromParts.count && common < toParts.count && fromParts[common].elementsEqual(toParts[common]) {
            common += 1
        }
        let up = Array(repeating: "..", count: fromParts.count - common)
        return (up + toParts[common...].map { String(decoding: $0, as: UTF8.self) }).joined(separator: "/")
    }

    /// A result as the views of the folder show an entry.
    public static func entry(_ item: SearchResultItem) -> DirectoryEntry {
        DirectoryEntry(
            path: item.path, name: item.name, fileExtension: item.fileExtension, kind: item.kind,
            isHidden: item.isHidden, isSymlink: item.isSymlink, isExecutable: nil, sizeBytes: item.sizeBytes,
            modifiedMs: item.modifiedMs, nameIsUnreadable: item.nameIsUnreadable ? true : nil)
    }

    // MARK: - Ordering

    /// Search updates arrive incrementally, so appending is the common path.
    public static func append(_ current: [SearchResultItem], _ next: [SearchResultItem]) -> [SearchResultItem] {
        next.isEmpty ? current : current + next
    }

    /// Sorting is pure and stable, so Apply Sort can reorder already-fetched results.
    public static func sort(
        _ items: [SearchResultItem], by sortBy: SearchResultsSortByPreference, direction: SortDirectionPreference,
        order: NameOrder = .current
    ) -> [SearchResultItem] {
        sortedIndexes(items, by: sortBy, direction: direction, order: order).map { items[$0] }
    }

    /// The positions of `items` in sorted order; items of the very same path keep their places. Each result's name
    /// (or path) is made a sort key once, compared byte by byte, and its category told once: the order `compare` gives,
    /// without the collator's work at each of the sort's comparisons.
    public static func sortedIndexes(
        _ items: [SearchResultItem], by sortBy: SearchResultsSortByPreference, direction: SortDirectionPreference,
        order: NameOrder = .current
    ) -> [Int] {
        let sign = direction == .asc ? 1 : -1
        let byPath = sortBy == .path
        var keys = NameKeys(capacity: items.count, order: order)
        for item in items { keys.append(byPath ? item.path.string : item.name) }
        let categories = sortBy == .category ? items.map(category(of:)) : []
        return keys.withOrderComparator { ordered in
            // As `compare`: by the key's order, then (by name) the paths as the order puts them, then their text.
            func compared(_ left: Int, _ right: Int) -> Int {
                if !categories.isEmpty {
                    let byCategory = FileCategory.compare(
                        categories[left], categories[right], compareWords: order.compareWords)
                    if byCategory != 0 { return byCategory }
                }
                let first = ordered(left, right)
                if first != 0 { return first }
                if !byPath {
                    let paths = order.compare(items[left].path.string, items[right].path.string)
                    if paths != 0 { return paths }
                }
                return NameOrder.compareText(items[left].path.string, items[right].path.string)
            }
            return items.indices.sorted { left, right in
                let result = compared(left, right) * sign
                return result != 0 ? result < 0 : left < right
            }
        }
    }

    /// `later` merged into `earlier`, each already in the order asked for: the order a sort of them all would give, with
    /// a tie going to the earlier result.
    public static func merge(
        _ earlier: [SearchResultItem], _ later: [SearchResultItem], by sortBy: SearchResultsSortByPreference,
        direction: SortDirectionPreference, order: NameOrder = .current
    ) -> [SearchResultItem] {
        let sign = direction == .asc ? 1 : -1
        var merged: [SearchResultItem] = []
        merged.reserveCapacity(earlier.count + later.count)
        // A batch a quarter as large as `earlier` or more is merged by a walk through both, a comparison for each
        // result. A smaller one, as most batches that stream in are, has each result's place searched for in what is
        // left of `earlier`, from where the one before it went (they come in order): its place is before the first
        // earlier result it sorts before, found by steps doubling from there, then halving between the last two. A
        // result whose place is near costs a comparison or two, one far a few more, where a walk would compare every
        // earlier result at every batch. Measured on 50,000 shown, each way is the quicker on its side of a quarter.
        if later.count * 4 >= earlier.count {
            var next = 0
            for item in later {
                while next < earlier.count, compare(item, earlier[next], by: sortBy, order: order) * sign >= 0 {
                    merged.append(earlier[next])
                    next += 1
                }
                merged.append(item)
            }
            merged += earlier[next...]
            return merged
        }
        var from = 0
        for item in later {
            func sortsBefore(_ index: Int) -> Bool {
                compare(item, earlier[index], by: sortBy, order: order) * sign < 0
            }
            var low = from
            var high = earlier.count
            var step = 1
            while low + step - 1 < earlier.count {
                let probe = low + step - 1
                if sortsBefore(probe) {
                    high = probe
                    break
                }
                low = probe + 1
                step *= 2
            }
            while low < high {
                let middle = low + (high - low) / 2
                if sortsBefore(middle) {
                    high = middle
                } else {
                    low = middle + 1
                }
            }
            merged += earlier[from..<low]
            merged.append(item)
            from = low
        }
        merged += earlier[from...]
        return merged
    }

    // The path is the tie-breaker, as the language orders it and then by its text, so the order is the same every time.
    private static func compare(
        _ left: SearchResultItem, _ right: SearchResultItem, by sortBy: SearchResultsSortByPreference,
        order: NameOrder
    ) -> Int {
        // Names and paths the order holds equal are told apart by their text, so equal ones come in a fixed order. Each
        // step is worked out only when the one before it holds the two equal: most pairs differ at the first.
        func byName() -> Int {
            let names = order.compare(left.name, right.name)
            return names != 0 ? names : order.compare(left.path.string, right.path.string)
        }
        let first: Int
        switch sortBy {
        case .name:
            first = byName()
        case .category:
            // A category is told from the extension, which every result has at once; each category by name.
            let categories = FileCategory.compare(
                category(of: left), category(of: right), compareWords: order.compareWords)
            first = categories != 0 ? categories : byName()
        case .path:
            first = order.compare(left.path.string, right.path.string)
        case .kind, .modified, .created, .lastOpened, .added, .dateTaken, .size, .tags:
            // Ordered by values read for every result once they come (`ContentPaneController`): until then, and among
            // results of the same value, by name.
            first = byName()
        }
        return first != 0 ? first : NameOrder.compareText(left.path.string, right.path.string)
    }

    static func category(of item: SearchResultItem) -> FileCategory {
        FileCategory.of(kind: item.kind, fileExtension: item.fileExtension)
    }

    // MARK: - Highlighting

    /// What a name search matched, to mark it in the names. Plain Text is marked as the filters match names; a regular
    /// expression with the search's smart case (`SmartCase`: case-sensitive only when the query has a capital letter of
    /// its own, not one of an escape such as `\S`). Glob patterns match
    /// the whole name, so they are not marked, and neither are patterns that the system's regular expressions don't
    /// take.
    public static func highlightPattern(
        query: String, patternMode: SearchPatternModePreference, matchScope: SearchMatchScopePreference
    ) -> HighlightPattern? {
        let trimmed = jsTrimmed(query)
        if trimmed.isEmpty || patternMode == .glob || matchScope != .name {
            return nil
        }
        if patternMode == .text {
            return NameTerms(trimmed).map(HighlightPattern.init(names:))
        }
        return HighlightPattern(regex: trimmed, ignoreCase: !SmartCase.regexHasUppercase(trimmed))
    }

    // MARK: - Folder column

    /// The folder a result is in, from where the search started, with › between folders ("Taxes › 2025"); a result
    /// right in that folder shows the folder's name (the startup disk's for `/`).
    public static func folderText(
        path: DiskPath, rootPath: DiskPath?, startupDiskName: String = VolumePaths.defaultStartupDiskName
    ) -> String {
        let pathUnits = Array(path.string.utf16)
        let lastSlash = pathUnits.lastIndex(of: slash) ?? -1
        let parentPath = Array(pathUnits[..<max(1, lastSlash)])
        var rootUnits = Array((rootPath?.string ?? "").utf16)
        if rootUnits.count > 1 {
            while rootUnits.last == slash { rootUnits.removeLast() }
        }
        let root = String(decoding: rootUnits, as: UTF16.self)
        if parentPath == rootUnits {
            if root == "/" { return startupDiskName }
            return root.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? root
        }
        let cut = root == "/" ? 1 : rootUnits.count + 1
        let relative = cut <= parentPath.count ? Array(parentPath[cut...]) : []
        return String(decoding: relative, as: UTF16.self)
            .split(separator: "/", omittingEmptySubsequences: true).joined(separator: " › ")
    }

    // MARK: - Trimming

    /// White space, line terminators and the byte order mark.
    static func isJSWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: true
        default: false
        }
    }

    /// The text without white space at either end: a typed query, a path typed in the path bar or Go To.
    static func jsTrimmed(_ text: String) -> String {
        var scalars = Substring(text).unicodeScalars[...]
        while let first = scalars.first, isJSWhitespace(first) { scalars.removeFirst() }
        while let last = scalars.last, isJSWhitespace(last) { scalars.removeLast() }
        return String(scalars)
    }

    /// Lowercased: full case mappings, and the Greek capital sigma lowered to its final form at the end of a word.
    static func jsLowercased(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        let scalars = Array(text.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            if scalar == "\u{03A3}" {
                result.append(isFinalSigma(scalars, at: index) ? "\u{03C2}" : "\u{03C3}")
            } else {
                result.append(contentsOf: scalar.properties.lowercaseMapping.unicodeScalars)
            }
        }
        return String(result)
    }

    private static func isFinalSigma(_ scalars: [Unicode.Scalar], at index: Int) -> Bool {
        var before = index - 1
        while before >= 0, scalars[before].properties.isCaseIgnorable { before -= 1 }
        guard before >= 0, scalars[before].properties.isCased else { return false }
        var after = index + 1
        while after < scalars.count, scalars[after].properties.isCaseIgnorable { after += 1 }
        return after >= scalars.count || !scalars[after].properties.isCased
    }
}
