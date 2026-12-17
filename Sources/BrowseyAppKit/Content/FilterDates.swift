// The dates the Date filter reads of a folder's items when its listing didn't give them, and what it worked out
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// The dates the Date filter needs of a folder's items that its listing didn't give (a link's own dates, Date Taken
/// read in another zone, Date Last Opened): read off the main thread, kept for the field, folder and zone they were
/// read for, and the Date menu's tree worked out once for a listing. When to read, and what a read still answers for,
/// its owner says (`ContentPaneController.reconcileFilterDateDemand`).
@MainActor
final class FilterDates {
    /// What a read is for: a listing (by its generation), a field, a folder, and for Date Taken the zone.
    struct Key: Equatable {
        var listingGeneration: Int
        var field: DateFilterField
        var folder: DiskPath
        /// Only `.dateTaken` depends on the local timezone; other fields leave this `nil`.
        var timeZoneID: String?

        init(listingGeneration: Int, field: DateFilterField, folder: DiskPath, timeZone: TimeZone) {
            self.listingGeneration = listingGeneration
            self.field = field
            self.folder = folder
            timeZoneID = field == .dateTaken ? timeZone.identifier : nil
        }
    }

    /// How a read ended, for its owner.
    enum Landed {
        /// What it was read for changed meanwhile: what is wanted now is to be asked for.
        case notWanted
        /// No answer: the dates stay unread, and the next demand asks again.
        case noAnswer
        /// Its dates are kept.
        case kept
    }

    private struct KeptDate {
        var modifiedMs: Int64?
        var sizeBytes: Int64?
        var ms: Int64?
    }

    /// The Date menu's tree for the folder's items, worked out once for a listing, a field, a day and a zone, so
    /// typing and counting never work out the items' days again.
    struct TreeKey: Equatable {
        var listingGeneration: Int
        var field: DateFilterField
        var today: CivilDay
        var timeZoneID: String
        var localeID: String
    }

    private var readCancel: ReadCancel?
    private var readTask: Task<Void, Never>?
    private var readGeneration = 0
    /// What the read under way is for.
    private(set) var inFlight: Key?
    /// Set once every item listed has a known date for this key, so keystrokes never scan the folder again.
    var completed: Key?

    private var keptField: DateFilterField?
    private var keptFolder: DiskPath?
    private var keptTimeZone: TimeZone?
    private var kept: [DiskPath: KeptDate] = [:]

    private var tree: (key: TreeKey, tree: DateFilterTree)?

    isolated deinit {
        readCancel?.cancel()
        readTask?.cancel()
    }

    /// Whether a read is under way, for a test waiting for the window to settle.
    var isReading: Bool { readTask != nil }
    /// Whether a read is under way or asked for and not ended.
    var hasRead: Bool { inFlight != nil || readCancel != nil }
    var hasTree: Bool { tree != nil }

    /// The date of `entry` for `field`, as far as it is known without reading the disk: the listing's, when it was
    /// read for it (`listingReads`), else one kept from a read.
    func resolved(
        _ entry: DirectoryEntry, field: DateFilterField, timeZone: TimeZone, folder: DiskPath,
        listingReads: ListingReads
    ) -> (known: Bool, ms: Int64?) {
        switch field {
        case .modified:
            if let modifiedMs = entry.modifiedMs { return (true, modifiedMs) }
            if !entry.isSymlink { return (true, nil) }
            if keptField == .modified, keptFolder == folder, let date = kept[DiskPath(entry.path)] {
                return (true, date.ms)
            }
            return (false, nil)
        case .created:
            if let createdMs = entry.createdMs { return (true, createdMs) }
            if !entry.isSymlink { return (true, nil) }
            if keptField == .created, keptFolder == folder, let date = kept[DiskPath(entry.path)] {
                return (true, date.ms)
            }
            return (false, nil)
        case .added:
            return (true, entry.addedMs)
        case .dateTaken:
            // The listing's, when it was read for Date Taken in this time zone: a picture's or a movie's, and none for
            // anything else or a file without the date.
            if listingReads.dateTakenTimeZoneID == timeZone.identifier {
                return (true, entry.dateTakenMs)
            }
            if keptField == .dateTaken, keptFolder == folder, keptTimeZone == timeZone,
                let date = kept[DiskPath(entry.path)], date.modifiedMs == entry.modifiedMs,
                date.sizeBytes == entry.sizeBytes
            {
                return (true, date.ms)
            }
            // Only a picture or a movie has a date taken, told by its name as the listing tells it, a link's too (whose
            // date is what it leads to's): anything else has none, with nothing to read.
            if entry.isDirectoryLike || !DatesTaken.hasDateTaken(fileExtension: entry.fileExtension) {
                return (true, nil)
            }
            return (false, nil)
        case .lastOpened:
            // The listing's, when it was read grouped by Date Last Opened.
            if listingReads.groupRead == .lastOpened {
                return (true, entry.groupTimeMs)
            }
            if keptField == .lastOpened, keptFolder == folder, let date = kept[DiskPath(entry.path)] {
                return (true, date.ms)
            }
            return (false, nil)
        }
    }

    /// The Date menu's tree worked out for `key` over `count` items, if it was.
    func tree(for key: TreeKey, count: Int) -> DateFilterTree? {
        guard let tree, tree.key == key, tree.tree.itemDays.count == count else { return nil }
        return tree.tree
    }

    func keep(_ tree: DateFilterTree, for key: TreeKey) {
        self.tree = (key, tree)
    }

    /// The tree and the dates found complete go: what they were worked out of changed.
    func forgetWorkedOut() {
        tree = nil
        completed = nil
    }

    func forgetTree() {
        tree = nil
    }

    /// The read under way stops and every date kept goes: another folder, or a Refresh.
    func forget() {
        stopRead()
        keptField = nil
        keptFolder = nil
        keptTimeZone = nil
        kept.removeAll()
        forgetWorkedOut()
    }

    func stopRead() {
        readGeneration &+= 1
        readCancel?.cancel()
        readCancel = nil
        readTask?.cancel()
        readTask = nil
        inFlight = nil
    }

    /// The folder was read again: the read under way stops; the dates kept of the items `changedPaths` named (nil:
    /// any) go, and a Date Taken stays only while the picture's own time and size do.
    func readAgain(changedPaths: [String]?, next: [DirectoryEntry]) {
        stopRead()
        guard let field = keptField else { return }
        // Anything may have changed: nothing kept holds. A Date Taken is read again cheaply, the picture's own
        // version deciding whether its header is read again (`DatesTaken`); a link's stamps are its own, and can't.
        guard let changedPaths else {
            kept.removeAll()
            return
        }
        // The items named changed: Last Opened and a link's target change no field of the listing, so theirs go.
        let touched = Set(changedPaths.map(DiskPath.init))
        let nextByPath = Dictionary(next.map { (DiskPath($0.path), $0) }, uniquingKeysWith: { first, _ in first })
        kept = kept.filter { key, date in
            guard let entry = nextByPath[key], !touched.contains(key) else { return false }
            if field == .dateTaken {
                return date.modifiedMs == entry.modifiedMs && date.sizeBytes == entry.sizeBytes
            }
            return true
        }
    }

    /// The folder went unwatched and is shown again: Date Last Opened and a link's dates change no field of the
    /// listing, so they go; a Date Taken stays where the picture's own time and size still say it is the one read.
    func folderWasUnwatched() {
        guard let field = keptField else { return }
        if field == .dateTaken {
            // A link has no time of its own in the listing: what it leads to may be another picture now.
            kept = kept.filter { $0.value.modifiedMs != nil }
        } else {
            kept.removeAll()
        }
    }

    /// The time zone changed: dates taken kept were read in the old one, and so was a read of them under way.
    func timeZoneChanged() {
        guard keptField == .dateTaken else { return }
        kept.removeAll()
        keptTimeZone = nil
        stopRead()
    }

    /// Reads the dates of `entries` for `key`'s field with `loader`, off the main thread, stopping any read before.
    /// Once they come: `stillWanted` says whether what they were read for still holds, then `landed` hears how it ended.
    func read(
        _ entries: [DirectoryEntry], for key: Key, timeZone: TimeZone,
        loader: @escaping @MainActor ([String], DateFilterField, TimeZone, ReadCancel) async -> [Int64?]?,
        stillWanted: @escaping () -> Bool,
        landed: @escaping (Landed) -> Void
    ) {
        stopRead()
        let generation = readGeneration
        let cancel = ReadCancel()
        readCancel = cancel
        inFlight = key
        let field = key.field
        let requestPaths = entries.map(\.path)
        let stamps = entries.map { (key: DiskPath($0.path), modifiedMs: $0.modifiedMs, sizeBytes: $0.sizeBytes) }
        readTask = Task { @MainActor [weak self] in
            let values = await loader(requestPaths, field, timeZone, cancel)
            guard let self, self.readGeneration == generation else { return }
            // The read now current has answered: it is no longer in flight, whatever its answer.
            self.readCancel = nil
            self.readTask = nil
            self.inFlight = nil
            guard !cancel.isCancelled, stillWanted() else { return landed(.notWanted) }
            guard let values, values.count == stamps.count else { return landed(.noAnswer) }
            if self.keptField != field || self.keptFolder != key.folder
                || (field == .dateTaken && self.keptTimeZone != timeZone)
            {
                self.kept.removeAll()
                self.keptField = field
                self.keptFolder = key.folder
                self.keptTimeZone = timeZone
            }
            for (stamp, ms) in zip(stamps, values) {
                self.kept[stamp.key] = KeptDate(modifiedMs: stamp.modifiedMs, sizeBytes: stamp.sizeBytes, ms: ms)
            }
            self.keptTimeZone = timeZone
            self.completed = key
            self.tree = nil
            landed(.kept)
        }
    }

    /// Marks the caches filled, for the tests that pin which of them a change of listing keeps.
    func fillForTests(key: Key) {
        completed = key
    }
}
