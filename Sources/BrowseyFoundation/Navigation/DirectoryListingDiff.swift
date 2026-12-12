import Foundation

public enum DirectoryListingDiff {

    /// What `keepUnchanged` decided.
    public struct Kept<T: Equatable>: Equatable {
        /// The new listing, in its order.
        public var entries: [T]
        /// Nothing changed: what is on screen stays as it is.
        public var isUnchanged: Bool
        /// The paths of `entries` that came or changed, in order: the rows to draw again.
        public var changedPaths: [String]
        /// Of `changedPaths`, those of items listed before whose items themselves changed (`sameItem`), not only what
        /// was read with them; empty without `sameItem`.
        public var itemsChanged: [String] = []
        /// Of `changedPaths`, those of items not listed before.
        public var came: [String] = []
    }

    /// A folder read again, as `next`, keeping each item of `shown` that is still there as it
    /// was, so that only the rows of the items that changed are drawn again. A value has no identity here, so what
    /// is kept is told by path, byte for byte: an item whose name is now spelled with its accent the other way is
    /// another item, though `==` on its text holds the two equal. `visuallyEqual` tells whether two entries for the
    /// same path draw identically even when non-visual metadata changed (so `isUnchanged` reflects full equality while
    /// `changedPaths` names only rows that need redrawing). `sameItem` tells, of two entries for a path that differ,
    /// whether the item itself is as it was (`itemsChanged`): an entry can differ by what was read with it alone.
    public static func keepUnchanged<T: Equatable>(
        shown: [T], next: [T], path: (T) -> String,
        visuallyEqual: (T, T) -> Bool = { $0 == $1 }, sameItem: ((T, T) -> Bool)? = nil
    ) -> Kept<T> {
        if shown.count == next.count,
            zip(shown, next).allSatisfy({ $0 == $1 && DiskPath(path($0)) == DiskPath(path($1)) })
        {
            return Kept(entries: next, isUnchanged: true, changedPaths: [])
        }
        var shownIndexByPath: [DiskPath: Int] = [:]
        shownIndexByPath.reserveCapacity(shown.count)
        for (index, entry) in shown.enumerated() {
            let key = DiskPath(path(entry))
            if shownIndexByPath[key] == nil { shownIndexByPath[key] = index }
        }
        var changed: [String] = []
        var itemsChanged: [String] = []
        var came: [String] = []
        for entry in next {
            let key = DiskPath(path(entry))
            guard let index = shownIndexByPath[key] else {
                changed.append(key.string)
                came.append(key.string)
                continue
            }
            if visuallyEqual(shown[index], entry) { continue }
            changed.append(key.string)
            if let sameItem, !sameItem(shown[index], entry) { itemsChanged.append(key.string) }
        }
        return Kept(
            entries: next, isUnchanged: false, changedPaths: changed, itemsChanged: itemsChanged, came: came)
    }
}
