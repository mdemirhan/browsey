// When a movie was taken, read from its metadata with AVFoundation
import AVFoundation
import BrowseyFoundation
import Foundation

/// When a movie was taken, from the movie's own metadata, read with AVFoundation, which reads the movie's header (its
/// `moov` box, wherever in the file it is) and none of its pictures or sound: about half a millisecond a movie once the
/// framework is loaded, an hour-long one too.
///
/// - **Its own creation date first**: QuickTime's `com.apple.quicktime.creationdate`, as an iPhone writes it
///   ("2026-05-14T18:02:11+0300"), else another date the metadata names the movie's creation date (QuickTime user
///   data's `©day`, MPEG-4's `date`, as AVFoundation's common key `creationDate` gathers them). It is read as the
///   camera's clock, as a picture's EXIF is (`DatesTaken.milliseconds(local:)`): 15:00 abroad reads 15:00 here, whatever
///   offset it wrote.
/// - **Else the movie header's creation time** (`mvhd`), which AVFoundation gives as the movie's creation date when no
///   metadata names one. The format says it is in UTC, so it is a moment, shown on this Mac's clock, as the dates the
///   file system keeps are; a camera that writes its own clock there instead (some action cameras do) is off by its
///   offset, which nothing in the file says. A header whose time is zero (the tools that don't set it) has none.
/// - **Nothing else**: a date the metadata names that isn't a date and a time (a year alone, a day alone) is no date
///   taken, rather than the guess AVFoundation makes of it (it read "2020-01-02" as the year 12170); nor is one
///   outside the years 1 to 9999.
enum MovieDates {
    /// The date taken of the movie at `url`; `.some(nil)` when it has none or can't be read, nil when `cancel` was
    /// tripped first, or no answer came within `patience` (a share that stopped answering, a file AVFoundation hangs
    /// on), and the read was let go with nothing known. AVFoundation answers asynchronously: the answer is awaited here,
    /// on the caller's thread, one of `BlockingWork`'s, which a read that never ends would otherwise hold for good. The
    /// read's task runs on a dispatch queue rather than Swift's shared pool, so it goes on even while every thread of
    /// that pool waits.
    static func taken(_ url: URL, cancel: ReadCancel?, patience: Double = patience) -> DatesTaken.Taken?? {
        let answer = Answer()
        let done = DispatchSemaphore(value: 0)
        let read = Task(executorPreference: DispatchQueue.global(qos: .userInitiated)) {
            answer.set(await taken(url))
            done.signal()
        }
        // Waited in steps, so a read no longer wanted lets go of its thread at once; the task is cancelled too, which
        // tells AVFoundation to stop (`taken(_:)`).
        let givesUp = DispatchTime.now() + patience
        while done.wait(timeout: min(.now() + 0.05, givesUp)) == .timedOut {
            if cancel?.isCancelled == true || DispatchTime.now() >= givesUp {
                read.cancel()
                return nil
            }
        }
        return .some(answer.value)
    }

    /// How long a movie's header is waited for: far longer than any header takes (half a millisecond on a disk of this
    /// Mac, a few hundred over a slow share), so only a read that will never end is let go.
    static let patience = 10.0

    /// The date taken of the movie at `url`, as the type's comment says; nil for none. A cancel of the task tells
    /// AVFoundation to stop loading, as a load under way doesn't look at the task itself.
    static func taken(_ url: URL) async -> DatesTaken.Taken? {
        let asset = AVURLAsset(url: url)
        return await withTaskCancellationHandler {
            await taken(asset)
        } onCancel: {
            asset.cancelLoading()
        }
    }

    private static func taken(_ asset: AVURLAsset) async -> DatesTaken.Taken? {
        guard let metadata = try? await asset.load(.metadata) else { return nil }
        let named = metadata.filter { $0.commonKey == .commonKeyCreationDate }
        let quickTime = named.filter { $0.identifier == .quickTimeMetadataCreationDate }
        for item in quickTime + named.filter({ $0.identifier != .quickTimeMetadataCreationDate }) {
            guard !Task.isCancelled else { return nil }
            if let text = try? await item.load(.stringValue), let taken = DatesTaken.taken(fromMovieDate: text) {
                return .clock(taken.local)
            }
        }
        // AVFoundation's creation date is the one the metadata names when it names one: the header's only without.
        guard named.isEmpty, !Task.isCancelled, let created = try? await asset.load(.creationDate),
            let date = try? await created.load(.dateValue)
        else { return nil }
        let ms = (date.timeIntervalSince1970 * 1000).rounded()
        guard (firstMoment...lastMoment).contains(ms) else { return nil }
        return .moment(Int64(ms))
    }

    /// 0001-01-01T00:00:00Z and 9999-12-31T23:59:59.999Z, in milliseconds since 1970.
    private static let firstMoment = -62_135_596_800_000.0
    private static let lastMoment = 253_402_300_799_999.0

    /// The answer, handed from the read's task to the waiting thread.
    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var taken: DatesTaken.Taken?
        var value: DatesTaken.Taken? { lock.withLock { taken } }
        func set(_ value: DatesTaken.Taken?) { lock.withLock { taken = value } }
    }
}
