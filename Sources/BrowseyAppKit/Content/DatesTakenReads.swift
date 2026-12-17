// The dates taken the List's column reads of a folder's pictures and movies, off the main thread
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// When each picture and movie was taken, for the List's column where the listing wasn't read for it: a picture's
/// from its facts, as the Previews view keeps them, a movie's read and kept by the time and size it had, each read off
/// the main thread as one list once the main loop turns, and its row drawn again as it comes.
@MainActor
final class DatesTakenReads {
    private struct MovieStamp: Equatable, Sendable {
        var modifiedMs: Int64?
        var sizeBytes: Int64?
    }

    /// A picture's sidecars, as the folder's listing pairs them: its facts are kept with their stamp.
    private let sidecarFiles: (DiskPath) -> [DirectoryEntry]
    /// The time zone the dates are read in.
    private let timeZone: () -> TimeZone
    /// Rows whose dates came, drawn again.
    var onRead: (Set<DiskPath>) -> Void = { _ in }
    /// A listing read for Date Taken in a zone no longer this Mac's, to be read again (`readAgainIfReadInAnotherZone`).
    var onListingReadInAnotherZone: (String) -> Void = { _ in }

    /// The pictures whose dates taken were asked for since the folder was last listed: one in iCloud only is asked for
    /// again only after the next listing.
    private var askedThisListing = Set<DiskPath>()
    /// The photos whose dates taken were asked for and aren't read yet, in the order they were asked (the rows on
    /// screen first). Forgotten with the folder (`forgetWanted`).
    private var wanted: [DiskPath: PreviewFactsReading.Wanted] = [:]
    private var order: [DiskPath] = []
    private var flushQueued = false
    private lazy var pictures: PreviewFactsReading = {
        let reading = PreviewFactsReading()
        reading.onRead = { [weak self] read in
            guard let self else { return }
            for item in read { self.wanted[item.key] = nil }
            self.order.removeAll { self.wanted[$0] == nil }
            self.onRead(Set(read.map(\.key)))
        }
        return reading
    }()

    private var movies: [DiskPath: (stamp: MovieStamp, date: Date?)] = [:]
    /// The movies asked for and not read yet, each with the time and size it had when asked.
    private var moviesWanted: [DiskPath: MovieStamp] = [:]
    /// The read under way, by its generation; its cancel stops it as the folder is left.
    private var moviesRead: (generation: Int, cancel: ReadCancel)?
    private var moviesGeneration = 0
    /// Movies said to have changed while the read under way asked for them: its answers for them may be from before,
    /// so they are kept wanted and read once more.
    private var moviesDoubted = Set<DiskPath>()

    /// The folder and zone last read again for (`readAgainIfReadInAnotherZone`), while its listings still came in
    /// another zone.
    private var readAgainInZone: (DiskPath, String)?

    init(sidecarFiles: @escaping (DiskPath) -> [DirectoryEntry], timeZone: @escaping () -> TimeZone) {
        self.sidecarFiles = sidecarFiles
        self.timeZone = timeZone
    }

    isolated deinit {
        moviesRead?.cancel.cancel()
    }

    /// When the item was taken, as read so far: a picture's or a movie's own date, and none for anything else or a file
    /// without the date. One not known yet is asked for, and its row drawn again as it comes (`onRead`).
    func dateTaken(of entry: DirectoryEntry) -> Date? {
        guard !entry.isDirectoryLike, DatesTaken.hasDateTaken(fileExtension: entry.fileExtension) else { return nil }
        guard PreviewFacts.kind(ofExtension: entry.fileExtension) == .picture else { return movieDateTaken(of: entry) }
        let key = DiskPath(entry.path)
        switch PreviewFactsCache.shared.known(key, PreviewFactsCache.Stamp(entry, sidecars: sidecarFiles(key))) {
        case .read(let facts): return facts?.dateTaken(in: timeZone())
        case .forNow(let facts):
            // Its own date, if any, for now; read again once a new listing may have brought it down, as Previews reads
            // it, but once a listing, so the rows drawn again as dates come don't ask for it over and over.
            if askedThisListing.insert(key).inserted { ask(key, entry) }
            return facts?.dateTaken(in: timeZone())
        case .unknown:
            askedThisListing.insert(key)
            ask(key, entry)
            return nil
        }
    }

    private func ask(_ key: DiskPath, _ entry: DirectoryEntry) {
        guard wanted[key] == nil else { return }
        wanted[key] = .init(entry, key: key, sidecars: sidecarFiles(key))
        order.append(key)
        guard !flushQueued else { return }
        flushQueued = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.flushQueued = false
            self.pictures.read(self.order.compactMap { self.wanted[$0] })
        }
    }

    /// A movie's date taken, for the List's column: read off the main thread with the others asked for, kept for the
    /// time and size the file had when asked, and asked again when they differ (the file replaced) or by the next
    /// listing when it had none (a file in iCloud only may have come down since).
    private func movieDateTaken(of entry: DirectoryEntry) -> Date? {
        let key = DiskPath(entry.path)
        let stamp = MovieStamp(modifiedMs: entry.modifiedMs, sizeBytes: entry.sizeBytes)
        if let known = movies[key], known.stamp == stamp { return known.date }
        if moviesWanted.updateValue(stamp, forKey: key) != stamp { readMoviesSoon() }
        return nil
    }

    /// The movies of `keys` may have changed though their time and size didn't: what was read of them goes, and a read
    /// of them under way is let answer for them no longer. `andUnstamped`: so are those read with no time of their own
    /// (a link's, whose size, when an order by size gives one, is what it leads to's).
    func doubtMovies(_ keys: Set<DiskPath>, andUnstamped: Bool = false) {
        movies = movies.filter { key, kept in
            kept.date != nil && !keys.contains(key) && !(andUnstamped && kept.stamp.modifiedMs == nil)
        }
        guard moviesRead != nil else { return }
        for (key, stamp) in moviesWanted where keys.contains(key) || (andUnstamped && stamp.modifiedMs == nil) {
            moviesDoubted.insert(key)
        }
    }

    /// The movies asked for are read as one list once the main loop turns, and their rows drawn again; an answer is
    /// kept only for the file as it was when asked, and nothing holds the pane while the read runs.
    private func readMoviesSoon() {
        guard moviesRead == nil else { return }
        moviesGeneration &+= 1
        let generation = moviesGeneration
        let cancel = ReadCancel()
        moviesRead = (generation, cancel)
        let zone = timeZone()
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let asked = self?.moviesAsked(generation: generation, cancel: cancel) else { return }
            let paths = asked.map(\.0.string)
            let read = await BlockingWork.runUnlessCancelled(qos: .utility) {
                DatesTaken.readMillisecondsIfNotCancelled(paths, timeZone: zone, qos: .utility, cancel: cancel)
            }
            guard let self, self.moviesRead?.generation == generation else { return }
            self.moviesRead = nil
            guard !cancel.isCancelled, let values = read ?? nil else { return }
            let doubted = self.moviesDoubted
            self.moviesDoubted.removeAll()
            for ((key, stamp), ms) in zip(asked, values) where self.moviesWanted[key] == stamp {
                guard !doubted.contains(key) else { continue }
                self.moviesWanted[key] = nil
                self.movies[key] = (
                    stamp, DateFilter.plausible(ms).map { Date(timeIntervalSince1970: Double($0) / 1000) }
                )
            }
            self.onRead(Set(asked.map(\.0)))
            if !self.moviesWanted.isEmpty { self.readMoviesSoon() }
        }
    }

    /// What the read of `generation` asks for, as it begins: nil, touching nothing, when it was stopped or replaced
    /// meanwhile (the doubts are the read under way's), or when nothing is wanted any longer.
    private func moviesAsked(generation: Int, cancel: ReadCancel) -> [(DiskPath, MovieStamp)]? {
        guard moviesRead?.generation == generation, !cancel.isCancelled else { return nil }
        moviesDoubted.removeAll()
        let asked = moviesWanted.map { ($0.key, $0.value) }
        guard !asked.isEmpty else {
            moviesRead = nil
            return nil
        }
        return asked
    }

    /// A listing read for Date Taken in a zone no longer this Mac's (the zone changed while it was read, on the way to
    /// another folder too) is read again, once for the folder and zone, so it can't stand nor be asked for over and
    /// over when the read can't be in this zone. A listing read in this zone, or with no Date Taken, ends that once:
    /// the same folder and zone asked for again later, after another change of zone, is read again too.
    func readAgainIfReadInAnotherZone(_ folder: String, _ reads: ListingReads) {
        let zoneID = timeZone().identifier
        guard let readIn = reads.dateTakenTimeZoneID, readIn != zoneID else {
            readAgainInZone = nil
            return
        }
        let asked = (DiskPath(folder), zoneID)
        guard readAgainInZone.map({ $0 != asked }) ?? true else { return }
        readAgainInZone = asked
        onListingReadInAnotherZone(folder)
    }

    /// The folder was listed again: a picture's date for now is asked for again, once.
    func listingReadAgain() {
        askedThisListing.removeAll()
    }

    /// The movies' dates go, and their read stops: the folder left, or the time zone changed.
    func forgetMovies() {
        moviesRead?.cancel.cancel()
        moviesRead = nil
        movies.removeAll()
        moviesWanted.removeAll()
        moviesDoubted.removeAll()
    }

    /// Another folder: the dates asked for in the last one are no longer wanted, and their read stops.
    func forgetWanted() {
        askedThisListing.removeAll()
        forgetMovies()
        guard !wanted.isEmpty else { return }
        wanted = [:]
        order = []
        pictures.stop()
    }

    var hasAskedThisListingForTests: Bool { !askedThisListing.isEmpty }

    func markAskedThisListingForTests(_ key: DiskPath) {
        askedThisListing.insert(key)
    }
}
