import BrowseyFoundation
import Foundation
import ImageIO
import os

/// When photos were taken, for renaming by date, and for the order, the groups and the List's column of Date Taken.
public enum DatesTaken {
    /// One answer per path, in order: "2026-05-14T18:02:11" on the clock of this Mac, or nil when the item has no
    /// such date (it isn't a photo, has no metadata, or can't be read). Reading many files takes a while, and a disk
    /// may stop answering, so it runs as `BlockingWork`. The photos are read a few at a time, and a date read before
    /// for the same version of a file (a folder sorted by Date Taken) is not read again.
    public static func read(_ paths: [String]) async -> [String?] {
        await BlockingWork.run { readLocals(paths) }
    }

    /// The date an order or groups by Date Taken go by, in milliseconds since 1970: when the photo was taken, as its
    /// EXIF says (DateTimeOriginal, else DateTimeDigitized), the camera's clock read on this Mac's (`milliseconds(local:)`);
    /// for anything else, or a photo without the date, `createdMs`, the file's creation date. Only the file's header is read, never its picture, and a file whose data is in iCloud
    /// only is not read at all, so nothing is downloaded.
    public static func milliseconds(of path: String, createdMs: Int64?) -> Int64? {
        takenMilliseconds(path) ?? createdMs
    }

    /// When the photo at `path` was taken, in milliseconds since 1970; nil for anything else. A file's header is read
    /// once for each version of it (`Version`): a folder sorted or grouped by Date Taken is listed again at every change
    /// in it, as each tag a cull puts on, and its photos' dates are then known without opening them again.
    public static func takenMilliseconds(_ path: String) -> Int64? {
        var calendar: Calendar?
        return takenMilliseconds(path, timeZone: .current, calendar: &calendar)
    }

    /// `takenMilliseconds` interpreted in `timeZone`, reusing `calendar` across a batch when a conversion is needed.
    static func takenMilliseconds(_ path: String, timeZone: TimeZone) -> Int64? {
        var calendar: Calendar?
        return takenMilliseconds(path, timeZone: timeZone, calendar: &calendar)
    }

    /// Whether a file with this extension can have a date taken, so it is worth reading: anything else has none.
    public static func hasDateTaken(fileExtension: String) -> Bool {
        PreviewFacts.kind(ofExtension: fileExtension) == .picture
    }

    private static func isPicturePath(_ path: String) -> Bool {
        hasDateTaken(fileExtension: String(NodePath.extname(path).dropFirst()))
    }

    private static func calendar(for timeZone: TimeZone, cached: inout Calendar?) -> Calendar {
        if let cached { return cached }
        var made = Calendar(identifier: .gregorian)
        made.timeZone = timeZone
        cached = made
        return made
    }

    /// When the photo at `path` was taken, in milliseconds since 1970 in `timeZone`. Warm hits in the same zone need
    /// no calendar work at all; a zone change converts the kept local string outside the lock and updates the entry
    /// only if the same file version is still kept.
    private static func takenMilliseconds(_ path: String, timeZone: TimeZone, calendar cached: inout Calendar?)
        -> Int64?
    {
        guard isPicturePath(path) else { return nil }
        var info = stat()
        guard stat(path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        let version = Version(info)
        let key = DiskPath(path)
        if let known = knownDates.withLock({ $0.read(key) }), known.version == version {
            guard let local = known.local else { return nil }
            if known.timeZone == timeZone { return known.milliseconds }
            let ms = milliseconds(local: local, calendar: calendar(for: timeZone, cached: &cached))
            knownDates.withLock { cache in
                if var current = cache.read(key), current.version == version {
                    current.milliseconds = ms
                    current.timeZone = timeZone
                    _ = cache.write(current, for: key)
                }
            }
            return ms
        }
        let local = taken(fromExif: exif(DiskPath(path).url(isDirectory: false)))?.local
        let ms = local.flatMap { milliseconds(local: $0, calendar: calendar(for: timeZone, cached: &cached)) }
        knownDates.withLock {
            _ = $0.write(Known(version: version, local: local, milliseconds: ms, timeZone: timeZone), for: key)
        }
        return ms
    }

    /// The date the photo at `path` was taken as the camera wrote it (`Known.local`), read once for each version of
    /// the file; nil when it isn't a photo or can't be looked at, and nil inside when it has no date. A file whose data
    /// is in iCloud only is not read: reading its header would download it.
    private static func knownLocal(_ path: String) -> String?? {
        guard isPicturePath(path) else { return nil }
        var info = stat()
        guard stat(path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        let version = Version(info)
        let key = DiskPath(path)
        if let known = knownDates.withLock({ $0.read(key) }), known.version == version {
            return .some(known.local)
        }
        let local = taken(fromExif: exif(DiskPath(path).url(isDirectory: false)))?.local
        knownDates.withLock { cache in
            if let current = cache.read(key), current.version == version {
                // Keep a same-version entry written concurrently (for example with converted milliseconds).
                return
            }
            _ = cache.write(Known(version: version, local: local, milliseconds: nil, timeZone: nil), for: key)
        }
        return .some(local)
    }

    /// Reads the local EXIF dates of `paths` (the photos among them) in one widened pass, skipping calendar work.
    private static func readLocals(_ paths: [String]) -> [String?] {
        let photoIndices = paths.indices.filter { isPicturePath(paths[$0]) }
        var results = [String?](repeating: nil, count: paths.count)
        guard !photoIndices.isEmpty else { return results }
        if photoIndices.count == 1 {
            let index = photoIndices[0]
            results[index] = knownLocal(paths[index]) ?? nil
            return results
        }
        let collected = OSAllocatedUnfairLock(initialState: [[(Int, String?)]]())
        BlockingWork.widened(to: min(readAheadAtOnce, photoIndices.count), qos: .userInitiated) { worker, workers in
            var localResults: [(Int, String?)] = []
            localResults.reserveCapacity(photoIndices.count / workers + 1)
            for position in stride(from: worker, to: photoIndices.count, by: workers) {
                let index = photoIndices[position]
                localResults.append((index, knownLocal(paths[index]) ?? nil))
            }
            let batch = localResults
            collected.withLock { $0.append(batch) }
        }
        for batch in collected.withLock({ $0 }) {
            for (index, value) in batch { results[index] = value }
        }
        return results
    }

    /// Reads the dates taken of `paths` (the photos among them) in one widened pass, returning milliseconds per path
    /// in the same order: a listing or search value pass uses the answers directly without a second stat or cache hit.
    static func readMilliseconds(
        _ paths: [String], timeZone: TimeZone = .current, qos: DispatchQoS.QoSClass = .userInitiated
    ) -> [Int64?] {
        readMillisecondsIfNotCancelled(paths, timeZone: timeZone, qos: qos, cancel: nil) ?? []
    }

    /// Reads the dates taken of `paths` (the photos among them) in one widened pass, stopping early and returning nil
    /// when `cancel` is tripped so unvisited slots are never published as known nils.
    public static func readMillisecondsIfNotCancelled(
        _ paths: [String], timeZone: TimeZone = .current, qos: DispatchQoS.QoSClass = .userInitiated,
        cancel: ReadCancel?
    ) -> [Int64?]? {
        if cancel?.isCancelled == true { return nil }
        let photoIndices = paths.indices.filter { isPicturePath(paths[$0]) }
        var results = [Int64?](repeating: nil, count: paths.count)
        guard !photoIndices.isEmpty else { return results }
        if photoIndices.count == 1 {
            if cancel?.isCancelled == true { return nil }
            let index = photoIndices[0]
            var cached: Calendar?
            results[index] = takenMilliseconds(paths[index], timeZone: timeZone, calendar: &cached)
            return cancel?.isCancelled == true ? nil : results
        }
        let collected = OSAllocatedUnfairLock(initialState: [[(Int, Int64?)]]())
        BlockingWork.widened(to: min(readAheadAtOnce, photoIndices.count), qos: qos) { worker, workers in
            var cached: Calendar?
            var localResults: [(Int, Int64?)] = []
            localResults.reserveCapacity(photoIndices.count / workers + 1)
            for position in stride(from: worker, to: photoIndices.count, by: workers) {
                if cancel?.isCancelled == true { return }
                let index = photoIndices[position]
                localResults.append((index, takenMilliseconds(paths[index], timeZone: timeZone, calendar: &cached)))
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

    /// Reads the dates taken of `paths` (the photos among them) a few at a time, into those kept, so a listing sorted or
    /// grouped by Date Taken then finds each one known: one file after another, 10,000 JPEGs took about 8 s before the
    /// list came; the disk answers several reads at once nearly as fast as one. Called from work that runs as
    /// `BlockingWork`, whose places the threads beyond the caller's are counted against (`widened`), so a disk that
    /// stops answering holds no more threads than the lane allows.
    public static func readAhead(_ paths: [String]) {
        let photos = paths.filter(isPicturePath)
        guard photos.count > 1 else { return }
        _ = readMilliseconds(photos)
    }

    /// How many photos' headers are read at once ahead of a listing.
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

    /// The date taken a version of a file has, kept as the camera wrote it alongside the milliseconds last computed
    /// for a concrete time zone, so repeated listings in the same zone need no calendar conversion.
    struct Known {
        var version: Version
        var local: String?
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

    /// "2026-05-14T18:02:11" on this Mac's clock, in milliseconds since 1970. A photo's time is the camera's clock as
    /// it showed it where it was taken, never moved into this Mac's zone: 15:00 abroad reads 15:00 here (the owner,
    /// 2026-11-29), and the Info panel says the offset the camera wrote beside it.
    public static func milliseconds(local: String) -> Int64? {
        milliseconds(local: local, timeZone: .current)
    }

    static func milliseconds(local: String, timeZone: TimeZone) -> Int64? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return milliseconds(local: local, calendar: calendar)
    }

    private static func milliseconds(local: String, calendar: Calendar) -> Int64? {
        let parts = local.split { $0 == "-" || $0 == "T" || $0 == ":" }.compactMap { Int($0) }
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
