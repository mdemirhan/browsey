import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// What a page asks of its window: the pickers, a notice.
@MainActor
protocol SettingsPageHost: AnyObject {
    var store: SettingsStore { get }
    var services: SettingsServices { get }
    var pageWindow: NSWindow? { get }
    func showNotice(_ text: String)
    func pageLayoutChanged()
    /// The color picker for the custom accent.
    var openColorPicker: ColorPicker { get }
    /// The accent of System Settings as `#rrggbb`, as the window's appearance has it.
    var systemAccentHex: String { get }
}

/// One tab's page: its groups, top to bottom, each told when the preferences change.
@MainActor
final class SettingsPageView: NSView {
    let tab: SettingsTab
    private(set) var blocks: [any SettingsBlock] = []
    private var refreshers: [(AppPreferences) -> Void] = []
    private weak var host: (any SettingsPageHost)?
    let theme: Theme
    /// The Shortcuts tab's view, whose search field goes beside the title.
    private(set) var shortcuts: ShortcutSettingsView?
    /// The Previews tab's row of the previews kept on disk, its Clear button, and the reading of their size under way.
    private(set) var cachedPreviewsRow: SettingsRowView?
    private(set) var clearCachedPreviewsButton: SettingsButton?
    private var cachedPreviewsReading: Task<Void, Never>?
    private var clearingCachedPreviews = false

    init(tab: SettingsTab, host: any SettingsPageHost, theme: Theme) {
        self.tab = tab
        self.host = host
        self.theme = theme
        super.init(frame: .zero)
        setAccessibilityIdentifier("settings.page")
        switch tab {
        case .general: buildGeneral()
        case .previews: buildPreviews()
        case .files: buildFiles()
        case .shortcuts: buildShortcuts()
        }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    isolated deinit {
        cachedPreviewsReading?.cancel()
    }

    override var isFlipped: Bool { true }

    private var store: SettingsStore? { host?.store }
    private var preferences: AppPreferences { store?.preferences ?? .defaults() }

    private func update(_ change: (inout AppPreferences) -> Void) { store?.update(change) }

    private func add(_ block: any SettingsBlock) {
        blocks.append(block)
        addSubview(block)
    }

    private func onRefresh(_ refresher: @escaping (AppPreferences) -> Void) { refreshers.append(refresher) }

    /// The preferences changed: every control shows them.
    func refresh() {
        let current = preferences
        for refresher in refreshers { refresher(current) }
    }

    /// Lays the groups out `width` wide; the page's height.
    func arrange(width: CGFloat) -> CGFloat {
        var y: CGFloat = 0
        for (index, block) in blocks.enumerated() {
            let height = block.arrange(width: width)
            block.frame = NSRect(x: 0, y: y, width: width, height: height)
            y += height
            // Sections are 20 apart; the Shortcuts list ends with its footer.
            if !(block is ShortcutSettingsView) || index < blocks.count - 1 { y += SettingsMetrics.sectionGap }
        }
        return y
    }

    // MARK: Building blocks

    private func section(
        _ title: String?, note: String? = nil, notePlace: SettingsSectionView.NotePlace = .belowCard,
        footer: SystemButton? = nil
    ) -> SettingsSectionView {
        let view = SettingsSectionView(title: title, note: note, notePlace: notePlace, footer: footer, theme: theme)
        add(view)
        return view
    }

    private func row(_ title: String, _ description: String? = nil, _ control: any SettingsSized) -> SettingsRowView {
        SettingsRowView(title: title, description: description, control: control, theme: theme)
    }

    private func toggle(
        _ section: SettingsSectionView, _ title: String, _ description: String?,
        _ keyPath: WritableKeyPath<AppPreferences, Bool>
    ) {
        let control = SettingsSwitch(label: title, isOn: preferences[keyPath: keyPath], theme: theme)
        control.onChange = { [weak self] value in self?.update { $0[keyPath: keyPath] = value } }
        section.card.add(row(title, description, control))
        onRefresh { control.isOn = $0[keyPath: keyPath] }
    }

    private func popup<Value: RawRepresentable & Equatable & Sendable>(
        _ section: SettingsSectionView, _ title: String, _ description: String?, label: String,
        options: [(Value, String)], _ keyPath: WritableKeyPath<AppPreferences, Value>
    ) where Value.RawValue == String {
        let control = SettingsPopup(
            label: label, options: options.map { .init(value: $0.0.rawValue, title: $0.1) },
            value: preferences[keyPath: keyPath].rawValue, theme: theme)
        control.onChange = { [weak self] raw in
            guard let value = Value(rawValue: raw) else { return }
            self?.update { $0[keyPath: keyPath] = value }
        }
        section.card.add(row(title, description, control))
        onRefresh { control.update(options: control.options, value: $0[keyPath: keyPath].rawValue) }
    }

    // MARK: General

    private func buildGeneral() {
        // Named for what it resets, the theme and the accent, as it sits under the Appearance box.
        let restore = SystemButton(title: "Restore Default Appearance", theme: theme)
        restore.setAccessibilityLabel("Restore the default appearance")
        let appearance = section("Appearance", footer: restore)
        restore.target = self
        restore.action = #selector(restoreAppearance(_:))
        let picker = AppearancePicker(theme: preferences.theme, appTheme: theme)
        picker.onChange = { [weak self] value in self?.update { $0.theme = value } }
        appearance.card.add(row("Theme", nil, picker))
        let accent = AccentSelector(accent: preferences.accent, theme: theme) { [weak self] in
            self?.host?.systemAccentHex ?? AppPreferenceLimits.blueAccent
        }
        accent.onChange = { [weak self] value in self?.update { $0.accent = value } }
        accent.openColorPicker = { [weak self] start, picked in self?.host?.openColorPicker(start, picked) }
        appearance.card.add(row("Accent color", nil, accent))
        // The Zoom row is not drawn.
        onRefresh {
            picker.update($0.theme)
            accent.update($0.accent)
        }

        let behavior = section("Behavior")
        toggle(
            behavior, "Reopen previous windows and tabs", "Otherwise Browsey opens one tab in your home folder.",
            \.restoreSessionOnStartup)
        toggle(
            behavior, "Show notifications",
            "Short messages in the window, such as when a copy, a move or a move to the Trash finishes.",
            \.notificationsEnabled)
        toggle(
            behavior, "Mark copied and cut items",
            "Items on the clipboard show a mark in the tree and the list.",
            \.markClipboardItems)
        toggle(
            behavior, "Calculate folder sizes automatically",
            "In the Info panel, for your home folder and any folder in it, and for apps anywhere.",
            \.autoCalculateFolderSizes)
        toggle(
            behavior, "Show available space in every folder",
            "Otherwise, the status bar shows available space only at a disk’s top folder or when a disk is selected.",
            \.showAvailableSpace)
        toggle(
            behavior, "Close the Viewer when opening another folder",
            "A folder opened in this pane, a new tab or a new window shows in the view saved for it, or else in the "
                + "view you used before the Viewer. The Viewer stays open when you go to a file with Follow or Open "
                + "in Other Pane.",
            \.leavesViewerInAnotherFolder)
        popup(
            behavior, "Use more memory, disk and processor for speed",
            "With More, the Viewer prepares more pictures and renders camera RAWs before you reach them. The picture "
                + "shown is made at full size for zooming in. More previews and recent folders stay in memory, and up "
                + "to 2 GB of previews are kept on disk instead of 1 GB.",
            label: "Use more memory, disk and processor for speed",
            options: MemoryForSpeed.allCases.map { ($0, $0.label) }, \.memoryForSpeed)
    }

    @objc private func restoreAppearance(_ sender: Any?) {
        update { SettingsValues.resetAppearance(&$0) }
    }

    private func pickApplication(_ failure: String) async -> ApplicationSelection? {
        guard let host else { return nil }
        do {
            return try await host.services.pickApplication(host.pageWindow)
        } catch {
            host.showNotice(failure)
            return nil
        }
    }

    // MARK: Previews

    private func buildPreviews() {
        let viewer = section("Viewer")
        toggle(
            viewer, "Use actual screen pixels for zoom",
            "On a Retina display, 100% shows one photo pixel on each screen pixel. When this is off, 100% shows each "
                + "photo pixel as 2×2 screen pixels.",
            \.viewerZoomPhysicalPixels)
        // The format on the pictures comes above the longer list of the kinds of the icon previews.
        let pictures = section("Preview Grid and Preview Rows")
        toggle(
            pictures, "Show the format on pictures",
            "Each picture shows RAW, JPG or HEIC at its top left, in folders with pictures in more than one format. "
                + "A caption with the file’s name shows the format already.",
            \.previewFormatBadges)
        let restore = SystemButton(title: "Restore Defaults", theme: theme)
        restore.setAccessibilityLabel("Restore Defaults")
        restore.target = self
        restore.action = #selector(restorePreviewKinds(_:))
        let kinds = section(
            "Icon Previews",
            note: "In the Icons view, each file shows a preview of what’s in it, or the icon of its kind. Turn off "
                + "the kinds whose previews you don’t need, and their icons show at once. Preview Grid and Preview "
                + "Rows always show previews.",
            notePlace: .aboveCard, footer: restore)
        for kind in PreviewKind.allCases {
            let control = SettingsSwitch(
                label: kind.label, isOn: !preferences.iconPreviewKindsOff.contains(kind), theme: theme)
            control.onChange = { [weak self] shown in
                self?.update { preferences in
                    var off = Set(preferences.iconPreviewKindsOff)
                    if shown { off.remove(kind) } else { off.insert(kind) }
                    preferences.iconPreviewKindsOff = PreviewKind.allCases.filter(off.contains)
                }
            }
            kinds.card.add(row(kind.label, kind.detail, control))
            onRefresh { control.isOn = !$0.iconPreviewKindsOff.contains(kind) }
        }
        buildCachedPreviews()
    }

    @objc private func restorePreviewKinds(_ sender: Any?) {
        update { $0.iconPreviewKindsOff = [] }
    }

    /// The previews and facts kept on disk, how much they take, and a button that removes them.
    private func buildCachedPreviews() {
        let cached = section("Cached Previews")
        let clear = SettingsButton(title: "Clear", theme: theme)
        clear.setAccessibilityLabel("Clear cached previews")
        clear.setAccessibilityIdentifier("settings.cachedPreviews.clear")
        clear.isEnabled = false
        clear.target = self
        clear.action = #selector(clearCachedPreviews(_:))
        let row = row("Previews kept on disk", Self.cachedPreviewsDescription(.reading), clear)
        cached.card.add(row)
        cachedPreviewsRow = row
        clearCachedPreviewsButton = clear
        // A clear asked for on this page before it was made again (another tab chosen meanwhile) is still going.
        if host?.services.clearingCachedPreviews() == true { showCachedPreviews(.clearing) }
        readCachedPreviewsSize()
    }

    /// What is known of the previews kept on disk.
    enum CachedPreviews: Equatable {
        /// What they take is being read.
        case reading
        /// They take this many bytes, read after `clearFailed` a clear that left some.
        case taking(Int, clearFailed: Bool = false)
        /// What they take couldn't be read.
        case unknown(clearFailed: Bool = false)
        /// They are being removed.
        case clearing
        /// None are on disk yet, and some are being written.
        case writing
    }

    /// What the row says of the previews kept on disk: what they are, then what is known of them.
    static func cachedPreviewsDescription(_ known: CachedPreviews) -> String {
        let what =
            "Previews and the shapes, dates and ratings of pictures are kept so that folders you’ve seen show at "
            + "once. Previews of a disk that isn’t encrypted stay after you eject it."
        let failed = " Some couldn’t be removed."
        switch known {
        case .reading: return what
        case .clearing: return what + " Clearing…"
        case .writing: return what + " Some are being kept now."
        case .unknown(let clearFailed): return what + (clearFailed ? failed : "") + " Their size can’t be read."
        case .taking(0, false): return what + " None are kept now."
        case .taking(0, true): return what + failed
        case .taking(let bytes, let clearFailed):
            // The number and its unit kept on one line.
            let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                .replacingOccurrences(of: " ", with: "\u{00A0}")
            return what + (clearFailed ? failed : "") + " They take \(size)."
        }
    }

    /// Shows what is known of the previews kept on disk; Clear is on while there may be some and none are being
    /// removed.
    private func showCachedPreviews(_ known: CachedPreviews) {
        cachedPreviewsRow?.setDescription(Self.cachedPreviewsDescription(known))
        switch known {
        case .reading, .clearing, .taking(0, false): clearCachedPreviewsButton?.isEnabled = false
        case .taking, .unknown, .writing: clearCachedPreviewsButton?.isEnabled = true
        }
        host?.pageLayoutChanged()
    }

    /// Reads what the previews kept on disk take, and whether the last clear left some, in the background, and shows
    /// it: as the Previews page opens (after a clear under way), as Settings comes back to the front, and after a clear.
    /// A read under way is that read: the page opening and Settings coming to the front at once walk the caches once.
    func readCachedPreviewsSize() {
        guard cachedPreviewsRow != nil, !clearingCachedPreviews, cachedPreviewsReading == nil,
            let services = host?.services
        else { return }
        cachedPreviewsReading = Task { @MainActor [weak self] in
            defer { if !Task.isCancelled { self?.cachedPreviewsReading = nil } }
            guard !Task.isCancelled else { return }
            let known = await services.cachedPreviews()
            guard let self, !Task.isCancelled, !clearingCachedPreviews else { return }
            if known.bytes == 0, !known.clearFailed, known.writing {
                showCachedPreviews(.writing)
            } else {
                showCachedPreviews(
                    known.bytes.map { .taking($0, clearFailed: known.clearFailed) }
                        ?? .unknown(clearFailed: known.clearFailed))
            }
        }
    }

    @objc private func clearCachedPreviews(_ sender: Any?) {
        guard let services = host?.services, !clearingCachedPreviews else { return }
        clearingCachedPreviews = true
        // A read under way is of what is being cleared.
        cachedPreviewsReading?.cancel()
        cachedPreviewsReading = nil
        showCachedPreviews(.clearing)
        Task { @MainActor [weak self] in
            await services.clearCachedPreviews()
            guard let self else { return }
            clearingCachedPreviews = false
            readCachedPreviewsSize()
        }
    }

    // MARK: Files

    private func buildFiles() {
        let opening = section("Opening Files")
        let grid = SettingsOpeningGrid(preferences: preferences, theme: theme)
        for views in OpeningViews.allCases {
            grid.doubleClick[views]?.onChange = { [weak self] raw in
                guard let value = DoubleClickAction(rawValue: raw) else { return }
                self?.update {
                    if views == .previews { $0.previewsDoubleClickAction = value } else { $0.doubleClickAction = value }
                }
            }
            grid.returnKey[views]?.onChange = { [weak self] raw in
                guard let value = ReturnKeyAction(rawValue: raw) else { return }
                self?.update {
                    if views == .previews { $0.previewsReturnKeyAction = value } else { $0.returnKeyAction = value }
                }
            }
        }
        opening.card.add(grid)
        onRefresh { grid.update($0) }
        popup(
            opening, "Open disk images and archives in",
            "Where a disk image opens once it is mounted. Also where an archive’s folder opens when it is extracted "
                + "to a folder that isn’t on screen.",
            label: "Open disk images and archives in",
            options: [(DiskImageOpensIn.window, "New Window"), (.tab, "New Tab")], \.diskImageOpensIn)
        let limit = SettingsNumberField(
            value: preferences.openItemLimit, unit: "items", label: "Open and Edit item limit", theme: theme)
        limit.onChange = { [weak self] value in self?.update { $0.openItemLimit = value } }
        opening.card.add(
            row("Open or edit at most", "Opening more at once opens none of them, and a notice says why.", limit))
        onRefresh { limit.update(value: $0.openItemLimit) }

        let editor = appPopup(
            "Text editor", default: AppPreferenceLimits.defaultTextEditor, current: { $0.defaultTextEditor },
            failure: SettingsText.chooseTextEditorFailed,
            set: { $0.defaultTextEditor = $1 ?? AppPreferenceLimits.defaultTextEditor })
        opening.card.add(row("Text editor", nil, editor))
        let terminal = appPopup(
            "Terminal", default: AppPreferenceLimits.defaultTerminalApplication,
            current: { $0.terminalApp ?? AppPreferenceLimits.defaultTerminalApplication },
            failure: SettingsText.chooseTerminalFailed, set: { $0.terminalApp = $1 })
        opening.card.add(row("Terminal", nil, terminal))

        let openWith = section(
            "First in Open With",
            note: "These apps come first in Open With, after the item\u{2019}s default app, for items they can open.")
        openWith.card.add(openWithList(), fullWidth: true)
    }

    /// The app in use, the default, Choose…; choosing the default clears the custom app.
    private func appPopup(
        _ label: String, default defaultApp: ApplicationSelection,
        current: @escaping (AppPreferences) -> ApplicationSelection, failure: String,
        set: @escaping (inout AppPreferences, ApplicationSelection?) -> Void
    ) -> SettingsAppPopup {
        let popup = SettingsAppPopup(label: label, application: current(preferences), defaultApplication: defaultApp)
        popup.onPick = { [weak self] pick in
            switch pick {
            case .defaultApplication:
                self?.update { set(&$0, nil) }
            case .other:
                Task { @MainActor [weak self] in
                    guard let self, let app = await self.pickApplication(failure) else { return }
                    self.update { set(&$0, app) }
                }
            }
        }
        onRefresh { popup.update(current($0)) }
        return popup
    }

    private func openWithList() -> SettingsListView {
        let list = SettingsListView(label: "First in Open With", keys: .items, theme: theme)
        let add = SettingsListBarButton(.add, label: "Add app to Open With", tooltip: "Add app to Open With")
        let remove = SettingsListBarButton(.remove, label: "Remove", tooltip: "Remove")
        let change = SettingsListBarButton(.text("Change…"), label: "Change")
        list.setBar([.segments([add, remove]), .button(change), .spacer])
        list.onSelectionChange = { [weak list, weak self] in
            guard let list, let self else { return }
            let apps = self.preferences.openWithApplications
            let selected = list.selectedIndex.flatMap { apps.indices.contains($0) ? apps[$0] : nil }
            remove.isEnabled = selected != nil
            change.isEnabled = selected != nil
            remove.label = selected.map { "Remove \($0.appName)" } ?? "Remove"
            change.label = selected.map { "Change \($0.appName)" } ?? "Change"
        }
        // Each app is known by its id, so moving, removing and changing stay right as the list changes.
        let id: (Int) -> String? = { [weak self] index in
            guard let apps = self?.preferences.openWithApplications, apps.indices.contains(index) else { return nil }
            return apps[index].id
        }
        list.onMove = { [weak self] from, to in
            guard let entry = id(from) else { return }
            self?.update {
                let index = $0.openWithApplications.firstIndex { $0.id == entry } ?? -1
                $0.openWithApplications = SettingsValues.move($0.openWithApplications, from: index, to: to)
            }
        }
        list.onRemove = { [weak self] index in
            guard let entry = id(index) else { return }
            self?.update { $0.openWithApplications.removeAll { $0.id == entry } }
        }
        list.onChange = { [weak self] index in
            guard let entry = id(index) else { return }
            Task { @MainActor [weak self] in
                guard let self, let app = await self.pickApplication(SettingsText.chooseAppFailed) else { return }
                self.update { preferences in
                    for position in preferences.openWithApplications.indices
                    where preferences.openWithApplications[position].id == entry {
                        preferences.openWithApplications[position].appPath = app.appPath
                        preferences.openWithApplications[position].appName = app.appName
                    }
                }
            }
        }
        add.onPress = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, let app = await self.pickApplication(SettingsText.chooseAppFailed) else { return }
                self.update {
                    $0.openWithApplications.append(
                        OpenWithApplication(
                            id: SettingsValues.openWithApplicationID(), appPath: app.appPath, appName: app.appName))
                }
            }
        }
        remove.onPress = { [weak list] in
            guard let list, let index = list.selectedIndex else { return }
            list.onRemove(index)
        }
        change.onPress = { [weak list] in
            guard let list, let index = list.selectedIndex else { return }
            list.onChange(index)
        }
        onRefresh { [weak self, weak list] preferences in
            guard let self, let list else { return }
            let missing = self.store?.missingOpenWithAppPaths ?? []
            list.setRows(
                preferences.openWithApplications.map { app in
                    let icon = SettingsAppIconView(path: app.appPath)
                    return SettingsListRow.Spec(
                        name: app.appName, path: app.appPath, missing: missing.contains(app.appPath), leading: icon)
                })
        }
        return list
    }

    // MARK: Shortcuts

    private func buildShortcuts() {
        // The colors as macOS names them: the tag keys' default tags follow the Mac's language and a color renamed in
        // Finder.
        let colorNames = host?.services.tagColorNames() ?? FinderTagColor.systemNames
        let view = ShortcutSettingsView(
            overrides: preferences.shortcutOverrides, openingFiles: preferences,
            tagKeys: preferences.tagKeysInUse(colorNames: colorNames),
            tagsInUse: host?.services.knownTags() ?? [], tagColorNames: colorNames, theme: theme)
        view.onChange = { [weak self] overrides in self?.update { $0.shortcutOverrides = overrides } }
        // Each slot's tag as chosen where it is not its default, and the slots left with none as set to None: a
        // default never comes back to a slot emptied here, and a slot on its default keeps following the names.
        view.onTagKeysChange = { [weak self] tags in
            let saved = TagKeys.saved(tags, colorNames: colorNames)
            self?.update {
                $0.tagKeys = saved.chosen
                $0.tagKeysCleared = saved.cleared
            }
        }
        view.onLayoutChange = { [weak self] in self?.host?.pageLayoutChanged() }
        shortcuts = view
        add(view)
        onRefresh {
            view.update(
                overrides: $0.shortcutOverrides, openingFiles: $0, tagKeys: $0.tagKeysInUse(colorNames: colorNames))
        }
        // The tag keys' pickers list the tags in use, asked of Spotlight again each time the page is built.
        if let read = host?.services.tagsInUse {
            Task { @MainActor [weak view] in
                let tags = await read()
                view?.tagsInUseRead(tags)
            }
        }
    }
}

/// An app's icon in a list row, 20 by 20.
final class SettingsAppIconView: NSView {
    let path: String
    /// Looked up once, not on each draw.
    private lazy var icon = SettingsAppIcon.image(path)

    init(path: String) {
        self.path = path
        super.init(frame: NSRect(x: 0, y: 0, width: SettingsMetrics.listIconSize, height: SettingsMetrics.listIconSize))
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        icon.draw(
            in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
