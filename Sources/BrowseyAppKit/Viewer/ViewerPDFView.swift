import AppKit
import PDFKit

/// A PDF shown by the viewer itself, as Preview shows one: its pages one under another, at the pane's width when it
/// opens and again with Zoom to Fit, kept so as the pane is resized and as the system's scroll bars change. It zooms,
/// and goes a page at a time with ← and → while the page is no wider than the pane.
///
/// The width is fitted here, not by PDFKit's `autoScales`, which fits the pages to the view's whole width: a scroller of
/// the legacy style beside them then covers their right edge, and they scroll sideways by its width, which takes ← and
/// → from the pages (`stepPage`).
final class ViewerPDFView: PDFView {
    /// The scale changed, or the page shown: the menus and the pane's bottom bar say so.
    var onChange: () -> Void = {}
    /// How the pages are sized: to the pane's width, or a scale chosen.
    private(set) var fit = Fit.width
    /// The scale this view set last: one it didn't set came from a pinch.
    private var scaleSet: CGFloat?
    /// ↑ and ↓ glide, as a web view's do; PDFKit's own move a line for each key repeat.
    private lazy var keyScroller = ViewerKeyScroller { [weak self] in self?.documentView?.enclosingScrollView }
    /// PDFKit's scroll view, resized or given the other style of scrollers: the width is fitted again.
    private var visibleArea: VisibleAreaWatch?
    private weak var watchedScroll: NSScrollView?

    enum Fit { case width, none }

    /// PDFKit's right-click items for the selection, with what the viewer adds below them, the file's items.
    var onMenu: ((NSMenu?) -> NSMenu?)?

    /// Where Copy puts the text selected: the clipboard, written by PDFKit's own Copy. A test gives a pasteboard of
    /// its own, which is given the selection's text, so a run never takes what the person at the Mac copied.
    var pasteboard = NSPasteboard.general

    override func copy(_ sender: Any?) {
        guard pasteboard !== NSPasteboard.general else { return super.copy(sender) }
        guard let selected = currentSelection?.attributedString, selected.length > 0 else { return }
        pasteboard.clearContents()
        pasteboard.writeObjects([selected])
    }

    /// A right-click: Copy alone where text is selected, over the file's menu (`onMenu`); PDFKit's own items (its zoom,
    /// page layouts and steps, Look Up) are the bar's, ⋯'s and the keys', or left out.
    override func menu(for event: NSEvent) -> NSMenu? {
        let own = super.menu(for: event)
        guard let onMenu else { return own }
        return onMenu(currentSelection?.string?.isEmpty == false ? SelectionMenu.copy(for: self) : nil)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        displayMode = .singlePageContinuous
        displaysPageBreaks = true
        autoScales = false
        minScaleFactor = 0.1
        maxScaleFactor = 8
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: self)
        center.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Shows `document` at the pane's width, or where the one before was (`keepingPlace`: the same file read again).
    func show(_ document: PDFDocument?, keepingPlace: Bool) {
        keyScroller.stop()
        let place = keepingPlace ? (page: currentPage.flatMap { self.document?.index(for: $0) }, fit, scaleFactor) : nil
        // A search in the document before is stopped while it is still that one's: it would go on through its pages,
        // and keep it, until its end.
        if document !== self.document { stopFinding() }
        self.document = document
        watchVisibleArea()
        guard let place, let document else {
            fitWidth()
            toTop()
            return
        }
        switch place.1 {
        case .width: fitWidth()
        case .none: setScale(place.2)
        }
        if let index = place.page, index < document.pageCount, let page = document.page(at: index) { go(to: page) }
    }

    // MARK: Zoom

    /// Which of Zoom In, Zoom Out, Actual Size and Zoom to Fit would change what shows.
    var canZoomInNow: Bool { document != nil && canZoomIn }
    var canZoomOutNow: Bool { document != nil && canZoomOut }
    var isActualSize: Bool { abs(scaleFactor - 1) < 0.005 }
    var fitsWidth: Bool { fit == .width }

    func zoomInStep() {
        let page = currentPage
        zoomIn(nil)
        fixedAfterZoom(on: page)
    }

    func zoomOutStep() {
        let page = currentPage
        zoomOut(nil)
        fixedAfterZoom(on: page)
    }

    func actualSize() { zoom(to: 1) }

    /// The pages at `scale` of their size, on the page the pane shows most of: 100%, or Zoom to 50% or 200%.
    func zoom(to scale: CGFloat) {
        let page = currentPage
        setScale(scale)
        fixedAfterZoom(on: page)
    }

    /// The pages as wide as the pane, as a PDF opens, on the page the pane shows most of.
    func fitWidth() {
        let page = currentPage
        fit = .width
        fitToWidth()
        if let page, currentPage != page { go(to: page) }
        onChange()
    }

    /// The scale that fits the widest page, with its margins, in the width that shows: PDFKit's own fit to the view's
    /// whole width, narrowed by a legacy scroller's width when the pages are too tall to show without one. Decided from
    /// the pages, not from whether a scroller shows now, so a scale that makes it come or go doesn't swing back.
    var widthFitScale: CGFloat {
        let whole = scaleFactorForSizeToFit
        guard whole > 0, let scroll = documentView?.enclosingScrollView else { return whole }
        let width = scroll.frame.width
        let scroller = scroll.legacyScrollerWidth
        guard scroller > 0, width > scroller, pagesAreTaller(than: scroll.frame.height, at: whole) else { return whole }
        return whole * (width - scroller) / width
    }

    /// Whether the pages, one under another with their breaks, are taller than `height` at `scale`: counted from the
    /// first page until they are, so a long document stops at its first pages.
    private func pagesAreTaller(than height: CGFloat, at scale: CGFloat) -> Bool {
        guard let document else { return false }
        let breaks = displaysPageBreaks ? pageBreakMargins.top + pageBreakMargins.bottom : 0
        var total: CGFloat = 0
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let size = page.bounds(for: displayBox).size
            total += (page.rotation % 180 == 0 ? size.height : size.width) + breaks
            if total * scale > height + 0.5 { return true }
        }
        return false
    }

    private func fitToWidth() {
        guard fit == .width, document != nil else { return }
        let scale = widthFitScale
        guard scale > 0 else { return }
        // Already at it (PDFKit's own first scale may be): taken as this view's, so a pinch from it is told apart.
        guard abs(scaleFactor - scale) > 0.0005 else {
            scaleSet = scaleFactor
            return
        }
        set(scale)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if fit == .width { needsLayout = true }
    }

    override func layout() {
        super.layout()
        fitToWidth()
    }

    private func watchVisibleArea() {
        guard let scroll = documentView?.enclosingScrollView, scroll !== watchedScroll else { return }
        watchedScroll = scroll
        visibleArea = VisibleAreaWatch(scroll) { [weak self] in
            guard let self, self.fit == .width else { return }
            self.needsLayout = true
        }
    }

    private func setScale(_ scale: CGFloat) {
        fit = .none
        set(scale)
    }

    private func set(_ scale: CGFloat) {
        let scale = min(max(scale, minScaleFactor), maxScaleFactor)
        scaleSet = scale
        scaleFactor = scale
    }

    private func fixedAfterZoom(on page: PDFPage?) {
        fit = .none
        scaleSet = scaleFactor
        if let page, currentPage != page { go(to: page) }
        onChange()
    }

    @objc private func scaleChanged() {
        // A scale this view didn't set came from a pinch: it is the one chosen from then on.
        if let scaleSet, abs(scaleSet - scaleFactor) > 0.005 {
            fit = .none
            self.scaleSet = scaleFactor
        }
        onChange()
    }

    @objc private func pageChanged() { onChange() }

    // MARK: Moving

    /// Moves the pages by `pages` of the pane's height, down or up (negative).
    func scroll(pages: CGFloat) {
        guard let scrollView = documentView?.enclosingScrollView, let document = scrollView.documentView else {
            _ = pages > 0 ? goToNextPage(nil) : goToPreviousPage(nil)
            return
        }
        let clip = scrollView.contentView
        var bounds = clip.bounds
        bounds.origin.y += (document.isFlipped ? 1 : -1) * bounds.height * pages
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// A plain arrow key, before PDFKit sees it: true when it glides the pages.
    func arrowKeyDown(_ event: NSEvent) -> Bool {
        document != nil && keyScroller.keyDown(event)
    }

    func arrowKeyUp(_ event: NSEvent) { keyScroller.keyUp(event) }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { keyScroller.stop() }
        super.viewWillMove(toWindow: newWindow)
    }

    /// The page after or before the one shown, while the page is no wider than the pane: wider, ← and → move it sideways
    /// as they would. At the first page or the last it stops quietly, as a list's arrows stop at its ends. False when
    /// they are left to the view.
    func stepPage(forward: Bool) -> Bool {
        guard let scrollView = documentView?.enclosingScrollView, let document = scrollView.documentView else {
            return false
        }
        if document.frame.width > scrollView.contentView.bounds.width + 1 { return false }
        if forward ? canGoToNextPage : canGoToPreviousPage {
            _ = forward ? goToNextPage(nil) : goToPreviousPage(nil)
        }
        return true
    }

    // MARK: Find

    /// The matches found of what is looked for, in the order of the pages, and the one shown.
    private(set) var matches: [PDFSelection] = []
    private(set) var matchIndex: Int?
    /// Looking for text, which is done a page at a time off the main thread.
    private(set) var isFinding = false
    var onFindChange: () -> Void = {}
    private var findObservers: [NSObjectProtocol] = []

    /// Looks for `text`, without regard to case or accents; the first match is shown once found. Empty stops.
    func find(_ text: String) {
        stopFinding()
        guard let document, !text.isEmpty else {
            onFindChange()
            return
        }
        let center = NotificationCenter.default
        findObservers = [
            center.addObserver(forName: .PDFDocumentDidFindMatch, object: document, queue: .main) { [weak self] note in
                // Told on the main queue, as asked.
                nonisolated(unsafe) let note = note
                MainActor.assumeIsolated {
                    self?.found(note.userInfo?["PDFDocumentFoundSelection"] as? PDFSelection)
                }
            },
            center.addObserver(forName: .PDFDocumentDidEndFind, object: document, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.endedFinding() }
            },
        ]
        isFinding = true
        document.beginFindString(text, withOptions: [.caseInsensitive, .diacriticInsensitive])
        onFindChange()
    }

    private func found(_ selection: PDFSelection?) {
        guard let selection else { return }
        selection.color = NSColor.findHighlightColor.withAlphaComponent(0.55)
        matches.append(selection)
        // Marked a page's worth at a time, not one by one, which would draw the pages again for each.
        if matches.count == 1 || matches.count % 50 == 0 { highlightedSelections = matches }
        if matchIndex == nil { showMatch(0) } else { onFindChange() }
    }

    private func endedFinding() {
        isFinding = false
        highlightedSelections = matches.isEmpty ? nil : matches
        onFindChange()
    }

    /// The next match, or the one before; it goes round at the ends. Beeps with none.
    func stepMatch(forward: Bool) {
        guard !matches.isEmpty else {
            NSSound.beep()
            return
        }
        let index = matchIndex.map { ($0 + (forward ? 1 : -1) + matches.count) % matches.count } ?? 0
        showMatch(index)
    }

    private func showMatch(_ index: Int) {
        matchIndex = index
        let match = matches[index]
        setCurrentSelection(match, animate: false)
        go(to: match)
        onFindChange()
    }

    /// Gone mid-search (the viewer put away), the search stops and its observers go: the document, which may be kept
    /// elsewhere, would otherwise go on looking through every page for no one.
    isolated deinit {
        for observer in findObservers { NotificationCenter.default.removeObserver(observer) }
        if isFinding { document?.cancelFindString() }
    }

    func stopFinding() {
        for observer in findObservers { NotificationCenter.default.removeObserver(observer) }
        findObservers = []
        if isFinding { document?.cancelFindString() }
        isFinding = false
        matches = []
        matchIndex = nil
        highlightedSelections = nil
        clearSelection()
    }

    // MARK: The zoom kept for the next file

    /// The zoom chosen, to show the next PDF at: nil while it is at the pane's width, as a PDF opens.
    var keptZoom: KeptZoom? {
        switch fit {
        case .width: nil
        case .none: .scale(scaleFactor)
        }
    }

    func apply(_ kept: KeptZoom?) {
        switch kept {
        case nil: break
        case .scale(let scale):
            setScale(scale)
            toTop()
            onChange()
        }
    }

    /// The top of the first page, at its left edge. PDFKit keeps another place as the scale it opens at is set: the
    /// first page's top was cut off by about a sixth of its height.
    private func toTop() {
        layoutDocumentView()
        guard let scrollView = documentView?.enclosingScrollView, let pages = scrollView.documentView else { return }
        let clip = scrollView.contentView
        var bounds = clip.bounds
        bounds.origin = NSPoint(
            x: pages.bounds.minX, y: pages.isFlipped ? pages.bounds.minY : pages.bounds.maxY - bounds.height)
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scrollView.reflectScrolledClipView(clip)
    }
}

/// A zoom scale kept from one file to the next of its kind as the viewer steps through a folder (nil means open fitted).
enum KeptZoom: Equatable {
    case scale(CGFloat)
}
