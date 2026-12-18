// What the viewer's large area shows a file as, one body for each way of showing it: its view, made when first
// needed, and what it answers for the bar, the keyboard, find, Select All, pages and zoom
import AppKit
import BrowseyFoundation
import PDFKit
import WebKit

/// The ways the viewer shows a file. `preview`: Markdown's; `richPreview`: the Preview of HTML, SVG, CSV and JSON.
enum ViewerBodyKind: Equatable, Sendable {
    case text, preview, richPreview, quickLook, image, pdf, media, message, card
}

/// One way the viewer's large area shows a file. One shows at a time (`ViewerController.showBody`); the others are
/// hidden, made or not. A body made when first needed (a PDF's, a movie's, a card) answers as an empty one until it
/// is: whatever only asks of it makes nothing. What doesn't apply to a body answers no, nothing or nil.
@MainActor
protocol ViewerBody: AnyObject {
    var kind: ViewerBodyKind { get }
    /// Its view in the large area, nil while it isn't made.
    var viewIfMade: NSView? { get }
    /// Shown, made first where it wasn't; or hidden, made or not.
    func setShown(_ shown: Bool)
    /// Another body shows in its place (`next`), its own find stopped: what it showed is let go.
    func letGo(for next: ViewerBodyKind)
    /// What it shows the file as, for which buttons the bar shows.
    var fileKind: ViewerFileKind { get }
    /// Its view that takes the keyboard while it shows; nil for the viewer itself.
    var keyboardView: NSView? { get }
    /// The view the file is in, which Select All gives the keyboard to unless it is in it already.
    var contentView: NSView? { get }
    /// Its own find, under the viewer's find bar; nil for none (text has the system's own).
    var finder: ViewerFinding? { get }
    /// What the find bar's field says it looks in; nil for the viewer's own words for a document.
    var findPlaceholder: String? { get }
    /// The marks its find left go.
    func stopFinding()
    /// What Select All would select in it, as one file shown alone.
    var selectAll: ViewerSelectAll.Content { get }
    /// Whether Select All of its own selected some of it.
    var selectsSomeText: Bool { get }
    /// A page or part of one; false where it doesn't move by pages.
    func page(_ pages: CGFloat) -> Bool
    /// Its pages or slides, 0 for none.
    var pageCount: Int { get }
    var pageIndex: Int? { get }
    func goToPage(_ index: Int) -> Bool
    /// It is text, which zooms by the pane's text size (`ViewerSettings.fontSize`).
    var zoomsTextSize: Bool { get }
    /// Which of its own zoom commands would change what shows; nil where it doesn't zoom by itself.
    var zoomSteps: Set<ViewerZoom>? { get }
    func zoom(_ zoom: ViewerZoom)
    /// Whether it zooms to 25%, 50%, 100% and 200%, which the ⋯ menu then shows.
    var hasZoomPresets: Bool { get }
    func canZoom(to scale: CGFloat) -> Bool
    /// Between `scale` and fit; false where it can't.
    func zoom(to scale: CGFloat) -> Bool
    /// Its zoom, for the bars; nil where it has none.
    var zoomScale: CGFloat? { get }
    /// The zoom the next file of its kind opens at, as it is now, given the one kept before.
    func zoomToKeep(_ kept: KeptZoom?) -> KeptZoom?
}

extension ViewerBody {
    func letGo(for next: ViewerBodyKind) {}
    var keyboardView: NSView? { nil }
    var contentView: NSView? { nil }
    var finder: ViewerFinding? { nil }
    var findPlaceholder: String? { nil }
    func stopFinding() {}
    var selectAll: ViewerSelectAll.Content { .other }
    var selectsSomeText: Bool { false }
    func page(_ pages: CGFloat) -> Bool { false }
    var pageCount: Int { 0 }
    var pageIndex: Int? { nil }
    func goToPage(_ index: Int) -> Bool { false }
    var zoomsTextSize: Bool { false }
    var zoomSteps: Set<ViewerZoom>? { nil }
    func zoom(_ zoom: ViewerZoom) {}
    var hasZoomPresets: Bool { false }
    func canZoom(to scale: CGFloat) -> Bool { false }
    func zoom(to scale: CGFloat) -> Bool { false }
    var zoomScale: CGFloat? { nil }
    func zoomToKeep(_ kept: KeptZoom?) -> KeptZoom? { kept }
}

/// Whether `text` has any: an empty file has nothing to select.
@MainActor private func hasText(_ text: NSTextView) -> Bool { (text.textStorage?.length ?? 0) > 0 }

// MARK: Text

/// The text itself, its source, read or edited.
@MainActor
final class ViewerTextBody: ViewerBody {
    let scrollView: ViewerTextScrollView
    let textView: ViewerTextView

    init(scrollView: ViewerTextScrollView, textView: ViewerTextView) {
        self.scrollView = scrollView
        self.textView = textView
    }

    var kind: ViewerBodyKind { .text }
    var viewIfMade: NSView? { scrollView }
    func setShown(_ shown: Bool) { scrollView.isHidden = !shown }
    var fileKind: ViewerFileKind { .text }
    var keyboardView: NSView? { textView }
    var contentView: NSView? { textView }
    var selectAll: ViewerSelectAll.Content { hasText(textView) ? .text : .other }
    var selectsSomeText: Bool { textView.selectedRange().length > 0 }
    func page(_ pages: CGFloat) -> Bool {
        textView.page(pages)
        return true
    }
    var zoomsTextSize: Bool { true }
}

// MARK: Markdown's Preview

extension ViewerMarkdownPreview: ViewerBody {
    var kind: ViewerBodyKind { .preview }
    var viewIfMade: NSView? { scroll }
    func setShown(_ shown: Bool) { scroll.isHidden = !shown }
    var fileKind: ViewerFileKind { .text }
    var keyboardView: NSView? { view }
    var contentView: NSView? { view }
    var finder: ViewerFinding? { find }
    var findPlaceholder: String? { "Find in Preview" }
    func stopFinding() { find.stopFinding() }
    var selectAll: ViewerSelectAll.Content { hasText(view) ? .text : .other }
    var selectsSomeText: Bool { view.selectedRange().length > 0 }
    func page(_ pages: CGFloat) -> Bool {
        view.page(pages)
        return true
    }
    var zoomsTextSize: Bool { true }
}

// MARK: The Preview of HTML, SVG, CSV and JSON

/// The Preview of HTML, SVG, CSV and JSON (`ViewerRichPreview`), made the first time one shows.
@MainActor
final class ViewerRichPreviewBody: ViewerBody {
    private(set) var ifMade: ViewerRichPreview?
    private let make: () -> ViewerRichPreview

    /// `make`: a Preview made, wired and in its place, hidden.
    init(make: @escaping () -> ViewerRichPreview) {
        self.make = make
    }

    var preview: ViewerRichPreview {
        if let made = ifMade { return made }
        let made = make()
        ifMade = made
        return made
    }

    var kind: ViewerBodyKind { .richPreview }
    var viewIfMade: NSView? { ifMade }
    func setShown(_ shown: Bool) {
        if shown { preview.isHidden = false } else { ifMade?.isHidden = true }
    }
    /// Its source keeps it, to switch back to at once; anything else lets it go.
    func letGo(for next: ViewerBodyKind) {
        if next != .text { ifMade?.clear() }
    }
    var fileKind: ViewerFileKind { .text }
    var keyboardView: NSView? { ifMade?.shownView }
    var contentView: NSView? { ifMade?.shownView }
    var finder: ViewerFinding? { ifMade?.finder }
    var findPlaceholder: String? { ifMade?.findPlaceholder ?? "Find in Preview" }
    func stopFinding() { ifMade?.stopFinding() }
    var selectAll: ViewerSelectAll.Content { ifMade?.hasSomethingToSelect == true ? .text : .other }
    var selectsSomeText: Bool { ifMade?.hasSelection == true }
    func page(_ pages: CGFloat) -> Bool { ifMade?.page(pages) ?? false }
    /// A drawing zooms as a picture; the rest is text, at the pane's text size: a page, a table and a tree follow it.
    var zoomsTextSize: Bool { ifMade?.showsDrawing != true }
    var zoomSteps: Set<ViewerZoom>? {
        guard ifMade?.showsDrawing == true else { return nil }
        // A drawing zooms as a picture: from a tenth of its size fitted to the room, its own size where it gives one.
        let web = preview.web
        let scales = ViewerWebPreview.drawingScales
        return ViewerBodyZoom.steps(
            zoomIn: web.drawingScale < scales.upperBound - 0.001, zoomOut: web.drawingScale > scales.lowerBound + 0.001,
            actualSize: web.drawingActualScale.map { abs(web.drawingScale - $0) > 0.001 } ?? false,
            fit: abs(web.drawingScale - 1) > 0.001)
    }
    func zoom(_ zoom: ViewerZoom) {
        let web = preview.web
        switch zoom {
        case .zoomIn: web.zoomDrawing(to: web.drawingScale * ViewerWebPreview.drawingStep)
        case .zoomOut: web.zoomDrawing(to: web.drawingScale / ViewerWebPreview.drawingStep)
        case .actualSize: web.zoomDrawing(to: web.drawingActualScale ?? 1)
        case .fit: web.zoomDrawing(to: 1)
        }
    }
}

// MARK: Pictures

/// A picture, Compare, or several items shown together (`ViewerPictures`).
@MainActor
final class ViewerPictureBody: ViewerBody {
    let pictures: ViewerPictures

    init(pictures: ViewerPictures) {
        self.pictures = pictures
    }

    /// The picture the zoom commands, the bar's zoom and the arrows' glide act on, as Z does
    /// (`ViewerPictures.zoomTarget`): the select, Compare's candidate following with Sync Pictures on, or the lead
    /// among several shown, the others following; with it off, the lead, which is Compare's candidate.
    var zoomedPicture: ViewerImageView { pictures.zoomTarget?.imageView ?? pictures.main.imageView }

    var kind: ViewerBodyKind { .image }
    var viewIfMade: NSView? { pictures.stage }
    func setShown(_ shown: Bool) { pictures.stage.isHidden = !shown }
    func letGo(for next: ViewerBodyKind) {
        if pictures.main.path != nil { pictures.clear() }
    }
    var fileKind: ViewerFileKind { .picture }
    /// With several shown, the lead's where it is a picture, else the viewer's own: the picture shown alone before is
    /// hidden behind them.
    var keyboardView: NSView? {
        if pictures.showsSeveral { return pictures.leadSlot?.imageView.keyboardView }
        return pictures.main.imageView.keyboardView
    }
    var contentView: NSView? { pictures.stage }
    var selectAll: ViewerSelectAll.Content { .picture(pictures.selectAllPicture) }
    /// Pictures shown together move by a drag only.
    func page(_ pages: CGFloat) -> Bool { !pictures.showsSeveral && zoomedPicture.scroll(pages: pages) }
    var zoomSteps: Set<ViewerZoom>? {
        let picture = zoomedPicture
        guard picture.image != nil else { return nil }
        return ViewerBodyZoom.steps(
            zoomIn: picture.canZoomIn, zoomOut: picture.canZoomOut,
            actualSize: !picture.isActualSize, fit: !picture.fits)
    }
    func zoom(_ zoom: ViewerZoom) {
        let picture = zoomedPicture
        switch zoom {
        case .zoomIn: picture.zoomInStep()
        case .zoomOut: picture.zoomOutStep()
        case .actualSize: picture.actualSize()
        case .fit: picture.fitToPane()
        }
    }
    var hasZoomPresets: Bool { true }
    func canZoom(to scale: CGFloat) -> Bool { pictures.zoomTarget?.imageView.canToggleZoom(to: scale) ?? false }
    func zoom(to scale: CGFloat) -> Bool {
        guard let target = pictures.zoomTarget?.imageView else { return false }
        target.presetToggle(to: scale)
        return true
    }
    /// In Compare, the candidate's, whose name, pixels and size the bars say: the two are zoomed by the share of each
    /// picture, so their scales differ. Over several, the picture the zoom acts on: the lead, or the first drawn where
    /// the lead is no picture.
    var zoomScale: CGFloat? {
        let main = pictures.main.imageView
        let picture =
            pictures.showsSeveral
            ? pictures.zoomTarget?.imageView ?? main
            : pictures.isComparing && pictures.candidate.path != nil ? pictures.candidate.imageView : main
        return picture.image == nil ? nil : picture.scale
    }
    func zoomToKeep(_ kept: KeptZoom?) -> KeptZoom? {
        let picture = pictures.main.imageView
        guard picture.image != nil else { return kept }
        switch picture.fit {
        case .opening, .fit: return nil
        case .none: return .scale(picture.scale)
        }
    }
}

// MARK: PDF

/// A PDF's view, made the first time one shows: most files never need it.
@MainActor
final class ViewerPDFBody: ViewerBody {
    private(set) var ifMade: ViewerPDFView?
    private let make: () -> ViewerPDFView

    /// `make`: the view made, wired and in its place, hidden.
    init(make: @escaping () -> ViewerPDFView) {
        self.make = make
    }

    var pdfView: ViewerPDFView {
        if let made = ifMade { return made }
        let made = make()
        ifMade = made
        return made
    }

    var kind: ViewerBodyKind { .pdf }
    var viewIfMade: NSView? { ifMade }
    func setShown(_ shown: Bool) {
        if shown { pdfView.isHidden = false } else { ifMade?.isHidden = true }
    }
    func letGo(for next: ViewerBodyKind) { ifMade?.document = nil }
    var fileKind: ViewerFileKind { .pdf }
    var keyboardView: NSView? { ifMade }
    var contentView: NSView? { ifMade }
    var finder: ViewerFinding? { ifMade.flatMap { $0.document != nil ? $0 : nil } }
    var findPlaceholder: String? { "Find in PDF" }
    func stopFinding() { ifMade?.stopFinding() }
    var selectAll: ViewerSelectAll.Content { ifMade?.document != nil ? .text : .other }
    var selectsSomeText: Bool { ifMade?.currentSelection?.string?.isEmpty == false }
    func page(_ pages: CGFloat) -> Bool {
        guard let pdfView = ifMade else { return false }
        pdfView.scroll(pages: pages)
        return true
    }
    var pageCount: Int { ifMade?.document?.pageCount ?? 0 }
    var pageIndex: Int? { ifMade.flatMap { view in view.currentPage.flatMap { view.document?.index(for: $0) } } }
    func goToPage(_ index: Int) -> Bool {
        guard let pdfView = ifMade, let page = pdfView.document?.page(at: index) else { return false }
        pdfView.go(to: page)
        return true
    }
    var zoomSteps: Set<ViewerZoom>? {
        guard let pdfView = ifMade, pdfView.document != nil else { return nil }
        return ViewerBodyZoom.steps(
            zoomIn: pdfView.canZoomInNow, zoomOut: pdfView.canZoomOutNow,
            actualSize: !pdfView.isActualSize, fit: !pdfView.fitsWidth)
    }
    func zoom(_ zoom: ViewerZoom) {
        switch zoom {
        case .zoomIn: pdfView.zoomInStep()
        case .zoomOut: pdfView.zoomOutStep()
        case .actualSize: pdfView.actualSize()
        case .fit: pdfView.fitWidth()
        }
    }
    var hasZoomPresets: Bool { true }
    func canZoom(to scale: CGFloat) -> Bool {
        guard let pdfView = ifMade, pdfView.document != nil else { return false }
        return !(abs(pdfView.scaleFactor - scale) <= 0.005 && pdfView.fitsWidth)
    }
    func zoom(to scale: CGFloat) -> Bool {
        if abs(pdfView.scaleFactor - scale) <= 0.005 {
            pdfView.fitWidth()
        } else {
            pdfView.zoom(to: scale)
        }
        return true
    }
    var zoomScale: CGFloat? { ifMade.flatMap { $0.document == nil ? nil : $0.scaleFactor } }
    func zoomToKeep(_ kept: KeptZoom?) -> KeptZoom? {
        guard let pdfView = ifMade, pdfView.document != nil else { return kept }
        return pdfView.keptZoom
    }
}

// MARK: Quick Look

/// Quick Look's preview of a file the viewer shows no other way: a document, a presentation, a spreadsheet.
@MainActor
final class ViewerQuickLookBody: ViewerBody {
    let quickLook: QuickLookHost
    /// The file it shows, while it shows.
    private let item: () -> URL?
    /// Quick Look shows the file as pictures of its slides, pages or sheets (Keynote, Pages, Numbers), with no text.
    private let showsPictures: () -> Bool
    /// The document is at its page's width, as it opens, and stays so as the pane is resized.
    var fitsWidth = true

    init(quickLook: QuickLookHost, item: @escaping () -> URL?, showsPictures: @escaping () -> Bool) {
        self.quickLook = quickLook
        self.item = item
        self.showsPictures = showsPictures
    }

    var kind: ViewerBodyKind { .quickLook }
    var viewIfMade: NSView? { quickLook }
    func setShown(_ shown: Bool) {
        let item = shown ? item() : nil
        quickLook.item = item
        quickLook.isHidden = item == nil
    }
    var fileKind: ViewerFileKind { .other }
    var keyboardView: NSView? { quickLook.isHidden ? nil : quickLook.keyboardView }
    var contentView: NSView? { quickLook.keyboardView }
    /// Its page or text of a document, whichever it shows it in.
    var finder: ViewerFinding? {
        guard !showsPictures() else { return nil }
        if quickLook.webView != nil { return quickLook.pageFind }
        if quickLook.textView != nil { return quickLook.textFind }
        return nil
    }
    func stopFinding() {
        quickLook.pageFind.stopFinding()
        quickLook.textFind.stopFinding()
    }
    /// A document whose text can be selected, which Select All reaches: a page (a Word document, HTML), loaded; not a
    /// spreadsheet, shown to look at, nor pictures (Keynote, Pages and Numbers documents, slides), a font, nor RTF and
    /// OpenDocument text, which it shows as text that can't be selected (Find finds in them all the same).
    var selectAll: ViewerSelectAll.Content {
        guard !showsPictures(), quickLook.letsTextBeSelected else { return .other }
        if quickLook.webView != nil { return .text }
        return quickLook.textView.map { $0.isSelectable && hasText($0) } == true ? .text : .other
    }
    /// Its text is asked as the viewer's is; its page selects in a process of its own, which can't be asked at once,
    /// and has text.
    var selectsSomeText: Bool { quickLook.webView != nil || (quickLook.textView?.selectedRange().length ?? 0) > 0 }
    func page(_ pages: CGFloat) -> Bool { !quickLook.isHidden && quickLook.scroll(pages: pages) }
    var pageCount: Int { quickLook.pageCount }
    var pageIndex: Int? { quickLook.currentPage }
    func goToPage(_ index: Int) -> Bool { quickLook.go(toPage: index) }
    var zoomSteps: Set<ViewerZoom>? {
        guard let zoom = quickLook.zoom, let fit = quickLook.fitZoom else { return nil }
        let range = QuickLookHost.zooms
        return ViewerBodyZoom.steps(
            zoomIn: zoom < range.upperBound - 0.001, zoomOut: zoom > range.lowerBound + 0.001,
            actualSize: abs(zoom - 1) > 0.001, fit: abs(zoom - fit) > 0.001)
    }
    func zoom(_ zoom: ViewerZoom) {
        guard let current = quickLook.zoom, let fit = quickLook.fitZoom else { return }
        let step = QuickLookHost.zoomStep
        let wanted: CGFloat =
            switch zoom {
            case .zoomIn: current * step
            case .zoomOut: current / step
            case .actualSize: 1
            case .fit: fit
            }
        fitsWidth = zoom == .fit
        _ = quickLook.setZoom(wanted)
    }
    var hasZoomPresets: Bool { true }
    /// Disabled only when already at `scale` and fitted, or out of Quick Look's 50%–500%.
    func canZoom(to scale: CGFloat) -> Bool {
        QuickLookHost.zooms.contains(scale)
            && quickLook.zoom.flatMap { zoom in
                quickLook.fitZoom.map { fit in
                    !(abs(zoom - scale) <= 0.001 && (fitsWidth || abs(zoom - fit) <= 0.001))
                }
            } ?? false
    }
    func zoom(to scale: CGFloat) -> Bool {
        guard let current = quickLook.zoom, let fit = quickLook.fitZoom else { return false }
        if abs(current - scale) <= 0.001 {
            fitsWidth = true
            _ = quickLook.setZoom(fit)
        } else {
            fitsWidth = false
            _ = quickLook.setZoom(scale)
        }
        return true
    }
    var zoomScale: CGFloat? { quickLook.zoom }
    func zoomToKeep(_ kept: KeptZoom?) -> KeptZoom? {
        guard let zoom = quickLook.zoom, let fit = quickLook.fitZoom else { return kept }
        return fitsWidth || abs(zoom - fit) < 0.001 ? nil : .scale(zoom)
    }

    /// A document loaded opens at its page's width, as a PDF does, or at the zoom the one before it was given.
    func opens(at kept: KeptZoom?) {
        switch kept {
        case nil:
            fitsWidth = true
            if let fit = quickLook.fitZoom { _ = quickLook.setZoom(fit) }
        case .scale(let scale):
            fitsWidth = false
            _ = quickLook.setZoom(scale)
        }
    }

    /// The pane resized: a document at its page's width stays so. True where its zoom changed.
    func keepsToWidth() -> Bool {
        guard fitsWidth, !quickLook.isHidden, let fit = quickLook.fitZoom, let zoom = quickLook.zoom,
            abs(zoom - fit) > 0.001
        else { return false }
        _ = quickLook.setZoom(fit)
        return true
    }
}

// MARK: Movies and sounds

/// A movie's or a sound's player, made the first time one shows.
@MainActor
final class ViewerMediaBody: ViewerBody {
    private(set) var ifMade: ViewerMediaView?
    private let make: () -> ViewerMediaView

    init(make: @escaping () -> ViewerMediaView) {
        self.make = make
    }

    var mediaView: ViewerMediaView {
        if let made = ifMade { return made }
        let made = make()
        ifMade = made
        return made
    }

    var kind: ViewerBodyKind { .media }
    var viewIfMade: NSView? { ifMade }
    func setShown(_ shown: Bool) {
        if shown { mediaView.isHidden = false } else { ifMade?.isHidden = true }
    }
    func letGo(for next: ViewerBodyKind) { ifMade?.show(nil) }
    var fileKind: ViewerFileKind { .media }
    var keyboardView: NSView? { ifMade }
}

// MARK: The card and the message

/// A file whose content the viewer doesn't show: its card (`ViewerContent`), made the first time one shows.
@MainActor
final class ViewerCardBody: ViewerBody {
    private(set) var ifMade: ViewerCardView?
    private let make: () -> ViewerCardView

    init(make: @escaping () -> ViewerCardView) {
        self.make = make
    }

    var card: ViewerCardView {
        if let made = ifMade { return made }
        let made = make()
        ifMade = made
        return made
    }

    var kind: ViewerBodyKind { .card }
    var viewIfMade: NSView? { ifMade }
    func setShown(_ shown: Bool) {
        if shown { card.isHidden = false } else { ifMade?.isHidden = true }
    }
    var fileKind: ViewerFileKind { .other }
}

/// A message in place of a file ("No Files Here", a file gone, too large or unreadable).
@MainActor
final class ViewerMessageBody: ViewerBody {
    let message: ViewerMessageView
    /// The pane says something in place of the items: the message gives way to it.
    private let givesWay: () -> Bool

    init(message: ViewerMessageView, givesWay: @escaping () -> Bool) {
        self.message = message
        self.givesWay = givesWay
    }

    var kind: ViewerBodyKind { .message }
    var viewIfMade: NSView? { message }
    func setShown(_ shown: Bool) { message.isHidden = !shown || givesWay() }
    var fileKind: ViewerFileKind { .other }
}

/// The zoom commands' steps.
enum ViewerBodyZoom {
    static func steps(zoomIn: Bool, zoomOut: Bool, actualSize: Bool, fit: Bool) -> Set<ViewerZoom> {
        var steps = Set<ViewerZoom>()
        if zoomIn { steps.insert(.zoomIn) }
        if zoomOut { steps.insert(.zoomOut) }
        if actualSize { steps.insert(.actualSize) }
        if fit { steps.insert(.fit) }
        return steps
    }

    /// The text's size, the pane's for every file it shows.
    static func textSizeSteps(_ fontSize: Double) -> Set<ViewerZoom> {
        steps(
            zoomIn: fontSize < ViewerSettings.fontSizes.upperBound,
            zoomOut: fontSize > ViewerSettings.fontSizes.lowerBound,
            actualSize: fontSize != ViewerSettings().fontSize, fit: false)
    }

    /// The text size a zoom command gives.
    static func textSize(after zoom: ViewerZoom, from size: Double) -> Double {
        switch zoom {
        case .zoomIn: size + 1
        case .zoomOut: size - 1
        case .actualSize, .fit: ViewerSettings().fontSize
        }
    }
}
