import BrowseyFoundation
import Foundation

/// Previews of the content of files, for icon view and the Previews view. A file is told from another by its path
/// byte for byte: two files whose names differ only in how an accent is spelled each have their preview and their
/// load.
///
/// Previews are asked for at `pixelSize(forIconSize:)` on their longest side: twice the icon, for a Retina display,
/// in three steps. A store keeps its previews in memory (Quick Look has its own cache on disk, and the Previews view's
/// pictures have `PreviewDiskCache`), under a budget of memory counted in their pictures' bytes, the least recently
/// used let go first and asked for again when wanted; the previews of the last folders left may be kept apart
/// (`foldersKept`). The answer that a file has no preview costs nothing and is kept apart, so it never takes a
/// picture's place. Told that macOS is short of memory, a store gives back the folders kept and half of what else it
/// keeps, or every picture when very short (`MemoryPressure`).
@MainActor
public final class ThumbnailStore {
    /// Previews for icons up to 32 points, the smallest: a quarter of the pixels of the next step, quicker to make and
    /// to draw where a screen shows hundreds.
    public nonisolated static let smallPixelSize = 64
    /// Previews for icons up to 64 points.
    public nonisolated static let pixelSize = 128
    /// Previews for larger icons.
    public nonisolated static let largePixelSize = 256

    /// The preview size that stays sharp for icons `iconSize` points square on a Retina display.
    public nonisolated static func pixelSize(forIconSize iconSize: Double) -> Int {
        if iconSize <= Double(smallPixelSize) / 2 { return smallPixelSize }
        return iconSize <= Double(pixelSize) / 2 ? pixelSize : largePixelSize
    }

    /// The answers that a file has no preview kept at most: a few hundred bytes each, so many large folders' worth.
    public nonisolated static let noPreviewEntries = 50_000

    /// The memory the Icons view's previews may take on a Mac with `physicalMemory` bytes: a sixty-fourth of it, from
    /// 128 to 512 MB. 512 MB keeps all of a folder of 10,000 files at 64 points; a 16 GB Mac keeps one of 5,000. The
    /// app's memory grows by about twice what is counted.
    public nonisolated static func iconMemoryLimit(physicalMemory: UInt64) -> Int {
        MemoryBudget.share(
            of: physicalMemory, divisor: 64, floor: 128 * MemoryBudget.megabyte, cap: 512 * MemoryBudget.megabyte)
    }

    /// The memory the Previews view's large previews may take on a Mac with `physicalMemory` bytes: a thirty-second
    /// of it at Standard, a sixteenth with More (Settings → General), from 128 MB to 1 GB.
    public nonisolated static func previewMemoryLimit(
        physicalMemory: UInt64, memory: MemoryForSpeed = .standard
    ) -> Int {
        MemoryBudget.share(
            of: physicalMemory, divisor: memory.previewMemoryDivisor, floor: memory.previewMemoryFloor,
            cap: memory.previewMemoryCap)
    }

    private struct Cached {
        /// The file's state the preview was made from; nil when the file could not be read.
        var version: String?
        /// Nil when Quick Look has no preview for the file.
        var picture: ThumbnailPicture?
        /// The size it was asked for at.
        var size: Int
        /// The colour space of the screen its picture was made for (nil: none in particular).
        var space: ScreenColorSpace?
        /// Whether it answers a request at `size` for a screen of `space`: a picture serves any size up to its own,
        /// made for that screen's space (made for another, Core Animation would convert it on the main thread as it
        /// draws it); none at one size says nothing of a smaller size, where there may be one (Quick Look refuses
        /// pictures too large), and is none for every screen.
        func covers(_ size: Int, in space: ScreenColorSpace?) -> Bool {
            picture != nil ? self.size >= size && self.space == space : self.size <= size
        }
        /// The listing the preview was last checked against the file for; nil once the file may have changed since,
        /// so that it is checked again the next time it is asked for.
        var checkedFor: AnyObject?
        /// The number of the load that made it: of two loads, the one begun later read the file later.
        var loadNumber: Int
    }

    /// A load under way, told when its file may have changed after it was read. Another request for the file at no
    /// larger size and for the same listing waits for it rather than asking again.
    @MainActor
    private final class PendingLoad {
        var fileChanged = false
        /// The size it asks for, the screen's colour space it is made for, and the listing it checks the file for.
        let size: Int
        let space: ScreenColorSpace?
        let listing: AnyObject
        /// Its job's number in the queue; whether it was taken back: out of the queue, or told to stop.
        var job = 0
        var isRemoved = false
        /// Whether it is wanted only ahead of need: the next page of the Previews view.
        var isAhead: Bool
        /// Those waiting for it, each with its own handle.
        var waiters: [Waiter] = []

        init(size: Int, space: ScreenColorSpace?, listing: AnyObject, isAhead: Bool) {
            self.size = size
            self.space = space
            self.listing = listing
            self.isAhead = isAhead
        }

        /// Whether a request at `size` for a screen of `space` and for `listing` is answered by this load.
        func serves(size: Int, space: ScreenColorSpace?, listing: AnyObject) -> Bool {
            !isRemoved && !fileChanged && self.size >= size && self.space == space && self.listing === listing
        }

        /// Whether its picture can be shown meanwhile to a request at `size` for another listing: the same file, read
        /// a moment before that listing was. The file is then checked for that listing (`Waiter.recheck`).
        func showsMeanwhile(size: Int, space: ScreenColorSpace?) -> Bool {
            !isRemoved && !fileChanged && self.size >= size && self.space == space
        }
    }

    /// One request waiting for a load.
    @MainActor
    private final class Waiter {
        /// Told the picture, and whether it is the request's last answer.
        let completion: @MainActor (ThumbnailPicture?, Bool) -> Void
        var cancelled = false
        /// Whether its request is wanted only ahead of need: the load it waits for is wanted now while any of its
        /// waiters is.
        var isAhead: Bool
        /// The request it made, when the load it waits for is another listing's: once that load answers, the file is
        /// checked for this one.
        var recheck: (kind: IconEntryKind, size: Int, space: ScreenColorSpace?, listing: AnyObject, ahead: Bool)?
        /// That check, once asked for.
        var followUp: LoadHandle?

        init(ahead: Bool, _ completion: @escaping @MainActor (ThumbnailPicture?, Bool) -> Void) {
            self.isAhead = ahead
            self.completion = completion
        }
    }

    private struct WeakLoad {
        weak var load: PendingLoad?
    }

    /// The pixels a preview `size` points across is asked for at on a screen of `scale`: in whole steps of 256, at
    /// most `limit` (the screen's longer side). The previews follow the pane's size, so the steps keep a window being
    /// resized from asking for each one again every few points.
    public nonisolated static func pixelSize(forPreviewSize size: Double, scale: Double = 2, limit: Int) -> Int {
        let stepped = max(1, Int((size * scale / 256).rounded(.up))) * 256
        return max(256, min(limit, stepped))
    }

    private let provider: any ThumbnailProviding
    private let queue: ThumbnailLoadQueue
    /// An alias of a file shows its original's preview, as the Previews view's large pictures do in Finder; elsewhere
    /// an alias keeps its icon, as Finder's icons and lists show one.
    public let previewsAliasesOriginals: Bool
    private var cache: CostLimitedCache<DiskPath, Cached>
    /// The bytes the previews may take, those of the folders kept included.
    public private(set) var memoryLimit: Int
    /// The previews of the last folders a pane left, the oldest first, kept apart from the rest so that the folder
    /// on screen doesn't push them out: Back to one shows its pictures at once.
    private var keptFolders: [KeptFolder] = []

    private struct KeptFolder {
        /// The folder: one left again takes the place it had.
        var folder: DiskPath
        var previews: [DiskPath: Cached] = [:]
        var cost = 0
    }

    /// How many folders left are kept (More memory for speed keeps 3; none at Standard): the oldest goes first, and
    /// they take half the memory limit at most, which the folder on screen can't take from them.
    public var foldersKept = 0 {
        didSet { fitKeptFolders() }
    }

    /// What the folders kept take.
    private var keptCost: Int { keptFolders.reduce(0) { $0 + $1.cost } }
    /// Each preview's average color, kept apart from it and after it is let go: three bytes, so a place scrolled
    /// back to, or a folder gone back into, shows its picture's color at once while Quick Look gives the picture
    /// again.
    private var colors = LRUCache<DiskPath, PictureColor>(capacity: ThumbnailStore.noPreviewEntries)
    /// The bytes the previews kept take now, those of the folders kept included.
    public var memoryUsed: Int { cache.totalCost + keptCost }
    /// How many loads were asked for: each load's number.
    private var loadCount = 0
    /// The loads under way of each file. One dropped from the queue before it started goes with its work, and the
    /// emptied lists are swept now and then.
    private var pending: [DiskPath: [WeakLoad]] = [:]
    /// Whether any thumbnail load is currently in flight, for deterministic tests.
    public var hasPendingLoads: Bool { pending.values.contains { $0.contains { $0.load != nil } } }

    /// A store keeping its previews' pictures under `memoryLimit` bytes, the Icons view's budget on this Mac unless
    /// another is given, and at most `noPreviewLimit` answers that a file has none.
    public init(
        provider: any ThumbnailProviding = FileThumbnailService(),
        queue: ThumbnailLoadQueue = ThumbnailLoadQueue(),
        memoryLimit: Int = ThumbnailStore.iconMemoryLimit(physicalMemory: ProcessInfo.processInfo.physicalMemory),
        noPreviewLimit: Int = ThumbnailStore.noPreviewEntries, previewsAliasesOriginals: Bool = false,
        pressure: MemoryPressure = .shared
    ) {
        self.previewsAliasesOriginals = previewsAliasesOriginals
        self.provider = provider
        self.queue = queue
        self.cache = CostLimitedCache(costLimit: memoryLimit, freeLimit: noPreviewLimit, cost: Self.cost)
        self.memoryLimit = memoryLimit
        pressure.subscribe(self) { [weak self] level in self?.relieve(level) }
    }

    /// Gives memory back as macOS asks: half of the pictures' bytes, or every picture when very short, and the oldest
    /// half of the answers that a file has none. Loads under way still answer.
    private func relieve(_ level: MemoryPressureLevel) {
        // The folders kept are the oldest: they go first.
        keptFolders = []
        cache.setCostLimit(memoryLimit)
        cache.relieve(level)
        // The colors are no pictures: half of them go, however short memory is.
        colors.keepNewest(colors.count / 2)
    }

    /// How many previews are kept, and answers that a file has none.
    public var count: Int { cache.count + keptFolders.reduce(0) { $0 + $1.previews.count } }

    /// A budget of `limit` bytes from now on (Settings → General changed): the least recently used go while over it,
    /// and the oldest folders kept while they take more than half of it.
    public func setMemoryLimit(_ limit: Int) {
        memoryLimit = limit
        fitKeptFolders()
    }

    /// How many pictures are kept in memory now, beside those of the folders kept: a pane leaving a folder offers no
    /// more than about this many of its files, the nearest to the screen.
    public var picturesKept: Int { cache.costingCount }

    /// A pane left `folder`, whose files are `paths`, those to keep first (the ones it showed, then the ones nearest):
    /// their previews are kept apart, as many as half the memory limit holds, when folders are kept at all. A folder
    /// kept before takes this one's place, the newest of them, with what is left of it after these.
    public func keepFolder(_ folder: DiskPath, _ paths: [DiskPath]) {
        guard foldersKept > 0 else { return }
        let budget = memoryLimit / 2
        var before = keptFolders.firstIndex { $0.folder == folder }.map { keptFolders.remove(at: $0).previews } ?? [:]
        var kept = KeptFolder(folder: folder)
        func take(_ path: DiskPath, _ cached: Cached) -> Bool {
            let price = Self.cost(cached)
            guard kept.cost + price <= budget else { return false }
            kept.previews[path] = cached
            kept.cost += price
            return true
        }
        for path in paths {
            if let cached = before.removeValue(forKey: path) {
                guard take(path, cached) else { break }
            } else if let cached = cache.peek(path), cached.picture != nil {
                guard take(path, cached) else { break }
                cache.remove(path)
            }
        }
        for (path, cached) in before where kept.previews[path] == nil {
            guard take(path, cached) else { break }
        }
        if !kept.previews.isEmpty { keptFolders.append(kept) }
        fitKeptFolders()
    }

    /// The paths of the previews kept of the folders left, the oldest folder first: for a test.
    public var keptFolderPaths: [Set<DiskPath>] { keptFolders.map { Set($0.previews.keys) } }

    /// The oldest folders kept go while there are more than `foldersKept` or they take more than half the memory; the
    /// rest of the memory is the other previews'.
    private func fitKeptFolders() {
        while !keptFolders.isEmpty, keptFolders.count > foldersKept || keptCost > memoryLimit / 2 {
            keptFolders.removeFirst()
        }
        cache.setCostLimit(memoryLimit - keptCost)
    }

    /// The preview kept of a folder left, taken back among the others: its folder is shown again.
    private func takeKept(_ path: DiskPath) -> Cached? {
        guard let index = keptFolders.firstIndex(where: { $0.previews[path] != nil }),
            let cached = keptFolders[index].previews.removeValue(forKey: path)
        else { return nil }
        keptFolders[index].cost -= Self.cost(cached)
        if keptFolders[index].previews.isEmpty { keptFolders.remove(at: index) }
        cache.setCostLimit(memoryLimit - keptCost)
        cache.write(cached, for: path)
        return cached
    }

    /// The preview kept of the file, among the others or a folder's kept, without using it.
    private func peekAny(_ path: DiskPath) -> Cached? {
        if let cached = cache.peek(path) { return cached }
        for folder in keptFolders.reversed() {
            if let cached = folder.previews[path] { return cached }
        }
        return nil
    }

    /// What a preview takes: the bytes of its picture's pixels, at most four a pixel
    /// (`QuickLookThumbnailRenderer.eightBitImage`).
    private static func cost(_ cached: Cached) -> Int {
        cached.picture?.bytes ?? 0
    }

    private func keep(_ cached: Cached, for path: DiskPath) {
        cache.write(cached, for: path)
        if let color = cached.picture?.averageColor { _ = colors.write(color, for: path) }
    }

    /// The average color of the file's preview, kept from the last time it was made; nil when none was, or it has
    /// none.
    public func averageColor(forPath path: String) -> PictureColor? {
        colors.peek(DiskPath(path))
    }

    /// Only files have previews of their content; folders, apps and other bundles keep the icons macOS
    /// draws for them.
    public static func canHaveThumbnail(_ kind: IconEntryKind) -> Bool {
        kind == .file || kind == .symlinkFile
    }

    /// Whether this store makes a preview of an item of `kind`: a file's, and an alias's of a file where its original's
    /// is shown.
    public func mayHaveThumbnail(_ kind: IconEntryKind) -> Bool {
        Self.canHaveThumbnail(kind) || (previewsAliasesOriginals && kind == .alias)
    }

    /// The preview already loaded for the file, if any; a drag shows it instead of the icon.
    public func loadedPicture(forPath path: String) -> ThumbnailPicture? {
        peekAny(DiskPath(path))?.picture
    }

    /// The preview kept of the file at `key`, for a pane to lay its place out by before asking for it: looked up by
    /// the key the pane has, without touching the order previews are let go in. None for one marked changed
    /// (`markChanged`), which may be of another file than the one at the path now.
    public func keptPicture(of key: DiskPath) -> ThumbnailPicture? {
        guard let cached = peekAny(key), cached.checkedFor != nil else { return nil }
        return cached.picture
    }

    /// Whether the store keeps any picture, to look one up by (an answer that a file has none is no picture).
    public var keepsPictures: Bool { cache.costingCount > 0 || !keptFolders.isEmpty }

    /// Lets go of every preview kept (no pane shows them any more); loads under way still answer, and the pictures on
    /// screen stay where they are drawn.
    public func dropCached() {
        cache.removeAll()
        keptFolders = []
        cache.setCostLimit(memoryLimit)
    }

    /// The files at `paths` (nil: any file) may have changed on disk, though the listing may not show it (an edit
    /// changes nothing a listing shows): the previews kept of them are checked against the files again the next time
    /// they are asked for, whatever the listing. A load under way of one is kept and given, and checked again too, as
    /// the file may have changed after it was read.
    public func markChanged(_ paths: Set<DiskPath>?) {
        if let paths {
            for path in paths {
                cache.modify(path) { $0.checkedFor = nil }
                for index in keptFolders.indices where keptFolders[index].previews[path] != nil {
                    keptFolders[index].previews[path]?.checkedFor = nil
                }
                for entry in pending[path] ?? [] { entry.load?.fileChanged = true }
            }
        } else {
            cache.modifyAll { $0.checkedFor = nil }
            for index in keptFolders.indices {
                for path in keptFolders[index].previews.keys { keptFolders[index].previews[path]?.checkedFor = nil }
            }
            for loads in pending.values {
                for entry in loads { entry.load?.fileChanged = true }
            }
        }
    }

    /// How many files may have loads listed, at the least, before the list of those finished is swept.
    private static let pendingSweep = 500
    /// How many files may have loads listed before the next sweep: twice as many as the last sweep left. A screen of
    /// the smallest icons, with a page above and below, has loads of hundreds of files under way at once, all alive:
    /// each sweep then comes after as many loads asked for as it goes through, so a burst of them costs the main thread
    /// in proportion to its size, not to its square.
    private var nextSweep = ThumbnailStore.pendingSweep

    private func started(_ load: PendingLoad, path: DiskPath) {
        if pending.count > nextSweep {
            pending = pending.filter { $0.value.contains { $0.load != nil } }
            nextSweep = max(Self.pendingSweep, pending.count * 2)
        }
        pending[path, default: []].append(WeakLoad(load: load))
    }

    private func finished(_ load: PendingLoad, path: DiskPath) {
        let left = (pending[path] ?? []).filter { $0.load != nil && $0.load !== load }
        pending[path] = left.isEmpty ? nil : left
    }

    /// Forgets every cached preview and queued request.
    public func reset() {
        cache.removeAll()
        keptFolders = []
        cache.setCostLimit(memoryLimit)
        colors.removeAll()
        queue.removeAll()
    }

    /// Calls `completion` with the item's preview (nil while it is loading or when there is none). A cached
    /// preview is given at once and checked against the file once per `listing`, so a file that changed
    /// gets a new preview the next time its folder is read, or once `markChanged` names it. One cached at a smaller
    /// `size` is given at once too, and asked for again at this size; a file with no preview at a larger size is asked
    /// for again at this one. `listing` stands for one reading of the folder:
    /// any object that changes when the list of items does. A load of the file under way that serves the request is
    /// waited for rather than asked again, and moves up the queue if it was asked for ahead of need.
    /// A preview kept at a smaller size is given at once, to show while the one asked for is made, when it was made for
    /// at least `standInAtLeast` pixels: the Info panel's large icon takes no stand-in under 128, which scaled up
    /// shows soft. `screen` is the colour space of the screen the picture is drawn on, which it is made in (nil: none
    /// in particular): one kept that was made for another screen is given at once too, as one of a smaller size is, and
    /// made again for this one. `ahead` asks for it ahead of need, behind every preview wanted now, as for an item made
    /// but off screen; the handle's `setAhead` moves it as the item comes on screen or leaves it.
    @discardableResult
    public func load(
        path: String, kind: IconEntryKind, size: Int = ThumbnailStore.pixelSize,
        shownIn screen: ScreenColorSpace? = nil,
        listing: AnyObject, standInAtLeast: Int = 0, ahead: Bool = false,
        completion: @escaping @MainActor (ThumbnailPicture?) -> Void
    ) -> LoadHandle {
        load(
            path: path, kind: kind, size: size, space: screen, listing: listing, ahead: ahead,
            standInAtLeast: standInAtLeast, completion: { picture, _ in completion(picture) })
    }

    /// As `load`, telling with each answer whether it is final: the preview checked against the file at the size asked,
    /// or the answer that it has none. One given at once otherwise is one to show meanwhile (the picture kept from
    /// before the file was checked, a smaller one), and another answer follows; a load another listing began answers
    /// first with its picture, then the check for this one. A load the file changed under as it was read (`markChanged`)
    /// answers with what it read, not final, then with the file checked again.
    @discardableResult
    public func load(
        path: String, kind: IconEntryKind, size: Int = ThumbnailStore.pixelSize,
        shownIn screen: ScreenColorSpace? = nil,
        listing: AnyObject, standInAtLeast: Int = 0, ahead: Bool = false,
        answer: @escaping @MainActor (_ picture: ThumbnailPicture?, _ final: Bool) -> Void
    ) -> LoadHandle {
        load(
            path: path, kind: kind, size: size, space: screen, listing: listing, ahead: ahead,
            standInAtLeast: standInAtLeast, completion: answer)
    }

    /// Asks for the file's preview ahead of need, as `load` would, so that it is cached once it is wanted: it waits
    /// behind every preview wanted now. The handle takes it back if it has not started.
    @discardableResult
    public func prefetch(
        path: String, kind: IconEntryKind, size: Int, shownIn screen: ScreenColorSpace? = nil, listing: AnyObject
    ) -> LoadHandle {
        load(path: path, kind: kind, size: size, space: screen, listing: listing, ahead: true) { _, _ in }
    }

    /// Whether a preview of the file, or the answer that it has none, is kept: one not kept yet is being loaded or
    /// will be.
    public func isKept(path: String) -> Bool {
        peekAny(DiskPath(path)) != nil
    }

    /// Whether the file's preview was asked for: it is being loaded, or kept.
    public func wasAsked(path: String) -> Bool {
        let key = DiskPath(path)
        return pending[key] != nil || peekAny(key) != nil
    }

    private func load(
        path: String, kind: IconEntryKind, size: Int, space: ScreenColorSpace?, listing: AnyObject, ahead: Bool,
        standInAtLeast: Int = 0, completion: @escaping @MainActor (ThumbnailPicture?, Bool) -> Void
    ) -> LoadHandle {
        guard mayHaveThumbnail(kind) else {
            completion(nil, true)
            return LoadHandle()
        }
        let followsAlias = kind == .alias
        // The file's key, made once for the request: what is kept and what is under way are both looked up by it.
        let key = DiskPath(path)
        let cached = cache.read(key) ?? takeKept(key)
        // Kept, checked for this listing and large enough: the answer, and the last.
        let answered = cached.map { $0.checkedFor === listing && $0.covers(size, in: space) } ?? false
        if let cached, !cached.covers(size, in: space), cached.size < standInAtLeast {
            // Too small a stand-in for where it shows: the picture asked for comes alone.
        } else {
            completion(cached?.picture, answered)
        }
        if answered { return LoadHandle() }
        // A preview too small, or made for a screen of another space, is made again even when the file is as it was,
        // and so is one there was none of at a larger size.
        let knownVersion = cached.flatMap { $0.covers(size, in: space) ? $0.version : nil }
        let wanted = cached?.picture != nil && cached?.space == space ? max(size, cached?.size ?? 0) : size
        let waiter = Waiter(ahead: ahead, completion)
        let loads = pending[key]?.lazy.compactMap(\.load)
        if let running = loads?.first(where: { $0.serves(size: wanted, space: space, listing: listing) }) {
            running.waiters.append(waiter)
            placeInLine(running)
            return handle(waiter, of: running)
        }
        // The folder was read again while the file's preview was being made (a download adding files to it, a step
        // of a window being resized): that load goes on and answers this request too, rather than being taken back
        // and begun again, which a folder that keeps changing would do to it over and over.
        if let other = loads?.first(where: { $0.showsMeanwhile(size: wanted, space: space) }) {
            waiter.recheck = (kind, size, space, listing, ahead)
            other.waiters.append(waiter)
            placeInLine(other)
            return handle(waiter, of: other)
        }
        let provider = self.provider
        loadCount += 1
        let number = loadCount
        let load = PendingLoad(size: wanted, space: space, listing: listing, isAhead: ahead)
        load.waiters = [waiter]
        started(load, path: key)
        load.job = queue.add(ahead: ahead) { [weak self] in
            // An alias's original, as the disk spells it; the alias itself when the original can't be found.
            // Scrolled past while it waits its turn, nothing is read, and the provider answers nothing at once.
            let source =
                followsAlias
                ? (await BlockingWork.runUnlessCancelled { Links.original(of: path) } ?? nil) ?? path : path
            let response = await provider.response(
                path: source, size: wanted, knownVersion: knownVersion, shownIn: space)
            guard let self else { return }
            self.finished(load, path: key)
            // Stopped part way, scrolled past: no picture says nothing of the file, and nothing is kept.
            if Task.isCancelled, response.picture == nil, !response.unchanged { return }
            // Told of a change while it was being read: given all the same, and checked again the next time.
            let checkedFor: AnyObject? = load.fileChanged ? nil : listing
            var thumbnail =
                response.unchanged && cached != nil
                ? Cached(
                    version: cached?.version, picture: cached?.picture, size: wanted, space: space,
                    checkedFor: checkedFor, loadNumber: number)
                : Cached(
                    version: response.version, picture: response.picture, size: wanted, space: space,
                    checkedFor: checkedFor, loadNumber: number)
            if thumbnail.picture == nil, let cached, cached.picture != nil, cached.space == space,
                cached.version == thumbnail.version
            {
                // No picture at the larger size of a file that is as it was: the smaller one stays.
                thumbnail.picture = cached.picture
            }
            if let current = self.cache.peek(key), current.picture != nil, current.size > wanted,
                current.space == space, current.checkedFor === listing, current.version == thumbnail.version
            {
                // A load of a larger size, asked for since and ended first, made a sharper picture of the file as it
                // is: it stays, and serves this load too.
                thumbnail = current
            } else if let current = self.cache.peek(key), current.loadNumber > number, current.space == space,
                current.version != thumbnail.version
                    || (current.size >= wanted && (current.picture != nil || thumbnail.picture == nil))
            {
                // A load begun later ended first, having read the file later: its picture stays, and serves this load
                // too, unless this one is a sharper picture of the file as that one found it, or a picture where that
                // one, at a larger size, found none.
                thumbnail = current
            } else {
                if let current = self.cache.peek(key), current.loadNumber > number,
                    current.version != thumbnail.version
                {
                    // A load for a screen of another space, begun later, found the file otherwise: this picture,
                    // the screen's own, is kept, and the file checked again the next time it is asked for.
                    thumbnail.checkedFor = nil
                }
                self.keep(thumbnail, for: key)
            }
            // The last answer is one checked against the file: not one the file changed under as it was read, nor one a
            // later read found another version of, which are checked again at once for the requests that asked.
            let checked = thumbnail.checkedFor != nil
            for waiter in load.waiters where !waiter.cancelled {
                // Not checked: the file is checked again for the request that asked, which this answer only shows
                // meanwhile, as a later listing's request is.
                if !checked, waiter.recheck == nil {
                    waiter.recheck = (kind, load.size, load.space, load.listing, waiter.isAhead)
                }
                // A request of a later listing is checked for it now: this answer is only its first.
                waiter.completion(thumbnail.picture, checked && waiter.recheck == nil)
                // One of a later listing: the file is checked for it now, which costs a look at the file unless it
                // changed.
                if let recheck = waiter.recheck, !waiter.cancelled {
                    waiter.recheck = nil
                    let followUp = self.load(
                        path: path, kind: recheck.kind, size: recheck.size, space: recheck.space,
                        listing: recheck.listing, ahead: recheck.ahead, completion: waiter.completion)
                    // Taken back as its first answer was told: the check goes too.
                    if waiter.cancelled { followUp.cancel() } else { waiter.followUp = followUp }
                }
            }
        }
        return handle(waiter, of: load)
    }

    /// Takes the waiter's request back, and the load once no one waits for it: out of the queue, or told to stop if it
    /// started (a picture it makes all the same is kept). One that started is told only once the main loop turns:
    /// a pane that shows its items again (the folder read again, the pane resized) takes every request back and
    /// makes it again at once, and the load under way then goes on for the new one.
    /// Its `setAhead` moves the load in the queue: wanted now while any of its waiters is, ahead of need otherwise.
    private func handle(_ waiter: Waiter, of load: PendingLoad) -> LoadHandle {
        LoadHandle(
            { [weak self, weak load] in
                waiter.cancelled = true
                waiter.followUp?.cancel()
                waiter.followUp = nil
                guard let self, let load, !load.isRemoved else { return }
                guard load.waiters.allSatisfy(\.cancelled) else {
                    // Others still wait: those left may all be wanted only ahead of need.
                    self.placeInLine(load)
                    return
                }
                self.takeBack(load)
            },
            ahead: { [weak self, weak load] isAhead in
                guard !waiter.cancelled, waiter.isAhead != isAhead else { return }
                waiter.isAhead = isAhead
                waiter.recheck?.ahead = isAhead
                waiter.followUp?.setAhead(isAhead)
                guard let self, let load, !load.isRemoved else { return }
                self.placeInLine(load)
            })
    }

    /// Moves a load not taken back to its place in the queue: among those wanted now while any request still waiting
    /// for it is wanted now, behind them once every one is wanted only ahead of need. One started goes on either way.
    private func placeInLine(_ load: PendingLoad) {
        guard !load.isRemoved else { return }
        let waiting = load.waiters.lazy.filter { !$0.cancelled }
        guard !waiting.isEmpty else { return }
        let wantedNow = waiting.contains { !$0.isAhead }
        if wantedNow, load.isAhead {
            load.isAhead = false
            queue.wantNow(load.job)
        } else if !wantedNow, !load.isAhead {
            load.isAhead = true
            queue.wantLater(load.job)
        }
    }

    /// Takes back a load no one waits for: out of the queue, or told to stop once the main loop turns.
    private func takeBack(_ load: PendingLoad) {
        if queue.remove(load.job) {
            load.isRemoved = true
            return
        }
        DispatchQueue.main.async { [weak self, weak load] in
            MainActor.assumeIsolated {
                guard let self, let load, !load.isRemoved, load.waiters.allSatisfy(\.cancelled) else { return }
                self.queue.stop(load.job)
                load.isRemoved = true
            }
        }
    }
}
