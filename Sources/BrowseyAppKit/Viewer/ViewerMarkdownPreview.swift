// Markdown's Preview in the viewer: made off the main thread from the text as it is now, with the pictures the file
// names read as it finds them, kept in place as they land, and the heading a link goes to
import AppKit
import BrowseyFoundation
import Foundation

/// What Markdown's Preview asks of the viewer that shows it.
@MainActor
protocol ViewerMarkdownPreviewHost: AnyObject {
    /// Which file shown this is: a Preview or a read of pictures begun for one file is let go once another shows.
    var showingNumber: Int { get }
    /// The text's changes, typed or read again: a Preview is made from the text as it is at one of them.
    var changes: Int { get }
    var currentTheme: ViewerTheme { get }
    var settings: ViewerSettings { get }
    var timers: any TimerScheduling { get }
    /// The Markdown the Preview is made from: the text as it is now, edits and all.
    var previewSource: String { get }
    /// The file the Markdown is read from, whose folder the pictures it names are found from.
    var previewFileURL: URL? { get }
}

/// Markdown's Preview of the text shown: its view, made off the main actor from the text as it is now
/// (`MarkdownRendering.made`), the pictures the Markdown names, read from the disk as the Preview finds them (the text
/// shows first, and the Preview is drawn again with them, where it was), its find, and the heading a link goes to.
/// Made with the viewer, as the text is; whether it shows is the viewer's (`scroll`).
@MainActor
final class ViewerMarkdownPreview {
    weak var host: ViewerMarkdownPreviewHost?

    let scroll = NSScrollView()
    /// TextKit 1, as a Markdown table is drawn with `NSTextTable`, which TextKit 2 doesn't lay out. It takes the keys
    /// of the text in Read: Return is Edit, and the page keys move it.
    let view = ViewerTextView(usingTextLayoutManager: false)
    /// Finds in Markdown's Preview, which the system's find bar would leave for the source.
    private(set) lazy var find = TextViewFind { [weak self] in self?.view }
    /// How Markdown's Preview is made, off the main actor: `MarkdownRendering.made`, or a test's, which takes its time.
    var make: @Sendable (String, ViewerTheme, Double, URL?, MarkdownImages) -> MarkdownPreview = {
        MarkdownRendering.made($0, theme: $1, fontSize: $2, file: $3, images: $4)
    }
    /// What waited for the Preview being shown searched it (`show`).
    private var searchedAsShown = false
    /// The pictures the Markdown names, read from the disk as the Preview finds them: the text shows first, and the
    /// Preview is drawn again with them.
    private var images = MarkdownImages() {
        didSet { imagesRead += 1 }
    }
    /// Counts the changes to `images`, which a Preview made from them names (`Made`).
    private var imagesRead = 0
    /// What the Preview on screen was made from, nil for none: one asked for again from the same is shown already.
    private var shows: Made?
    /// The Preview being made off the main actor (`render`), and what waits for it to show (`whenShown`).
    private var making: (made: Made, task: Task<Void, Never>, then: [() -> Void])?
    /// Counts the Previews asked for: one made after another was asked for is let go.
    private var asked = 0
    /// The Preview of the file shown, made as the Viewer view came up (`ViewerController.show`), until it is asked for.
    private var ahead: ViewerPreviewAhead?
    /// The file was read again after it changed on disk: its pictures are read again too, and the ones read before
    /// stay in the Preview until then, so it keeps its place.
    private var imagesAreStale = false
    /// The file whose pictures are being read (its `showingNumber`), so one read goes at a time.
    private var readingImagesFor: Int?
    /// That read, stopped between two pictures once another file is shown.
    private var imagesReading: Task<Void, Never>?
    /// The heading a link went to, and where the Preview was once there: pictures read after it move it down, and it
    /// is gone to again while nothing has scrolled since.
    private var headingShown: (name: String?, place: CGFloat)?
    /// The heading to show once the file being read shows its Preview: a link to another file named one.
    private var pendingHeading: String?

    /// What the Preview shows.
    var text: NSAttributedString { view.attributedString() }

    // A Preview being made and its pictures being read stop with the viewer that asked for them, as they do as it
    // shows another file (`forgetFile`): left on, they would go on reading off the main thread for a tab closed.
    isolated deinit {
        making?.task.cancel()
        ahead?.making.cancel()
        imagesReading?.cancel()
    }

    /// Another file is to show: `ahead` is its Preview made as the Viewer view came up, `heading` the heading its
    /// Preview opens at.
    func willShow(ahead: ViewerPreviewAhead?, heading: String?) {
        self.ahead = ahead
        pendingHeading = heading
        headingShown = nil
    }

    /// The file asked for is read: the heading it was to open at is gone to once its Preview shows.
    func fileRead() {
        guard let heading = pendingHeading else { return }
        pendingHeading = nil
        whenShown { [weak self] in self?.showHeading(heading) }
    }

    /// The file was read again after it changed on disk: the pictures it names are read again with its next Preview.
    func fileReadAgain() {
        imagesAreStale = true
    }

    /// What was made or read for the file shown is let go: another file shows, or several items in its place.
    func forgetFile() {
        images = MarkdownImages()
        imagesAreStale = false
        // The Preview made for the file before, and what waited for it, aren't this file's.
        letGoOfMaking()
        ahead?.making.cancel()
        ahead = nil
        imagesReading?.cancel()
        imagesReading = nil
    }

    /// The viewer is put away: the Preview shows nothing, and no heading is waited for.
    func putAway() {
        view.textStorage?.setAttributedString(NSAttributedString())
        shows = nil
        headingShown = nil
        pendingHeading = nil
    }

    /// What the Preview is made from: the file and its text as typed or read (`changes`), the theme, the size and the
    /// pictures read. The same again makes the same Preview.
    private struct Made: Equatable {
        let file: Int
        let changes: Int
        let theme: ViewerTheme
        let fontSize: Double
        let imagesRead: Int
    }

    /// The Preview of the text as it is now, made off the main actor (`MarkdownRendering.made`): a megabyte of Markdown
    /// takes about a second to parse and lay out in attributes, which would hold the window on every file shown and
    /// every picture landing. What shows meanwhile: the same file's Preview as it was, until the new
    /// one replaces it, so a picture landing, a theme or a size never blanks it; another file's, stepped from in the
    /// Preview, for at most `MainWindowController.viewerOpeningLimit`, as the Viewer view coming up waits, then nothing;
    /// what wasn't on screen (`keepingWhatShows` false), nothing at once. One asked for from what the Preview on screen
    /// was made from is shown already. Once it shows, what waits for it runs (`whenShown`).
    func render(keepingWhatShows: Bool = true) {
        guard let host else { return }
        let made = Made(
            file: host.showingNumber, changes: host.changes, theme: host.currentTheme,
            fontSize: host.settings.fontSize, imagesRead: imagesRead)
        if making?.made == made { return }
        let waiting = making?.then ?? []
        making?.task.cancel()
        making = nil
        asked += 1
        let asked = self.asked
        if shows == made {
            for work in waiting { work() }
            return
        }
        if shows?.file != host.showingNumber {
            if keepingWhatShows && shows != nil {
                let limit = MainWindowController.viewerOpeningLimit
                let timers = host.timers
                Task { [weak self] in
                    guard await timers.sleep(for: limit), let self, asked == self.asked, self.making != nil
                    else { return }
                    self.clear()
                }
            } else {
                clear()
            }
        }
        let markdown = host.previewSource
        let fileURL = host.previewFileURL
        let images = self.images
        // Made as the Viewer view came up, from the same: shown now, in the frame it comes up in, or waited for.
        let ahead = self.ahead
        self.ahead = nil
        if let ahead, ahead.theme == made.theme, ahead.fontSize == made.fontSize, ahead.file == fileURL,
            !images.hasTried, ahead.text == markdown
        {
            if let preview = ahead.made {
                return show(preview, madeFrom: made, fileURL: fileURL, then: waiting)
            }
            let task = Task { [weak self] in
                // Another Preview asked for meanwhile takes this one back, and its making with it if not begun.
                let making = ahead.making
                let preview = await withTaskCancellationHandler {
                    await making.value
                } onCancel: {
                    making.cancel()
                }
                guard let preview, let self, asked == self.asked, !Task.isCancelled else { return }
                self.show(preview, madeFrom: made, fileURL: fileURL)
            }
            making = (made, task, waiting)
            return
        }
        // Made from other than the Preview is made from now (another theme or size, the text changed, a picture tried):
        // it isn't made, if it hasn't begun.
        ahead?.making.cancel()
        let make = self.make
        let task = Task { [weak self] in
            // One asked for since (the next file stepped onto, a picture landing) cancels this: still waiting for its
            // turn, it is never made.
            guard
                let preview = await BlockingWork.runUnlessCancelled({
                    make(markdown, made.theme, made.fontSize, fileURL, images)
                }), let self, asked == self.asked, !Task.isCancelled
            else { return }
            self.show(preview, madeFrom: made, fileURL: fileURL)
        }
        making = (made, task, waiting)
    }

    /// A Preview made, shown in place of what the Preview showed, then the pictures it names that aren't read are read,
    /// what waited for it runs (the place it is scrolled to among them), and what the find bar looks for is looked for
    /// in it again, as the matches found in the text before would mark the wrong characters.
    /// `then`: what waited for it besides what waits for the Preview being made, if one is.
    private func show(
        _ preview: MarkdownPreview, madeFrom made: Made, fileURL: URL?, then: [() -> Void] = []
    ) {
        let waiting = (making?.then ?? []) + then
        making = nil
        view.textStorage?.setAttributedString(MarkdownRendering.dress(preview.text))
        view.backgroundColor = NSColor(made.theme.background)
        shows = made
        if imagesAreStale, fileURL != nil {
            readImages(preview.named, again: true)
        } else {
            readImages(preview.untried, again: false)
        }
        searchedAsShown = false
        for work in waiting { work() }
        // A find run as it showed (a file stepped onto with the find bar open) has looked in it already; else what is
        // looked for is looked for again in the text drawn anew.
        if !searchedAsShown { find.textChanged() }
    }

    /// Looks for `text` in the Preview just shown, as what waited for it: it isn't looked for again as it shows.
    func findAsShown(_ text: String) {
        find.find(text)
        searchedAsShown = true
    }

    /// The Preview empty, on the theme's background, while the file's own is made.
    private func clear() {
        view.textStorage?.setAttributedString(NSAttributedString())
        if let host { view.backgroundColor = NSColor(host.currentTheme.background) }
        shows = nil
    }

    /// Runs `work` once the Preview shows the text as it is now: at once where it does, else once it is made.
    func whenShown(_ work: @escaping () -> Void) {
        guard making != nil else { return work() }
        making?.then.append(work)
    }

    /// The Preview being made, and what waited for it, let go: another file is shown.
    private func letGoOfMaking() {
        making?.task.cancel()
        making = nil
        asked += 1
    }

    /// The pictures the Preview names and hasn't read, read off the main actor and out of Swift's shared threads
    /// (`BlockingWork`), one read at a time, stopped once another file shows; the Preview is drawn again with them,
    /// where it was, when it changes by them. `again`: every picture the file names, read in place of those read
    /// before.
    private func readImages(_ urls: [URL], again: Bool) {
        guard let host, readingImagesFor != host.showingNumber else { return }
        if again { imagesAreStale = false }
        guard !urls.isEmpty else {
            if again { images = MarkdownImages() }
            return
        }
        let number = host.showingNumber
        let spent = again ? 0 : images.bytes
        readingImagesFor = number
        imagesReading = Task { [weak self] in
            let cancel = ReadCancel()
            let read = await withTaskCancellationHandler {
                await BlockingWork.run { MarkdownImages.read(urls, spent: spent, cancel: cancel) }
            } onCancel: {
                cancel.cancel()
            }
            guard let self else { return }
            if self.readingImagesFor == number {
                self.readingImagesFor = nil
                self.imagesReading = nil
            }
            guard number == self.host?.showingNumber, !Task.isCancelled else { return }
            // None read, and none shown before that these take the place of: the Preview would be drawn the same. Unless
            // the file changed while they were read, whose Preview couldn't read its pictures again then: drawn again,
            // it does.
            let changes = read.hasPictures || (again && self.images.hasPictures)
            if again { self.images = read } else { self.images.add(read) }
            guard changes || self.imagesAreStale, !self.scroll.isHidden else { return }
            let place = self.scroll.contentView.bounds.origin
            self.render()
            self.whenShown { [weak self] in
                guard let self, !self.scroll.isHidden else { return }
                if let shown = self.headingShown, shown.place == place.y {
                    self.showHeading(shown.name)
                    return
                }
                self.scroll.contentView.scroll(to: place)
                self.scroll.reflectScrolledClipView(self.scroll.contentView)
            }
        }
    }

    /// The heading named `name` at the top of the Preview, or its top for nil. False when the Preview isn't shown or
    /// has no such heading.
    @discardableResult
    func showHeading(_ name: String?) -> Bool {
        guard !scroll.isHidden else { return false }
        var location = 0
        if let name {
            guard let line = MarkdownLink.headingLine(name, in: host?.previewSource ?? "") else { return false }
            let preview = view.attributedString()
            location =
                MarkdownRendering.location(fromSourceLine: line, in: preview)
                ?? MarkdownRendering.location(ofSourceLine: line, in: preview)
        }
        // Laid out whole, as it is drawn, so it is as tall as the way to the heading.
        if let manager = view.layoutManager, let container = view.textContainer {
            manager.ensureLayout(for: container)
            view.sizeToFit()
        }
        view.scrollLineToTop(location)
        headingShown = (name, scroll.contentView.bounds.origin.y)
        return true
    }
}
