import AppKit
import BrowseyFoundation

/// The Preview of a text that isn't Markdown (`TextPreview`): an HTML page or an SVG drawing (`ViewerWebPreview`), a
/// CSV or TSV file's table (`ViewerTablePreview`), JSON's tree (`ViewerTreePreview`). Each view is made the first time
/// a file needs it, and kept. A table and a tree are read from the text off the main thread, as a large file takes
/// seconds; JSON that can't be read says where and why, and its source is a click away.
@MainActor
final class ViewerRichPreview: NSView {
    /// Return while reading: Edit.
    var onEdit: () -> Void = {}
    /// The view's own right-click menu with the file's items under it.
    var onMenu: (NSMenu?) -> NSMenu? = { $0 }
    var onLink: (MarkdownLink) -> Void = { _ in }
    /// What shows changed: a page loaded, a drawing zoomed, a table or a tree read.
    var onChange: () -> Void = {}
    var onFindChange: () -> Void = {}

    private(set) var webIfMade: ViewerWebPreview?
    private(set) var tableIfMade: ViewerTablePreview?
    private(set) var treeIfMade: ViewerTreePreview?
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    /// What shows: the kind of Preview, and what it was made from.
    private(set) var kind: TextPreview?
    private(set) var shows: Made?
    private var reading: Task<Void, Never>?
    private var theme = TextViewerTheme.light[0]
    private var textSize: Double = 13
    private var pictureBackground: NSColor = .windowBackgroundColor

    /// What a Preview is made from: the file read (its number), the text's changes since, and its kind.
    struct Made: Equatable {
        let file: Int
        let changes: Int
        let kind: TextPreview
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityIdentifier("textViewer.richPreview")
        title.font = ThemeFonts.sans(DesignTokens.typeScale.title3, .semibold)
        title.alignment = .center
        detail.font = ThemeFonts.sans(DesignTokens.typeScale.callout)
        detail.alignment = .center
        for label in [title, detail] {
            label.isHidden = true
            addSubview(label)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        for view in [webIfMade, tableIfMade, treeIfMade].compactMap({ $0 }) as [NSView] { view.frame = bounds }
        let width = min(bounds.width - 48, 520)
        title.frame = NSRect(x: (bounds.width - width) / 2, y: bounds.height / 2 - 40, width: width, height: 24)
        let height = detail.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 400)).height ?? 40
        detail.frame = NSRect(x: (bounds.width - width) / 2, y: bounds.height / 2 - 8, width: width, height: height)
    }

    // MARK: The views, made when first needed

    var web: ViewerWebPreview {
        if let made = webIfMade { return made }
        let made = ViewerWebPreview(frame: bounds)
        made.onEdit = { [weak self] in self?.onEdit() }
        made.onMenu = { [weak self] own in self?.onMenu(own) ?? own }
        made.onLink = { [weak self] link in self?.onLink(link) }
        made.onChange = { [weak self] in self?.onChange() }
        made.pageFind.onFindChange = { [weak self] in self?.onFindChange() }
        webIfMade = made
        place(made)
        return made
    }

    var table: ViewerTablePreview {
        if let made = tableIfMade { return made }
        let made = ViewerTablePreview(frame: bounds)
        made.onEdit = { [weak self] in self?.onEdit() }
        made.onMenu = { [weak self] own in self?.onMenu(own) ?? own }
        made.find.onFindChange = { [weak self] in self?.onFindChange() }
        made.applyLook(theme: theme, textSize: textSize)
        tableIfMade = made
        place(made)
        return made
    }

    var tree: ViewerTreePreview {
        if let made = treeIfMade { return made }
        let made = ViewerTreePreview(frame: bounds)
        made.onEdit = { [weak self] in self?.onEdit() }
        made.onMenu = { [weak self] own in self?.onMenu(own) ?? own }
        made.find.onFindChange = { [weak self] in self?.onFindChange() }
        made.applyLook(theme: theme, textSize: textSize)
        treeIfMade = made
        place(made)
        return made
    }

    private func place(_ view: NSView) {
        view.isHidden = true
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view, positioned: .below, relativeTo: title)
    }

    // MARK: Showing

    /// Shows `text`, the file at `path`, as `made.kind` says; one made from the same again is shown already. The same
    /// file again (an edit) keeps its place.
    func show(_ text: String, path: String, made: Made) {
        guard made != shows else { return }
        let sameFile = shows.map { $0.file == made.file && $0.kind == made.kind } ?? false
        shows = made
        kind = made.kind
        reading?.cancel()
        reading = nil
        switch made.kind {
        case .webPage, .svg:
            show(web)
            let isDrawing = made.kind == .svg
            web.show(
                text, path: path, isDrawing: isDrawing,
                made: ViewerWebPreview.Made(file: made.file, changes: made.changes, path: path, isDrawing: isDrawing),
                background: pictureBackground, textSize: textSize)
        case .table(let separator):
            let table = self.table
            if !sameFile { show(nil) }
            reading = Task { [weak self] in
                let read = await Self.read { isCancelled in
                    DelimitedText.parse(text, separator: separator, isCancelled: isCancelled)
                }
                guard let self, !Task.isCancelled, let read, self.shows == made else { return }
                self.show(table)
                table.show(read, keepingPlace: sameFile)
                self.onChange()
            }
        case .tree(let lines):
            let tree = self.tree
            if !sameFile { show(nil) }
            reading = Task { [weak self] in
                let read = await Self.read { isCancelled in
                    JSONOutline.parse(text, lines: lines, isCancelled: isCancelled)
                }
                guard let self, !Task.isCancelled, let read, self.shows == made else { return }
                switch read {
                case .success(let root):
                    self.show(tree)
                    tree.show(root, keepingPlace: sameFile)
                case .failure(let failure):
                    tree.clear()
                    self.showMessage(
                        lines ? "Not Valid JSON Lines" : "Not Valid JSON",
                        "Line \(failure.line), column \(failure.column): \(failure.message)")
                }
                self.onChange()
            }
        case .markdown:
            break
        }
    }

    /// `parse` run off the main thread, told to stop as the task it runs for is cancelled (another file shown): a
    /// large file's read stops within a few thousand rows rather than running to its end. Nil once cancelled.
    nonisolated static func read<T: Sendable>(
        _ parse: @escaping @Sendable (@escaping @Sendable () -> Bool) -> T?
    ) async -> T? {
        let cancel = ReadCancel()
        let read = await withTaskCancellationHandler {
            await BlockingWork.runUnlessCancelled { parse({ cancel.isCancelled }) }
        } onCancel: {
            cancel.cancel()
        }
        return read ?? nil
    }

    /// Only `view` shows, or nothing for nil (a table or a tree being read).
    private func show(_ view: NSView?) {
        for each in [webIfMade, tableIfMade, treeIfMade].compactMap({ $0 }) as [NSView] {
            each.isHidden = each !== view
        }
        title.isHidden = true
        detail.isHidden = true
    }

    private func showMessage(_ heading: String, _ text: String) {
        show(nil)
        title.stringValue = heading
        detail.stringValue = text
        title.isHidden = false
        detail.isHidden = false
        needsLayout = true
    }

    /// Nothing shown: what was is let go (a page, a table's rows, a tree), as another file is shown.
    func clear() {
        reading?.cancel()
        reading = nil
        shows = nil
        kind = nil
        webIfMade?.clear()
        tableIfMade?.clear()
        treeIfMade?.clear()
        show(nil)
    }

    func applyLook(theme: TextViewerTheme, textSize: Double, pictureBackground: NSColor) {
        self.theme = theme
        self.textSize = textSize
        self.pictureBackground = pictureBackground
        let text = NSColor(theme.text)
        title.textColor = text
        detail.textColor = NSColor(theme.gutterText)
        appearance = NSAppearance(named: theme.appearance == .dark ? .darkAqua : .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(theme.background).cgColor
        webIfMade?.setTextSize(textSize)
        webIfMade?.setBackground(pictureBackground)
        tableIfMade?.applyLook(theme: theme, textSize: textSize)
        treeIfMade?.applyLook(theme: theme, textSize: textSize)
    }

    // MARK: What the viewer asks of it

    /// The view shown, which takes the keyboard.
    var shownView: NSView? {
        if let web = webIfMade, !web.isHidden { return web.webView }
        if let table = tableIfMade, !table.isHidden { return table.tableView }
        if let tree = treeIfMade, !tree.isHidden { return tree.outlineView }
        return nil
    }

    /// What it says in place of the Preview (JSON that can't be read), its heading and its line; nil while it says
    /// nothing.
    var messageShown: String? { title.isHidden ? nil : title.stringValue + " — " + detail.stringValue }

    /// Whether what shows is a drawing, which zooms as a picture.
    var showsDrawing: Bool { kind == .svg && webIfMade?.isDrawing == true }

    /// Whether what shows has nothing for the find bar to find: a drawing, or JSON that can't be read. A table or a tree
    /// being read has, once it is.
    var hasNothingToFind: Bool { showsDrawing || messageShown != nil }

    /// What the find bar finds in; nil for a drawing, and while nothing shows.
    var finder: ViewerFinding? {
        if let web = webIfMade, !web.isHidden { return web.isDrawing ? nil : web.pageFind }
        if let table = tableIfMade, !table.isHidden { return table.find }
        if let tree = treeIfMade, !tree.isHidden { return tree.find }
        return nil
    }

    var findPlaceholder: String {
        switch kind {
        case .table: "Find in Table"
        case .tree: "Find in JSON"
        default: "Find in Page"
        }
    }

    func stopFinding() {
        webIfMade?.pageFind.stopFinding()
        tableIfMade?.find.stopFinding()
        treeIfMade?.find.stopFinding()
    }

    /// Whether Select All has anything to select: a page's text, a table's or a tree's rows.
    var hasSomethingToSelect: Bool {
        if let web = webIfMade, !web.isHidden { return !web.isDrawing }
        if let table = tableIfMade, !table.isHidden { return table.hasRows }
        if let tree = treeIfMade, !tree.isHidden { return tree.hasRows }
        return false
    }

    /// Whether some of it is selected, for Copy: a page answers in a process of its own, so a page counts as selected.
    var hasSelection: Bool {
        if let web = webIfMade, !web.isHidden { return !web.isDrawing }
        if let table = tableIfMade, !table.isHidden { return !table.tableView.selectedRowIndexes.isEmpty }
        if let tree = treeIfMade, !tree.isHidden { return !tree.outlineView.selectedRowIndexes.isEmpty }
        return false
    }

    /// A page or part of one further or back; false where nothing shows.
    func page(_ pages: CGFloat) -> Bool {
        if let web = webIfMade, !web.isHidden {
            web.page(pages)
        } else if let table = tableIfMade, !table.isHidden {
            table.page(pages)
        } else if let tree = treeIfMade, !tree.isHidden {
            tree.page(pages)
        } else {
            return false
        }
        return true
    }
}
