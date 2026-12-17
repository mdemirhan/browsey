// The Rating filter's reads of the ratings of a folder's pictures
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// The ratings the Rating filter reads of the folder's pictures, and those it read, kept while a rating is chosen: a
/// folder of more pictures than the facts kept for the app hold (`PreviewFactsCache`), or those facts halved as macOS is
/// short of memory, is filtered by what was read, and a picture is read again only once it changed, never over and
/// over. A rating for now (a sidecar in iCloud only, not read) is asked for again once a listing, as the stamp stays
/// when the sidecar comes down (`askedThisListing`).
@MainActor
final class RatingReads {
    private struct KeptRating {
        var stamp: PreviewFactsCache.Stamp
        var rating: XMPRating?
        var forNow: Bool
    }

    /// A picture's sidecars, as the folder's listing pairs them: its rating is read from them too.
    private let sidecarFiles: (DiskPath) -> [DirectoryEntry]
    /// Every rating asked for is read.
    var onAllRead: () -> Void = {}

    /// The pictures whose ratings are being read, by the stamp they are read for.
    private var waiting: [DiskPath: PreviewFactsCache.Stamp] = [:]
    /// The ratings read, by the stamp they were read for.
    private var kept: [DiskPath: KeptRating] = [:]
    /// The pictures whose ratings for now were asked for again since the folder was last listed.
    private var askedThisListing = Set<DiskPath>()
    /// How many pictures' ratings were asked for, for a test: each once, unless it changed or its rating is for now.
    private(set) var askedCount = 0
    /// How many pictures' ratings asked for are still being read, for a test.
    var leftToRead: Int { waiting.count }
    private lazy var reading: PreviewFactsReading = {
        let reading = PreviewFactsReading(read: PreviewsViewController.factsReader(), disk: PreviewThumbnails.factsDisk)
        reading.onRead = { [weak self] read in self?.didRead(read) }
        return reading
    }()

    init(sidecarFiles: @escaping (DiskPath) -> [DirectoryEntry]) {
        self.sidecarFiles = sidecarFiles
    }

    /// Whether any rating is read or waited for.
    var holdsAny: Bool { !waiting.isEmpty || !kept.isEmpty }

    private func stamp(of entry: DirectoryEntry, key: DiskPath) -> PreviewFactsCache.Stamp {
        PreviewFactsCache.Stamp(entry, sidecars: sidecarFiles(key))
    }

    /// A picture whose rating isn't read as it is now, nor before.
    func isUnknown(_ entry: DirectoryEntry) -> Bool {
        guard !entry.isDirectoryLike, PreviewFacts.kind(ofExtension: entry.fileExtension) == .picture else {
            return false
        }
        let key = DiskPath(entry.path)
        let cache = PreviewFactsCache.shared
        return cache.facts(of: key, stamp(of: entry, key: key)) == nil && cache.lastFacts(of: key) == nil
            && kept[key] == nil
    }

    /// A picture's values in the Rating menu, as its facts say: the facts of the picture as it is now, or as it was
    /// while it is read again (a sidecar Lightroom rewrote); none for a folder, any other file, or a picture never
    /// read.
    func values(of entry: DirectoryEntry) -> [FilterValue] {
        guard !entry.isDirectoryLike, PreviewFacts.kind(ofExtension: entry.fileExtension) == .picture else {
            return []
        }
        let key = DiskPath(entry.path)
        let cache = PreviewFactsCache.shared
        let stamp = stamp(of: entry, key: key)
        let keptNow = kept[key].flatMap { $0.stamp == stamp ? $0 : nil }
        // What was read whole comes before a rating for now: the filter's, then the app's.
        if let keptNow, !keptNow.forNow { return FilterValue.ratings(keptNow.rating) }
        let known = cache.known(key, stamp)
        if case .read(let facts) = known { return FilterValue.ratings(facts?.rating) }
        if let keptNow { return FilterValue.ratings(keptNow.rating) }
        if case .forNow(let facts) = known { return FilterValue.ratings(facts?.rating) }
        if let last = cache.lastFacts(of: key) { return FilterValue.ratings(last?.rating) }
        guard let keptBefore = kept[key] else { return [] }
        return FilterValue.ratings(keptBefore.rating)
    }

    /// Reads the ratings of the pictures among `items` not known as they are now, at the facts' priority; says whether
    /// any was never read, which holds the Rating filter off until it is.
    func read(_ items: [DirectoryEntry]) -> Bool {
        let cache = PreviewFactsCache.shared
        // Room for the facts of every picture of the folder, as Previews makes it.
        cache.makeRoom(for: items.count)
        var wanted: [PreviewFactsReading.Wanted] = []
        var neverRead = false
        for entry in items where !entry.isDirectoryLike {
            guard PreviewFacts.kind(ofExtension: entry.fileExtension) == .picture else { continue }
            let key = DiskPath(entry.path)
            let sidecars = sidecarFiles(key)
            let stamp = PreviewFactsCache.Stamp(entry, sidecars: sidecars)
            let keptNow = kept[key].flatMap { $0.stamp == stamp ? $0 : nil }
            if let keptNow, !keptNow.forNow { continue }
            // A rating for now (a sidecar in iCloud only) is asked for again once a listing, which may have brought
            // the sidecar down: its stamp is the same either way.
            switch cache.known(key, stamp) {
            case .read: continue
            case .forNow: guard askedThisListing.insert(key).inserted else { continue }
            case .unknown:
                guard askedThisListing.insert(key).inserted || keptNow == nil else { continue }
                if cache.lastFacts(of: key) == nil, kept[key] == nil { neverRead = true }
            }
            guard waiting[key] != stamp else { continue }
            waiting[key] = stamp
            askedCount += 1
            wanted.append(.init(entry, key: key, sidecars: sidecars))
        }
        // Those kept on disk from a read before come from there at once, the rest are read.
        if !wanted.isEmpty { reading.add(wanted, lookingUp: true) }
        return neverRead
    }

    /// Ratings came: once none is left to read, `onAllRead`.
    private func didRead(_ read: [PreviewFactsReading.Read]) {
        for item in read {
            // Read for the version waited for; one read for an earlier one is passed over.
            guard let stamp = waiting[item.key], stamp == item.stamp else { continue }
            waiting[item.key] = nil
            // Kept here as found, whatever the facts kept for the app let go of since; one for now as such.
            let forNow: Bool
            switch item.found {
            case .facts, .none: forNow = false
            case .forNow, .inCloudOnly, .unanswered: forNow = true
            }
            kept[item.key] = KeptRating(stamp: stamp, rating: item.found.facts?.rating, forNow: forNow)
        }
        if waiting.isEmpty { onAllRead() }
    }

    /// The folder was listed again: a rating for now is asked for again, once.
    func listingReadAgain() {
        askedThisListing.removeAll()
    }

    /// The ratings read and left to read go with the folder.
    func forget() {
        waiting.removeAll()
        kept.removeAll()
        askedThisListing.removeAll()
        reading.stop()
    }

    var hasAskedThisListingForTests: Bool { !askedThisListing.isEmpty }

    func markAskedThisListingForTests(_ key: DiskPath) {
        askedThisListing.insert(key)
    }
}
