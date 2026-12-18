// The items the Viewer view shows, in the list's order, worked out once for each list
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import UniformTypeIdentifiers

/// The items of the list the Viewer view shows, in its order: the filmstrip's places, which the arrows step through,
/// folders too, as a list's arrows do; the files among them, which are read ahead; and the pictures Compare steps to.
/// Worked out once for each list, so that a step, Compare's step and the bar's state cost the same in a folder of
/// thousands as in one of ten.
@MainActor
final class ViewerStrip {
    /// The list they were worked out from, kept so that a list made anew is told apart from it (`isOf`).
    private let list: [DirectoryEntry]
    /// For each item, its place among the files, or -1 for a folder.
    private let ranks: [Int]
    /// The files' paths, in the list's order: what is read ahead of a step.
    let files: [String]
    /// The pictures among the files, in their order.
    private(set) lazy var pictures: [String] = files.filter(PictureReader.isPicture(path:))
    /// Every item's path, in the list's order: what the arrows step through.
    private(set) lazy var items: [DiskPath] = list.map(\.path)
    /// What the filmstrip shows of each item.
    private(set) lazy var filmstripItems: [FilmstripItem] = list.map {
        FilmstripItem(path: $0.path.string, icon: $0.iconEntry, tagColors: tagColors($0))  // path-border
    }
    /// An item's tag colors, as the strip shows them.
    private let tagColors: (DirectoryEntry) -> [FinderTagColor]
    /// The reading of the folder the list is of (`ContentPaneHost.readingGeneration`): a list of the same reading is
    /// the same files filtered another way, whose previews the strip keeps without checking them again.
    let reading: Int?

    /// The items at `places` take their tags as they are now: those whose dots change, with them.
    func retag(_ places: [Int]) -> [(index: Int, colors: [FinderTagColor])] {
        var changed: [(index: Int, colors: [FinderTagColor])] = []
        for place in places where list.indices.contains(place) {
            let colors = tagColors(list[place])
            guard filmstripItems[place].tagColors != colors else { continue }
            filmstripItems[place].tagColors = colors
            changed.append((place, colors))
        }
        return changed
    }

    init(
        _ list: [DirectoryEntry], reading: Int? = nil,
        tagColors: @escaping (DirectoryEntry) -> [FinderTagColor] = { $0.tagColors ?? [] }
    ) {
        self.list = list
        self.reading = reading
        self.tagColors = tagColors
        var ranks: [Int] = []
        ranks.reserveCapacity(list.count)
        var files: [String] = []
        for entry in list {
            if Self.isFile(entry) {
                ranks.append(files.count)
                files.append(entry.path.string)  // path-border
            } else {
                ranks.append(-1)
            }
        }
        self.ranks = ranks
        self.files = files
    }

    /// A file, an app or another package, a link to a file, or an alias not known to lead to a folder: not a folder.
    static func isFile(_ entry: DirectoryEntry) -> Bool { entry.kind.isViewableFile || entry.kind == .alias }

    var count: Int { list.count }

    /// Whether these were worked out from `other`: the same array, not merely an equal one, which takes no longer to
    /// tell for thousands of items than for one.
    func isOf(_ other: [DirectoryEntry]) -> Bool {
        list.count == other.count
            && list.withUnsafeBufferPointer { kept in
                other.withUnsafeBufferPointer { kept.baseAddress == $0.baseAddress }
            }
    }

    /// The place among the files of the item at `index` of the list; nil for a folder.
    func fileRank(at index: Int) -> Int? {
        ranks.indices.contains(index) && ranks[index] >= 0 ? ranks[index] : nil
    }

    /// The item `step` items from the one at `index` of the list; nil past an end.
    func item(from index: Int, by step: Int) -> String? {
        guard step != 0, list.indices.contains(index + step) else { return nil }
        return list[index + step].path.string  // path-border
    }

    /// The picture after (`step` 1) or before (-1) the item at `index` of the list; nil past an end.
    func picture(from index: Int, by step: Int) -> String? {
        var at = index + step.signum()
        while list.indices.contains(at) {
            // path-border
            if ranks[at] >= 0, PictureReader.isPicture(path: list[at].path.string) { return list[at].path.string }
            at += step.signum()
        }
        return nil
    }

    func endItem(last: Bool) -> String? { (last ? list.last?.path : list.first?.path)?.string }  // path-border

    /// The place of `path` in the list, by its bytes; a walk through it, for an item that left the list since.
    func place(of path: String) -> Int? {
        let path = DiskPath(path)  // path-border
        return list.firstIndex { $0.path == path }
    }

    /// The first item after the place `index`, or the last before it, that `matches`.
    func item(after index: Int, where matches: (String) -> Bool) -> String? {
        list[min(list.count, index + 1)...].lazy.map(\.path.string).first(where: matches)  // path-border
    }

    func item(before index: Int, where matches: (String) -> Bool) -> String? {
        list[..<max(0, min(index, list.count))].lazy.map(\.path.string).last(where: matches)  // path-border
    }

    /// The item that took the place of those that left from `gap` (how many items came before them), or the one
    /// before it at the end; the first item with no gap.
    /// `gone`: items going (a write let go of them), still listed until the folder is read again, which `gap` doesn't
    /// count and which are passed over.
    func item(near gap: Int?, skipping gone: Set<DiskPath> = []) -> String? {
        guard gone.isEmpty else {
            let staying = list.lazy.filter { !gone.contains($0.path) }.map(\.path.string)  // path-border
            return staying.dropFirst(gap ?? 0).first ?? staying.last
        }
        guard let gap, !list.isEmpty else { return list.first?.path.string }  // path-border
        return list[min(max(gap, 0), list.count - 1)].path.string  // path-border
    }

    /// The items among `paths`, in the list's order.
    func items(among paths: [String], in content: ContentPaneController) -> [String] {
        placedItems(among: paths, in: content).map(\.path)
    }

    /// The items among `paths` with their places in the list, in the list's order: what a step finds its place in by
    /// the place of the item it is on (`index(ofPlace:in:)`), never comparing paths one by one, as a selection may
    /// hold thousands.
    func placedItems(among paths: [String], in content: ContentPaneController) -> [(path: String, place: Int)] {
        // path-border
        paths.compactMap { path in content.position(of: DiskPath(path)).map { (path: path, place: $0) } }
            .sorted { $0.place < $1.place }
    }

    /// The pictures among `paths`, in the list's order.
    func pictures(among paths: [String], in content: ContentPaneController) -> [String] {
        placedPictures(among: paths, in: content).map(\.path)
    }

    /// The pictures among `paths` with their places, in the list's order.
    func placedPictures(among paths: [String], in content: ContentPaneController) -> [(path: String, place: Int)] {
        placedItems(among: paths, in: content).filter {
            fileRank(at: $0.place) != nil && PictureReader.isPicture(path: $0.path)
        }
    }

    /// Where the item at `place` is among `placed`, in the list's order: found by halving, nil for none.
    static func index(ofPlace place: Int?, in placed: [(path: String, place: Int)]) -> Int? {
        guard let place else { return nil }
        var low = 0
        var high = placed.count
        while low < high {
            let middle = (low + high) / 2
            if placed[middle].place < place { low = middle + 1 } else { high = middle }
        }
        return low < placed.count && placed[low].place == place ? low : nil
    }
}
