import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import os

/// The system's clipboard as Browsey's clipboard of files keeps in step with it (`SharedClipboard`): Browsey's list
/// written there, so Finder and other apps paste it, and files another app copied read from it, so Browsey pastes
/// them. Only the live app has one; tests give it a clipboard of their own, never this Mac's.
///
/// The clipboard holds one item per file, and writing or reading thousands of them takes long (writing 10,000 took
/// 0.3 s, reading 150,000 more than 2 s, measured 2026-12-08): both are done off the main thread, the clipboard opened
/// again by its name there, as Paste as File reads it (`SystemClipboard.read()`).
@MainActor
final class SystemFileClipboard {
    let pasteboard: NSPasteboard
    /// Whether Browsey may read the clipboard without macOS asking: what the system says of it (`readsFreely`), or
    /// what a test says.
    var canRead: () -> Bool
    private(set) var link = SystemClipboardLink()
    /// The writes, one after another in the order they were asked for, off the main thread.
    private let writer = DispatchQueue(label: "app.browsey.system-clipboard", qos: .userInitiated)
    /// What only the writer's queue reads and changes.
    private let writerState = WriterState()
    /// Writes asked for and not yet done.
    private var pendingWrites = 0
    /// The deliberate writes asked for so far (`write`): a copy of a file's contents asked for before one of them
    /// lands nothing (`land`).
    private var deliberateWrites = 0
    /// Those waiting for the writes asked for so far to be done (`settled`), each by a number of its own, so one that
    /// stops waiting at its time limit is taken off alone.
    private var waitingForWrites: [(id: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var nextWaiter = 0
    /// The change count the last write waiting its turn was asked at: a tidy-up asked while writes wait is asked at it
    /// too, so it can't write over something another app copied meanwhile.
    private var queuedAsked: Int?
    /// One of the writes since the writes were last all done was left out, as another app copied ahead of it.
    private var leftOutSinceSettled = false
    /// The writes asked for are all done; true when one of them was left out (`SharedClipboard`).
    var onWritesSettled: (_ leftOut: Bool) -> Void = { _ in }
    /// Run on the writer's queue before each write, before each read of another app's files, and before each copy of
    /// a file's contents lands: tests hold them there, to fix the order of what they check.
    var beforeWrite: (@Sendable () -> Void)?
    var beforeRead: (@Sendable () -> Void)?
    var beforeLanding: (@Sendable () -> Void)?

    init(pasteboard: NSPasteboard, canRead: (() -> Bool)? = nil) {
        self.pasteboard = pasteboard
        self.canRead = canRead ?? { Self.readsFreely(pasteboard) }
    }

    /// macOS lets Browsey read `pasteboard` without asking. Where it would ask, or refuse, files copied in another app
    /// are left as text copied there is: Browsey's list stays, and the button shows what ⌘V pastes. Looking at what
    /// kinds of things the clipboard holds, and at its change count, never asks.
    static func readsFreely(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.accessBehavior == .alwaysAllow
    }

    /// The clipboard's change count, which goes up with every copy in any app.
    var changeCount: Int { pasteboard.changeCount }

    /// The system's clipboard holds Browsey's list, or will once the writes asked for are done: nothing was copied
    /// anywhere since Browsey wrote it or took it in.
    var holdsList: Bool { pendingWrites > 0 || link.holdsList(at: pasteboard.changeCount) }

    /// Writes asked for are not done yet.
    var hasPendingWrites: Bool { pendingWrites > 0 }

    /// Writes are under way and the clipboard has changed since the last of them was asked for: another app may have
    /// copied ahead of them (or one of them is done, which only waiting tells apart).
    var mayBeOvertaken: Bool { pendingWrites > 0 && pasteboard.changeCount != queuedAsked }

    /// Something was copied, in some app, since the clipboard was last looked at. Browsey's own writes under way are
    /// not: what they write is its list.
    var hasUnlookedChange: Bool { pendingWrites == 0 && link.lookedAt != pasteboard.changeCount }

    // MARK: Out

    /// Writes `clipboard` on the system's clipboard, in place of whatever it held: each item's address, a folder's
    /// with a slash at its end, and on the first their names as text, as Finder writes a copy. An empty clipboard
    /// empties it. What is written is known without reading the disk. It is written off the main thread, after the
    /// writes asked for before it; something another app copied since it was asked for is left as it is, as what was
    /// copied last. `deliberate`: something was done to put files on the clipboard (a Copy, an Add, Put Back), which
    /// is asked at the clipboard as it is now; a tidy-up is asked where the clipboard last held the list, or where the
    /// writes waiting were asked, so a copy another app makes at any moment after is never written over.
    func write(_ clipboard: CopyPasteClipboard, deliberate: Bool) {
        let items = ClipboardRules.systemItems(clipboard)
        let name = pasteboard.name
        let asked =
            deliberate
            ? pasteboard.changeCount
            : (pendingWrites > 0 ? queuedAsked : link.heldAt) ?? pasteboard.changeCount
        queuedAsked = asked
        let state = writerState
        let hold = beforeWrite
        pendingWrites += 1
        if deliberate {
            deliberateWrites += 1
            // A copy of a file's contents waiting its turn was asked for before this: it lands nothing.
            withdrawLandings()
        }
        writer.async { [weak self] in
            hold?()
            let written = Self.writeNow(
                items, to: NSPasteboard(name: name), asked: asked, deliberate: deliberate, state: state)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.wrote(at: written) }
            }
        }
    }

    /// What the writer knows of the clipboard, kept on its queue and read and changed only there.
    private final class WriterState: @unchecked Sendable {
        /// The change count after the writer's last write of the list.
        var lastWritten: Int?
        /// The changes the writer made one after another, its writes of the list and the copies of a file's contents
        /// it landed, with nothing copied anywhere between them: the change count before the first, and the one after
        /// the last.
        var ownRun: (from: Int, to: Int)?

        /// Every change to the clipboard since change count `asked` (`now` at most) was the writer's own.
        func onlyOwnChanges(since asked: Int, now: Int) -> Bool {
            if now == asked { return true }
            guard let ownRun else { return false }
            return ownRun.to == now && ownRun.from <= asked
        }

        /// The writer changed the clipboard from change count `before` to `after`.
        func changed(from before: Int, to after: Int) {
            if let ownRun, ownRun.to == before {
                self.ownRun = (ownRun.from, after)
            } else {
                ownRun = (before, after)
            }
        }
    }

    /// Writes `items` on `pasteboard`, unless something was copied since the write was asked for, at `asked`: its
    /// change count after, or nil when it left what was copied as it was. A deliberate write goes over the writer's
    /// own changes since it was asked (its writes of the list, and a copy of a file's contents asked before it), as
    /// what was asked last; a tidy-up only over the list, where the clipboard holds it as it was asked or as the
    /// writer last wrote it.
    private nonisolated static func writeNow(
        _ items: [SystemClipboardItem], to pasteboard: NSPasteboard, asked: Int, deliberate: Bool, state: WriterState
    ) -> Int? {
        // Made before the clipboard is emptied, so it is empty for as short a time as can be.
        let written = items.map { item in
            let pasted = NSPasteboardItem()
            pasted.setString(DiskPath(item.path).url(isDirectory: item.isDirectory).absoluteString, forType: .fileURL)
            return pasted
        }
        written.first?.setString(ClipboardRules.systemNamesText(items), forType: .string)
        let now = pasteboard.changeCount
        let free =
            deliberate ? state.onlyOwnChanges(since: asked, now: now) : now == asked || now == state.lastWritten
        guard free else { return nil }
        let emptied = pasteboard.clearContents()
        state.lastWritten = emptied
        if !written.isEmpty {
            guard pasteboard.writeObjects(written), pasteboard.changeCount == emptied else {
                state.lastWritten = nil
                state.ownRun = nil
                return nil
            }
        }
        state.changed(from: now, to: emptied)
        return emptied
    }

    private func wrote(at changeCount: Int?) {
        pendingWrites -= 1
        if let changeCount { link.wrote(at: changeCount) } else { leftOutSinceSettled = true }
        guard pendingWrites == 0 else { return }
        queuedAsked = nil
        let leftOut = leftOutSinceSettled
        leftOutSinceSettled = false
        let waiting = waitingForWrites
        waitingForWrites = []
        for each in waiting { each.continuation.resume() }
        onWritesSettled(leftOut)
    }

    /// Returns once the writes asked for so far are done.
    func settled() async {
        await waitForWrites(within: nil)
    }

    /// Returns once the writes asked for so far are done, or `limit` has passed, whichever comes first.
    func settled(within limit: Duration) async {
        await waitForWrites(within: limit)
    }

    private func waitForWrites(within limit: Duration?) async {
        guard pendingWrites > 0 else { return }
        let id = nextWaiter
        nextWaiter += 1
        await withCheckedContinuation { continuation in
            waitingForWrites.append((id, continuation))
            guard let limit else { return }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: limit)
                self?.stopWaiting(id)
            }
        }
    }

    /// The waiter `id` stops waiting at its time limit, if the writes haven't let it go already: each is let go once.
    private func stopWaiting(_ id: Int) {
        guard let index = waitingForWrites.firstIndex(where: { $0.id == id }) else { return }
        waitingForWrites.remove(at: index).continuation.resume()
    }

    // MARK: A file's contents

    /// The clipboard as a copy of a file's contents was asked for (Copy Contents), for its landing to tell what was
    /// copied since (`land`).
    struct ContentsMark: Sendable {
        fileprivate let changeCount: Int
        fileprivate let deliberateWrites: Int
    }

    /// What a copy of a file's contents came to.
    enum ContentsLanding: Equatable, Sendable {
        case landed
        /// Something was copied since it was asked for, in Browsey or another app, and stays.
        case overtaken
        /// The clipboard refused it.
        case refused
    }

    /// A copy of a file's contents waiting its turn on the writer's queue, which a later copy withdraws.
    private final class Landing: Sendable {
        private let withdrawn = OSAllocatedUnfairLock(initialState: false)
        func withdraw() { withdrawn.withLock { $0 = true } }
        var isWithdrawn: Bool { withdrawn.withLock { $0 } }
    }

    /// The copies of a file's contents waiting their turn behind Browsey's writes.
    private var waitingLandings: [Landing] = []
    /// The looks and landings of copies of a file's contents waiting their turn on the writer's queue.
    private var contentsWaiting = 0

    /// A copy of a file's contents waits its turn behind Browsey's writes, to look at the clipboard or to land.
    var hasContentsWaiting: Bool { contentsWaiting > 0 }

    /// Marks the clipboard as a copy of a file's contents is asked for. A copy asked for before, still waiting its
    /// turn behind Browsey's writes, lands nothing: this one is asked for last.
    func markContents() -> ContentsMark {
        withdrawLandings()
        return ContentsMark(changeCount: pasteboard.changeCount, deliberateWrites: deliberateWrites)
    }

    private func withdrawLandings() {
        for landing in waitingLandings { landing.withdraw() }
    }

    /// Nothing was copied since `mark`, once the writes asked for so far are done (`land`).
    func nothingCopied(since mark: ContentsMark) async -> Bool {
        guard deliberateWrites == mark.deliberateWrites else { return false }
        let asked = mark.changeCount
        let free = await afterWrites { pasteboard, state in
            state.onlyOwnChanges(since: asked, now: pasteboard.changeCount)
        }
        // Something put on the clipboard in Browsey while this waited is written after it, as what was done last.
        return free && deliberateWrites == mark.deliberateWrites
    }

    /// Lands a copy of a file's contents asked for at `mark`, by `write`: after the writes asked for so far, in turn
    /// with them, and unless something was copied since. The writes of the list asked for before the mark and the
    /// tidy-ups since aren't a copy, nor is a copy of contents asked for before it, landed meanwhile: what Browsey
    /// writes of itself never makes the copy asked for last land nothing. Something copied in another app, or done in
    /// Browsey to put files on the clipboard (`write` with `deliberate`) or a later copy of contents asked for, after
    /// the mark, is, and stays: one asked for while this waits its turn withdraws it.
    func land(
        since mark: ContentsMark, _ write: @escaping @Sendable (NSPasteboard) -> PasteboardWrite
    ) async -> ContentsLanding {
        guard deliberateWrites == mark.deliberateWrites else { return .overtaken }
        let asked = mark.changeCount
        let hold = beforeLanding
        let landing = Landing()
        waitingLandings.append(landing)
        defer { waitingLandings.removeAll { $0 === landing } }
        return await afterWrites { pasteboard, state in
            guard !landing.isWithdrawn else { return .overtaken }
            hold?()
            let now = pasteboard.changeCount
            guard state.onlyOwnChanges(since: asked, now: now) else { return .overtaken }
            switch write(pasteboard) {
            case .written(let landed):
                state.changed(from: now, to: landed)
                return .landed
            case .overtaken:
                state.ownRun = nil
                return .overtaken
            case .refused:
                state.ownRun = nil
                return .refused
            }
        }
    }

    /// Runs `work` on the writer's queue, after the writes asked for so far, on the clipboard opened again by its name.
    private func afterWrites<Answer: Sendable>(
        _ work: @escaping @Sendable (NSPasteboard, WriterState) -> Answer
    ) async -> Answer {
        let name = pasteboard.name
        let state = writerState
        contentsWaiting += 1
        defer { contentsWaiting -= 1 }
        return await withCheckedContinuation { continuation in
            writer.async { continuation.resume(returning: work(NSPasteboard(name: name), state)) }
        }
    }

    // MARK: In

    /// What a look at the system's clipboard found.
    enum Found: Equatable {
        case nothingNew
        /// Something other than files Browsey may read was copied: Browsey's list stays.
        case somethingElse
        /// Another app copied files, the clipboard at this change count: they are read off the main thread
        /// (`items(onPasteboardNamed:)`).
        case files(changeCount: Int)
    }

    /// Looks at the system's clipboard: its change count and what kinds of things it holds, nothing more. While
    /// Browsey's own writes are under way there is nothing new: what they write is its list.
    func look() -> Found {
        guard pendingWrites == 0 else { return .nothingNew }
        let changeCount = pasteboard.changeCount
        let types = pasteboard.types ?? []
        let holdsFiles = types.contains(.fileURL) || types.contains(Self.legacyFilenames)
        switch link.look(at: changeCount, holdsFiles: holdsFiles, canRead: canRead()) {
        case .nothingNew: return .nothingNew
        case .somethingElse: return .somethingElse
        case .otherFiles: return .files(changeCount: changeCount)
        }
    }

    /// The paths an older app writes for the files it copies.
    nonisolated static let legacyFilenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    /// The files on the clipboard named `name`, as they are on disk: each item's address read (or the paths an older
    /// app wrote, where there are none), each path as its disk spells it, with its kind, what isn't there left out.
    /// Only the files' addresses are read: files an app only promises (Photos, Mail) aren't asked for. Reads the
    /// clipboard and the disk: off the main thread.
    nonisolated static func items(onPasteboardNamed name: NSPasteboard.Name, hold: (@Sendable () -> Void)? = nil)
        -> [DraggedInItem]
    {
        hold?()
        let pasteboard = NSPasteboard(name: name)
        let urls = pasteboard.pasteboardItems?.compactMap { $0.string(forType: .fileURL) } ?? []
        let legacy = urls.isEmpty ? pasteboard.propertyList(forType: legacyFilenames) as? [String] ?? [] : []
        let paths = DragPasteboard.paths(fileURLStrings: urls, legacyPaths: legacy)
        return DragPasteboard.draggedIn(DragPasteboardContents(changeCount: 0, paths: paths)).items
    }

    /// Browsey's list is now the files another app copied, which the clipboard held at `changeCount`.
    func tookIn(at changeCount: Int) {
        link.tookIn(at: changeCount)
    }
}
