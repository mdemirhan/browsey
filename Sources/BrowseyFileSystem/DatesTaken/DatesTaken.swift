import BrowseyFoundation
import Foundation
import ImageIO
import os

/// When pictures and movies were taken, for renaming by date, and for the order, the groups and the List's column of
/// Date Taken. Only the file says it: a picture's EXIF, a movie's metadata (`MovieDates`), never a date the file system
/// keeps. Anything else has none.
public enum DatesTaken {
    /// One answer per path, in order: "2026-05-14T18:02:11" on the clock of this Mac, or nil when the item has no
    /// such date (it isn't a picture or a movie, has no metadata, or can't be read). Reading many files takes a while,
    /// and a disk may stop answering, so it runs as `BlockingWork`. The files are read a few at a time, and a date read
    /// before for the same version of a file (a folder sorted by Date Taken) is not read again.
    public static func read(_ paths: [String]) async -> [String?] {
        await BlockingWork.run { readLocals(paths) }
    }

    /// Whether a file of this extension (without its dot, any case) can have a Date Taken: a picture or a movie, as its
    /// category says. Anything else has none, and is never read for one.
    public static func hasDateTaken(fileExtension: String) -> Bool {
        readKind(fileExtension: fileExtension) != nil
    }

    /// When the picture or movie at `path` was taken, in milliseconds since 1970; nil for anything else. A file's
    /// header is read once for each version of it (`Version`): a folder sorted or grouped by Date Taken is listed again
    /// at every change in it, as each tag a cull puts on, and its dates are then known without opening the files again.
    public static func takenMilliseconds(_ path: String) -> Int64? {
        var calendar: Calendar?
        return takenMilliseconds(path, timeZone: .current, calendar: &calendar, cancel: nil) ?? nil
    }

    /// `takenMilliseconds` interpreted in `timeZone`, reusing `calendar` across a batch when a conversion is needed.
    static func takenMilliseconds(_ path: String, timeZone: TimeZone) -> Int64? {
        var calendar: Calendar?
        return takenMilliseconds(path, timeZone: timeZone, calendar: &calendar, cancel: nil) ?? nil
    }

    /// What a file is read as for its date taken.
    enum ReadKind {
        /// Its EXIF, with ImageIO.
        case picture
        /// Its metadata, with AVFoundation (`MovieDates`).
        case movie
    }

    static func readKind(fileExtension: String) -> ReadKind? {
        guard !fileExtension.isEmpty else { return nil }
        switch FileCategory.of(fileExtension: fileExtension, isFolder: false) {
        case .pictures: return .picture
        case .movies: return .movie
        default: return nil
        }
    }

    private static func readKind(ofPath path: String) -> ReadKind? {
        readKind(fileExtension: String(NodePath.extname(path).dropFirst()))
    }

    private static func mayHaveDateTaken(_ path: String) -> Bool { readKind(ofPath: path) != nil }

    private static func calendar(for timeZone: TimeZone, cached: inout Calendar?) -> Calendar {
        if let cached { return cached }
        var made = Calendar(identifier: .gregorian)
        made.timeZone = timeZone
        cached = made
        return made
    }

    /// A date taken as the file gives it.
    enum Taken: Hashable, Sendable {
        /// The camera's clock as it showed it, "2026-05-14T18:02:11": a picture's EXIF, a movie's own creation date.
        /// It is read on this Mac's clock whatever offset the camera wrote (`milliseconds(local:)`).
        case clock(String)
        /// A moment, in milliseconds since 1970: a movie header's creation time, which is in UTC. It is shown on this
        /// Mac's clock, as the file system's dates are.
        case moment(Int64)

        /// In milliseconds since 1970, with `calendar` in the zone asked for; nil for a clock no calendar shows.
        func milliseconds(_ calendar: Calendar) -> Int64? {
            switch self {
            case .clock(let local): DatesTaken.milliseconds(local: local, calendar: calendar)
            case .moment(let ms): ms
            }
        }

        /// As "2026-05-14T18:02:11" on the clock of `calendar`'s zone: a moment moved into it, a camera's clock as it
        /// was.
        func local(_ calendar: Calendar) -> String {
            switch self {
            case .clock(let local): return local
            case .moment(let ms):
                let parts = calendar.dateComponents(
                    [.year, .month, .day, .hour, .minute, .second],
                    from: Date(timeIntervalSince1970: Double(ms) / 1000))
                func pad(_ value: Int?, _ width: Int) -> String {
                    let text = String(value ?? 0)
                    return String(repeating: "0", count: max(0, width - text.count)) + text
                }
                return "\(pad(parts.year, 4))-\(pad(parts.month, 2))-\(pad(parts.day, 2))T"
                    + "\(pad(parts.hour, 2)):\(pad(parts.minute, 2)):\(pad(parts.second, 2))"
            }
        }
    }

    /// The date taken of the file at `path`, read from it; `.some(nil)` when it has none, nil when the read was stopped
    /// by `cancel` (a movie's, which AVFoundation answers in its own time) and nothing is known. A file whose data is in
    /// iCloud only is never handed here.
    private static func readTaken(_ path: String, _ kind: ReadKind, cancel: ReadCancel?) -> Taken?? {
        let url = DiskPath(path).url(isDirectory: false)
        switch kind {
        case .picture:
            return .some(taken(fromExif: exif(url)).map { .clock($0.local) })
        case .movie:
            return MovieDates.taken(url, cancel: cancel)
        }
    }

    /// When the file at `path` was taken, in milliseconds since 1970 in `timeZone`; `.some(nil)` when it has none, nil
    /// when `cancel` stopped the read. Warm hits in the same zone need no calendar work at all; a zone change converts
    /// the kept date outside the lock and updates the entry only if the same file version is still kept. A file whose
    /// data is in iCloud only is not read: reading its header would download it.
    private static func takenMilliseconds(
        _ path: String, timeZone: TimeZone, calendar cached: inout Calendar?, cancel: ReadCancel?
    ) -> Int64?? {
        guard let kind = readKind(ofPath: path) else { return .some(nil) }
        var info = stat()
        // A folder or a link to one named like a picture has none, and isn't handed to ImageIO or AVFoundation.
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_flags & UInt32(SF_DATALESS) == 0
        else { return .some(nil) }
        let version = Version(info)
        let key = DiskPath(path)
        if let known = knownDates.withLock({ $0.read(key) }), known.version == version {
            guard let taken = known.taken else { return .some(nil) }
            if known.timeZone == timeZone { return .some(known.milliseconds) }
            let ms = taken.milliseconds(calendar(for: timeZone, cached: &cached))
            knownDates.withLock { cache in
                if var current = cache.read(key), current.version == version {
                    current.milliseconds = ms
                    current.timeZone = timeZone
                    _ = cache.write(current, for: key)
                }
            }
            return .some(ms)
        }
        guard let read = readTaken(path, kind, cancel: cancel) else { return nil }
        let ms = read.flatMap { $0.milliseconds(calendar(for: timeZone, cached: &cached)) }
        knownDates.withLock {
            _ = $0.write(Known(version: version, taken: read, milliseconds: ms, timeZone: timeZone), for: key)
        }
        return .some(ms)
    }

    /// The date the file at `path` was taken on this Mac's clock (`Taken.local`), read once for each version of the
    /// file; nil when it can't have one or can't be looked at, and nil inside when it has none. A file whose data is in
    /// iCloud only is not read: reading its header would download it.
    private static func knownLocal(_ path: String, calendar cached: inout Calendar?) -> String?? {
        guard let kind = readKind(ofPath: path) else { return nil }
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_flags & UInt32(SF_DATALESS) == 0
        else { return nil }
        let version = Version(info)
        let key = DiskPath(path)
        let calendar = calendar(for: .current, cached: &cached)
        if let known = knownDates.withLock({ $0.read(key) }), known.version == version {
            return .some(known.taken?.local(calendar))
        }
        // A read that gave no answer in time knows nothing: none for now, kept for no version.
        guard let read = readTaken(path, kind, cancel: nil) else { return .some(nil) }
        knownDates.withLock { cache in
            if let current = cache.read(key), current.version == version {
                // Keep a same-version entry written concurrently (for example with converted milliseconds).
                return
            }
            _ = cache.write(Known(version: version, taken: read, milliseconds: nil, timeZone: nil), for: key)
        }
        return .some(read?.local(calendar))
    }

    /// Reads the local dates taken of `paths` (the pictures and movies among them) in one widened pass.
    private static func readLocals(_ paths: [String]) -> [String?] {
        let dated = paths.indices.filter { mayHaveDateTaken(paths[$0]) }
        var results = [String?](repeating: nil, count: paths.count)
        guard !dated.isEmpty else { return results }
        if dated.count == 1 {
            let index = dated[0]
            var cached: Calendar?
            results[index] = knownLocal(paths[index], calendar: &cached) ?? nil
            return results
        }
        let collected = OSAllocatedUnfairLock(initialState: [[(Int, String?)]]())
        BlockingWork.widened(to: min(readAheadAtOnce, dated.count), qos: .userInitiated) { worker, workers in
            var cached: Calendar?
            var localResults: [(Int, String?)] = []
            localResults.reserveCapacity(dated.count / workers + 1)
            for position in stride(from: worker, to: dated.count, by: workers) {
                let index = dated[position]
                localResults.append((index, knownLocal(paths[index], calendar: &cached) ?? nil))
            }
            let batch = localResults
            collected.withLock { $0.append(batch) }
        }
        for batch in collected.withLock({ $0 }) {
            for (index, value) in batch { results[index] = value }
        }
        return results
    }

    /// Reads the dates taken of `paths` (the pictures and movies among them) in one widened pass, returning
    /// milliseconds per path in the same order: a listing or search value pass uses the answers directly without a
    /// second stat or cache hit.
    static func readMilliseconds(
        _ paths: [String], timeZone: TimeZone = .current, qos: DispatchQoS.QoSClass = .userInitiated
    ) -> [Int64?] {
        readMillisecondsIfNotCancelled(paths, timeZone: timeZone, qos: qos, cancel: nil) ?? []
    }

    /// Reads the dates taken of `paths` (the pictures and movies among them) in one widened pass, stopping early and
    /// returning nil when `cancel` is tripped so unvisited slots are never published as known nils. A movie's read
    /// under way when it is tripped is let go at once (`MovieDates`).
    public static func readMillisecondsIfNotCancelled(
        _ paths: [String], timeZone: TimeZone = .current, qos: DispatchQoS.QoSClass = .userInitiated,
        cancel: ReadCancel?
    ) -> [Int64?]? {
        if cancel?.isCancelled == true { return nil }
        let dated = paths.indices.filter { mayHaveDateTaken(paths[$0]) }
        var results = [Int64?](repeating: nil, count: paths.count)
        guard !dated.isEmpty else { return results }
        if dated.count == 1 {
            let index = dated[0]
            var cached: Calendar?
            // A read that gave no answer without being stopped knows nothing: none for now, read again next time.
            results[index] =
                takenMilliseconds(paths[index], timeZone: timeZone, calendar: &cached, cancel: cancel) ?? nil
            return cancel?.isCancelled == true ? nil : results
        }
        let collected = OSAllocatedUnfairLock(initialState: [[(Int, Int64?)]]())
        BlockingWork.widened(to: min(readAheadAtOnce, dated.count), qos: qos) { worker, workers in
            var cached: Calendar?
            var localResults: [(Int, Int64?)] = []
            localResults.reserveCapacity(dated.count / workers + 1)
            for position in stride(from: worker, to: dated.count, by: workers) {
                if cancel?.isCancelled == true { return }
                let index = dated[position]
                // A read that gave no answer without being stopped knows nothing: none for now, read again next time.
                let ms = takenMilliseconds(paths[index], timeZone: timeZone, calendar: &cached, cancel: cancel)
                if ms == nil, cancel?.isCancelled == true { return }
                localResults.append((index, ms ?? nil))
            }
            if cancel?.isCancelled == true { return }
            let batch = localResults
            collected.withLock { $0.append(batch) }
        }
        if cancel?.isCancelled == true { return nil }
        for batch in collected.withLock({ $0 }) {
            for (index, value) in batch { results[index] = value }
        }
        return results
    }

    /// Reads the dates taken of `paths` (the pictures and movies among them) a few at a time, into those kept, so a
    /// listing sorted or grouped by Date Taken then finds each one known: one file after another, 10,000 JPEGs took
    /// about 8 s before the list came; the disk answers several reads at once nearly as fast as one. Called from work
    /// that runs as `BlockingWork`, whose places the threads beyond the caller's are counted against (`widened`), so a
    /// disk that stops answering holds no more threads than the lane allows.
    public static func readAhead(_ paths: [String]) {
        let dated = paths.filter(mayHaveDateTaken)
        guard dated.count > 1 else { return }
        _ = readMilliseconds(dated)
    }

    /// How many files' headers are read at once ahead of a listing.
    static let readAheadAtOnce = 4

    /// A version of a file: its modification time to the nanosecond, its size and its file number. Its date taken
    /// is read again when any of them changes.
    struct Version: Hashable {
        var seconds: Int
        var nanoseconds: Int
        var size: Int64
        var file: UInt64

        init(_ info: stat) {
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
            size = info.st_size
            file = info.st_ino
        }
    }

    /// The date taken a version of a file has, kept as the file gives it alongside the milliseconds last computed
    /// for a concrete time zone, so repeated listings in the same zone need no calendar conversion.
    struct Known {
        var version: Version
        var taken: Taken?
        var milliseconds: Int64?
        var timeZone: TimeZone?
    }

    /// The dates taken read, by exact path, the most recently asked kept: about 450 bytes each with the path and the
    /// cache's own bookkeeping, so some 45 MB when full. Half go when macOS is short of memory (`relievesMemoryPressure`).
    private static let knownDates = OSAllocatedUnfairLock(uncheckedState: LRUCache<DiskPath, Known>(capacity: 100_000))

    /// Whether a date is kept for `path`, for a test.
    static func isKnown(_ path: String) -> Bool { knownDates.withLock { $0.contains(DiskPath(path)) } }

    /// The cached entry for `path`, for a test.
    static func knownEntry(_ path: String) -> Known? { knownDates.withLock { $0.read(DiskPath(path)) } }

    /// Lets go of the oldest half of the dates kept, however short memory is: they are no pictures, and each one gone
    /// costs only a header read when its folder is sorted by Date Taken again.
    static func relieve(_ level: MemoryPressureLevel) {
        knownDates.withLock { $0.keepNewest($0.count / 2) }
    }

    /// Signs the dates kept up with `pressure`, for the app's life: called once at launch.
    @MainActor public static func relievesMemoryPressure(_ pressure: MemoryPressure = .shared) {
        pressure.subscribe(pressureOwner) { relieve($0) }
    }

    /// What signs the dates up: it lives as long as the app.
    private final class PressureOwner: Sendable {}
    private static let pressureOwner = PressureOwner()

    /// When a photo was taken, as its EXIF writes it: DateTimeOriginal, else DateTimeDigitized, as
    /// "2026-05-14T18:02:11", and the offset from UTC the camera wrote with it ("+03:00"), if it wrote one.
    public static func taken(fromExif exif: [CFString: Any]?) -> (local: String, offset: String?)? {
        guard let exif else { return nil }
        if let local = localDate(fromExif: exif[kCGImagePropertyExifDateTimeOriginal]) {
            return (local, (exif[kCGImagePropertyExifOffsetTimeOriginal] as? String).flatMap(validOffset))
        }
        guard let local = localDate(fromExif: exif[kCGImagePropertyExifDateTimeDigitized]) else { return nil }
        return (local, (exif[kCGImagePropertyExifOffsetTimeDigitized] as? String).flatMap(validOffset))
    }

    private static func validOffset(_ offset: String) -> String? { timeZone(offset: offset) == nil ? nil : offset }

    /// When a movie was taken, as its own creation date writes it in ISO 8601 (QuickTime's
    /// `com.apple.quicktime.creationdate`, "2026-05-14T18:02:11+0300"): "2026-05-14T18:02:11", the camera's clock, and
    /// the offset from UTC it wrote with it as EXIF writes one ("+03:00"; "Z" is "+00:00"), if it wrote one. Fractions
    /// of a second are dropped. Nil for anything that isn't a date and a time to the second.
    public static func taken(fromMovieDate text: String) -> (local: String, offset: String?)? {
        let bytes = Array(text.utf8)
        guard bytes.count >= 19, bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-"),
            bytes[10] == UInt8(ascii: "T") || bytes[10] == UInt8(ascii: " "), bytes[13] == UInt8(ascii: ":"),
            bytes[16] == UInt8(ascii: ":"), let local = localDate(fromExif: text)
        else { return nil }
        var rest = bytes[19...]
        if rest.first == UInt8(ascii: ".") {
            rest = rest.dropFirst().drop { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
        }
        return (local, movieOffset(Array(rest)))
    }

    /// "+03:00", "+0300", "+03" or "Z" as EXIF writes an offset ("+03:00"); nil for anything else.
    private static func movieOffset(_ bytes: [UInt8]) -> String? {
        if bytes == [UInt8(ascii: "Z")] { return "+00:00" }
        guard let sign = bytes.first, sign == UInt8(ascii: "+") || sign == UInt8(ascii: "-") else { return nil }
        let digits = bytes.dropFirst().filter { $0 != UInt8(ascii: ":") }
        guard digits.count == 4 || digits.count == 2,
            bytes.count == 1 + digits.count || (bytes.count == 6 && bytes[3] == UInt8(ascii: ":")),
            digits.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) })
        else { return nil }
        let hours = String(decoding: digits.prefix(2), as: UTF8.self)
        let minutes = digits.count == 4 ? String(decoding: digits.suffix(2), as: UTF8.self) : "00"
        return validOffset("\(String(decoding: [sign], as: UTF8.self))\(hours):\(minutes)")
    }

    /// "2026-05-14T18:02:11" on this Mac's clock, in milliseconds since 1970. A photo's time is the camera's clock as
    /// it showed it where it was taken, never moved into this Mac's zone: 15:00 abroad reads 15:00 here (the owner,
    /// 2026-11-29), and the Info panel says the offset the camera wrote beside it.
    public static func milliseconds(local: String) -> Int64? {
        milliseconds(local: local, timeZone: .current)
    }

    /// The camera's clock `local` kept as a clock time (`PreviewFacts.takenClockMs`): the milliseconds since 1970 that
    /// the same clock time is in UTC; nil for a date no clock shows.
    static func clockMilliseconds(local: String) -> Int64? {
        milliseconds(local: local, timeZone: .gmt)
    }

    /// The clock time `clockMs` (`clockMilliseconds(local:)`) read in `timeZone`, as `milliseconds(local:)` reads one:
    /// its parts taken in UTC and put together again in `timeZone`.
    static func milliseconds(clockMs: Int64, timeZone: TimeZone) -> Int64? {
        let parts = utcCalendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: Date(timeIntervalSince1970: Double(clockMs) / 1000))
        guard let year = parts.year, let month = parts.month, let day = parts.day, let hour = parts.hour,
            let minute = parts.minute, let second = parts.second
        else { return nil }
        return milliseconds(
            [year, month, day, hour, minute, second], calendar: zoneCalendars.withLock { $0.calendar(for: timeZone) })
    }

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// The calendar of the zone last asked for, made again only when another is.
    private static let zoneCalendars = OSAllocatedUnfairLock(initialState: ZoneCalendar())

    private struct ZoneCalendar {
        var made: Calendar?

        mutating func calendar(for timeZone: TimeZone) -> Calendar {
            if let made, made.timeZone == timeZone { return made }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            made = calendar
            return calendar
        }
    }

    static func milliseconds(local: String, timeZone: TimeZone) -> Int64? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return milliseconds(local: local, calendar: calendar)
    }

    private static func milliseconds(local: String, calendar: Calendar) -> Int64? {
        milliseconds(local.split { $0 == "-" || $0 == "T" || $0 == ":" }.compactMap { Int($0) }, calendar: calendar)
    }

    /// The year, month, day, hour, minute and second `parts` in `calendar`'s zone; nil for six parts no clock shows.
    private static func milliseconds(_ parts: [Int], calendar: Calendar) -> Int64? {
        guard parts.count == 6 else { return nil }
        // A date no clock shows (the 13th month, 25 o'clock, 31 February) is no date, rather than rolled into another.
        guard (1...12).contains(parts[1]), (1...31).contains(parts[2]), (0...23).contains(parts[3]),
            (0...59).contains(parts[4]), (0...60).contains(parts[5])
        else { return nil }
        let components = DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4], second: parts[5])
        guard let date = calendar.date(from: components),
            calendar.component(.month, from: date) == parts[1], calendar.component(.day, from: date) == parts[2]
        else { return nil }
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    /// EXIF's "+03:00" or "-05:30" as a time zone; nil for anything else.
    static func timeZone(offset: String) -> TimeZone? {
        let bytes = Array(offset.utf8)
        guard bytes.count == 6, bytes[0] == UInt8(ascii: "+") || bytes[0] == UInt8(ascii: "-"),
            bytes[3] == UInt8(ascii: ":"), let hours = Int(String(decoding: bytes[1..<3], as: UTF8.self)),
            let minutes = Int(String(decoding: bytes[4..<6], as: UTF8.self))
        else { return nil }
        let seconds = (hours * 3600 + minutes * 60) * (bytes[0] == UInt8(ascii: "-") ? -1 : 1)
        return TimeZone(secondsFromGMT: seconds)
    }

    /// "2026:05:14 18:02:11" (EXIF) becomes "2026-05-14T18:02:11"; nil for anything else.
    static func localDate(fromExif value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let bytes = Array(text.utf8)
        guard bytes.count >= 19 else { return nil }
        for position in [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15, 17, 18] {
            guard (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[position]) else { return nil }
        }
        // Cameras that don't know the date write zeros, or spaces.
        if bytes.starts(with: Array("0000".utf8)) { return nil }
        func part(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        // A date no clock shows (the 13th month, 31 February, 25 o'clock) is no date, for every reader of it alike.
        guard let year = Int(part(0..<4)), let month = Int(part(5..<7)), let day = Int(part(8..<10)),
            let hour = Int(part(11..<13)), let minute = Int(part(14..<16)), let second = Int(part(17..<19)),
            CivilDay(year: year, month: month, day: day).isValid, (0...23).contains(hour), (0...59).contains(minute),
            (0...60).contains(second)
        else { return nil }
        return "\(part(0..<4))-\(part(5..<7))-\(part(8..<10))T\(part(11..<13)):\(part(14..<16)):\(part(17..<19))"
    }

    /// The picture's EXIF, from its header only; nil when it has none or can't be read.
    private static func exif(_ url: URL) -> [CFString: Any]? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any]
        else { return nil }
        return properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
    }
}
