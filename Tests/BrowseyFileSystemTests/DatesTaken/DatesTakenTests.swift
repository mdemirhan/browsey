import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import ImageIO
import Testing

@testable import BrowseyFileSystem

@Suite struct DatesTakenTests {
    private func write(_ data: Data, _ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    /// taken.jpg with its DateTimeOriginal (its only date) replaced by `date`.
    private func photoDated(_ date: String, at url: URL) throws {
        var data = DatesTakenFixtures.taken
        let original = Data("2021:07:04 09:15:30".utf8)
        let range = try #require(data.range(of: original))
        data.replaceSubrange(range, with: Data(date.utf8))
        try write(data, url)
    }

    @Test func readsTheDateAPhotoWasTakenOnePerPath() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        try write(Data("not a photo".utf8), root.appending("notes.txt"))
        // A photo's extension with something else in it.
        try write(Data("not really a photo".utf8), root.appending("broken.jpg"))
        try write(DatesTakenFixtures.taken, root.appending("taken.jpg"))
        try write(DatesTakenFixtures.digitized, root.appending("digitized.jpg"))
        try write(DatesTakenFixtures.undated, root.appending("undated.jpg"))
        // A movie has one too: this one's header was made 2020-02-03 04:05:06 UTC, shown on this Mac's clock.
        try write(DatesTakenFixtures.clip, root.appending("clip.mov"))
        let names = [
            "taken.jpg", "digitized.jpg", "undated.jpg", "clip.mov", "notes.txt", "broken.jpg", "missing.jpg",
            "no extension",
        ]
        let answers = await DatesTaken.read(names.map { DiskPath(root.appending($0).path) })
        #expect(
            answers == [
                "2021-07-04T09:15:30", "2019-12-31T23:59:58", nil, Self.onThisMacsClock(1_580_702_706), nil, nil, nil,
                nil,
            ])
        #expect(await DatesTaken.read([]).isEmpty)
    }

    // Date Taken, as an order, groups and the List's column go by it: a photo's EXIF date, on this Mac's clock whatever
    // offset the camera wrote; anything else, and a photo without one, has none, whatever dates the disk keeps.
    @Test func dateTakenIsThePhotosOwnAndNothingElse() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        try write(DatesTakenFixtures.taken, root.appending("taken.jpg"))
        try write(DatesTakenFixtures.undated, root.appending("undated.jpg"))
        try write(Data("text".utf8), root.appending("notes.txt"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let local = try #require(
            calendar.date(from: DateComponents(year: 2021, month: 7, day: 4, hour: 9, minute: 15, second: 30)))
        let expected = Int64(local.timeIntervalSince1970 * 1000)
        #expect(DatesTaken.takenMilliseconds(DiskPath(root.appending("taken.jpg").path)) == expected)
        #expect(DatesTaken.takenMilliseconds(DiskPath(root.appending("undated.jpg").path)) == nil)
        #expect(DatesTaken.takenMilliseconds(DiskPath(root.appending("notes.txt").path)) == nil)
        #expect(DatesTaken.takenMilliseconds(DiskPath(root.appending("missing.jpg").path)) == nil)
        // The camera's clock is read on this Mac's, whatever offset it wrote: 09:15 abroad is 09:15 here. The offset is
        // kept beside it for the Info panel, a malformed one dropped.
        #expect(DatesTaken.milliseconds(local: "2021-07-04T09:15:30") == expected)
        // A date no clock shows is no date, not rolled into another.
        #expect(DatesTaken.milliseconds(local: "2024-13-45T25:61:61") == nil)
        #expect(DatesTaken.milliseconds(local: "2023-02-31T10:00:00") == nil)
        #expect(DatesTaken.milliseconds(local: "2024-02-29T10:00:00") != nil)
        let taken = DatesTaken.taken(fromExif: [
            kCGImagePropertyExifDateTimeOriginal: "2021:07:04 09:15:30",
            kCGImagePropertyExifOffsetTimeOriginal: "-05:30",
        ])
        #expect(taken?.local == "2021-07-04T09:15:30" && taken?.offset == "-05:30")
        let digitized = DatesTaken.taken(fromExif: [
            kCGImagePropertyExifDateTimeDigitized: "2021:07:04 09:15:30",
            kCGImagePropertyExifOffsetTimeDigitized: "3:00",
        ])
        #expect(digitized?.local == "2021-07-04T09:15:30" && digitized?.offset == nil)
        #expect(DatesTaken.taken(fromExif: [:]) == nil)
        #expect(DatesTaken.timeZone(offset: "03:00") == nil && DatesTaken.timeZone(offset: "+3:00") == nil)
    }

    // Sorted or grouped by Date Taken, a listing reads each photo's header: the photos by when they were taken, and a
    // photo without the date last, with none (never when it was made); with neither, nothing is read.
    @Test func aListingSortedOrGroupedByDateTakenReadsEachItemsDate() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        try write(DatesTakenFixtures.undated, root.appending("a undated.jpg"))
        try write(DatesTakenFixtures.taken, root.appending("b taken.jpg"))
        try write(DatesTakenFixtures.digitized, root.appending("c digitized.jpg"))
        let service = DirectoryService(
            fileSystem: NativeFileSystem(), cache: ResponseCache(), kinds: KindLabeler(describer: nil))
        let sorted = try await service.snapshot(
            path: DiskPath(root.url.path), sortBy: .dateTaken, sortDirection: .ascending, foldersFirst: false)
        #expect(sorted.entries.map(\.name) == ["c digitized.jpg", "b taken.jpg", "a undated.jpg"])
        #expect(sorted.entries[0].dateTakenMs != nil && sorted.entries[1].dateTakenMs != nil)
        #expect(sorted.entries[2].dateTakenMs == nil)
        // Descending too, the photo without the date stays last.
        let descending = try await service.snapshot(
            path: DiskPath(root.url.path), sortBy: .dateTaken, sortDirection: .descending, foldersFirst: false)
        #expect(descending.entries.map(\.name) == ["b taken.jpg", "c digitized.jpg", "a undated.jpg"])
        let grouped = try await service.snapshot(path: DiskPath(root.url.path), groupRead: .dateTaken)
        let taken = try #require(grouped.entries.first { $0.name == "b taken.jpg" })
        #expect(
            taken.groupTimeMs == DatesTaken.takenMilliseconds(taken.path) && taken.groupTimeMs != nil)
        let plain = try await service.snapshot(path: DiskPath(root.url.path))
        #expect(plain.entries.allSatisfy { $0.dateTakenMs == nil && $0.groupTimeMs == nil })
    }

    // A photo's header is read once a version: asked again as its folder is listed again, its date comes without the
    // file being opened; saved again with another date (a new modification time and size), it is read again.
    @Test func aPhotosDateIsReadOnceForEachVersionOfIt() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let url = root.appending("shot.jpg")
        try photoDated("2021:07:04 09:15:30", at: url)
        let path = DiskPath(url.path)
        let first = DatesTaken.takenMilliseconds(path)
        #expect(first != nil)
        // Kept: a thousand more asks open nothing, and take no time to speak of.
        let (same, seconds) = CPUTime.measureThread {
            (0..<1_000).allSatisfy { _ in DatesTaken.takenMilliseconds(path) == first }
        }
        #expect(same)
        #expect(seconds < 0.5)
        // Another version of the file: another date.
        try photoDated("2023:01:02 03:04:05", at: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: url.path)
        let second = try #require(DatesTaken.takenMilliseconds(DiskPath(url.path)))
        #expect(second != first)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let expected = try #require(
            calendar.date(from: DateComponents(year: 2023, month: 1, day: 2, hour: 3, minute: 4, second: 5)))
        #expect(second == Int64(expected.timeIntervalSince1970 * 1000))
        // Gone: no date, and nothing kept answers for it.
        try FileManager.default.removeItem(at: url)
        #expect(DatesTaken.takenMilliseconds(DiskPath(url.path)) == nil)
    }

    // The dates read for a batch rename are kept as a listing's are, so a folder sorted by Date Taken (or a second
    // rename) finds them known; a file saved again since is read again.
    @Test func datesReadForARenameAreKeptForEachVersion() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let shot = root.appending("shot.jpg")
        let other = root.appending("other.jpg")
        try photoDated("2021:07:04 09:15:30", at: shot)
        try photoDated("2022:01:01 12:00:00", at: other)
        #expect(!DatesTaken.isKnown(DiskPath(shot.path)))
        #expect(
            await DatesTaken.read([shot.path, other.path].map(DiskPath.init)) == [
                "2021-07-04T09:15:30", "2022-01-01T12:00:00",
            ])
        #expect(DatesTaken.isKnown(DiskPath(shot.path)) && DatesTaken.isKnown(DiskPath(other.path)))
        #expect(
            DatesTaken.takenMilliseconds(DiskPath(shot.path)) == DatesTaken.milliseconds(local: "2021-07-04T09:15:30"))
        try photoDated("2023:01:02 03:04:05", at: shot)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: shot.path)
        #expect(await DatesTaken.read([shot.path].map(DiskPath.init)) == ["2023-01-02T03:04:05"])
    }

    // The dates kept give memory back when macOS is short of it: the oldest half goes at each warning, so one not
    // asked for again is gone after a few, and is read again from the file when it is next asked for.
    @Test func theDatesKeptLetGoOfTheOldestWhenMemoryIsShort() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let shot = root.appending("shot.jpg")
        try photoDated("2021:07:04 09:15:30", at: shot)
        let expected = DatesTaken.takenMilliseconds(DiskPath(shot.path))
        #expect(DatesTaken.isKnown(DiskPath(shot.path)))
        let pressure = await MemoryPressure()
        await DatesTaken.relievesMemoryPressure(pressure)
        // At most the 100,000 kept halve down to none; others' tests may add their own meanwhile, never this one.
        var warnings = 0
        while DatesTaken.isKnown(DiskPath(shot.path)) && warnings < 40 {
            await pressure.tell(.warning)
            warnings += 1
        }
        #expect(!DatesTaken.isKnown(DiskPath(shot.path)))
        #expect(DatesTaken.takenMilliseconds(DiskPath(shot.path)) == expected)
        #expect(DatesTaken.isKnown(DiskPath(shot.path)))
    }

    // Read ahead a few at a time, the photos' dates are those read one by one, and what isn't a photo is left alone.
    @Test func datesReadAheadAreThoseReadOneByOne() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        var paths: [DiskPath] = []
        for index in 0..<24 {
            let url = root.appending(String(format: "p%02d.jpg", index))
            try photoDated(String(format: "2022:03:%02d 10:00:00", index + 1), at: url)
            paths.append(DiskPath(url.path))
        }
        try write(Data("text".utf8), root.appending("notes.txt"))
        DatesTaken.readAhead(paths + [DiskPath(root.appending("notes.txt").path)])
        let ahead = paths.map(DatesTaken.takenMilliseconds)
        #expect(ahead.allSatisfy { $0 != nil })
        #expect(Set(ahead.compactMap { $0 }).count == paths.count)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let first = try #require(calendar.date(from: DateComponents(year: 2022, month: 3, day: 1, hour: 10)))
        #expect(ahead[0] == Int64(first.timeIntervalSince1970 * 1000))
    }

    @Test func exifDatesAreStrictlyDigits() {
        #expect(DatesTaken.localDate(fromExif: "2026:05:14 18:02:11") == "2026-05-14T18:02:11")
        #expect(DatesTaken.localDate(fromExif: "2026:05:14 18:02:1x") == nil)
        #expect(DatesTaken.localDate(fromExif: "2026:05:14 18:02") == nil)
        #expect(DatesTaken.localDate(fromExif: 5) == nil)
        #expect(DatesTaken.localDate(fromExif: nil) == nil)
    }

    @Test func readsAPhotoWhoseExtensionIsInCapitals() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let path = root.appending("IMG_0001.JPG")
        try write(DatesTakenFixtures.taken, path)
        #expect(await DatesTaken.read([path.path].map(DiskPath.init)) == ["2021-07-04T09:15:30"])
    }

    @Test func readsAPhotoWhoseFolderAndNameHaveAccents() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let path = root.appending("Café").appendingPathComponent("été.jpg")
        try write(DatesTakenFixtures.taken, path)
        #expect(await DatesTaken.read([path.path].map(DiskPath.init)) == ["2021-07-04T09:15:30"])
    }

    @Test func readsTheDateAHeicPhotoWasTaken() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let path = root.appending("taken.heic")
        try write(DatesTakenFixtures.takenHeic, path)
        #expect(await DatesTaken.read([path.path].map(DiskPath.init)) == ["2021-07-04T09:15:30"])
    }

    @Test func findsNoDateInAPhotoWhoseCameraWroteZerosOrSpaces() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let zeros = root.appending("zeros.jpg")
        let spaces = root.appending("spaces.jpg")
        try photoDated("0000:00:00 00:00:00", at: zeros)
        try photoDated("    :  :     :  :  ", at: spaces)
        #expect(await DatesTaken.read([zeros.path, spaces.path].map(DiskPath.init)) == [nil, nil])
    }

    // Milliseconds cached for one time zone recompute when the zone changes, and a local-only read preserves the
    // cached milliseconds on the same file version.
    @Test func cachedMillisecondsRecomputeAcrossTimeZonesAndSurviveLocalRead() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let shot = root.appending("shot.jpg")
        try photoDated("2021:07:04 09:15:30", at: shot)
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        let tokyo = try #require(TimeZone(secondsFromGMT: 9 * 3600))
        let utcMs = try #require(DatesTaken.takenMilliseconds(DiskPath(shot.path), timeZone: utc))
        #expect(DatesTaken.knownEntry(DiskPath(shot.path))?.timeZone == utc)
        #expect(DatesTaken.knownEntry(DiskPath(shot.path))?.milliseconds == utcMs)

        let tokyoMs = try #require(DatesTaken.takenMilliseconds(DiskPath(shot.path), timeZone: tokyo))
        #expect(utcMs - tokyoMs == 9 * 3600 * 1000)
        #expect(DatesTaken.knownEntry(DiskPath(shot.path))?.timeZone == tokyo)
        #expect(DatesTaken.knownEntry(DiskPath(shot.path))?.milliseconds == tokyoMs)

        // Local-only read preserves the cached zone and milliseconds for the same version.
        #expect(await DatesTaken.read([shot.path].map(DiskPath.init)) == ["2021-07-04T09:15:30"])
        #expect(DatesTaken.knownEntry(DiskPath(shot.path))?.timeZone == tokyo)
        #expect(DatesTaken.knownEntry(DiskPath(shot.path))?.milliseconds == tokyoMs)

        // Batch readMilliseconds matches per-path conversion in the requested zone.
        #expect(DatesTaken.readMilliseconds([shot.path].map(DiskPath.init), timeZone: utc) == [utcMs])
    }

    // Search values for Date Taken are only when the photo was taken: none for a photo without the date or a file that
    // isn't one, and nothing else looked at.
    @Test func itemValuesDateTakenIsOnlyWhenThePhotoWasTaken() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let taken = root.appending("taken.jpg")
        let undated = root.appending("undated.jpg")
        let note = root.appending("notes.txt")
        try write(DatesTakenFixtures.taken, taken)
        try write(DatesTakenFixtures.undated, undated)
        try write(Data("hello".utf8), note)

        let native = NativeFileSystem()
        let fake = FakeFileSystem()
        fake.statHandler = { try native.stat(DiskPath($0)) }
        fake.lstatHandler = { try native.lstat(DiskPath($0)) }

        let values = ExplorerListing.values(
            [taken.path, undated.path, note.path].map(DiskPath.init), field: .dateTaken, fake,
            kinds: KindLabeler(describer: nil))
        #expect(values[0].number == DatesTaken.takenMilliseconds(DiskPath(taken.path)) && values[0].number != nil)
        #expect(values[1].number == nil)
        #expect(values[2].number == nil)
        #expect(fake.lookedUp.isEmpty)
    }

    // Cooperative cancellation stops DatesTaken and filterDates without publishing partial results as known nils; a
    // Date Taken is only ever when the picture was taken.
    @Test func filterDatesAndDatesTakenRespectCancellationAndHaveNoFallbacks() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let taken = root.appending("taken.jpg")
        let undated = root.appending("undated.jpg")
        let note = root.appending("notes.txt")
        try write(DatesTakenFixtures.taken, taken)
        try write(DatesTakenFixtures.undated, undated)
        try write(Data("hello".utf8), note)

        let cancelled = ReadCancel()
        cancelled.cancel()
        #expect(
            DatesTaken.readMillisecondsIfNotCancelled(
                ([taken.path, undated.path]).map(DiskPath.init), timeZone: .current, cancel: cancelled) == nil)

        let items = [taken.path, undated.path, note.path]
        let native = NativeFileSystem()
        #expect(
            ExplorerListing.filterDates(
                items.map(DiskPath.init), field: .dateTaken, timeZone: .current, cancel: cancelled, native) == nil)
        #expect(
            ExplorerListing.filterDates(
                items.map(DiskPath.init), field: .lastOpened, timeZone: .current, cancel: cancelled, native) == nil
        )

        // Uncancelled Date Taken is the picture's EXIF date, and none for a picture without it or a file that isn't
        // one: never its creation date, and nothing else looked at.
        let active = ReadCancel()
        let fake = FakeFileSystem()
        let result = try #require(
            ExplorerListing.filterDates(
                items.map(DiskPath.init), field: .dateTaken, timeZone: .current, cancel: active, fake))
        #expect(result[0] != nil)
        #expect(result[0] == DatesTaken.takenMilliseconds(DiskPath(taken.path)))
        #expect(result[1] == nil)
        #expect(result[2] == nil)
        #expect(fake.lookedUp.isEmpty)

        // Date Added is the date added, each item asked.
        let added = FakeFileSystem()
        added.addedHandler = { path in path == note.path ? 555 : nil }
        let addedResult = try #require(
            ExplorerListing.filterDates(
                items.map(DiskPath.init), field: .added, timeZone: .current, cancel: ReadCancel(), added))
        #expect(addedResult == [nil, nil, 555])

        // Mid-batch cancellation stops symlink stat iteration before reaching later items and returns nil.
        let midCancel = ReadCancel()
        let midFake = FakeFileSystem()
        midFake.statHandler = { path in
            midCancel.cancel()
            return try native.stat(DiskPath(path))
        }
        let symlinkItems = [taken.path, undated.path, note.path]
        #expect(
            ExplorerListing.filterDates(
                symlinkItems.map(DiskPath.init), field: .modified, timeZone: .current, cancel: midCancel, midFake)
                == nil)
        #expect(midFake.lookedUp == [taken.path])

        // Symlink .modified / .created resolution follows target first, falling back to lstat for broken symlinks.
        let liveLink = root.appending("live-link.jpg")
        let brokenLink = root.appending("broken-link.jpg")
        try FileManager.default.createSymbolicLink(atPath: liveLink.path, withDestinationPath: taken.path)
        try FileManager.default.createSymbolicLink(
            atPath: brokenLink.path, withDestinationPath: root.appending("missing.jpg").path)
        let targetStat = try native.stat(DiskPath(taken.path))
        let brokenLstat = try native.lstat(DiskPath(brokenLink.path))
        let linkItems = [liveLink.path, brokenLink.path]
        let resolvedMod = try #require(
            ExplorerListing.filterDates(
                linkItems.map(DiskPath.init), field: .modified, timeZone: .current, cancel: ReadCancel(), native))
        #expect(resolvedMod == [targetStat.mtimeMs, brokenLstat.mtimeMs])
        let resolvedCreated = try #require(
            ExplorerListing.filterDates(
                linkItems.map(DiskPath.init), field: .created, timeZone: .current, cancel: ReadCancel(), native))
        #expect(resolvedCreated == [targetStat.birthtimeMs, brokenLstat.birthtimeMs])
    }

    // MARK: Movies

    /// `seconds` since 1970 as "2020-02-03T04:05:06" on this Mac's clock.
    static func onThisMacsClock(_ seconds: TimeInterval) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: seconds))
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
            parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// `DatesTaken.takenMilliseconds` as the app calls it, on a thread of `BlockingWork`'s.
    private func takenMilliseconds(_ path: String, timeZone: TimeZone = .current) async -> Int64? {
        await BlockingWork.run { DatesTaken.takenMilliseconds(DiskPath(path), timeZone: timeZone) }
    }

    // A movie's own creation date, QuickTime's as an iPhone writes it, is the camera's clock: read on this Mac's clock
    // whatever offset it wrote, as a photo's EXIF is, in a QuickTime movie and in an MPEG-4 one (where AVFoundation
    // writes it as the file's `date`), whatever the header's time.
    @Test func aMoviesOwnCreationDateIsTheCamerasClock() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let mov = root.appending("IMG_0001.MOV")
        let mp4 = root.appending("IMG_0002.mp4")
        let west = root.appending("IMG_0003.m4v")
        try await TestMovies.write(mov, metadata: [(.quickTimeMetadataCreationDate, "2026-05-14T18:02:11+0300")])
        try await TestMovies.write(
            mp4, type: .mp4, metadata: [(.quickTimeMetadataCreationDate, "2026-05-14T18:02:11.250+03:00")])
        try await TestMovies.write(west, metadata: [(.quickTimeMetadataCreationDate, "2025-12-31T23:59:59-0530")])
        #expect(
            await DatesTaken.read([mov.path, mp4.path, west.path].map(DiskPath.init))
                == ["2026-05-14T18:02:11", "2026-05-14T18:02:11", "2025-12-31T23:59:59"])
        #expect(await takenMilliseconds(mov.path) == DatesTaken.milliseconds(local: "2026-05-14T18:02:11"))
        #expect(await takenMilliseconds(west.path) == DatesTaken.milliseconds(local: "2025-12-31T23:59:59"))
        // Read on the clock of the zone asked for, as a photo's.
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        let tokyo = try #require(TimeZone(secondsFromGMT: 9 * 3600))
        let inUTC = try #require(await takenMilliseconds(mov.path, timeZone: utc))
        let inTokyo = try #require(await takenMilliseconds(mov.path, timeZone: tokyo))
        #expect(inUTC - inTokyo == 9 * 3600 * 1000)
    }

    // Without a creation date of its own, a movie's is its header's creation time, in UTC: a moment, the same in every
    // zone, shown on this Mac's clock.
    @Test func aMovieWithoutItsOwnDateHasItsHeadersTime() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let clip = root.appending("clip.mov")
        try write(DatesTakenFixtures.clip, clip)
        let moment: Int64 = 1_580_702_706_000
        #expect(await takenMilliseconds(clip.path) == moment)
        let tokyo = try #require(TimeZone(secondsFromGMT: 9 * 3600))
        #expect(await takenMilliseconds(clip.path, timeZone: tokyo) == moment)
        #expect(await DatesTaken.read([clip.path].map(DiskPath.init)) == [Self.onThisMacsClock(1_580_702_706)])
        // One AVFoundation writes now has its header's time of now.
        let written = root.appending("written.mov")
        let before = Date()
        try await TestMovies.write(written)
        let header = try #require(await takenMilliseconds(written.path))
        #expect(abs(Double(header) / 1000 - before.timeIntervalSince1970) < 60)
    }

    // A creation date the metadata names that isn't a date and a time is none: never AVFoundation's guess at it, nor
    // the header's time it hides. A file that isn't a movie under a movie's name has none either.
    @Test func aMovieWhoseDateIsntADateAndATimeHasNone() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let dayOnly = root.appending("day.mov")
        let userData = root.appending("user data.mov")
        let broken = root.appending("broken.mov")
        try await TestMovies.write(dayOnly, metadata: [(.quickTimeUserDataCreationDate, "2020-01-02")])
        try await TestMovies.write(userData, metadata: [(.quickTimeUserDataCreationDate, "2020-01-02T03:04:05")])
        try write(Data("not really a movie".utf8), broken)
        #expect(
            await DatesTaken.read([dayOnly.path, userData.path, broken.path].map(DiskPath.init)) == [
                nil, "2020-01-02T03:04:05", nil,
            ])
        #expect(await takenMilliseconds(dayOnly.path) == nil)
        #expect(await takenMilliseconds(broken.path) == nil)
    }

    // A movie is read once a version, as a photo is: saved again with another date, it is read again.
    @Test func aMoviesDateIsReadOnceForEachVersionOfIt() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let movie = root.appending("IMG_0004.MOV")
        try await TestMovies.write(movie, metadata: [(.quickTimeMetadataCreationDate, "2026-05-14T18:02:11+0300")])
        let first = try #require(await takenMilliseconds(movie.path))
        #expect(DatesTaken.isKnown(DiskPath(movie.path)))
        #expect(DatesTaken.knownEntry(DiskPath(movie.path))?.taken == .clock("2026-05-14T18:02:11"))
        let moviePath = DiskPath(movie.path)
        let (same, seconds) = await BlockingWork.run {
            CPUTime.measureThread { (0..<1_000).allSatisfy { _ in DatesTaken.takenMilliseconds(moviePath) == first } }
        }
        #expect(same)
        #expect(seconds < 0.5)
        try await TestMovies.write(movie, metadata: [(.quickTimeMetadataCreationDate, "2023-01-02T03:04:05+0100")])
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: movie.path)
        #expect(await takenMilliseconds(movie.path) == DatesTaken.milliseconds(local: "2023-01-02T03:04:05"))
    }

    // Read ahead with photos, a few at a time, movies give the dates read one by one; a read stopped before it begins
    // gives nothing and keeps nothing.
    @Test func moviesReadAheadWithPhotosAndStopWhenAsked() async throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        var made: [String] = []
        for index in 0..<6 {
            let movie = root.appending(String(format: "m%02d.mov", index))
            try await TestMovies.write(
                movie, metadata: [(.quickTimeMetadataCreationDate, String(format: "2022-03-%02dT10:00:00Z", index + 1))]
            )
            let photo = root.appending(String(format: "p%02d.jpg", index))
            try photoDated(String(format: "2022:04:%02d 10:00:00", index + 1), at: photo)
            made += [movie.path, photo.path]
        }
        let paths = made
        let stopped = ReadCancel()
        stopped.cancel()
        #expect(
            await BlockingWork.run {
                DatesTaken.readMillisecondsIfNotCancelled(paths.map(DiskPath.init), cancel: stopped)
            } == nil)
        #expect(paths.allSatisfy { !DatesTaken.isKnown(DiskPath($0)) })
        let read = try #require(
            await BlockingWork.run {
                DatesTaken.readMillisecondsIfNotCancelled(paths.map(DiskPath.init), cancel: ReadCancel())
            })
        for index in 0..<6 {
            #expect(
                read[2 * index] == DatesTaken.milliseconds(local: String(format: "2022-03-%02dT10:00:00", index + 1)))
            #expect(
                read[2 * index + 1]
                    == DatesTaken.milliseconds(local: String(format: "2022-04-%02dT10:00:00", index + 1)))
        }
    }

    @Test func aMoviesOwnDateIsADateAndATimeWithAnyOffset() {
        func taken(_ text: String) -> [String?]? {
            DatesTaken.taken(fromMovieDate: text).map { [$0.local, $0.offset] }
        }
        #expect(taken("2026-05-14T18:02:11+0300") == ["2026-05-14T18:02:11", "+03:00"])
        #expect(taken("2026-05-14T18:02:11-05:30") == ["2026-05-14T18:02:11", "-05:30"])
        #expect(taken("2026-05-14T18:02:11+09") == ["2026-05-14T18:02:11", "+09:00"])
        #expect(taken("2026-05-14T18:02:11Z") == ["2026-05-14T18:02:11", "+00:00"])
        #expect(taken("2026-05-14T18:02:11.123456+0300") == ["2026-05-14T18:02:11", "+03:00"])
        #expect(taken("2026-05-14 18:02:11") == ["2026-05-14T18:02:11", nil])
        // An offset that isn't one is left out; the date and time stand.
        #expect(taken("2026-05-14T18:02:11+3:00") == ["2026-05-14T18:02:11", nil])
        #expect(taken("2026-05-14T18:02:11+03:0") == ["2026-05-14T18:02:11", nil])
        #expect(taken("2026-05-14T18:02:11 PST") == ["2026-05-14T18:02:11", nil])
        // Not a date and a time to the second.
        #expect(taken("2026-05-14") == nil)
        #expect(taken("2026-05-14T18:02") == nil)
        #expect(taken("2026:05:14 18:02:11") == nil)
        #expect(taken("0000-00-00T00:00:00Z") == nil)
        #expect(taken("") == nil)
    }

    // A picture or a movie can have a date taken, by its category; nothing else is read for one.
    @Test func picturesAndMoviesHaveADateTaken() {
        for fileExtension in ["jpg", "HEIC", "dng", "mov", "MP4", "m4v"] {
            #expect(DatesTaken.hasDateTaken(fileExtension: fileExtension), "\(fileExtension)")
        }
        for fileExtension in ["", "txt", "pdf", "mp3", "ts", "xmp"] {
            #expect(!DatesTaken.hasDateTaken(fileExtension: fileExtension), "\(fileExtension)")
        }
    }

    // A date no clock shows (31 February, the 13th month, 25 o'clock) is no date taken, for a picture's EXIF and a
    // movie's own date alike, so Batch Rename never puts one in a name.
    @Test func aDateNoClockShowsIsNoDateTaken() {
        #expect(DatesTaken.localDate(fromExif: "2023:02:31 10:00:00") == nil)
        #expect(DatesTaken.localDate(fromExif: "2023:13:01 10:00:00") == nil)
        #expect(DatesTaken.localDate(fromExif: "2023:02:28 25:00:00") == nil)
        #expect(DatesTaken.localDate(fromExif: "2024:02:29 10:00:00") == "2024-02-29T10:00:00")
        #expect(DatesTaken.localDate(fromExif: "1582:10:10 12:00:00") == nil)
        #expect(DatesTaken.taken(fromMovieDate: "2023-02-31T10:00:00+0300") == nil)
        #expect(DatesTaken.taken(fromMovieDate: "2023-02-28T10:00:00+0300")?.local == "2023-02-28T10:00:00")
    }

    // A camera's clock kept as a clock time reads, in any zone, as the clock time read there does, across a change of
    // the clocks too, and quickly for a large folder.
    @Test func aClockTimeReadsInAnyZoneAsTheTimeItself() throws {
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        // An ordinary time, the hour the clocks skip in spring, and the hour they show twice in autumn.
        for local in ["2026-10-14T09:12:30", "2026-03-08T02:30:00", "2026-11-01T01:30:00", "1999-12-31T23:59:59"] {
            let clock = try #require(DatesTaken.clockMilliseconds(local: local))
            for zone in [newYork, tokyo, TimeZone.gmt] {
                #expect(
                    DatesTaken.milliseconds(clockMs: clock, timeZone: zone)
                        == DatesTaken.milliseconds(local: local, timeZone: zone), "\(local) in \(zone.identifier)")
            }
        }
        let clocks = (0..<50_000).map { Int64($0) * 3_600_000 + 1_600_000_000_000 }
        let measured = CPUTime.measureThread {
            clocks.reduce(Int64(0)) { $0 &+ (DatesTaken.milliseconds(clockMs: $1, timeZone: newYork) ?? 0) }
        }
        #expect(measured.value != 0)
        #expect(measured.seconds < 0.5, "\(measured.seconds) s for 50,000 dates")
    }
}
