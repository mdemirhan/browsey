// Browsey's clipboard of files and the system's: whether the system's still holds Browsey's list, what a look at it
// finds, what Browsey writes there, and the list made of files another app copied
import Foundation

/// What Browsey knows of the system's clipboard, by its change count, which goes up with every copy in any app: when
/// it last held Browsey's list, and the last change Browsey looked at.
///
/// Browsey's list is on the system's clipboard just after Browsey wrote it there, or took it in from files another
/// app copied; anything copied since (text, a picture, other files) takes its place.
public struct SystemClipboardLink: Equatable, Sendable {
    /// The change count when the system's clipboard last held Browsey's list; nil until it has.
    public private(set) var heldAt: Int?
    /// The last change count Browsey looked at, so one copy is looked at once.
    public private(set) var lookedAt: Int?

    public init() {}

    /// Whether the system's clipboard, at `changeCount`, still holds Browsey's list.
    public func holdsList(at changeCount: Int) -> Bool {
        heldAt == changeCount
    }

    /// Browsey wrote its list, which the system's clipboard holds at `changeCount`.
    public mutating func wrote(at changeCount: Int) {
        heldAt = changeCount
        lookedAt = changeCount
    }

    /// Browsey took in the files another app copied, which its list now is: the system's clipboard holds it at
    /// `changeCount`.
    public mutating func tookIn(at changeCount: Int) {
        heldAt = changeCount
        lookedAt = changeCount
    }

    /// What a look at the system's clipboard found (`look`).
    public enum Look: Equatable, Sendable {
        /// Nothing was copied since the last look, or the clipboard holds Browsey's own list.
        case nothingNew
        /// Another app copied files, which Browsey can read: they become its list.
        case otherFiles
        /// Something else was copied (text, a picture, nothing), or files Browsey isn't allowed to read: Browsey's list
        /// stays, and the system's clipboard no longer holds it.
        case somethingElse
    }

    /// Looks at the system's clipboard at `changeCount`, which holds files when `holdsFiles`; `canRead` says whether
    /// Browsey may read them without macOS asking. A change is looked at once: the next look at the same count finds
    /// nothing new, whatever it found.
    public mutating func look(at changeCount: Int, holdsFiles: Bool, canRead: Bool) -> Look {
        guard lookedAt != changeCount else { return .nothingNew }
        lookedAt = changeCount
        if heldAt == changeCount { return .nothingNew }
        return holdsFiles && canRead ? .otherFiles : .somethingElse
    }
}

/// An item as Browsey writes it on the system's clipboard: its path, and whether it is a folder, which its address
/// says with a slash at its end, as Finder's does.
public struct SystemClipboardItem: Equatable, Sendable {
    public var path: String
    public var isDirectory: Bool

    public init(path: String, isDirectory: Bool) {
        self.path = path
        self.isDirectory = isDirectory
    }

    public static func == (lhs: SystemClipboardItem, rhs: SystemClipboardItem) -> Bool {
        JSString.equals(lhs.path, rhs.path) && lhs.isDirectory == rhs.isDirectory
    }
}

extension ClipboardRules {
    /// What Browsey writes on the system's clipboard for `clipboard`: every item, cut and copied alike, in its order.
    /// Whether one is a folder is what was known of it when it was put on, so nothing is read from the disk; an item
    /// put on from a bare path is written as a file's address, which every app reads as the item it names.
    public static func systemItems(_ clipboard: CopyPasteClipboard) -> [SystemClipboardItem] {
        clipboard.picks.map { pick in
            let kind = pick.entry?.kind
            return SystemClipboardItem(path: pick.path, isDirectory: kind == .directory || kind == .bundle)
        }
    }

    /// The text written beside the items' addresses, as Finder writes it: their names, one a line, so a text field
    /// pasted into gets the names.
    public static func systemNamesText(_ items: [SystemClipboardItem]) -> String {
        items.map { PathText.leafName($0.path) }.joined(separator: "\n")
    }

    /// Whether a change that only tidies the list (an item taken off, followed to where it went, the list emptied or
    /// used up) changes what the system's clipboard should hold: its items, or their order. A switch between copy and
    /// cut, or a name kept, leaves the same files.
    public static func changesSystemItems(from before: CopyPasteClipboard, to after: CopyPasteClipboard) -> Bool {
        !before.sourcePaths.elementsEqual(after.sourcePaths, by: JSString.equals)
    }

    /// The list made of the files another app copied: each to be copied, as a copy in Finder is, under `stamp`. A
    /// folder and an item inside it keep the folder, and two items of one name are both kept, the later pasted under a
    /// name of its own (Keep Both): nothing is asked, as the person is only switching to Browsey.
    public static func takeIn(
        _ paths: [String], entries: [DiskPath: ClipboardSourceEntry], stamp: String
    ) -> CopyPasteClipboard {
        let plan = planAdd(.empty, .copy, paths, entries: entries)
        return applyAdd(plan, to: .empty, answer: .keepBoth, stamp: stamp).clipboard
    }
}
