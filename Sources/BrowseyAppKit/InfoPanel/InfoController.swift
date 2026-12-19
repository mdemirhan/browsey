// The target, its properties, the volume and Open With answers, and the folder size controls
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// Keeps the Info panel describing what the window points at, and carries out what it offers.
@MainActor
final class InfoController {
    unowned let host: MainWindowController
    /// Whether `host` is still there: a timer or an answer can outlast the tab while something still holds this controller.
    private weak var liveHost: MainWindowController?
    let panel: InfoPanelView
    let auto: AutoFolderSizeController
    /// The pane the panel describes: the active one when it was last followed.
    private weak var followedPane: ContentPaneController?

    // The target.
    /// "Get Info" on an item: the panel describes this path whatever the selection.
    private(set) var targetOverride: DiskPath?
    private var seenSelection = ContentSelection.empty
    // Every read below goes through a `LatestRead`: after the same short wait, replacing what waits, the latest
    // answer only.
    // Properties: what is asked for and shown (`InfoPropertiesLoad`), and its read.
    private(set) var propertiesLoad = InfoPropertiesLoad(recentLimit: InfoMetrics.propertiesCacheLimit)
    private let propertiesRead = LatestRead<DiskPath, ItemProperties>()
    private var properties: InfoItem? { propertiesLoad.shown }
    private var loading: Bool { propertiesLoad.isLoading }
    // The volume.
    private var volume: (path: DiskPath, value: InfoVolume)?
    private var volumeRequested: DiskPath?
    private let volumeRead = LatestRead<DiskPath, VolumeInfo.Sizes>()
    // Open With: what macOS is asked and answered (`OpenWithLookupLoad`), and the waits before asking and for it.
    private var lookup = OpenWithLookupLoad<OpenWithLookup>()
    private let lookupRead = LatestRead<DiskPath, OpenWithLookup?>()
    /// The last answer for each kind of file, by its extension: the apps a kind opens with are the same for every
    /// file of it, so the next file of a kind shows them at once while macOS is asked again.
    private var lookupByType: [String: OpenWithLookup] = [:]
    // What the panel was last painted for, and the item being waited for (`InfoMetrics.holdGrace`).
    private var paintedKey: DisplayKey?
    /// What the panel describes, by the paths' bytes: twins spelled otherwise are other items.
    private enum DisplayKey: Equatable {
        case item(DiskPath?)
        case items([DiskPath])
        /// More items than have a Tags row: how many, and where they start and end.
        case manyItems(count: Int, first: DiskPath, last: DiskPath)
        /// Another tab's item, which the pop-out showed.
        case anotherTab
    }
    /// The hold's deadline, set at the first change not yet shown and kept through the changes after it, so a key
    /// held down shows an item every `holdGrace` at least; and whether it has passed.
    private var holdDeadline: TimerToken?
    private var holdPassed = false
    /// Whether the panel is keeping the item before while another one's answers come: its buttons do nothing
    /// meanwhile, as what they would act on isn't the item shown.
    private var isHolding: Bool { holdDeadline != nil }
    /// How long another item is waited for before it shows with dashes (tests set it to 0).
    var holdGrace = InfoMetrics.holdGrace
    private var frameTimer: TimerToken?
    private var frameQueued: Bool { frameTimer != nil }
    private var lookupPatience: TimerToken?
    private(set) var timers: any TimerScheduling = TaskTimerScheduler()

    /// Injects a timer scheduler for every delayed read and hold timer of the Info panel (used by deterministic tests).
    func setTimers(_ timers: any TimerScheduling) {
        holdDeadline?.cancel()
        holdDeadline = nil
        holdPassed = false
        lookupPatience?.cancel()
        lookupPatience = nil
        frameTimer?.cancel()
        frameTimer = nil
        self.timers = timers
        propertiesRead.timers = timers
        volumeRead.timers = timers
        lookupRead.timers = timers
        tagsLoad.timers = timers
        detailsRead.timers = timers
        signingRead.timers = timers
    }

    /// Whether any background read of the Info panel is currently waiting or running, for deterministic tests.
    var isAsking: Bool {
        propertiesRead.isAsking || volumeRead.isAsking || lookupRead.isAsking || tagsLoad.isAsking
            || detailsRead.isAsking || signingRead.isAsking
    }
    // The copy buttons.
    private var observation: ExplorerWindowObservation?
    private var relativeRelease: RelativeClock.Release?
    private var refreshQueued = false
    // The tags: of the items last read, and those asked for (waiting or being read); stale once they changed, shown
    // until read again. Only the answer to the latest request is kept.
    private var tagsRead: (key: [DiskPath], value: FinderTagsOnItems)?
    private let tagsLoad = LatestRead<[DiskPath], FinderTagsOnItems>()
    /// How many reads of the tags have come back, their answers given or dropped, for a test.
    var tagReadsEnded: Int { tagsLoad.readsEnded }
    private var tagsStale = false
    // The details of the one item described (`InfoDetailsReader`), and an app's signing: those read, shown until read
    // again; stale once its folder changed.
    private var details: (path: DiskPath, value: InfoDetails)?
    private let detailsRead = LatestRead<DiskPath, InfoDetails?>()
    private var detailsStale = false {
        didSet { if detailsStale { detailsChanges += 1 } }
    }
    /// Counts the times they went stale: an answer clears the mark only if none came after its read was asked for.
    private var detailsChanges = 0
    /// Whether the read again waits `fetchDelay`: the folder changed, where a change this window made reads at once.
    private var detailsWait = false
    private var signing: (path: DiskPath, value: InfoDetails.Signing?)?
    private let signingRead = LatestRead<DiskPath, InfoDetails.Signing?>()
    /// Reads an item's details, with a picture's sidecars as the pane's listing pairs them where it can say
    /// (`ContentPaneController.listedSidecars`), and an app's signing (tests put their own).
    var detailsReader: @Sendable (DiskPath, [DirectoryEntry]?, ReadCancel) -> InfoDetails? = {
        InfoDetailsReader.read($0, sidecars: $1, cancel: $2)
    }
    var signingReader: @Sendable (DiskPath) -> InfoDetails.Signing? = { InfoDetailsReader.signing($0) }
    /// Reads the tags of the items (tests put their own).
    var tagsReader: @Sendable ([DiskPath]) -> FinderTagsOnItems = {
        FinderTags.onItems($0, sparingAsked: true)
    }
    /// The items the Tags row describes, for its popover.
    private var tagPaths: [DiskPath] = []
    /// The items the panel describes, for the permissions popover its Sharing & Permissions title opens.
    private var permissionPaths: [DiskPath] = []
    /// The picture the panel describes, for the popover its All Metadata… opens.
    private(set) var metadataPath: DiskPath?
    let actions: InfoActions
    /// Whether Option is held as the Open With menu opens, which opens it as Always Open With: the keyboard's own
    /// state, replaceable so a test doesn't go by the keys someone is holding.
    var optionHeld: @MainActor () -> Bool = { NSEvent.modifierFlags.contains(.option) }

    init(host: MainWindowController, panel: InfoPanelView) {
        self.host = host
        liveHost = host
        self.panel = panel
        followedPane = host.content
        auto = AutoFolderSizeController(sizes: host.folderSizes, scheduler: host.clock)
        actions = InfoActions(host: host)
        // On the window's clock before the first update below, which may set a timer.
        setTimers(host.clock)
        actions.onLookupsForgotten = { [weak self] in self?.forgetLookups() }
        wirePanel(panel)
        observation = host.observe { [weak self] change in
            guard let self else { return }
            switch change {
            case .folder:
                // A change from outside keeps what the panel shows.
                if !self.host.isTakingInOutsideChange { self.targetOverride = nil }
                self.folderChanged()
            case .selection:
                // The tree's selection says so too, as the tree refreshes: only the list's lets Get Info's item go.
                // Items that left the folder aren't a selection made: they just drop out of it.
                if self.content.selection != self.seenSelection {
                    self.seenSelection = self.content.selection
                    if !self.host.isTakingInOutsideChange { self.targetOverride = nil }
                }
                self.update()
            case .panels, .preferences, .view, .history, .search: self.update()
            default: break
            }
        }
        watchDetails(of: host.content)
        // Something can still hold this controller when its tab has gone, and `host` is unowned.
        relativeRelease = RelativeClock.shared.subscribe { [weak self, weak host] in
            guard let host, host.window?.isBehindAnotherTab != true else { return }
            // Free space changes with copies anywhere on the disk, which no folder change here tells of.
            self?.volumeRequested = nil
            self?.update()
        }
        update()
    }

    isolated deinit {
        holdDeadline?.cancel()
        lookupPatience?.cancel()
        frameTimer?.cancel()
        relativeRelease?()
    }

    /// A pane's list read more of its items' details: the panel updates when it is the active one. The
    /// host is held weakly here: a read can end after its tab has gone, and `host` is unowned.
    func watchDetails(of content: ContentPaneController) {
        content.listenToDetails(as: self) { [weak self, weak content, weak host] in
            guard let self, let content, let host, content === host.content else { return }
            self.queueUpdate()
        }
        content.listenToTagChanges(as: self) { [weak self, weak content, weak host] in
            guard let self, let content, let host, content === host.content else { return }
            self.tagsChanged()
        }
    }

    /// Another pane became active: the panel describes its selection.
    func followActivePane() {
        guard host.content !== followedPane else { return }
        followedPane = host.content
        seenSelection = content.selection
        targetOverride = nil
        paintedKey = nil
        update()
    }

    /// The panel this controller shows into: its window's, or the one in a window of its own while this tab drives it.
    /// Each press reaches the window through `liveHost`, not the unowned `host`: the popped-out panel is the app's,
    /// and a press on it that came after this tab went does nothing.
    private func wirePanel(_ panel: InfoPanelView) {
        panel.iconStore = host.services.iconStore
        panel.onClose = { [weak self] in self?.liveHost?.updatePanels { $0.propertiesOpen = false } }
        panel.onPopOut = { [weak self, weak panel] in
            guard let panel, let host = self?.liveHost else { return }
            host.setInfoPanelPoppedOut(!panel.isPoppedOut)
        }
        panel.onShowOriginal = { [weak self] original in
            guard let self, let host = self.liveHost else { return }
            // The original was read through the item's path: one whose name can't be read leads to another's.
            if let item = self.resolved?.item.path, host.refusesUnreadableNames([item]) { return }
            host.revealOriginal(original)
        }
        panel.onOpen = { [weak self] in
            guard let self, let host = self.liveHost, !self.isHolding, let path = self.resolved?.item.path,
                !host.refusesUnreadableNames([path])
            else { return }
            self.actions.openExternally(path)
        }
        panel.onOpenWithMenu = { [weak self] anchor in
            guard let self, self.liveHost != nil else { return }
            self.presentOpenWith(from: anchor, changeDefault: false)
        }
        panel.onOpensWithMenu = { [weak self] anchor in
            guard let self, self.liveHost != nil else { return }
            self.presentOpenWith(from: anchor, changeDefault: true)
        }
        panel.onEditTags = { [weak self] anchor in
            guard let self, let host = self.liveHost, !self.tagPaths.isEmpty else { return }
            host.editTags(self.tagPaths, from: anchor)
        }
        panel.onEditPermissions = { [weak self] anchor in
            guard let self, let host = self.liveHost, !self.permissionPaths.isEmpty else { return }
            host.editPermissions(self.permissionPaths, from: anchor)
        }
        panel.onShowAllMetadata = { [weak self] anchor in
            guard let self, let host = self.liveHost, let path = self.metadataPath else { return }
            host.showAllMetadata(path, from: anchor)
        }
        panel.onCalculate = { [weak self] in
            guard let self, self.liveHost != nil else { return }
            self.calculate(forced: false)
        }
        panel.onRecalculate = { [weak self] in
            guard let self, self.liveHost != nil else { return }
            self.calculate(forced: true)
        }
        panel.onCancel = { [weak self] in
            guard let self, self.liveHost != nil else { return }
            self.cancelCalculating()
        }
        panel.onCopyText = { [weak self] text, what in
            guard let self, self.liveHost != nil else { return }
            _ = self.actions.copy(text, what: what)
        }
    }

    var resolvedItemPath: DiskPath? { resolved?.item.path }
    private var content: ContentPaneController { host.content }
    /// Whether a panel shows what this controller describes: its window's, or the one in a window of its own while
    /// this tab is the one in front.
    private var panelOpen: Bool { host.panels.propertiesOpen || drivesPopOut }
    private var drivesPopOut: Bool {
        let preferences = host.preferences
        return preferences.infoPanelPoppedOut && preferences.infoPanelPopOutShown && InfoPopOut.shared.owner === host
    }
    private var shownPanel: InfoPanelView { drivesPopOut ? InfoPopOut.shared.panel : panel }
    /// The home folder, inside which folders are measured by themselves (tests put their own).
    var homePath = DiskPath.home
    private var folderPath: DiskPath? { host.shownFolderPath }

    // MARK: The target

    /// Where the views point: the Get Info target, else the lead the Viewer view shows (Compare's candidate, the lead
    /// among several shown), else the selection's lead, else the folder on screen.
    var targetPath: DiskPath? {
        if let targetOverride { return targetOverride }
        if let viewerLeadShown { return viewerLeadShown }
        if let lead = content.selection.leadPath { return lead }
        return folderPath
    }

    /// Compare's candidate or the lead among several shown in the active pane's Viewer view: the panel describes it, as
    /// for one item shown, not the items selected.
    private var viewerLeadShown: DiskPath? {
        guard let viewer = host.activePane.viewer else { return nil }
        return viewer.severalLead ?? viewer.comparePath ?? viewer.compareWhenShown
    }
    /// `viewerLeadShown` as the panel was last brought up to date.
    private var describedViewerLead: DiskPath?

    /// A viewer's state changed: the panel follows Compare's candidate and the lead among several shown when another
    /// leads, or Compare or several shown began or ended; the rest of a viewer's changes leave it as it is.
    func viewerMayHaveChanged() {
        guard viewerLeadShown != describedViewerLead else { return }
        update()
    }

    /// "Get Info": the panel opens and describes `path`.
    func showInfo(for path: DiskPath) {
        targetOverride = path
        if host.preferences.infoPanelPoppedOut {
            host.showInfoPopOut(focus: false)
        } else if !panelOpen {
            host.updatePanels { $0.propertiesOpen = true }
        }
        scheduleFetch(path, immediately: true)
        update()
    }

    /// The views follow the selection again.
    func letShowInfosItemGo() {
        guard targetOverride != nil else { return }
        targetOverride = nil
        update()
    }

    private func infoEntry(_ entry: DirectoryEntry) -> InfoEntry {
        InfoEntry(
            path: entry.path, name: entry.name, fileExtension: entry.fileExtension,
            kind: BrowseyFoundation.EntryKind(rawValue: entry.kind.rawValue) ?? .other, isHidden: entry.isHidden,
            isSymlink: entry.isSymlink)
    }

    /// What the folder's read gave of an item, before its own details are read.
    private func listedMetadata(_ entry: DirectoryEntry) -> InfoMetadata {
        let isFile = entry.kind == .file || entry.kind == .symlinkFile
        return InfoMetadata(
            kindLabel: InfoPreview.fallbackKindLabel(
                kind: BrowseyFoundation.EntryKind(rawValue: entry.kind.rawValue) ?? .other,
                fileExtension: entry.fileExtension),
            createdAt: entry.listedCreatedAt, modifiedAt: entry.listedModifiedAt,
            sizeBytes: isFile ? entry.sizeBytes : nil,
            sizeStatus: isFile && entry.sizeBytes != nil ? .ready : .deferred,
            permissionMode: entry.permissionMode)
    }

    private func infoMetadata(_ metadata: EntryMetadata?) -> InfoMetadata? {
        metadata.map {
            InfoMetadata(
                kindLabel: $0.kindLabel, createdAt: $0.createdAt, modifiedAt: $0.modifiedAt, sizeBytes: $0.sizeBytes,
                sizeStatus: BrowseyFoundation.SizeStatus(rawValue: $0.sizeStatus.rawValue) ?? .deferred,
                permissionMode: $0.permissionMode)
        }
    }

    /// The item the views show for the target.
    var resolved: InfoPreview.Resolved? {
        guard let path = targetPath else { return nil }
        // A folder is never inside its own ordinary listing (though an ancestor search can return it as a result).
        let listed =
            content.searchDisplay == nil && path == content.folderPath
            ? nil : content.listedEntry(at: path)
        let found = listed.map { [infoEntry($0)] } ?? []
        // What the list knows of it already (its size, dates and mode, from the folder's read) shows at once, so the
        // panel comes up whole and its values fill in where they are as the rest is read.
        let known = infoMetadata(content.metadata(for: path)) ?? listed.map(listedMetadata)
        let metadata = known.map { [path: $0] } ?? [:]
        return InfoPreview.resolve(
            path: path, currentPath: folderPath, entries: found, metadataByPath: metadata, properties: properties,
            homePath: homePath, startupDiskName: startupDiskName)
    }

    private var startupDiskName: String { host.services.startupDisk.name }

    /// Whether the item is being asked for, or about to be: a test seam.
    var isAskingForItem: Bool { propertiesRead.isWaiting || loading }

    /// The startup disk was renamed: the item is asked for again, so `/` comes back with its new name.
    func namesChanged() {
        if let path = targetPath { scheduleFetch(path, immediately: true) }
        update()
    }

    // MARK: Properties

    /// This window changed the items' permissions: what the panel shows of them is read again now.
    func itemsChanged() {
        detailsStale = true
        detailsWait = false
        if let path = targetPath { scheduleFetch(path, immediately: true) }
        update()
    }

    private func folderChanged() {
        // The folder reloaded or another one opened: what is shown stays, and is asked for again.
        volumeRequested = nil
        tagsStale = true
        detailsStale = true
        detailsWait = true
        if let path = targetPath { scheduleFetch(path, immediately: false) }
        update()
    }

    private func scheduleFetch(_ path: DiskPath, immediately: Bool) {
        guard panelOpen, folderPath != nil else {
            propertiesRead.stop()
            propertiesLoad.stop()
            return
        }
        guard liveHost != nil else { return }
        let request = propertiesLoad.ask(path)
        let service = host.services.directoryService
        let disk = startupDiskName
        propertiesRead.askAsync(
            path, after: immediately ? 0 : InfoMetrics.fetchDelay,
            read: { _ in await service.itemProperties(path: path, startupDiskName: disk) },
            answered: { [weak self] item in
                guard let self else { return }
                let mapped = InfoItem(
                    path: item.path, name: item.name, fileExtension: item.fileExtension,
                    kind: BrowseyFoundation.EntryKind(rawValue: item.kind.rawValue) ?? .other,
                    kindLabel: item.kindLabel,
                    isHidden: item.isHidden, isSymlink: item.isSymlink, createdAt: item.createdAt,
                    modifiedAt: item.modifiedAt, sizeBytes: item.sizeBytes,
                    sizeStatus: BrowseyFoundation.SizeStatus(rawValue: item.sizeStatus.rawValue) ?? .deferred,
                    permissionMode: item.permissionMode, addedAt: item.addedAt, lastOpenedAt: item.lastOpenedAt,
                    original: item.isLink ? item.originalPath.map { .found($0) } ?? .missing : nil)
                guard self.propertiesLoad.answered(path, mapped, request: request) else { return }
                self.updateNextFrame()
            })
    }

    // MARK: Details

    /// The details of the one item described, read again once its folder changed; those read show until then.
    private func detailsState(_ path: DiskPath) -> InfoDetailsState {
        if details?.path != path || detailsStale, detailsRead.asked != path { requestDetails(path) }
        guard let read = details, read.path == path else { return .pending }
        return .read(read.value)
    }

    private func requestDetails(_ path: DiskPath) {
        // The mark stays until the answer is in: a read that never runs (the panel hidden while it waits) leaves the
        // details to be read again when it shows.
        let asked = detailsChanges
        let reader = detailsReader
        let sidecars = content.listedSidecars(of: path)
        // Another item's at once, as the panel waits for them, and the same item's after this window changed it, so
        // its rows change together; the same item's again because its folder changed, after the wait a folder read
        // again has.
        let waits = detailsWait && details?.path == path
        detailsWait = false
        detailsRead.ask(
            path, after: waits ? InfoMetrics.fetchDelay : 0, read: { reader(path, sidecars, $0) },
            answered: { [weak self] value in
                guard let self else { return }
                if let value { self.details = (path, value) }
                if self.detailsChanges == asked { self.detailsStale = false }
                self.updateNextFrame()
            })
    }

    /// An app's signing: read after the same wait, cancelled when the panel moves on.
    private func signingState(_ item: InfoItem) -> InfoSigningState {
        guard item.kind == .bundle, item.fileExtension.lowercased() == "app" else { return .none }
        let path = item.path
        if signing?.path != path, signingRead.asked != path {
            let reader = signingReader
            signingRead.ask(
                path, qos: .utility, read: { _ in reader(path) },
                answered: { [weak self] value in
                    guard let self else { return }
                    self.signing = (path, value)
                    self.updateNextFrame()
                })
        }
        guard let read = signing, read.path == path else { return .pending }
        return .read(read.value)
    }

    // MARK: Tags

    /// The Tags row of `paths`: read when they are other items than those last read, or changed since; what was read
    /// shows until then. None for more items than the right-click menu's colors read.
    private func tagsState(_ paths: [DiskPath], editable: Bool) -> InfoTagsState {
        guard !paths.isEmpty, paths.count <= TagColorsMenuRow.stateLimit else {
            tagPaths = []
            return .hidden
        }
        tagPaths = editable ? paths : []
        let key = paths
        if tagsRead?.key != key || tagsStale { requestTags(paths, key: key) }
        guard let read = tagsRead, read.key == key else { return .pending }
        let tags = read.value.tags.map {
            InfoTag(name: $0.name, colorNumber: $0.color?.rawValue, count: read.value.count(of: $0))
        }
        return .read(InfoTags(tags: tags, itemCount: paths.count, editable: editable))
    }

    /// Asks after the wait the item's properties have, in place of what was waiting: a selection that grows item by
    /// item reads only where it stops, not every selection on the way.
    private func requestTags(_ paths: [DiskPath], key: [DiskPath]) {
        guard tagsLoad.asked != key else { return }
        tagsStale = false
        let reader = tagsReader
        // One item's tags at once; several wait, so a selection grown item by item reads only where it stops.
        tagsLoad.ask(
            key, after: paths.count > 1 ? InfoMetrics.fetchDelay : 0, read: { _ in reader(paths) },
            answered: { [weak self] read in
                guard let self else { return }
                self.tagsRead = (key, read)
                self.updateNextFrame()
            })
    }

    /// This window changed tags: those shown are read again.
    private func tagsChanged() {
        tagsStale = true
        tagsLoad.stop()
        queueUpdate()
    }

    // MARK: Volume

    /// A seam of the tests.
    static var volumeSizes: @Sendable (DiskPath) -> VolumeInfo.Sizes = { VolumeInfo.sizes(atPath: $0) }

    private func requestVolume(_ path: DiskPath) {
        guard volumeRequested != path else { return }
        volumeRequested = path
        let read = Self.volumeSizes
        volumeRead.ask(
            path, after: 0, read: { _ in read(path) },
            answered: { [weak self] sizes in
                guard let self, self.volumeRequested == path else { return }
                self.volume = (path, InfoVolume(totalBytes: sizes.totalBytes, availableBytes: sizes.availableBytes))
                self.updateNextFrame()
            })
    }

    // MARK: Open With

    /// The extension a file's Open With answer is kept by; nil for one whose answer is its own (no extension, an
    /// alias, which opens with its original's apps).
    private static func lookupType(_ item: InfoItem) -> String? {
        guard item.kind == .file, !item.fileExtension.isEmpty else { return nil }
        return item.fileExtension.lowercased()
    }

    private func requestLookup(_ path: DiskPath, type: String? = nil) {
        guard let host = liveHost, let generation = lookup.request(path) else { return }
        // The kind's last answer shows at once; macOS is asked all the same, and its answer takes its place.
        if let type, let known = lookupByType[type] { _ = lookup.answered(generation, known) }
        lookupPatience?.cancel()
        let pinned = host.preferences.openWithApplications
        lookupPatience = timers.schedule(after: InfoMetrics.openWithPatience) { [weak self] in
            guard let self, self.lookup.patienceRanOut(generation) else { return }
            self.updateNextFrame()
        }
        lookupRead.askAsync(
            path, after: 0,
            read: { _ in
                await SystemActions.openWithApplications(paths: [path], pinnedAppPaths: pinned.map(\.appPath))
            },
            answered: { [weak self] answer in
                guard let self else { return }
                if let type, let answer {
                    if self.lookupByType.count >= 64 { self.lookupByType.removeAll() }
                    self.lookupByType[type] = answer
                }
                guard self.lookup.answered(generation, answer) else { return }
                self.updateNextFrame()
            })
    }

    /// Always Open With changed what a kind opens in: every answer is forgotten and asked again.
    func forgetLookups() {
        OpenWithCatalog.shared.forget()
        lookupByType = [:]
        if let path = lookup.forget() { requestLookup(path) }
    }

    var openWithLookup: OpenWithLookup? { lookup.path.flatMap(lookup.answer(for:)) }

    // MARK: Showing

    private func queueUpdate() {
        guard !refreshQueued else { return }
        refreshQueued = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshQueued = false
                self?.update()
            }
        }
    }

    /// Describes the target again (cheap: nothing is read from disk here).
    func update() {
        guard liveHost != nil else { return }
        describedViewerLead = viewerLeadShown
        let popOut = InfoPopOut.shared
        popOut.sync(host.preferences, host: host)
        // The panel is in a window of its own: a window's own column shows none; asked open (a window view, the
        // toolbar's state of before), it is the other window that is shown.
        if host.preferences.infoPanelPoppedOut, host.panels.propertiesOpen {
            DispatchQueue.main.async { [weak host] in
                guard let host else { return }
                host.updatePanels { $0.propertiesOpen = false }
                if !host.preferences.infoPanelPopOutShown { host.showInfoPopOut(focus: false) }
            }
        }
        if drivesPopOut, popOut.wiredBy !== self {
            popOut.wiredBy = self
            wirePanel(popOut.panel)
            // The window shows another tab's item: this tab's is another item, which waits for its answers as one
            // does, instead of showing at once with dashes.
            if paintedKey == nil { paintedKey = .anotherTab }
        }
        // The folders measured by itself first: a size waiting for that measurement reads as its last one
        // (`WindowFolderSizes.measureByItself`), for the selection's sum as for the item's size. With Always, also
        // with the panel closed.
        updateAutoSize(host.preferences)
        // A tab not yet shown (restored at launch, or merged in, waiting unread) asks the disk nothing either: coming
        // to the front reads its folder and updates the panel.
        guard panelOpen, host.loaded else {
            // It doesn't show: nothing is described or asked for. Opening it updates it (`.panels`).
            propertiesRead.stop()
            tagsLoad.stop()
            detailsRead.stop()
            signingRead.stop()
            volumeRead.stop()
            propertiesLoad.stop()
            volumeRequested = nil
            paintedKey = nil
            holdDeadline?.cancel()
            holdDeadline = nil
            holdPassed = false
            return
        }
        let preferences = host.preferences
        let shortcuts = shortcutDisplay(preferences)
        shownPanel.closeTooltip = Tooltips.format("Hide Info Panel", shortcutLabel: shortcuts.label(.toggleInfoPanel))
        let selection = selectionDetails()
        // Another item: asked at once, as what it takes is under a millisecond and the panel waits for it
        // (`holdGrace`); a folder read again waits instead (`folderChanged`).
        if let path = targetPath, propertiesLoad.needsAsking(path) {
            scheduleFetch(path, immediately: true)
        }
        // What Tags…, Edit… and All Metadata… act on is what the panel shows: while it keeps the item before, they
        // keep it too.
        let shownTagPaths = tagPaths
        let shownPermissionPaths = permissionPaths
        let shownMetadataPath = metadataPath
        let panelNext = panelDisplay(preferences, shortcuts, selection)
        guard paints(displayKey(selection), ready: answersReady(selection)) else {
            tagPaths = shownTagPaths
            permissionPaths = shownPermissionPaths
            metadataPath = shownMetadataPath
            return
        }
        shownPanel.show(panelNext)
    }

    // MARK: Painting once

    /// What the panel describes: the item, the items, or nothing.
    private func displayKey(_ selection: SelectionDetails?) -> DisplayKey {
        guard let selection else { return .item(targetPath) }
        let entries = selection.entries
        // More items than have a Tags row have nothing to wait for: how many they are and where they start and end
        // says enough, where every path kept would cost more than the rest of an update.
        if entries.count > TagColorsMenuRow.stateLimit, let first = entries.first, let last = entries.last {
            return .manyItems(count: entries.count, first: first.path, last: last.path)
        }
        return .items(entries.map(\.path))
    }

    /// Whether the answers that are quick to come are in for what is described: the item's properties, its details,
    /// its apps and its tags; for several items, their tags. What takes longer (an app's signing, a folder's size)
    /// fills in where it is afterwards.
    private func answersReady(_ selection: SelectionDetails?) -> Bool {
        if let selection {
            guard selection.entries.count <= TagColorsMenuRow.stateLimit else { return true }
            let key = selection.entries.map { $0.path }
            return tagsRead?.key == key && !tagsStale
        }
        guard let path = targetPath else { return true }
        guard let resolved, resolved.item.path == path, !resolved.pending else { return false }
        if details?.path != path { return false }
        let item = resolved.item
        let isFile = item.kind == .file || item.kind == .symlinkFile
        if lookup.opensWith(for: path, isFile: isFile, canAlways: OpenWithMenu.canAlwaysOpenWith) == .pending {
            return false
        }
        if VolumePaths.isVolumeRootPath(path), volume?.path != path { return false }
        return tagsRead?.key == [path]
    }

    /// Whether to paint now: the same item again (its values change in place), the first item since the panel
    /// opened, or another item whose quick answers are in. Otherwise what is shown stays while they come, up to
    /// `holdGrace`; past it the other item shows with dashes, and its answers fill in where they are.
    private func paints(_ key: DisplayKey, ready: Bool) -> Bool {
        if key == paintedKey || paintedKey == nil || ready || holdPassed {
            paintedKey = key
            holdDeadline?.cancel()
            holdDeadline = nil
            holdPassed = false
            return true
        }
        guard holdDeadline == nil else { return false }
        holdDeadline = timers.schedule(after: holdGrace) { [weak self] in
            guard let self, self.holdDeadline != nil else { return }
            self.holdDeadline = nil
            self.holdPassed = true
            self.update()
        }
        return false
    }

    /// An answer came: what came within the same frame is shown in one change.
    private func updateNextFrame() {
        guard !frameQueued else { return }
        frameTimer = timers.schedule(after: InfoMetrics.frameInterval) { [weak self] in
            self?.frameTimer = nil
            self?.update()
        }
    }

    private func shortcutDisplay(_ preferences: AppPreferences) -> ShortcutDisplay {
        ShortcutDisplay(
            shortcuts: ShortcutCommands.resolve(preferences.shortcutOverrides),
            returnKeyAction: preferences.returnKeyAction)
    }

    /// Several selected items: their entries (those shown), the sum of their sizes and the folder size controls.
    private struct SelectionDetails {
        var entries: [DirectoryEntry]
        var size: SelectionSize
        /// Their kinds, dates and modes, summed up once for the panel.
        var facts: InfoSelectionFacts
    }

    private var shownSelectedEntries: [DirectoryEntry] {
        content.selectedEntries.filter { content.position(of: $0.path) != nil }
    }

    /// What the panel sums up of several items selected, as it would show them: a test seam.
    var selectionFactsShown: InfoSelectionFacts? { selectionDetails()?.facts }

    /// The total size the panel shows of several items selected: a test seam.
    var selectionSizeShown: SelectionSize? { selectionDetails()?.size }

    private func requestFileDetails(_ entries: [DirectoryEntry]) {
        content.requestMetadata(for: entries.filter { !$0.isFolderSizeEligible })
    }

    private func selectionDetails() -> SelectionDetails? {
        guard viewerLeadShown == nil, content.selection.paths.count > 1 else { return nil }
        let entries = shownSelectedEntries
        guard entries.count > 1 else { return nil }
        requestFileDetails(entries)
        let items = entries.map { SelectionItem(path: $0.path, isFolderSizeEligible: $0.isFolderSizeEligible) }
        // Each file's size as it is now, as the status bar's: what was read since it changed, else the listing's.
        let size = SelectionSizing.summarize(
            items,
            fileSizeAt: { [content] index, item in
                content.detailsNow(at: item.path).value(
                    { $0.sizeStatus == .ready ? $0.sizeBytes : nil }, listed: entries[index].sizeBytes)
            },
            folderSize: { [folderSizes = host.folderSizes] in folderSizes.entryNow($0) })
        return SelectionDetails(entries: entries, size: size, facts: selectionFacts(entries))
    }

    /// The last measurement of the folder shown: what its size says while it is measured again.
    private var lastMeasured = FolderMeasurementKept()

    private func panelDisplay(
        _ preferences: AppPreferences, _ shortcuts: ShortcutDisplay, _ selection: SelectionDetails?
    )
        -> InfoPanelDisplay
    {
        permissionPaths = []
        metadataPath = nil
        if let selection {
            lastMeasured.forget()
            permissionPaths = selection.entries.map(\.path)
            let files = selection.entries.filter { $0.kind != .directory }.count
            let summary = InfoSelection(
                count: selection.entries.count, folderCount: selection.entries.count - files, fileCount: files,
                totalBytes: selection.size.totalBytes, parentPath: Self.sharedParent(selection.entries))
            let hasFolders = selection.size.folderSizeEntry != nil
            return InfoPanelDisplay(
                body: .selection(
                    .init(
                        paths: selection.entries.map(\.path), summary: summary,
                        sections: InfoPanelModel.selectionContent(
                            summary, facts: selection.facts, hasFolderSize: hasFolders,
                            folderSize: selection.size.folderSizeEntry, homePath: homePath,
                            startupDiskName: startupDiskName,
                            tags: selectionTags(selection.entries)),
                        folderSize: selection.size.folderSizeEntry)), wantsSpinner: false)
        }
        guard let resolved else {
            lastMeasured.forget()
            let wants = loading
            return InfoPanelDisplay(body: loading ? .blank : .empty, wantsSpinner: wants)
        }
        let item = resolved.item
        permissionPaths = [item.path]
        let isVolume = VolumePaths.isVolumeRootPath(item.path)
        if isVolume { requestVolume(item.path) }
        requestLookup(item.path, type: Self.lookupType(item))
        let isFile = item.kind == .file || item.kind == .symlinkFile
        let opens = lookup.opensWith(for: item.path, isFile: isFile, canAlways: OpenWithMenu.canAlwaysOpenWith)
        let folderPath = item.kind.isFolderSizeEligible ? item.path : nil
        let folderSize = folderPath.map { host.folderSizes.entryNow($0) }
        let measuredBefore = lastMeasured.measuredBefore(folderSize, of: folderPath)
        // A disk's root and what is in the Trash show their tags; they aren't changed from here.
        let tags = tagsState(
            [item.path],
            editable: !isVolume && !Paths.isInsideTrash(item.path, homePath: homePath)
                && item.path != FavoriteLabel.trashPath(homePath: homePath))
        let content = InfoPanelModel.itemContent(
            item: item, pending: resolved.pending, volume: volume?.path == item.path ? volume?.value : nil,
            isVolumeRoot: isVolume, hasFolderSize: folderSize != nil, folderSize: folderSize,
            measuredBefore: measuredBefore, opensWith: opens,
            dates: .shared, homePath: homePath, startupDiskName: startupDiskName, tags: tags,
            details: detailsState(item.path), signing: signingState(item))
        if content.section(.image)?.allMetadata == true { metadataPath = item.path }
        let app =
            isFile
            ? lookup.answer(for: item.path)?.defaultApp.map {
                InfoOpenApp(path: $0.path, name: $0.name)
            }
            : nil
        return InfoPanelDisplay(
            body: .item(
                .init(
                    item: item, content: content, folderSize: folderSize, folderSizeBefore: measuredBefore,
                    openApp: app)),
            wantsSpinner: resolved.pending || (loading && properties == nil))
    }

    /// The folder every one of `entries` is in; nil when they are in several (search results). Each is checked against
    /// the first one's folder by its own name, which costs a comparison where taking each path apart cost far more
    /// for a whole folder selected.
    static func sharedParent(_ entries: [DirectoryEntry]) -> DiskPath? {
        guard let first = entries.first else { return nil }
        let parent = first.path.parent
        let prefix = Array(parent.string.utf8) + (parent.isRoot ? [] : [UInt8(ascii: "/")])
        // By bytes, as the rows are: a row in a folder spelled otherwise is in another folder.
        let shared = entries.allSatisfy {
            let path = $0.path.string.utf8
            return path.count == prefix.count + $0.name.utf8.count && path.starts(with: prefix)
                && path.dropFirst(prefix.count).elementsEqual($0.name.utf8)
        }
        return shared ? parent : nil
    }

    /// The Tags row of several items: none for more than are read, which aren't looked at one by one either.
    private func selectionTags(_ entries: [DirectoryEntry]) -> InfoTagsState {
        guard entries.count <= TagColorsMenuRow.stateLimit else { return tagsState([], editable: false) }
        return tagsState(
            entries.map(\.path),
            editable: !entries.contains { Paths.isInsideTrash($0.path, homePath: homePath) })
    }

    /// What the panel sums up of several items, from the listing: their kinds, dates and modes.
    private func selectionFacts(_ entries: [DirectoryEntry]) -> InfoSelectionFacts {
        var facts = InfoSelectionFacts()
        // As they are now: an item changed since its details were read (a folder another app wrote into) has the
        // listing's, read with the change, as no row on screen reads it again here.
        for entry in entries {
            let now = content.detailsNow(at: entry.path)
            facts.kindLabels.append(
                now.value(\.kindLabel, listed: entry.kindLabel)
                    ?? InfoPreview.fallbackKindLabel(
                        kind: BrowseyFoundation.EntryKind(rawValue: entry.kind.rawValue) ?? .other,
                        fileExtension: entry.fileExtension))
            if let date = now.value(\.createdAt, listed: entry.listedCreatedAt) { facts.created.append(date) }
            if let date = now.value(\.modifiedAt, listed: entry.listedModifiedAt) { facts.modified.append(date) }
            facts.modes.append(now.value(\.permissionMode, listed: entry.permissionMode))
        }
        return facts
    }

    // MARK: Folder sizes

    /// The folder paths the panel's size controls work on now: the selected folders, or the one folder it describes.
    private var sizeTargets: [DiskPath] {
        if let selection = selectionDetails() { return selection.size.folderPaths }
        guard let item = resolved?.item, item.kind.isFolderSizeEligible else { return [] }
        return [item.path]
    }

    private func calculate(forced: Bool) {
        guard !isHolding, liveHost?.refusesUnreadableNames(sizeTargets) != true else { return }
        host.folderSizes.ask(forced ? .recalculate : .calculate, of: sizeTargets)
        update()
    }

    private func cancelCalculating() {
        guard !isHolding else { return }
        host.folderSizes.ask(.stop, of: sizeTargets)
        update()
    }

    /// The Calculate Size command: what `calculateSizePaths` names, measured again, one folder or several. Unlike
    /// the menus' item it never opens the panel.
    func calculateSizeCommand() {
        host.folderSizes.ask(.recalculate, of: host.calculateSizePaths)
        update()
    }

    /// The folders the window measures by itself (Settings → General ▸ Calculate folder sizes automatically): those
    /// the panel describes while it is open, and with Always the same with it closed, but for Get Info's item, which
    /// the closed panel no longer shows, and the folder of search results or of a Trash listing other disks, whose
    /// size the status bar doesn't show either. Decided before anything is looked up, as it runs at every update.
    private func updateAutoSize(_ preferences: AppPreferences) {
        let mode = preferences.autoFolderSizeMode
        let open = panelOpen
        // A tab behind another tab, in a minimized window, or not yet shown (restored or merged in, waiting unread)
        // measures nothing by itself: what it asked for goes, and it asks again when it is shown.
        let window = host.window
        let hidden = !host.loaded || window?.isBehindAnotherTab == true || window?.isMiniaturized == true
        guard !hidden, mode == .always || (mode == .infoPanel && open) else { return auto.setPath(nil) }
        var selected: (path: DiskPath, kind: BrowseyFoundation.EntryKind)?
        if let entry = content.selectedEntries.first, content.selection.paths.count == 1 {
            selected = (entry.path, BrowseyFoundation.EntryKind(rawValue: entry.kind.rawValue) ?? .other)
        }
        // With nothing selected it describes the folder on screen, however it was opened: its kind is the one the
        // panel has for it once its properties are in (a bundle opened as a folder), else a folder's. With the panel
        // closed, as the status bar shows it: none over search results or a Trash listing other disks.
        var folder: (path: DiskPath, kind: BrowseyFoundation.EntryKind)?
        if content.selection.paths.isEmpty, let folderPath {
            if open {
                let item = resolved?.item
                folder = (folderPath, item?.path == folderPath ? item?.kind ?? .directory : .directory)
            } else if content.searchDisplay == nil, content.statusFolderPath != nil {
                folder = (folderPath, .directory)
            }
        }
        let shown = open && targetOverride != nil ? resolved?.item : nil
        // Several selected: the folders among those shown, from the top of the list down.
        var several: [(path: DiskPath, kind: BrowseyFoundation.EntryKind)] = []
        if viewerLeadShown == nil, content.selection.paths.count > 1 {
            let placed = content.selectedEntries.filter(\.isFolderSizeEligible).compactMap { entry in
                content.position(of: entry.path).map { (entry, $0) }
            }
            several = placed.sorted { $0.1 < $1.1 }.map {
                ($0.0.path, BrowseyFoundation.EntryKind(rawValue: $0.0.kind.rawValue) ?? .other)
            }
        }
        // A folder whose name can't be read is never measured: its path reaches no folder, or another one.
        let unreadable = content.unreadableNamePaths
        auto.setPaths(
            AutoFolderSize.paths(
                measures: true,
                selectedPaths: content.selection.paths, selected: selected, selection: several,
                shownFolder: folder,
                showInfoPath: open ? targetOverride : nil, infoItem: shown.map { ($0.path, $0.kind) },
                homePath: homePath
            ).filter { !unreadable.contains($0) })
    }

    // MARK: Open With

    /// The menu: under its button, 4 pt below, its right edge on the button's.
    private func showMenu(_ menu: AppMenu, anchor: NSView, window: NSWindow, onClose: @escaping () -> Void) {
        guard let host = AppMenuPresenter.overlayHost(of: window) else { return }
        let rect = anchor.convert(anchor.bounds, to: host)
        let top = (host.isFlipped ? rect.maxY : host.bounds.height - rect.minY) + 4
        AppMenuPresenter.shared.show(
            menu, in: window, at: NSPoint(x: rect.maxX - menu.size.width, y: top), owner: anchor, onClose: onClose)
    }

    /// A row of the Open With menus: an app with its own icon, else plain text from the same edge.
    static func openWithRow(_ action: OpenWithAction) -> AppMenuItem {
        var row = AppMenuItem(title: action.label)
        if case .application(_, _, let appPath, _, _) = action { row.appPath = appPath }
        return row
    }

    /// What says the menu's apps are for Always Open With, while Option is held.
    static var alwaysOpenWithHeading: AppMenuItem { .heading("Always Open With") }

    private func presentOpenWith(from anchor: NSView, changeDefault: Bool) {
        guard !isHolding, let item = resolved?.item, let window = anchor.window,
            liveHost?.refusesUnreadableNames([item.path]) != true
        else { return }
        let pinned = host.preferences.openWithApplications
        let lookupValue = lookup.answer(for: item.path)
        let isFile = item.kind == .file || item.kind == .symlinkFile
        let always = isFile && OpenWithMenu.canAlwaysOpenWith(lookupValue)
        let kind = always ? lookupValue?.kinds.first : nil
        let defaultApp = lookupValue?.defaultApp
        func build(optionHeld: Bool) -> [AppMenuItem] {
            let useAlways = changeDefault || (optionHeld && always)
            let list = OpenWithMenu.menuItems(lookup: lookupValue, pinned: pinned, always: useAlways)
            var items: [AppMenuItem] = []
            if useAlways && !changeDefault {
                items.append(Self.alwaysOpenWithHeading)
            }
            for entry in list {
                switch entry {
                case .separator: items.append(.separator)
                case .action(let action):
                    var menuItem = Self.openWithRow(action)
                    menuItem.action = { [weak self] in
                        if changeDefault {
                            if case .application(_, _, let appPath, _, _) = action, appPath == defaultApp?.path {
                                return
                            }
                            self?.actions.changeDefaultApp(action, kind: kind)
                        } else {
                            self?.actions.runOpenWith(action, paths: [item.path], kind: kind)
                        }
                    }
                    items.append(menuItem)
                }
            }
            return items
        }
        // The panel marked open is the one cleared, even when the menu closes after the tab has gone or the popped-out
        // panel has gone to another tab: the window isn't asked again.
        let marked = shownPanel
        let setOpen: (Bool) -> Void = { [weak marked] open in
            if changeDefault {
                marked?.setOpensWithMenuOpen(open)
            } else {
                marked?.setOpenMenuOpen(open)
            }
        }
        let held = optionHeld()
        let menu = AppMenu(
            items: build(optionHeld: held), identifier: "contextMenu.submenu",
            rowIdentifier: "infoPanel.openWithMenu.item", minWidth: 200)
        // Option swaps the menu to Always Open With while it is open.
        if !changeDefault, always { menu.watchOption(held: held, items: build(optionHeld:)) }
        showMenu(menu, anchor: anchor, window: window) { setOpen(false) }
        setOpen(true)
    }
}
