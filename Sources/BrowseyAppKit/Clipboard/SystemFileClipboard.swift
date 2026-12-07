import AppKit
import BrowseyFileSystem
import BrowseyFoundation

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
    /// Run on the writer's queue before each write, and before each read of another app's files: tests hold them
    /// there, to fix the order of what they check.
    var beforeWrite: (@Sendable () -> Void)?
    var beforeRead: (@Sendable () -> Void)?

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
        writer.async { [weak self] in
            hold?()
            let written = Self.writeNow(items, to: NSPasteboard(name: name), asked: asked, state: state)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.wrote(at: written) }
            }
        }
    }

    /// The change count after the writer's last write, kept on its queue.
    private final class WriterState: @unchecked Sendable {
        var lastWritten: Int?
    }

    /// Writes `items` on `pasteboard`, unless another app copied since the write was asked for, at `asked`, or since
    /// the writer's last write: its change count after, or nil when it left another app's copy as it was.
    private nonisolated static func writeNow(
        _ items: [SystemClipboardItem], to pasteboard: NSPasteboard, asked: Int, state: WriterState
    ) -> Int? {
        // Made before the clipboard is emptied, so it is empty for as short a time as can be.
        let written = items.map { item in
            let pasted = NSPasteboardItem()
            pasted.setString(DiskPath(item.path).url(isDirectory: item.isDirectory).absoluteString, forType: .fileURL)
            return pasted
        }
        written.first?.setString(ClipboardRules.systemNamesText(items), forType: .string)
        let now = pasteboard.changeCount
        guard now == asked || now == state.lastWritten else { return nil }
        let emptied = pasteboard.clearContents()
        state.lastWritten = emptied
        guard !written.isEmpty else { return emptied }
        guard pasteboard.writeObjects(written), pasteboard.changeCount == emptied else {
            state.lastWritten = nil
            return nil
        }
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
