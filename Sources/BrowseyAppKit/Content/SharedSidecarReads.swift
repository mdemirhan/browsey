// What a folder's shared sidecars say they are for, read off the main thread and kept while they are unchanged
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// What each shared sidecar read said it is for (`photoshop:SidecarForExtension`, nil for none), by its path, with the
/// time and size its entry had then: the pairings, made again by a folder read, a search's results or their end, are
/// narrowed by it at once, and only a sidecar not read yet, or changed since, is read again, once at a time.
@MainActor
final class SharedSidecarReads {
    private var named: [DiskPath: (modified: Int64?, size: Int64?, ext: String?)] = [:]
    /// The shared sidecars being read now, not asked for again until they are read.
    private var reading = Set<DiskPath>()
    /// Awaited before the shared sidecars are read: lets a test hold a read while the folder is read again.
    var readWaits: (@MainActor () async -> Void)?

    /// What is known of the shared sidecars of `sidecars`: the picture's extension each names, where it was read and
    /// hasn't changed since; those not read, or changed; and their entries.
    func known(of sidecars: ListingSidecars) -> (
        known: [DiskPath: String], unread: [DiskPath], entries: [DiskPath: DirectoryEntry]
    ) {
        let shared = sidecars.shared
        guard !shared.isEmpty else { return ([:], [], [:]) }
        var entries: [DiskPath: DirectoryEntry] = [:]
        let wanted = Set(shared)
        for sidecar in sidecars.byPicture.values.joined() where wanted.contains(DiskPath(sidecar.path)) {
            entries[DiskPath(sidecar.path)] = sidecar
        }
        var known: [DiskPath: String] = [:]
        var unread: [DiskPath] = []
        for sidecar in shared {
            let entry = entries[sidecar]
            // Read under the time and size it has now. One with neither (a link) holds until the folder is listed, or
            // the search run, again (`forgetUnstamped`).
            if let read = named[sidecar], read.modified == entry?.modifiedMs, read.size == entry?.sizeBytes {
                if let ext = read.ext { known[sidecar] = ext }
            } else {
                unread.append(sidecar)
            }
        }
        return (known, unread, entries)
    }

    /// What a read read: each sidecar with the time and size its entry had when it was asked for.
    typealias Read = [(path: DiskPath, modified: Int64?, size: Int64?)]

    /// Reads the sidecars of `unread` not being read already, away from the main thread, and keeps what each says;
    /// `done` hears which were read, so one whose entry changed meanwhile can be read again. Nothing to read calls
    /// nothing.
    func read(_ unread: [DiskPath], entries: [DiskPath: DirectoryEntry], done: @escaping (Read) -> Void) {
        let toRead = unread.filter { !reading.contains($0) }
        guard !toRead.isEmpty else { return }
        reading.formUnion(toRead)
        let stamps = toRead.map { (path: $0, modified: entries[$0]?.modifiedMs, size: entries[$0]?.sizeBytes) }
        Task { [weak self] in
            if let wait = self?.readWaits { await wait() }
            // A sidecar in iCloud only says nothing for now, which isn't kept: downloaded, it keeps its time and size.
            let read = await BlockingWork.run(qos: .utility) {
                stamps.map { stamp in
                    let path = stamp.path.string
                    return (
                        stamp, XMPLookup.cachedSidecar(path)?.sidecarForExtension,
                        !QuickLookThumbnailRenderer.isInCloudOnly(path)
                    )
                }
            }
            guard let self else { return }
            // What was read is kept though the pairing changed meanwhile (the next poll of a search, another folder):
            // it isn't read again.
            for (stamp, ext, local) in read {
                self.reading.remove(stamp.path)
                if local { self.named[stamp.path] = (stamp.modified, stamp.size, ext) }
            }
            done(read.map { ($0.0.path, $0.0.modified, $0.0.size) })
        }
    }

    /// What was read of the sidecars with no time and size goes: nothing would tell it changed.
    func forgetUnstamped() {
        guard named.values.contains(where: { $0.modified == nil && $0.size == nil }) else { return }
        named = named.filter { $0.value.modified != nil || $0.value.size != nil }
    }
}
