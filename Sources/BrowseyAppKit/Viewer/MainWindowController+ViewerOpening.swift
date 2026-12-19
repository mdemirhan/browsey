// The Viewer view comes up in one go: what it shows first is made ready while the view before stays on screen
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// The read of the file a Viewer view coming up shows first, handed to its viewer: the file when it was read in time,
/// otherwise the read itself, still under way, which the viewer waits for rather than reading the file again.
struct ViewerReadAhead {
    let path: DiskPath
    let file: ViewerFile?
    let reading: Task<ViewerFile?, Never>
    /// The viewer took the read (it came up on this file): its own to call off from then on.
    var taken = false
    /// The Markdown Preview of the file, made with the read where the viewer will show it.
    var preview: ViewerPreviewAhead?
}

/// A Markdown file's Preview made while the Viewer view comes up, from what the viewer will make it from (its text, the
/// pane's theme and size, its address, no picture read yet), handed to the viewer with the read: the viewer shows it in
/// the frame it comes up in where it is made by then, and waits for it where it isn't, rather than making it again.
struct ViewerPreviewAhead {
    let text: String
    let theme: ViewerTheme
    let fontSize: Double
    let file: URL
    /// Its making, off the main actor; nil once cancelled before it began (the Viewer view not coming up after all).
    let making: Task<MarkdownPreview?, Never>
    /// It, once made.
    var made: MarkdownPreview?
}

/// The Viewer view of a pane being made ready to come up: the file it shows first being read, and its picture being
/// made where it is one, until both are or `MainWindowController.viewerOpeningLimit` has passed.
@MainActor
final class ViewerOpening {
    /// The file shown first, as the list names it.
    let path: DiskPath
    /// The folder, the view and the search results it comes up over: another one by then, and it doesn't.
    let folder: DiskPath?
    let view: ExplorerViewMode
    let searching: Bool
    /// Brings the Viewer view up, as Space and ⌘6 do.
    let enter: () -> Void
    /// What runs once it is up (Compare from a list), each press's own, in order.
    var followUps: [() -> Void] = []
    /// The file, read.
    var file: ViewerFile?
    /// Its read, handed to the viewer, finished or not.
    var reading: Task<ViewerFile?, Never>?
    /// A picture is waited for: the file is a picture file.
    var waitsForPicture = false
    /// Its picture can be drawn, or can't be made at all (drawn in its place by what draws such a file).
    var pictureReady = false
    /// The file is Markdown the viewer shows as its Preview, being made (`preview`): it is waited for as a picture is.
    var preview: ViewerPreviewAhead?
    /// The loader's listener, once `load` has returned: the picture heard of as it is kept already is waited for
    /// only once the opening is set up.
    var listening: Int?
    var limit: Task<Void, Never>?
    /// The previews asked for ahead for the filmstrip (`prefetchStrip`): left to finish once it comes up, as the strip
    /// asks for the same, and taken back if it doesn't.
    var stripLoads: [LoadHandle] = []
    /// It came up: what it asked for ahead is the Viewer's now.
    private(set) var entered = false
    private let loader: PictureLoader

    init(
        path: DiskPath, folder: DiskPath?, view: ExplorerViewMode, searching: Bool, loader: PictureLoader = .shared,
        enter: @escaping () -> Void
    ) {
        self.path = path
        self.folder = folder
        self.view = view
        self.searching = searching
        self.loader = loader
        self.enter = enter
    }

    var isReady: Bool {
        file != nil && (!waitsForPicture || pictureReady) && (preview.map { $0.made != nil } ?? true)
    }

    /// What the loader was asked for it is given back: its listener, and the file kept wanted. Once it is up, the
    /// viewer listens and wants it in its place. Its read not handed to a viewer is called off, if it hasn't begun.
    func letGo() {
        limit?.cancel()
        reading?.cancel()
        reading = nil
        // A Preview made for it and not handed to a viewer isn't made, if it hasn't begun.
        preview?.making.cancel()
        preview = nil
        if let listening { loader.stopListening(path, listening) }
        listening = nil
        loader.keep(only: [], for: ObjectIdentifier(self))
    }

    /// It comes up now.
    func comeUp() {
        entered = true
        enter()
    }

    /// It won't come up: what it asked for ahead for the filmstrip is taken back too.
    func abandon() {
        letGo()
        for handle in stripLoads { handle.cancel() }
        stripLoads = []
    }

    isolated deinit {
        // Its pane gone before it came up (the pane, the tab or the window closed): nothing stays asked for it.
        if entered { letGo() } else { abandon() }
    }
}

extension MainWindowController {
    /// The longest the view before stays on screen once the Viewer view is asked for: a picture's screen-sized decode
    /// takes 60 to 80 ms, so most come up whole; a slower one shows as it comes.
    static let viewerOpeningLimit: Duration = .milliseconds(150)

    /// Brings `pane`'s Viewer view up with `enter`, then runs `then`, once what it shows first is ready, so it comes up
    /// in one frame, its body, background, bar, filmstrip and status bar together, with the file's picture or text in
    /// it: the file is read and its picture made first, the view before staying on screen meanwhile, for at most
    /// `viewerOpeningLimit`. A second press brings it up at once, each press's `then` after. A pane that by then shows
    /// another folder, view or search, is renaming, or has a dialog open, doesn't come up; Esc and a view chosen
    /// meanwhile take it back (`cancelViewerOpening`). Where the window isn't on screen (a test's), it comes up at once.
    func openViewerWhenReady(_ pane: BrowserPane, then: (() -> Void)? = nil, enter: @escaping () -> Void) {
        if let pending = pane.viewerOpening {
            if stillApplies(pending, to: pane) {
                if let then { pending.followUps.append(then) }
                return finishOpening(pane)
            }
            cancelViewerOpening(in: pane)
        }
        guard let window, holdsViewerOpening ?? window.isVisible, let lead = viewerLead(of: pane),
            pane.content.selection.paths.count == 1, let entry = pane.content.listedEntry(at: lead),
            // By the path: a real item and a row whose name can't be read may share it, and a picture its sidecar.
            !pane.content.listsUnreadableName(among: [lead])
        else {
            enter()
            then?()
            return
        }
        let opening = ViewerOpening(
            path: lead, folder: pane.shownFolderPath, view: pane.shownViewMode,
            searching: pane.showsSearchResults,
            enter: enter)
        if let then { opening.followUps.append(then) }
        pane.viewerOpening = opening
        let read = readViewerFile
        let reading = Task { await read(lead) }
        opening.reading = reading
        Task { [weak self, weak pane, weak opening] in
            guard let file = await reading.value, let self, let pane, let opening, pane.viewerOpening === opening
            else { return }
            opening.file = file
            // Markdown the viewer shows as its Preview: the Preview is made too, as a picture is, so it comes up drawn.
            if let preview = self.previewAhead(of: file, in: pane) {
                opening.preview = preview
                Task { [weak self, weak pane, weak opening] in
                    guard let made = await preview.making.value, let self, let pane, let opening,
                        pane.viewerOpening === opening
                    else { return }
                    opening.preview?.made = made
                    if opening.isReady { self.finishOpening(pane) }
                }
            }
            if opening.isReady { self.finishOpening(pane) }
        }
        if Self.isPictureFile(entry) {
            opening.waitsForPicture = true
            let rawFiles = pane.viewerSettings(preferences).rawFiles
            let room = ViewerController.pictureRoom(on: window.screen, showsHDR: PictureLoader.shared.showsHDR)
            // As the viewer will ask for it (`PictureSlot.currentWants`), at the screen's size and whole where More
            // makes one with the picture, so what is made now is what it draws, not made again.
            let shows = rawFiles.show
            let wants = PictureWants(
                embedded: shows.showsEmbedded || shows == .embeddedOnly, rendered: shows != .embeddedOnly,
                room: room.size, hdr: room.hdr,
                whole: preferences.memoryForSpeed == .more && shows != .embeddedOnly,
                adjustments: rawFiles.adjustments)
            let loader = PictureLoader.shared
            // Kept wanted, so another viewer telling the loader what it wants doesn't take this work back.
            loader.keep(only: [lead], adjustments: rawFiles.adjustments, for: ObjectIdentifier(opening))
            let token = loader.load(
                lead, wants: wants, ahead: false, sidecars: pane.content.listedSidecars(of: lead)
            ) { [weak self, weak pane, weak opening] versions in
                guard let opening, !opening.pictureReady, PictureSlot.canDraw(versions, rawFiles: shows) else {
                    return
                }
                opening.pictureReady = true
                guard let self, let pane, opening.listening != nil, pane.viewerOpening === opening, opening.isReady
                else { return }
                self.finishOpening(pane)
            }
            opening.listening = token ?? 0
        }
        // The strip's length on screen: the pane's width at the bottom, its height on the right.
        let bounds = pane.content.view.bounds
        opening.stripLoads = prefetchStrip(
            of: pane, around: lead,
            length: pane.content.viewerFilmstrip.side.isVertical ? bounds.height : bounds.width)
        let timers = clock
        opening.limit = Task { [weak self, weak pane, weak opening] in
            guard await timers.sleep(for: Self.viewerOpeningLimit), let self, let pane, let opening,
                pane.viewerOpening === opening
            else { return }
            self.finishOpening(pane)
        }
    }

    /// The Viewer view `pane` was making ready won't come up: Esc, or another view chosen meanwhile. False with none.
    @discardableResult
    func cancelViewerOpening(in pane: BrowserPane) -> Bool {
        guard let opening = pane.viewerOpening else { return false }
        pane.viewerOpening = nil
        opening.abandon()
        return true
    }

    /// Esc while the active pane's Viewer view is being made ready takes it back, as Esc would leave it once up.
    func escapeViewerOpening(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            return false
        }
        return cancelViewerOpening(in: activePane)
    }

    /// Whether `opening` still comes up in `pane`: the folder, view and search it was asked over are on screen, in a
    /// pane of this window not showing the Viewer view already.
    private func stillApplies(_ opening: ViewerOpening, to pane: BrowserPane) -> Bool {
        pane.shownFolderPath == opening.folder && pane.shownViewMode == opening.view
            && pane.showsSearchResults == opening.searching && pane.shownViewMode != .viewer && pane.viewer == nil
            && panes.contains { $0 === pane }
    }

    /// The Viewer view `pane` is making ready comes up now, with what is ready of it, then what was to run once it is
    /// up; not if it no longer applies, or a name is being typed in the list or a dialog is open.
    private func finishOpening(_ pane: BrowserPane) {
        guard let opening = pane.viewerOpening else { return }
        pane.viewerOpening = nil
        guard stillApplies(opening, to: pane), pane.content.inlineRename == nil, !isDialogOpen,
            window?.attachedSheet == nil
        else { return opening.abandon() }
        pane.viewerReadAhead = opening.reading.map {
            ViewerReadAhead(path: opening.path, file: opening.file, reading: $0, preview: opening.preview)
        }
        opening.comeUp()
        // Taken by the viewer with the read, the read and the Preview are the viewer's now; those not taken (the Viewer
        // came up on another file, stepped to meanwhile) are let go with the opening.
        if pane.viewerReadAhead?.taken == true { opening.reading = nil }
        if pane.viewerReadAhead?.preview == nil { opening.preview = nil }
        pane.viewerReadAhead = nil
        // Let go once the viewer has asked for the file itself, so what was made for it (a whole) is taken, not dropped.
        opening.letGo()
        for followUp in opening.followUps { followUp() }
    }

    /// The Preview of `file`, begun now, where it is Markdown the pane's viewer will show as its Preview: in Read and
    /// as its Preview, as the pane opens files, with the pane's theme as the window draws it and its size. Nil for any
    /// other file; a viewer
    /// that makes its Preview from anything else after all (Edit chosen meanwhile) makes its own.
    private func previewAhead(of file: ViewerFile, in pane: BrowserPane) -> ViewerPreviewAhead? {
        guard case .text(let text, _, let language, _) = file.content,
            TextPreview.of(language: language, fileName: file.path.name) == .markdown,
            !pane.viewerDefaults.editing, pane.viewerOpensPreview, let window
        else { return nil }
        let settings = pane.viewerSettings(preferences)
        let theme = settings.theme(appAppearance: ChromeColors.appearance(of: window.contentView))
        let address = file.path.url(isDirectory: false)
        let make = makeViewerPreview
        let making = Task {
            await BlockingWork.runUnlessCancelled { make(text, theme, settings.fontSize, address, MarkdownImages()) }
        }
        return ViewerPreviewAhead(text: text, theme: theme, fontSize: settings.fontSize, file: address, making: making)
    }

    /// The previews of the items the filmstrip will show on screen around `lead` are asked for now, while the Viewer
    /// view is made ready, as the strip asks for them: those kept are in its first frame, the rest come sooner. None
    /// while the strip is turned off. Gives the requests, which the opening takes back if it doesn't come up.
    private func prefetchStrip(of pane: BrowserPane, around lead: DiskPath, length: CGFloat) -> [LoadHandle] {
        let content = pane.content
        guard pane.viewerSettings(preferences).pictureTools.filmstrip, let place = content.position(of: lead)
        else {
            return []
        }
        let entries = content.entries
        let side = content.viewerFilmstrip.size
        let half = Int(length / FilmstripView.step(for: content.viewerFilmstrip)) / 2 + 1
        let range = max(0, place - half)..<min(entries.count, place + half + 1)
        let size = ThumbnailStore.pixelSize(forIconSize: Double(side))
        let listing = NSObject()
        // The space of the strip's screen, as the strip and the Icons view ask for, so they share the pictures.
        let space = ScreenColorSpace.of(window)
        // The file shown first, then outward from it, as they are drawn.
        return range.sorted(by: { abs($0 - place) < abs($1 - place) }).map { index in
            let entry = entries[index]
            return IconThumbnails.store.load(
                path: entry.path, kind: entry.iconEntry.kind, size: size, shownIn: space, listing: listing
            ) { _ in }
        }
    }
}
