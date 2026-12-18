// Tab View Options: the sheet that saves a tab view, its parts in a sidebar
import AppKit
import BrowseyFoundation

/// The sheet over a tab that saves what it keeps as a tab view, or changes one saved. The Name is in its header; a
/// sidebar lists its parts (the tab, then each pane's Folder, View and Search Results, under the pane), and one part's
/// rows show beside it. The sheet is as tall as its tallest part, so it keeps one height whichever is shown. Its rows
/// are Folder View Options' (a checkbox titled with each setting and its control in a column that starts at the same
/// place in every row; Starts In with the view the Viewer closes to beside it; each view's own options one view at a
/// time, chosen by its icon). A value chosen is kept from then on.
///
/// Its controls are made once; `refresh` shows the draft in them. The pane parts' controls are one set, showing the
/// pane chosen in the sidebar.
@MainActor
final class TabViewOptionsSheet: SavedViewSheet {
    override class var width: Double { 720 }
    override var rowsWidth: Double { contentWidth - Self.sidebarWidth - Self.sidebarGap }
    override var controlColumn: Double { 150 }

    private(set) var draft: TabViewDraft
    /// The tab views kept, to say which name is taken and to choose one by name.
    private let saved: [TabView]
    /// A saved tab view over this tab, for one chosen by its name.
    private let load: (TabView) -> TabViewDraft
    /// Whether the sheet is for a tab view being edited, or a window view's tab: Columns then reads "as saved" (or "as
    /// kept").
    private let editing: Bool

    /// The pane whose parts show, and which of its parts; or the tab's own part.
    enum Part: String, CaseIterable { case tab, folder, view, search }
    private(set) var shownGroup = TabViewDraft.PaneGroup.left
    private(set) var shownPart = Part.view

    var onSave: (TabViewDraft) -> Void = { _ in }
    /// Choose Folder…, for a pane group: the folder chosen, or nil.
    var chooseFolder: (@escaping (String?) -> Void) -> Void = { $0(nil) }

    /// What the pop-ups whose items change offer now, in their order.
    private var dividerChoices: [TabViewDraft.Divider] = []
    private var folderPaths: [DiskPath] = []
    private var sizeValues: [ViewSizeKind: [Int]] = [:]

    private static let modes = ExplorerViewMode.menuOrder
    private static let groupFields = [GroupByPreference.none] + GroupByPreference.menuOrder
    private static let sortFields = SortByPreference.menuOrder
    private let subtitle = NSTextField(labelWithString: "")
    private lazy var sidebar: SheetSidebar = {
        let sidebar = SheetSidebar(identifier: "tabViewOptions.parts")
        sidebar.chosen = { [weak self] id in self?.partChosen(id) }
        return sidebar
    }()
    private lazy var body = sidebarBody(sidebar, pages: [tabPage, folderPage, viewPage, searchPage])

    // MARK: The tab's part

    private lazy var panesPopUp = popUp(["One", "Two"], label: "Panes", id: "panes") { [weak self] index in
        self?.change {
            $0.panes = index == 1 ? 2 : 1
            $0.keepsPanes = true
        }
    }
    private lazy var panesRow = keepRow("Panes", panesPopUp) { [weak self] on in self?.change { $0.keepsPanes = on } }

    /// With one pane: whether the second pane the tab keeps closed is forgotten, so Two Panes opens a new one.
    private lazy var forgetBox: ClosureButton = {
        let box = ClosureButton(checkboxWithTitle: "Forget the Second Pane") { [weak self] box in
            self?.change { $0.forgetsSecondPane = box.state == .on }
        }
        box.setAccessibilityIdentifier("tabViewOptions.forgetSecondPane")
        return box
    }()
    private lazy var forgetRow: NSView = {
        let detail = note(
            "The tab forgets the second pane it had, so Two Panes opens a new one rather than bringing it back.")
        let lines = NSStackView(views: [forgetBox, indented(detail)])
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 2
        return row(indented(lines), nil, height: 50)
    }()
    private lazy var tabCard = card([panesRow.view, forgetRow, dividerRow.view, hiddenRow.view])
    /// What the Tab part is for: a tab view's, or a window view's tab's own (the sheet with no Name).
    private var tabPageNote: String {
        named
            ? "What the tab view sets for the tab. Rows left unchecked stay as the tab has them."
            : "What the window view keeps of this tab. Rows left unchecked come from the pane you open it from."
    }
    private lazy var tabPage = page(tabPageNote, [(tabCard, 0)])
    /// Where values come from when kept: the tab view being edited, or the window view's tab.
    private var keptWords: String { named ? "as saved." : "as kept." }

    private lazy var dividerPopUp = popUp(label: "Divider", id: "divider") { [weak self] index in
        guard let self, dividerChoices.indices.contains(index) else { return }
        let choice = dividerChoices[index]
        change {
            $0.divider = choice
            $0.keepsDivider = true
        }
    }
    /// Narrower with a share typed beside it, so the field and its words fit the row.
    private lazy var dividerWidth = dividerPopUp.constraints.first { $0.firstAttribute == .width }
    /// Kept as it is typed; held within what a drag of the divider allows once the field is left.
    private lazy var shareField = numberField(
        label: "Left pane\u{2019}s share in percent", id: "customShare", width: 44,
        changed: { [weak self] percent in
            self?.change {
                $0.customShare = Double(percent) / 100
                $0.keepsDivider = true
            }
        }, ended: { [weak self] in self?.refresh() })
    private lazy var percent: NSTextField = {
        let field = NSTextField(labelWithString: "% for the left pane")
        field.textColor = .secondaryLabelColor
        return field
    }()
    private lazy var dividerRow = keepRow("Divider", pair(dividerPopUp, shareField, percent)) { [weak self] on in
        self?.change { $0.keepsDivider = on }
    }

    private lazy var hiddenPopUp = popUp(["Shown", "Hidden"], label: "Hidden Files", id: "hidden") {
        [weak self] index in
        self?.change {
            $0.hidden = index == 0
            $0.keepsHidden = true
        }
    }
    private lazy var hiddenRow = keepRow("Hidden Files", hiddenPopUp) { [weak self] on in
        self?.change { $0.keepsHidden = on }
    }

    // MARK: A pane's Folder

    private lazy var folderPopUp = popUp(label: "Folder", width: 220, id: "folder") { [weak self] index in
        self?.folderChosen(index)
    }
    private lazy var folderNote = note("Stays on the tab\u{2019}s folder")
    private lazy var folderRow = keepRow("Folder", NSStackView(views: [folderPopUp, folderNote])) { [weak self] on in
        self?.changePane { $0.keepsFolder = on }
    }
    private lazy var filtersBox: ClosureButton = {
        let box = ClosureButton(checkboxWithTitle: "Filters") { [weak self] box in
            self?.changePane { $0.keepsFilters = box.state == .on }
        }
        box.setAccessibilityIdentifier("tabViewOptions.keep.Filters")
        return box
    }()
    private lazy var filtersDetail: NSTextField = {
        let field = NSTextField(wrappingLabelWithString: "")
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.preferredMaxLayoutWidth = rowsWidth - 20
        field.setAccessibilityIdentifier("tabViewOptions.filtersDetail")
        return field
    }()
    private lazy var filtersRow: NSView = {
        let lines = NSStackView(views: [filtersBox, indented(filtersDetail)])
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 2
        return row(lines, nil, height: 50)
    }()
    private lazy var folderPage = page("", [(card([folderRow.view, filtersRow]), 0)])

    // MARK: A pane's View

    /// Starts In: its checkbox over the view's pop-up and, where the view is the Viewer, "Closes To" over the view it
    /// closes to, beside it. Starting in the Viewer opens it over that view.
    private lazy var viewBox: ClosureButton = {
        let box = ClosureButton(checkboxWithTitle: "Starts In") { [weak self] box in
            self?.changePane { $0.keep(.view, box.state == .on) }
        }
        box.setAccessibilityIdentifier("\(identifierPrefix).keep.Starts In")
        return box
    }()
    private lazy var viewPopUp: ClosurePopUp = {
        let popup = popUp(Self.modes.map(\.menuName), label: "Starts In", id: "view") { [weak self] index in
            // Into the Viewer, it closes to the view it started in until now.
            self?.changePane { pane in pane.set(.view) { $0.setView(Self.modes[index], closingTo: $0.view) } }
        }
        ViewOptionsControls.dress(popup, Self.modes)
        return popup
    }()
    private lazy var closesToTitle = label("Closes To")
    private lazy var closesToPopUp: ClosurePopUp = {
        let after = ViewOptionsControls.viewsAfterViewer
        let popup = popUp(after.map(\.menuName), label: "Closes To", id: "viewerClosesTo") { [weak self] index in
            guard after.indices.contains(index) else { return }
            self?.changePane { pane in pane.set(.view) { $0.setViewerClosesTo(after[index]) } }
        }
        ViewOptionsControls.dress(popup, after)
        return popup
    }()
    private lazy var viewRow = ViewChoiceRow(
        title: viewBox, view: viewPopUp, closesTitle: closesToTitle, closesTo: closesToPopUp,
        indent: FolderViewPopover.lineIndent, gap: FolderViewPopover.closesToGap)

    private lazy var groupPopUp = popUp(Self.groupFields.map(\.title), label: "Group By", id: "groupBy") {
        [weak self] index in
        self?.changePane { pane in
            let reversed = pane.values.groupReversed == true
            pane.set(.groupBy) {
                $0.groupBy = Self.groupFields[index]
                $0.groupReversed = Self.groupFields[index] != .none && reversed ? true : nil
            }
        }
    }
    private lazy var groupOrderPopUp = popUp(
        ["In Order", "Reversed"], label: "Group order", width: 110, id: "groupOrder"
    ) { [weak self] index in
        self?.changePane { $0.set(.groupBy) { $0.groupReversed = index == 1 ? true : nil } }
    }
    private lazy var groupRow = keepRow("Group By", pair(groupPopUp, groupOrderPopUp)) { [weak self] on in
        self?.changePane { $0.keep(.groupBy, on) }
    }

    private lazy var sortPopUp = popUp(Self.sortFields.map(\.title), label: "Sort By", id: "sortBy") {
        [weak self] index in
        self?.changePane { pane in
            let direction = pane.values.sort?.direction ?? .asc
            pane.set(.sort) { $0.sort = FolderViewSort(by: Self.sortFields[index], direction: direction) }
        }
    }
    private lazy var sortOrderPopUp = popUp(
        ["Ascending", "Descending"], label: "Sort order", width: 110, id: "sortOrder"
    ) { [weak self] index in
        self?.changePane { pane in
            let by = pane.values.sort?.by ?? .name
            pane.set(.sort) { $0.sort = FolderViewSort(by: by, direction: index == 0 ? .asc : .desc) }
        }
    }
    private lazy var sortRow = keepRow("Sort By", pair(sortPopUp, sortOrderPopUp)) { [weak self] on in
        self?.changePane { $0.keep(.sort, on) }
    }

    private lazy var firstPopUp = popUp(
        ["Before Files", "Mixed with Files"], label: "Folders First", id: "foldersFirst"
    ) { [weak self] index in
        self?.changePane { $0.set(.foldersFirst) { $0.foldersFirst = index == 0 } }
    }
    private lazy var firstRow = keepRow("Folders First", firstPopUp) { [weak self] on in
        self?.changePane { $0.keep(.foldersFirst, on) }
    }

    // MARK: Each view's options

    /// "Each View's Options": every line of every view's options kept, Follow and Text among them, or none.
    private lazy var allViewsBox = ViewOptionsControls.allViewsBox(id: "\(identifierPrefix).keep.eachView") {
        [weak self] in
        guard let self else { return }
        let pane = draft[shownGroup]
        let every =
            FolderViewSetting.eachView.allSatisfy(pane.kept.contains)
            && pane.paneOwnLinesKept == TabViewDraft.Pane.paneOwnLines
        changePane { pane in
            for mode in ExplorerViewMode.menuOrder { pane.keep(linesOf: mode, !every) }
        }
    }

    /// Each view's lines, made once: a control for each of its options.
    private lazy var viewLines: [ExplorerViewMode: [NSView]] = Dictionary(
        uniqueKeysWithValues: ExplorerViewMode.menuOrder.map { ($0, optionLines($0)) })

    private static let lineHeight = 30.0

    /// Each view's options, one view at a time, chosen by its icon; its lines are those made once.
    private lazy var viewPanel: ViewOptionsPanel = {
        // Room for the tallest view's lines, as they measure, whichever view shows.
        let tallest = viewLines.values.map { ViewOptionsPanel.height(of: $0) }.max() ?? 0
        let panel = ViewOptionsPanel(
            id: identifierPrefix, shown: .icons, rowHeight: FolderViewPopover.rowHeight, linesHeight: tallest
        ) { [weak self] mode, on in
            self?.changePane { $0.keep(linesOf: mode, on) }
        }
        panel.onChoose = { [weak self] mode in self?.choose(mode) }
        return panel
    }()

    /// A view's lines: a control for each of its options. Made once, by `viewLines`.
    private func optionLines(_ mode: ExplorerViewMode) -> [NSView] {
        switch mode {
        case .icons, .list:
            let size: ViewSizeKind = mode == .icons ? .icons : .compactList
            guard let popup = sizePopUps[size] else { return [] }
            return [plainRow(Self.sizeTitle(size), popup, indented: true, height: Self.lineHeight)]
        case .details:
            let lines = NSStackView(views: [columnsNames, columnsSource])
            lines.orientation = .vertical
            lines.alignment = .leading
            lines.spacing = 1
            return [row(indented(lines), nil, height: 44)]
        case .previewGrid, .previewRows:
            guard let layout = mode.previewsLayout else { return [] }
            return previewGroups[layout]?.rows.map(\.view) ?? []
        case .viewer:
            return viewerRows.map(\.row.view) + [textRow.view]
        }
    }

    /// A line of a view's options with a checkbox of its own, which keeps it alone, titled with its name and lined up
    /// under the view's checkbox's title; its control in the controls' column.
    private func lineRow(_ title: String, id: String, _ control: NSView, _ toggled: @escaping (Bool) -> Void) -> KeepRow
    {
        let box = ClosureButton(checkboxWithTitle: title) { box in toggled(box.state == .on) }
        box.setAccessibilityIdentifier("\(identifierPrefix).keep.\(id)")
        // A line whose controls take two rows (the Filmstrip line) has its checkbox beside the first.
        let below = (control as? NSStackView)?.roomUnderFirstRow ?? 0
        return KeepRow(
            view: row(indented(box, below: below), control, height: Self.lineHeight), box: box, control: control)
    }

    /// A line of a view's options kept as `setting`.
    private func lineRow(_ setting: FolderViewSetting, _ control: NSView) -> KeepRow {
        lineRow(setting.lineTitle, id: setting.rawValue, control) { [weak self] on in
            self?.changePane { $0.keep(setting, on) }
        }
    }

    /// Whose options show, the pane's: the view it starts in at first, then the one chosen by its icon.
    private var chosenViews: [TabViewDraft.PaneGroup: ExplorerViewMode] = [:]

    private func chosenView(of group: TabViewDraft.PaneGroup) -> ExplorerViewMode {
        chosenViews[group] ?? draft[group].values.view ?? .details
    }

    /// A view's icon clicked: its options show. A size being typed in the view's options left is ended by the panel
    /// as its lines go out of sight.
    private func choose(_ mode: ExplorerViewMode) {
        chosenViews[shownGroup] = mode
        refresh()
    }

    /// The Icons view's and the Compact List's size pop-ups.
    private static let plainSizes: [ViewSizeKind] = [.icons, .compactList]
    private lazy var sizePopUps: [ViewSizeKind: ClosurePopUp] = Dictionary(
        uniqueKeysWithValues: Self.plainSizes.map { size in
            let popup = popUp(label: Self.sizeTitle(size), id: "size.\(size.rawValue)") { [weak self] index in
                guard let self, let value = sizeValues[size]?[index] else { return }
                changePane { $0.set(size, value) }
            }
            return (size, popup)
        })

    /// A preview view's lines, each kept on its own: its size, then its captions (what, then where), the background
    /// behind the pictures and how it shows sidecars, in the order the toolbar's view menu and the status bar list
    /// them. Each preview view has its own.
    private struct PreviewGroup {
        let size: SizeComboBox
        let caption: ClosurePopUp
        let place: ClosurePopUp
        let background: ClosurePopUp
        let sidecars: ClosurePopUp
        /// Its lines, in `PreviewViewKeeps.Part.allCases`' order.
        let rows: [KeepRow]
    }

    private lazy var previewGroups: [PreviewsLayout: PreviewGroup] = Dictionary(
        uniqueKeysWithValues: PreviewsLayout.allCases.map { ($0, previewGroup($0)) })

    private func previewGroup(_ layout: PreviewsLayout) -> PreviewGroup {
        let key = layout.rawValue
        // Typed or chosen; kept as it is typed, as Return saves the sheet at once.
        let size = SizeComboBox(valid: AppPreferenceLimits.clampPreviewSize)
        size.chosen = { [weak self] value in
            guard let self else { return }
            changePane { $0.set(ViewSizeKind.previews(layout), value) }
        }
        size.typed = size.chosen
        size.setAccessibilityIdentifier("\(identifierPrefix).previewSize.\(key)")
        size.setAccessibilityLabel("\(layout.title) Size")
        size.translatesAutoresizingMaskIntoConstraints = false
        size.widthAnchor.constraint(equalToConstant: FolderViewPopover.popUpWidth).isActive = true
        let caption = popUp(
            PreviewCaption.allCases.map(\.title), label: "\(layout.title) Captions", width: Self.halfWidth,
            id: "previewCaptions.\(key)"
        ) { [weak self] index in
            guard let self else { return }
            let place = shownPreviewLooks[layout].captionPlace
            changePane {
                $0.set(.captions, of: layout) {
                    $0.captions = PreviewCaptions(caption: PreviewCaption.allCases[index], place: place)
                }
            }
        }
        let place = popUp(
            PreviewCaptionPlace.allCases.map(\.title), label: "\(layout.title) Captions Place", width: Self.halfWidth,
            id: "previewCaptionPlace.\(key)"
        ) { [weak self] index in
            guard let self else { return }
            let caption = shownPreviewLooks[layout].caption
            changePane {
                $0.set(.captions, of: layout) {
                    $0.captions = PreviewCaptions(caption: caption, place: PreviewCaptionPlace.allCases[index])
                }
            }
        }
        let background = popUp(
            PictureBackground.allCases.map(\.title), label: "\(layout.title) Background", id: "previewBackground.\(key)"
        ) { [weak self] index in
            self?.changePane { $0.set(.background, of: layout) { $0.background = PictureBackground.allCases[index] } }
        }
        let sidecars = popUp(
            SidecarMode.allCases.map(\.title), label: "\(layout.title) Sidecar Files", id: "previewSidecars.\(key)"
        ) { [weak self] index in
            self?.changePane { $0.set(.sidecars, of: layout) { $0.sidecars = SidecarMode.allCases[index] } }
        }
        let controls: [PreviewViewKeeps.Part: NSView] = [
            .size: size, .captions: pair(caption, place), .background: background, .sidecars: sidecars,
        ]
        return PreviewGroup(
            size: size, caption: caption, place: place, background: background, sidecars: sidecars,
            rows: PreviewViewKeeps.Part.allCases.compactMap { part in
                controls[part].map { lineRow(.preview(layout, part), $0) }
            })
    }

    /// The Viewer's lines, each kept on its own: its look (the captions of several items shown together, what then
    /// where; the filmstrip's size and captions; the background behind its pictures; how its strip shows sidecars), whether a text opens to be read or
    /// edited, Follow, the picture tools shown, the pointer tool and how RAW files show.
    private lazy var viewerCaptionPopUp = popUp(
        PreviewCaption.allCases.map(\.title), label: "Several Shown Captions",
        width: FolderViewPopover.viewerLineWidth - FolderViewPopover.previewPlaceWidth - Self.pairSpacing,
        id: "viewerCaptions"
    ) { [weak self] index in
        guard let self else { return }
        let place = shownViewerCaptions.place
        changePane {
            $0.set(.viewerCaptions) {
                $0.viewer?.captions = PreviewCaptions(caption: PreviewCaption.allCases[index], place: place)
            }
        }
    }
    private lazy var viewerCaptionPlacePopUp = popUp(
        PreviewCaptionPlace.allCases.map(\.title), label: "Several Shown Captions Place",
        width: FolderViewPopover.previewPlaceWidth, id: "viewerCaptionPlace"
    ) { [weak self] index in
        guard let self else { return }
        let caption = shownViewerCaptions.caption
        changePane {
            $0.set(.viewerCaptions) {
                $0.viewer?.captions = PreviewCaptions(caption: caption, place: PreviewCaptionPlace.allCases[index])
            }
        }
    }
    /// The Viewer's captions as the pane's page shows them.
    private var shownViewerCaptions = ViewerKeeps.firstCaptions
    /// The filmstrip's size, typed or chosen, kept as it is typed, as Return saves the sheet at once; then its
    /// captions.
    private lazy var filmstripSizeBox: SizeComboBox = {
        let box = SizeComboBox(valid: AppPreferenceLimits.clampFilmstripSize)
        box.chosen = { [weak self] value in
            guard let self else { return }
            var look = shownFilmstrip
            look.size = value
            changePane { $0.set(.viewerFilmstrip) { $0.viewer?.filmstrip = look } }
        }
        box.typed = box.chosen
        box.setAccessibilityIdentifier("\(identifierPrefix).filmstripSize")
        box.setAccessibilityLabel("Filmstrip Size")
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: FolderViewPopover.previewPlaceWidth).isActive = true
        return box
    }()
    private lazy var filmstripCaptionPopUp = popUp(
        FilmstripCaption.allCases.map(\.title), label: "Filmstrip Captions",
        width: FolderViewPopover.viewerLineWidth - FolderViewPopover.previewPlaceWidth - Self.pairSpacing,
        id: "filmstripCaptions"
    ) { [weak self] index in
        guard let self else { return }
        var look = shownFilmstrip
        look.caption = FilmstripCaption.allCases[index]
        changePane { $0.set(.viewerFilmstrip) { $0.viewer?.filmstrip = look } }
    }
    /// The side the filmstrip runs along, under its size and captions.
    private lazy var filmstripSidePopUp = popUp(
        FilmstripSide.allCases.map(\.title), label: "Filmstrip Side", width: FolderViewPopover.viewerLineWidth,
        id: "filmstripSide"
    ) { [weak self] index in
        guard let self else { return }
        var look = shownFilmstrip
        look.side = FilmstripSide.allCases[index]
        changePane { $0.set(.viewerFilmstrip) { $0.viewer?.filmstrip = look } }
    }
    /// The filmstrip as the pane's page shows it.
    private var shownFilmstrip = FilmstripLook.first
    /// Between the two pop-ups of a pair (`pair`).
    private static let pairSpacing = 8.0
    private lazy var viewerBackgroundPopUp = popUp(
        PictureBackground.allCases.map(\.title), label: "Viewer Background",
        width: FolderViewPopover.viewerLineWidth, id: "viewerBackground"
    ) { [weak self] index in
        self?.changePane { $0.set(.viewerBackground) { $0.viewer?.background = PictureBackground.allCases[index] } }
    }
    private lazy var viewerSidecarsPopUp = popUp(
        SidecarMode.allCases.map(\.title), label: "Viewer Sidecar Files",
        width: FolderViewPopover.viewerLineWidth, id: "viewerSidecars"
    ) { [weak self] index in
        self?.changePane { $0.set(.viewerSidecars) { $0.viewer?.sidecars = SidecarMode.allCases[index] } }
    }
    private lazy var editPopUp = popUp(
        ["Read", "Edit"], label: "Read or Edit", width: FolderViewPopover.viewerLineWidth, id: "readEdit"
    ) { [weak self] index in
        self?.changePane { $0.set(.viewerEditing) { $0.viewer?.editing = index == 1 } }
    }
    private lazy var followPopUp = popUp(
        ["On", "Off"], label: "Follow", width: FolderViewPopover.viewerLineWidth, id: "follow"
    ) { [weak self] index in
        self?.changePane { $0.set(follows: index == 0) }
    }
    private lazy var pictureToolsPullDown = ViewOptionsControls.pictureToolsPullDown(
        width: FolderViewPopover.viewerLineWidth, id: "\(identifierPrefix).pictureTools"
    ) { [weak self] tool in
        self?.changePane { pane in
            pane.set(.pictureTools) { keeps in
                var shown = keeps.viewer?.pictureTools ?? PictureToolsShown()
                shown[keyPath: tool].toggle()
                keeps.viewer?.pictureTools = shown
            }
        }
    }
    private lazy var pointerToolPopUp = popUp(
        ViewOptionsControls.pointerTools.map(\.label), label: "Pointer Tool",
        width: FolderViewPopover.viewerLineWidth, id: "pointerTool"
    ) { [weak self] index in
        let pointers = ViewOptionsControls.pointerTools
        guard pointers.indices.contains(index) else { return }
        self?.changePane { $0.set(.pointerTool) { $0.viewer?.pointerTool = pointers[index] } }
    }
    private lazy var rawFilesPullDown = ViewOptionsControls.rawFilesPullDown(
        width: FolderViewPopover.viewerLineWidth, id: "\(identifierPrefix).rawFiles"
    ) { [weak self] choice in
        self?.changePane { pane in
            pane.set(.rawFiles) { keeps in
                let current = keeps.viewer?.rawFiles ?? RawFilesOptions()
                keeps.viewer?.rawFiles = choice.applied(to: current)
            }
        }
    }
    /// The sizes the Text line offers: every size the viewer's text takes.
    private static let textSizes = Array(
        stride(
            from: ViewerSettings.fontSizes.lowerBound,
            through: ViewerSettings.fontSizes.upperBound, by: 1))
    /// The Text line: the text's size, then Wrap Lines and Line Numbers, ticked where on.
    private lazy var textSizePopUp = popUp(
        Self.textSizes.map { "\(Int($0)) pt" }, label: "Text Size", width: FolderViewPopover.previewPlaceWidth,
        id: "textSize"
    ) { [weak self] index in
        guard Self.textSizes.indices.contains(index) else { return }
        self?.changePane { $0.changeText { $0.fontSize = Self.textSizes[index] } }
    }
    private lazy var textLinesPullDown: ClosurePopUp = {
        let pullDown = ClosurePopUp(pullDownTitle: "", items: Self.textLines.map(\.title)) { [weak self] index in
            guard Self.textLines.indices.contains(index) else { return }
            self?.changePane { $0.changeText { $0[keyPath: Self.textLines[index].on].toggle() } }
        }
        (pullDown.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingTail
        pullDown.setAccessibilityIdentifier("\(identifierPrefix).textLines")
        pullDown.setAccessibilityLabel("Wrap Lines and Line Numbers")
        pullDown.translatesAutoresizingMaskIntoConstraints = false
        pullDown.widthAnchor.constraint(
            equalToConstant: FolderViewPopover.viewerLineWidth - FolderViewPopover.previewPlaceWidth - Self.pairSpacing
        ).isActive = true
        return pullDown
    }()
    /// The Text line's pull-down's items: each turns one on or off.
    private static let textLines: [(title: String, on: WritableKeyPath<ViewerTextLook, Bool>)] = [
        ("Wrap Lines", \.wrapLines), ("Line Numbers", \.lineNumbers),
    ]

    /// The Viewer's lines, with the setting each keeps; Follow's and Text's none, as a folder's view has neither.
    private lazy var viewerRows: [(setting: FolderViewSetting?, row: KeepRow)] = [
        (.viewerCaptions, lineRow(.viewerCaptions, pair(viewerCaptionPopUp, viewerCaptionPlacePopUp))),
        (
            .viewerFilmstrip,
            lineRow(.viewerFilmstrip, stacked(pair(filmstripSizeBox, filmstripCaptionPopUp), filmstripSidePopUp))
        ),
        (.viewerBackground, lineRow(.viewerBackground, viewerBackgroundPopUp)),
        (.viewerSidecars, lineRow(.viewerSidecars, viewerSidecarsPopUp)),
        (.viewerEditing, lineRow(.viewerEditing, editPopUp)),
        (
            nil,
            lineRow("Follow", id: "viewerFollows", followPopUp) { [weak self] on in
                self?.changePane { $0.keepsFollows = on }
            }
        ),
        (.pictureTools, lineRow(.pictureTools, pictureToolsPullDown)),
        (.pointerTool, lineRow(.pointerTool, pointerToolPopUp)),
        (.rawFiles, lineRow(.rawFiles, rawFilesPullDown)),
    ]
    /// The Viewer's Text line, kept on its own as Follow's is.
    private lazy var textRow = lineRow("Text", id: "viewerText", pair(textSizePopUp, textLinesPullDown)) {
        [weak self] on in
        self?.changePane { $0.keepsText = on }
    }

    private lazy var viewPage = page(
        "",
        [
            (card([viewRow]), 12),
            (sectionTitle("In Every View"), 2),
            (card([groupRow.view, sortRow.view, firstRow.view]), 12),
            (allViewsBox, 2),
            (card([viewPanel]), 0),
        ])

    /// A line under a checkbox, its control and its name dimmed while the checkbox's setting isn't kept.
    private static func enable(line: NSView, _ on: Bool) {
        enable(line, on)
        func names(_ view: NSView) {
            if let field = view as? NSTextField, !field.isEditable {
                let color: NSColor = on ? .labelColor : .disabledControlTextColor
                if field.textColor != color { field.textColor = color }
            }
            for child in view.subviews where !(child is NSControl && !(child is NSTextField)) { names(child) }
        }
        names(line)
    }

    /// Two pop-ups side by side in the room of one and a half.
    private static let halfWidth = 116.0
    /// Each preview view's captions as the pane's page shows them.
    private var shownPreviewLooks = PreviewLooks.defaults

    /// The List's columns: which show, in order, as the pane has them now or as saved.
    private lazy var columnsNames: NSTextField = {
        let field = NSTextField(wrappingLabelWithString: "")
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.preferredMaxLayoutWidth = rowsWidth - 20
        field.setAccessibilityIdentifier("tabViewOptions.columns")
        return field
    }()
    private lazy var columnsSource: NSTextField = {
        let field = NSTextField(labelWithString: "")
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .tertiaryLabelColor
        return field
    }()

    // MARK: A pane's Search Results

    private lazy var searchResultsBox: ClosureButton = {
        let box = ClosureButton(checkboxWithTitle: "Search View") { [weak self] box in
            self?.changePane { $0.keepsSearchResults = box.state == .on }
        }
        box.setAccessibilityIdentifier("tabViewOptions.keep.Search View")
        return box
    }()
    private lazy var searchResultsDetail: NSTextField = {
        let field = NSTextField(wrappingLabelWithString: "")
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.preferredMaxLayoutWidth = rowsWidth - 20
        field.setAccessibilityIdentifier("tabViewOptions.searchResultsDetail")
        return field
    }()
    private lazy var searchResultsRow: NSView = {
        let lines = NSStackView(views: [searchResultsBox, indented(searchResultsDetail)])
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 2
        return row(lines, nil, height: 50)
    }()
    private lazy var searchPage = page("", [(card([searchResultsRow]), 0)])

    // MARK: Made once

    /// `startsOn`: the pane shown first while two are kept, the pane the keyboard is in. `load`: a saved tab view over
    /// this tab, for one chosen by its name. `named` false: a window view's tab's own settings, with no Name and no
    /// All Tab Views…, its Done giving them back to Window View Options under it.
    init(
        draft: TabViewDraft, saved: [TabView], subtitle: String,
        startsOn: TabViewDraft.PaneGroup = .left, named: Bool = true, load: @escaping (TabView) -> TabViewDraft
    ) {
        self.draft = draft
        self.saved = saved
        self.load = load
        editing = draft.editingID != nil
        shownGroup = draft.paneGroups.contains(startsOn) ? startsOn : draft.paneGroups[0]
        super.init(
            identifierPrefix: "tabViewOptions", kind: "tab view", names: saved.map(\.name), name: draft.name,
            placeholder: "Tab view name", named: named)
        self.subtitle.stringValue = subtitle
        if named {
            addHeaderWithName(symbol: "rectangle.split.2x1", title: "Tab View Options", subtitle: self.subtitle)
        } else {
            addHeaderAlone(symbol: "rectangle.split.2x1", title: "Tab View Options", subtitle: self.subtitle)
        }
        add(body, after: Self.bodyGap)
        addSummary()
        let reset = ClosureButton(title: "Reset") { [weak self] in self?.change { $0.reset() } }
        reset.bezelStyle = .push
        reset.toolTip = "Unchecks everything"
        reset.setAccessibilityIdentifier("tabViewOptions.reset")
        setFooter(manageTitle: named ? "All Tab Views\u{2026}" : nil, leading: [reset])
        refresh()
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: State

    /// The tab view another has this name: Save replaces it.
    var takenBy: TabView? {
        guard let index = SavedViewNames.index(named: draft.name, in: saved), saved[index].id != draft.editingID
        else { return nil }
        return saved[index]
    }

    override var takenName: String? { takenBy?.name }
    override var canSave: Bool { (!named || !SavedViewNames.clean(draft.name).isEmpty) && !draft.keeps.isEmpty }

    /// With no Name, the keyboard starts in the sidebar.
    override var initialResponder: NSView? { named ? nameBox : sidebar.list }

    override func nameTyped(_ name: String) { change { $0.name = name } }

    /// A saved tab view chosen by name: its settings fill the sheet in, if asked to, to change it; else the sheet
    /// keeps what it has, to save in its place.
    override func namePicked(_ index: Int) {
        guard saved.indices.contains(index) else { return }
        let view = saved[index]
        Task { @MainActor [weak self] in
            guard let self, await askToLoad(view.name) else { return }
            draft = load(view)
            // Each pane's options start again on the view it starts in.
            chosenViews = [:]
            refresh()
        }
    }

    override func save() {
        draft.name = SavedViewNames.clean(nameBox.stringValue)
        onSave(draft)
    }

    private func change(_ edit: (inout TabViewDraft) -> Void) {
        edit(&draft)
        refresh()
    }

    private func changePane(_ edit: (inout TabViewDraft.Pane) -> Void) {
        let group = shownGroup
        change { edit(&$0[group]) }
    }

    /// A part chosen in the sidebar: "tab", or a pane's ("left.view").
    private func partChosen(_ id: String) {
        let pieces = id.split(separator: ".").map(String.init)
        if pieces.count == 2, let part = Part(rawValue: pieces[1]),
            let group = draft.paneGroups.first(where: { Self.key(of: $0) == pieces[0] })
        {
            shownGroup = group
            shownPart = part
        } else {
            shownPart = .tab
        }
        refresh()
    }

    /// A folder chosen in the Folder pop-up: one shown now or saved, or Choose Folder….
    private func folderChosen(_ index: Int) {
        if folderPaths.indices.contains(index) {
            let path = folderPaths[index]
            changePane {
                $0.folder = path
                $0.keepsFolder = true
            }
            return
        }
        let group = shownGroup
        chooseFolder { [weak self] chosen in
            guard let self else { return }
            guard let chosen else {
                refresh()
                return
            }
            change {
                $0[group].folder = DiskPath(chosen)  // path-border
                $0[group].keepsFolder = true
            }
        }
    }

    // MARK: Showing the draft

    /// Every control shows the draft and the part shown. Nothing is made or taken away; a field being typed in keeps
    /// what is typed.
    private func refresh() {
        if !draft.paneGroups.contains(shownGroup) { shownGroup = draft.paneGroups[0] }
        refreshName(draft.name)
        refreshSidebar()
        refreshTabRows()
        let pane = draft[shownGroup]
        refreshFolder(pane)
        refreshView(pane)
        refreshSettings(pane)
        refreshEachView(pane)
        refreshSearchResults(pane)
        body.show(page: Part.allCases.firstIndex(of: shownPart) ?? 0)
        Self.set(summary, SavedViewText.parts(draft.keeps).joined(separator: " \u{00B7} "))
        contentChanged()
    }

    private func refreshSidebar() {
        var rows: [SheetSidebar.Row] = [.item(id: "tab", title: "Tab", symbol: "macwindow")]
        for group in draft.paneGroups {
            let key = Self.key(of: group)
            rows += [
                .heading(group.title),
                .item(id: "\(key).folder", title: "Folder", symbol: "folder"),
                .item(id: "\(key).view", title: "View", symbol: "square.grid.2x2"),
                .item(id: "\(key).search", title: "Search Results", symbol: "magnifyingglass"),
            ]
        }
        sidebar.show(rows, selected: shownPart == .tab ? "tab" : "\(Self.key(of: shownGroup)).\(shownPart.rawValue)")
    }

    private func refreshTabRows() {
        // With the panes not kept, the pane pages are the active pane's: said once here, which one that is.
        if let line = tabPage.arrangedSubviews.first as? NSTextField {
            let activePane =
                draft.paneGroups.contains(.activePane)
                ? " The active pane is whichever pane is active when the \(named ? "tab view is applied" : "tab opens")."
                : ""
            Self.set(line, tabPageNote + activePane)
        }
        panesPopUp.selectItem(at: draft.panes == 2 ? 1 : 0)
        panesRow.show(kept: draft.keepsPanes)
        tabCard.set(forgetRow, shown: draft.keepsPanes && draft.panes == 1)
        let forgets: NSControl.StateValue = draft.forgetsSecondPane ? .on : .off
        if forgetBox.state != forgets { forgetBox.state = forgets }
        // The divider's choices: what the tab has now, and what the tab view being edited keeps.
        var choices: [(TabViewDraft.Divider, String)] = [
            (.even, "Even"),
            (.shareNow, "As Now: \(SavedViewText.dividerText(.share(draft.shareNow)))"),
            (.widthNow, "As Now: \(SavedViewText.dividerText(.leftWidth(draft.widthNow)).capitalizedFirst)"),
        ]
        // Saved where it isn't one shown now already, which then stands for it: a window view's tab kept as it is keeps
        // the share it has now.
        var shownAs: TabViewDraft.Divider?
        if let saved = draft.savedDivider, saved != .even {
            if saved == .share(draft.shareNow) {
                shownAs = .shareNow
            } else if saved == .leftWidth(draft.widthNow) {
                shownAs = .widthNow
            } else {
                let source = named ? "Saved" : "Kept"
                choices.append((.saved, "\(source): \(SavedViewText.dividerText(saved).capitalizedFirst)"))
            }
        }
        choices.append((.custom, "Custom"))
        dividerChoices = choices.map(\.0)
        let chosen = draft.divider == .saved ? shownAs ?? .saved : draft.divider
        Self.show(dividerPopUp, titles: choices.map(\.1), selected: dividerChoices.firstIndex(of: chosen) ?? 1)
        let custom = draft.divider == .custom
        let width: CGFloat = custom ? 120 : FolderViewPopover.popUpWidth
        if dividerWidth?.constant != width { dividerWidth?.constant = width }
        Self.set(shareField, hidden: !custom)
        Self.set(percent, hidden: !custom)
        shareField.show("\(Int((draft.customShare * 100).rounded()))")
        let two = draft.keepsPanes && draft.panes == 2
        dividerRow.show(kept: draft.keepsDivider && two, available: two)
        hiddenPopUp.selectItem(at: draft.hidden ? 0 : 1)
        hiddenRow.show(kept: draft.keepsHidden)
    }

    private func refreshFolder(_ pane: TabViewDraft.Pane) {
        if let line = folderPage.arrangedSubviews.first as? NSTextField {
            let pane = Self.paneWords(shownGroup)
            Self.set(line, "The folder \(pane) goes to, and its filter bar.")
        }
        var paths = draft.foldersNow.map(\.path)
        var titles = draft.foldersNow.map { "\($0.path.name) (\($0.pane))" }
        // A folder is matched by its text: the one kept and the one on screen may spell an accent two ways and are
        // one row.
        if let folder = pane.folder, !paths.contains(where: { $0.string == folder.string }) {  // path-border
            paths.append(folder)
            titles.append(folder.name)
        }
        folderPaths = paths
        let selected = pane.folder.flatMap { folder in paths.firstIndex { $0.string == folder.string } }  // path-border
        Self.show(folderPopUp, titles: titles + ["Choose Folder\u{2026}"], selected: selected ?? 0)
        Self.set(folderPopUp, hidden: !pane.keepsFolder)
        Self.set(folderNote, hidden: pane.keepsFolder)
        folderRow.show(kept: pane.keepsFolder, dims: false)
        let filters: NSControl.StateValue = pane.keepsFilters ? .on : .off
        if filtersBox.state != filters { filtersBox.state = filters }
        let now = pane.filters.summary
        Self.set(
            filtersDetail,
            "The bar shown or hidden and what is chosen in it: \(now), "
                + (editing && pane.keepsFilters ? keptWords : "as this pane has it now."))
        filtersDetail.textColor = pane.keepsFilters ? .secondaryLabelColor : .tertiaryLabelColor
    }

    private func refreshView(_ pane: TabViewDraft.Pane) {
        if let line = viewPage.arrangedSubviews.first as? NSTextField {
            let pane = Self.paneWords(shownGroup)
            Self.set(line, "What \(pane) starts with. Rows left unchecked stay as the pane has them.")
        }
        let kept = pane.kept.contains(.view)
        let state: NSControl.StateValue = kept ? .on : .off
        if viewBox.state != state { viewBox.state = state }
        let mode = pane.values.view ?? .details
        Self.show(viewPopUp, titles: Self.modes.map(\.menuName), selected: Self.modes.firstIndex(of: mode) ?? 0) {
            ViewOptionsControls.dress($0, Self.modes)
        }
        let after = ViewOptionsControls.viewsAfterViewer
        Self.show(
            closesToPopUp, titles: after.map(\.menuName),
            selected: after.firstIndex(of: pane.values.viewerClosesTo ?? FolderViewKeeps.viewerClosesToFirst) ?? 0
        ) { ViewOptionsControls.dress($0, after) }
        // The view the Viewer closes to is the Viewer's own: hidden with any other view, its place kept.
        Self.set(closesToPopUp, hidden: mode != .viewer)
        Self.set(closesToTitle, hidden: mode != .viewer)
        Self.enable(viewPopUp, kept)
        Self.enable(closesToPopUp, kept)
        let color: NSColor = kept ? .labelColor : .disabledControlTextColor
        if closesToTitle.textColor != color { closesToTitle.textColor = color }
    }

    /// Group By, Sort By and Folders First: the pane's, in every view.
    private func refreshSettings(_ pane: TabViewDraft.Pane) {
        let values = pane.values
        let grouped = values.groupBy ?? .none
        groupPopUp.selectItem(at: Self.groupFields.firstIndex(of: grouped) ?? 0)
        groupOrderPopUp.selectItem(at: values.groupReversed == true ? 1 : 0)
        groupRow.show(kept: pane.kept.contains(.groupBy))
        let ordersGroups = pane.kept.contains(.groupBy) && grouped != .none
        if groupOrderPopUp.isEnabled != ordersGroups { groupOrderPopUp.isEnabled = ordersGroups }
        let sort = values.sort ?? FolderViewSort(by: .name, direction: .asc)
        sortPopUp.selectItem(at: Self.sortFields.firstIndex(of: sort.by) ?? 0)
        sortOrderPopUp.selectItem(at: sort.direction == .asc ? 0 : 1)
        sortRow.show(kept: pane.kept.contains(.sort))
        firstPopUp.selectItem(at: values.foldersFirst == false ? 1 : 0)
        firstRow.show(kept: pane.kept.contains(.foldersFirst))
    }

    /// Each view's options: the view chosen (or the one the pane starts in) shown with its lines, how much of each
    /// view is kept, and every view's lines' controls, each dimmed while it isn't kept.
    private func refreshEachView(_ pane: TabViewDraft.Pane) {
        let values = pane.values
        for size in Self.plainSizes {
            guard let popup = sizePopUps[size] else { continue }
            let now = (size == .icons ? values.sizes.iconSize : values.sizes.compactListWidth) ?? size.defaultValue
            let choices = FolderViewPopover.sizeChoices(size.view, current: now)
            sizeValues[size] = choices.map(\.value)
            Self.show(popup, titles: choices.map(\.title), selected: choices.firstIndex { $0.value == now } ?? 0)
        }
        refreshPreviews(pane)
        refreshViewer(pane)
        let columns = values.columns
        Self.set(columnsNames, columns.map(FolderViewText.columnNames) ?? "Name")
        let keepsColumns = pane.kept.contains(.columns)
        Self.set(
            columnsSource, editing && keepsColumns ? (named ? "As saved" : "As kept") : "As this pane has them now")
        columnsNames.textColor = keepsColumns ? .labelColor : .secondaryLabelColor
        let shown = chosenView(of: shownGroup)
        var kept: [ExplorerViewMode: NSControl.StateValue] = [:]
        for mode in ExplorerViewMode.menuOrder {
            let lines = pane.keptLines(of: mode)
            kept[mode] = ViewOptionsPanel.state(kept: lines.kept, of: lines.of)
        }
        viewPanel.show(shown, lines: viewLines[shown] ?? [], kept: kept, notKept: "Stays as the pane has it")
        // The Icons view's and the Compact List's one line, kept with the view's checkbox.
        for mode in [ExplorerViewMode.icons, .list] {
            let on = FolderViewSetting.options(of: mode).allSatisfy(pane.kept.contains)
            for line in viewLines[mode] ?? [] { Self.enable(line: line, on) }
        }
        for layout in PreviewsLayout.allCases {
            guard let group = previewGroups[layout] else { continue }
            for (part, row) in zip(PreviewViewKeeps.Part.allCases, group.rows) {
                row.show(kept: pane.kept.contains(.preview(layout, part)))
            }
            // Where nothing shows, there is no place to choose.
            if shownPreviewLooks[layout].caption == .none { group.place.isEnabled = false }
        }
        for (setting, row) in viewerRows {
            row.show(kept: setting.map(pane.kept.contains) ?? pane.keepsFollows)
        }
        textRow.show(kept: pane.keepsText)
        // Where the Viewer's captions show nothing, there is no place to choose.
        if shownViewerCaptions.caption == .none { viewerCaptionPlacePopUp.isEnabled = false }
        allViewsBox.state = ViewOptionsControls.allViewsState(
            kept: FolderViewSetting.eachView.filter(pane.kept.contains).count + pane.paneOwnLinesKept,
            of: FolderViewSetting.eachView.count + TabViewDraft.Pane.paneOwnLines)
    }

    /// Each preview view's lines: its size, captions, background and sidecars.
    private func refreshPreviews(_ pane: TabViewDraft.Pane) {
        var looks = PreviewLooks.defaults
        for layout in PreviewsLayout.allCases {
            guard let group = previewGroups[layout] else { continue }
            let preview = pane.values.sizes[layout] ?? PreviewViewKeeps()
            let size = preview.size ?? AppPreferenceLimits.previewSizeDefault(layout)
            let look = preview.look(over: looks[layout])
            looks[layout] = look
            group.size.show(FolderViewPopover.sizeChoices(layout.view, current: size).map(\.value), value: size)
            group.caption.selectItem(at: PreviewCaption.allCases.firstIndex(of: look.caption) ?? 0)
            group.place.selectItem(at: PreviewCaptionPlace.allCases.firstIndex(of: look.captionPlace) ?? 0)
            group.background.selectItem(at: PictureBackground.allCases.firstIndex(of: look.background) ?? 0)
            group.sidecars.selectItem(at: SidecarMode.allCases.firstIndex(of: preview.sidecars ?? .files) ?? 0)
        }
        shownPreviewLooks = looks
    }

    /// The Viewer's lines: its look, Read or Edit, Follow, the picture tools, the pointer tool, RAW files and Text.
    private func refreshViewer(_ pane: TabViewDraft.Pane) {
        let viewer = pane.values.viewer ?? ViewerKeeps()
        let captions = viewer.captions ?? ViewerKeeps.firstCaptions
        viewerCaptionPopUp.selectItem(at: PreviewCaption.allCases.firstIndex(of: captions.caption) ?? 0)
        viewerCaptionPlacePopUp.selectItem(at: PreviewCaptionPlace.allCases.firstIndex(of: captions.place) ?? 0)
        shownViewerCaptions = captions
        let filmstrip = viewer.filmstrip ?? .first
        let range = AppPreferenceLimits.filmstripSizeRange
        filmstripSizeBox.show(
            Array(stride(from: range.lowerBound, through: range.upperBound, by: 16)), value: filmstrip.size)
        filmstripCaptionPopUp.selectItem(at: FilmstripCaption.allCases.firstIndex(of: filmstrip.caption) ?? 0)
        filmstripSidePopUp.selectItem(at: FilmstripSide.allCases.firstIndex(of: filmstrip.side) ?? 0)
        shownFilmstrip = filmstrip
        viewerBackgroundPopUp.selectItem(
            at: PictureBackground.allCases.firstIndex(of: viewer.background ?? .window) ?? 0)
        viewerSidecarsPopUp.selectItem(at: SidecarMode.allCases.firstIndex(of: viewer.sidecars ?? .fold) ?? 0)
        editPopUp.selectItem(at: viewer.editing == true ? 1 : 0)
        followPopUp.selectItem(at: pane.follows ? 0 : 1)
        // What Follow shows: with two panes, the other pane's selection; otherwise, the file selected here.
        let two = shownGroup == .left || shownGroup == .right
        let other = shownGroup == .left ? "right" : "left"
        followPopUp.toolTip =
            two
            ? "On: the Viewer shows the file selected in the \(other) pane. Off: the file selected here."
            : "On: with two panes, the Viewer shows the file selected in the other pane. Off: the file selected here."
        ViewOptionsControls.show(viewer.pictureTools ?? PictureToolsShown(), in: pictureToolsPullDown)
        let pointer = viewer.pointerTool ?? .none
        pointerToolPopUp.selectItem(at: ViewOptionsControls.pointerTools.firstIndex(of: pointer) ?? 0)
        ViewOptionsControls.show(viewer.rawFiles ?? RawFilesOptions(), in: rawFilesPullDown)
        let text = pane.text
        textSizePopUp.selectItem(at: Self.textSizes.firstIndex(of: text.fontSize) ?? 0)
        let on = Self.textLines.filter { text[keyPath: $0.on] }.map(\.title)
        let title = on.isEmpty ? "None" : on.count == Self.textLines.count ? "Both" : on.joined(separator: ", ")
        if textLinesPullDown.item(at: 0)?.title != title { textLinesPullDown.item(at: 0)?.title = title }
        for (index, line) in Self.textLines.enumerated() {
            textLinesPullDown.item(at: index + 1)?.state = text[keyPath: line.on] ? .on : .off
        }
        textLinesPullDown.toolTip = on.isEmpty ? "Lines not wrapped, no line numbers" : on.joined(separator: ", ")
    }

    private func refreshSearchResults(_ pane: TabViewDraft.Pane) {
        if let line = searchPage.arrangedSubviews.first as? NSTextField {
            Self.set(
                line,
                "How \(Self.paneWords(shownGroup)) shows search results. The \(named ? "tab view" : "tab") keeps all of these settings or none of them."
            )
        }
        let state: NSControl.StateValue = pane.keepsSearchResults ? .on : .off
        if searchResultsBox.state != state { searchResultsBox.state = state }
        Self.set(
            searchResultsDetail,
            "View, sort, groups, columns and sizes, "
                + (editing && pane.keepsSearchResults ? keptWords : "as results show in this pane now."))
        searchResultsDetail.textColor = pane.keepsSearchResults ? .secondaryLabelColor : .tertiaryLabelColor
    }

    // MARK: Words

    /// A pane group as the sidebar's ids name it.
    private static func key(of group: TabViewDraft.PaneGroup) -> String {
        switch group {
        case .left: "left"
        case .right: "right"
        case .onePane: "pane"
        case .activePane: "active"
        }
    }

    /// A pane group as a page's first line says it.
    static func paneWords(_ group: TabViewDraft.PaneGroup) -> String {
        switch group {
        case .left: "the left pane"
        case .right: "the right pane"
        case .onePane: "the pane"
        case .activePane: "the active pane"
        }
    }

    static func sizeTitle(_ size: ViewSizeKind) -> String {
        switch size {
        case .icons: "Icon Size"
        case .compactList: "Column Width"
        case .previewGrid: "Preview Grid"
        case .previewRows: "Preview Rows"
        }
    }

    #if DEBUG
        func changeForTesting(_ edit: (inout TabViewDraft) -> Void) { change(edit) }
        func showGroupForTesting(_ group: TabViewDraft.PaneGroup, part: Part = .view) {
            shownGroup = group
            shownPart = part
            refresh()
        }
    #endif
}

extension String {
    /// The text with its first letter a capital: "left pane 420 pt" as a choice reads it.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
