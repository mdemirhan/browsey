// The order and bars of a folder sorted by size, the states, the selection colors and the cells
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyAppKit
@testable import BrowseyFileSystem

struct ContentModelTests {
    // The listing's types have no public initializers: they are made as they come, from JSON.
    static func entry(_ name: String, kind: BrowseyFileSystem.EntryKind = .file, size: Int64? = nil) -> DirectoryEntry {
        var json: [String: Any] = [
            "path": "/f/\(name)", "name": name, "fileExtension": (name as NSString).pathExtension,
            "kind": kind.rawValue, "isHidden": false, "isSymlink": false,
        ]
        if let size { json["sizeBytes"] = size }
        // A literal that fails to decode is a mistake in this file.
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        return (try? JSONDecoder().decode(DirectoryEntry.self, from: data))!
    }

    @Test func bundlesAreEligibleForFolderSizesWithoutBeingFolders() {
        let bundle = Self.entry("App.app", kind: .bundle)
        #expect(bundle.isFolderSizeEligible)
        #expect(!bundle.isDirectoryLike)
        #expect(Self.entry("dir", kind: .directory).isFolderSizeEligible)
        // A link to a folder is not measured.
        #expect(!Self.entry("link", kind: .symlinkDirectory).isFolderSizeEligible)
        #expect(Self.entry("link", kind: .symlinkDirectory).isDirectoryLike)
    }

    // The listing tells a package from a plain folder, and a missing folder fails.
    @Test func theListingTellsAPackageFromAPlainFolder() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("content-model-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("Tool.app"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("plain"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = try await DirectoryService().snapshot(path: DiskPath(root.path))
        let tool = try #require(snapshot.entries.first { $0.name == "Tool.app" })
        let plain = try #require(snapshot.entries.first { $0.name == "plain" })
        #expect(tool.kind == .bundle && !tool.isDirectoryLike)
        #expect(plain.kind == .directory && plain.isDirectoryLike)
        await #expect(throws: (any Error).self) {
            try await DirectoryService().snapshot(path: DiskPath(root.appendingPathComponent("missing.app").path))
        }
    }

    // While sorted by size, folders order by their calculated size, and
    // the bars scale to the largest size of all the entries.
    @Test func aSizeSortIsFinishedWithTheFolderSizes() {
        let listed = [
            Self.entry("big.bin", size: 900), Self.entry("dir", kind: .directory),
            Self.entry("small.txt", size: 10), Self.entry("huge", kind: .directory),
        ]
        let contents = FolderContents(path: "/f", listed: listed)
        let folderSizes: [String: Int64] = ["/f/huge": 5000]
        let shown = contents.shown(sortBy: .size, direction: .desc, foldersFirst: true) { folderSizes[$0.string] }
        // Folders first: the calculated one, then the unknown; then the files by size.
        #expect(shown.map(\.name) == ["huge", "dir", "big.bin", "small.txt"])
        #expect(contents.largestSize { folderSizes[$0.string] } == 5000)
        #expect(contents.largestSize { _ in nil } == 900)
        #expect(FolderContents(path: "/f", listed: [Self.entry("d", kind: .directory)]).largestSize { _ in nil } == nil)
    }

    // Other orders are kept as the listing made them; the filter narrows by name.
    @Test func otherOrdersAndTheFilter() {
        let listed = [Self.entry("b.txt"), Self.entry("a.txt"), Self.entry("Notes.md")]
        var contents = FolderContents(path: "/f", listed: listed)
        #expect(
            contents.shown(sortBy: .name, direction: .asc, foldersFirst: true) { _ in nil }.map(\.name) == [
                "b.txt", "a.txt", "Notes.md",
            ])
        contents.filter = "TXT"
        #expect(
            contents.shown(sortBy: .name, direction: .asc, foldersFirst: true) { _ in nil }.map(\.name) == [
                "b.txt", "a.txt",
            ])
    }

    // Only a folder that is gone counts as gone; the Trash needs Full Disk Access.
    @Test func readFailuresAreToldApart() {
        #expect(FolderReadFailure.isGone(ExplorerError.system(code: ENOENT, path: "/x")))
        #expect(FolderReadFailure.isGone(ExplorerError.system(code: ENOTDIR, path: "/x")))
        #expect(FolderReadFailure.isGone(ExplorerError.notADirectory("/x")))
        #expect(!FolderReadFailure.isGone(ExplorerError.system(code: EACCES, path: "/ENOENT")))
        #expect(!FolderReadFailure.isGone(ExplorerError.system(code: EPERM, path: "/x")))
        let refused = FolderReadFailure.readError(ExplorerError.system(code: EPERM, path: "/Users/demo/.Trash"))
        #expect(FolderReadFailure.isTrashRefused(path: "/Users/demo/.Trash", error: refused, homePath: "/Users/demo"))
        #expect(!FolderReadFailure.isTrashRefused(path: "/Users/demo/Other", error: refused, homePath: "/Users/demo"))
        #expect(
            !FolderReadFailure.isTrashRefused(
                path: "/Users/demo/.Trash", error: FolderReadError(message: "No such file", errnum: ENOENT),
                homePath: "/Users/demo"))
        #expect(!FolderReadFailure.isTrashRefused(path: "/Users/demo/.Trash", error: nil, homePath: "/Users/demo"))
        #expect(!FolderReadFailure.isTrashRefused(path: nil, error: refused, homePath: "/Users/demo"))
    }

    // The home folder and the listing are both spelled as the disk spells them: the Trash is known by its bytes, and a
    // home spelled the other way is another folder.
    @Test func theTrashRefusedIsKnownByItsBytes() {
        let refused = FolderReadFailure.readError(ExplorerError.system(code: EPERM, path: "/Users/ren\u{E9}/.Trash"))
        let composed: DiskPath = "/Users/ren\u{E9}"
        let decomposed: DiskPath = "/Users/rene\u{301}"
        #expect(
            FolderReadFailure.isTrashRefused(path: composed.appending(".Trash"), error: refused, homePath: composed))
        #expect(
            FolderReadFailure.isTrashRefused(path: decomposed.appending(".Trash"), error: refused, homePath: decomposed)
        )
        #expect(
            !FolderReadFailure.isTrashRefused(path: decomposed.appending(".Trash"), error: refused, homePath: composed))
    }

    // The selection is the accent in the focused list of the front window, grey otherwise.
    @Test func selectionColorsFollowFocus() {
        let theme = Theme(appearance: .light, accentHex: "#007aff")
        let layout = DesignTokens.details
        func colors(_ selected: Bool, odd: Bool = false, focused: Bool, active: Bool) -> RowColors {
            RowColors.make(
                theme: theme, layout: layout, selected: selected, odd: odd, paneFocused: focused, windowActive: active)
        }
        let focused = colors(true, focused: true, active: true)
        #expect(focused.background == theme.accent.selectionBg)
        #expect(focused.name == theme.accent.onSelection && focused.cell == theme.accent.onSelection)
        #expect(focused.sizeBar == theme.accent.onSelection && focused.sizeBarAlpha == 0.28)
        let unfocused = colors(true, focused: false, active: true)
        #expect(unfocused.background == theme.palette.bgActiveInactive)
        #expect(unfocused.name == theme.palette.textPrimary && unfocused.cell == theme.palette.textSecondary)
        let background = colors(true, focused: true, active: false)
        #expect(background.background == theme.palette.bgActiveInactive)
        #expect(background.cell == theme.palette.textPrimary)
        // Stripes: odd rows only, ink at 3.5%.
        #expect(colors(false, odd: false, focused: true, active: true).background == nil)
        #expect(
            colors(false, odd: true, focused: true, active: true).background
                == theme.palette.neutralInk.withAlpha(0.035))
    }

    // The cells' texts.
    @Test func cellTexts() {
        let folder = Self.entry("dir", kind: .directory)
        let file = Self.entry("a.txt")
        #expect(ListCellText.size(entry: folder, metadata: nil, folderSize: .idle).text == "--")
        #expect(ListCellText.size(entry: folder, metadata: nil, folderSize: .idle).isPlaceholder)
        #expect(
            ListCellText.size(entry: folder, metadata: nil, folderSize: .calculating(jobID: "j")).text == "Calculating…"
        )
        #expect(
            ListCellText.size(entry: folder, metadata: nil, folderSize: .calculating(jobID: "j", waiting: true)).text
                == "Waiting…")
        #expect(ListCellText.size(entry: folder, metadata: nil, folderSize: .error(message: "x")).text == "--")
        #expect(
            ListCellText.size(
                entry: folder, metadata: nil,
                folderSize: FolderSizeEntry.ready(sizeBytes: 1_500_000, diskBytes: 0, fileCount: 0, folderCount: 0)
            ).text == "1.5 MB")
        // A file whose details are still loading shows nothing.
        #expect(ListCellText.size(entry: file, metadata: nil, folderSize: .idle).text == "")
        let metadataJSON: [String: Any] = [
            "path": file.path.string, "kindLabel": "Plain Text", "createdAt": "2026-10-13T14:30:00.000Z",
            "modifiedAt": "2026-10-13T14:37:00.000Z", "sizeBytes": 999, "sizeStatus": "ready",
            "permissionMode": 0o100644,
        ]
        let metadata = try! ISODateForTests.decoder.decode(
            EntryMetadata.self, from: JSONSerialization.data(withJSONObject: metadataJSON))
        #expect(ListCellText.size(entry: file, metadata: metadata, folderSize: .idle).text == "999 B")
        #expect(
            ListCellText.permissions(entry: file, metadata: metadata)
                == ListCellContent(text: "644", tooltip: "rw-r--r--"))
        #expect(ListCellText.permissions(entry: file, metadata: nil).text == "")
        // Until its details are read, a row shows what its folder read gave; the details win once read.
        var listed = file
        listed.sizeBytes = 120
        listed.modifiedMs = 1_760_366_220_000
        listed.permissionMode = 0o600
        #expect(ListCellText.size(entry: listed, metadata: nil, folderSize: .idle).text == "120 B")
        #expect(ListCellText.permissions(entry: listed, metadata: nil).text == "600")
        #expect(ListCellText.modifiedAt(listed, nil) == Date(timeIntervalSince1970: 1_760_366_220))
        #expect(ListCellText.size(entry: listed, metadata: metadata, folderSize: .idle).text == "999 B")
        #expect(ListCellText.permissions(entry: listed, metadata: metadata).text == "644")
        #expect(ListCellText.modifiedAt(listed, metadata) == metadata.modifiedAt)
        let now = ISODateForTests.date("2026-10-13T14:38:00.000Z")
        let date = ListCellText.date(metadata.modifiedAt, now: now)
        #expect(date.text == "Just now" || date.text == "1 min ago")
        #expect(date.tooltip?.isEmpty == false)
        #expect(ListCellText.date(nil, now: now).text == "")
        #expect(ListCellText.readsInMinutes(metadata.modifiedAt, now: now))
    }

    // The Date Added and Date Last Opened columns, from a file on disk to the cell: the folder read gives when the
    // file was put in the folder, macOS's own attribute when it was last opened, and each cell says its date. A row
    // whose details aren't read yet, and a file never opened, show nothing.
    @Test func theDateAddedAndLastOpenedCellsShowAFilesDates() async throws {
        try await withTemporaryDirectory(prefix: "date-columns") { folder in
            let opened = folder.url.appendingPathComponent("opened.txt").path
            let fresh = folder.url.appendingPathComponent("fresh.txt").path
            for path in [opened, fresh] { FileManager.default.createFile(atPath: path, contents: Data("a".utf8)) }
            // What macOS writes when a file is opened: seconds and nanoseconds.
            var stamp = (Int64(1_700_000_000).littleEndian, Int64(250_000_000).littleEndian)
            let written = withUnsafeBytes(of: &stamp) {
                setxattr(opened, "com.apple.lastuseddate#PS", $0.baseAddress, $0.count, 0, 0)
            }
            #expect(written == 0)

            let service = DirectoryService()
            let listing = try await service.snapshot(path: DiskPath(folder.path))
            #expect(listing.entries.map(\.name) == ["fresh.txt", "opened.txt"])
            var listedAdded: [DiskPath: Int64?] = [:]
            for entry in listing.entries { listedAdded.updateValue(entry.addedMs, forKey: entry.path) }
            let items = try await service.metadata(
                directoryPath: DiskPath(folder.path), paths: listing.entries.map(\.path), listedAdded: listedAdded
            ).items
            let entry = try #require(listing.entries.last)
            let metadata = try #require(items.last)
            #expect(metadata.path == entry.path)

            // The temporary folder's disk keeps Date Added: the one the folder read gave, to the millisecond.
            let addedMs = try #require(entry.addedMs)
            let added = try #require(metadata.addedAt)
            #expect(abs(added.timeIntervalSince1970 * 1000 - Double(addedMs)) < 1)
            #expect(abs(added.timeIntervalSinceNow) < 3600)
            let lastOpened = try #require(metadata.lastOpenedAt)
            #expect(abs(lastOpened.timeIntervalSince1970 - 1_700_000_000.25) < 0.001)
            #expect(items.first?.lastOpenedAt == nil)
            #expect(items.first?.addedAt != nil)

            let now = Date()
            func cell(_ column: DetailColumn, _ metadata: EntryMetadata?) -> ListCellContent {
                ListCellText.content(column: column, entry: entry, metadata: metadata, folderSize: .idle, now: now)
            }
            #expect(cell(.added, metadata) == ListCellText.date(added, now: now))
            #expect(!cell(.added, metadata).text.isEmpty)
            #expect(cell(.added, metadata).tooltip?.isEmpty == false)
            #expect(cell(.lastOpened, metadata) == ListCellText.date(lastOpened, now: now))
            #expect(!cell(.lastOpened, metadata).text.isEmpty)
            #expect(cell(.lastOpened, metadata).tooltip?.isEmpty == false)
            // Details not read yet: Date Added is the folder read's; Date Last Opened isn't in it. A file never opened.
            #expect(cell(.added, nil) == ListCellText.date(entry.listedAddedAt, now: now))
            #expect(!cell(.added, nil).text.isEmpty)
            #expect(cell(.lastOpened, nil).text == "")
            #expect(cell(.lastOpened, items.first).text == "")
        }
    }

    // A selection keeps the paths that still exist (an anchor that left falls back to the lead).
    @Test func aSelectionKeepsWhatStillExists() {
        let selection = ContentSelection(paths: ["/a", "/b", "/c"], anchorPath: "/a", leadPath: "/c")
        let kept = selection.sanitized(entryPaths: ["/b", "/c"])
        #expect(kept.paths == ["/b", "/c"])
        #expect(kept.anchorPath == "/c" && kept.leadPath == "/c")
        #expect(
            ContentSelection.of(["/x", "/y"])
                == ContentSelection(paths: ["/x", "/y"], anchorPath: "/x", leadPath: "/y"))
        #expect(selection.sanitized(entryPaths: []).isEmpty)
    }

    // Collection item root views actually receive AppKit's NSCollectionView self-sizing query and return attributes
    // unchanged, avoiding Auto Layout fitting on every visible cell.
    @MainActor
    @Test func collectionItemRootsSkipSelfSizing() {
        let sizes = WindowFolderSizes(backend: FakeJobs(), owner: 1)
        let icons = ContentPaneController(mode: .icons, folderSizes: sizes, loaders: .placeholder)
        icons.view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        icons.show(
            folder: "/f", entries: [Self.entry("a.txt"), Self.entry("b.txt")], selecting: nil, keepingScroll: false)
        icons.view.layoutSubtreeIfNeeded()
        let iconItems =
            (icons.pane as? IconViewController)?.collection.visibleItems().compactMap { $0 as? IconItem } ?? []
        #expect(!iconItems.isEmpty)
        #expect(iconItems.allSatisfy { $0.root.preferredAttributesBypassCount > 0 })

        let compact = ContentPaneController(mode: .list, folderSizes: sizes, loaders: .placeholder)
        compact.view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        compact.show(
            folder: "/f", entries: [Self.entry("a.txt"), Self.entry("b.txt")], selecting: nil, keepingScroll: false)
        compact.view.layoutSubtreeIfNeeded()
        let compactItems =
            (compact.pane as? CompactListViewController)?.collection.visibleItems().compactMap {
                $0 as? CompactListItem
            }
            ?? []
        #expect(!compactItems.isEmpty)
        #expect(compactItems.allSatisfy { $0.root.preferredAttributesBypassCount > 0 })
    }

    // List cells omit eager tooltips during row population and compute exact date/permission tooltips lazily on hover.
    @MainActor
    @Test func listBarResolvesTooltipsLazilyOnHover() {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let modified = Date(timeIntervalSince1970: 1_759_999_000)
        let json: [String: Any] = [
            "path": "/f/note.txt", "name": "note.txt", "fileExtension": "txt",
            "kind": BrowseyFileSystem.EntryKind.file.rawValue, "isHidden": false, "isSymlink": false,
            "modifiedMs": Int64(modified.timeIntervalSince1970 * 1000), "permissionMode": 0o644,
        ]
        let entry = try! JSONDecoder().decode(DirectoryEntry.self, from: JSONSerialization.data(withJSONObject: json))

        let displayModified = ListCellText.content(
            column: .modified, entry: entry, metadata: nil, folderSize: .idle, now: now, includeTooltips: false)
        #expect(displayModified.text == ListCellText.dateText(modified, now: now))
        #expect(displayModified.tooltip == nil)

        let sizes = WindowFolderSizes(backend: FakeJobs(), owner: 1)
        let controller = ContentPaneController(mode: .details, folderSizes: sizes, loaders: .placeholder)
        controller.show(folder: "/f", entries: [entry], selecting: nil, keepingScroll: false)
        let columns = DetailsColumnSet(
            columns: [.name, .modified, .permissions], widths: [.name: 180, .modified: 120, .permissions: 80])
        let bar = DetailsBarView()
        bar.frame = NSRect(x: 0, y: 0, width: 460, height: 28)
        bar.configure(
            entry: entry, key: entry.path, row: 0, selected: false, host: controller,
            columnSet: columns, layout: DesignTokens.details)
        bar.layoutSubtreeIfNeeded()

        #expect(bar.toolTip == nil)
        #expect(bar.toolTip(at: NSPoint(x: 20, y: 14)) == entry.path.string)
        let modifiedLabel = bar.subviews.first { $0.accessibilityIdentifier() == "list.row.cell.modified" }
        #expect(modifiedLabel?.toolTip == nil)
        if let frame = modifiedLabel?.frame {
            #expect(bar.toolTip(at: NSPoint(x: frame.midX, y: frame.midY)) == DateText.shared.exactDateTime(modified))
        }
        let permsLabel = bar.subviews.first { $0.accessibilityIdentifier() == "list.row.cell.permissions" }
        #expect(permsLabel?.toolTip == nil)
        if let frame = permsLabel?.frame {
            #expect(bar.toolTip(at: NSPoint(x: frame.midX, y: frame.midY)) == PermissionText.split(0o644)?.symbolic)
        }

        // Each visible column has its own disjoint tooltip region so sliding horizontally across a row prompts AppKit
        // to re-query the tooltip for every cell.
        let regions = bar.registeredToolTipRects
        #expect(regions.count >= 3)
        for i in regions.indices {
            for j in (i + 1)..<regions.count {
                #expect(
                    regions[i].intersection(regions[j]).isEmpty,
                    "overlapping tooltip rects \(regions[i]) & \(regions[j])")
            }
        }
        let colTagsBefore = bar.registeredColumnToolTipTags
        let nameTagsBefore = bar.registeredNameToolTipTags

        // Recycling onto another untagged row with the same columns keeps all tooltip tags unchanged (no scroll churn).
        let second = Self.entry("other.txt")
        bar.configure(
            entry: second, key: second.path, row: 1, selected: false, host: controller,
            columnSet: columns, layout: DesignTokens.details)
        bar.layoutSubtreeIfNeeded()
        #expect(bar.registeredColumnToolTipTags == colTagsBefore)
        #expect(bar.registeredNameToolTipTags == nameTagsBefore)

        // Recycling onto a tagged row splits the Name tooltip region into name + tag dots without touching column tags.
        var taggedLoaders = ContentLoaders.placeholder
        taggedLoaders.tags = { _ in [entry.path: [FinderTag(name: "Work", color: .blue)]] }
        let taggedController = ContentPaneController(mode: .details, folderSizes: sizes, loaders: taggedLoaders)
        let taggedJSON: [String: Any] = [
            "path": "/f/note.txt", "name": "note.txt", "fileExtension": "txt",
            "kind": BrowseyFileSystem.EntryKind.file.rawValue, "isHidden": false, "isSymlink": false,
            "tagColors": [FinderTagColor.blue.rawValue],
        ]
        let taggedEntry = try! JSONDecoder().decode(
            DirectoryEntry.self, from: JSONSerialization.data(withJSONObject: taggedJSON))
        taggedController.show(folder: "/f", entries: [taggedEntry], selecting: nil, keepingScroll: false)
        bar.configure(
            entry: taggedEntry, key: taggedEntry.path, row: 0, selected: false, host: taggedController,
            columnSet: columns, layout: DesignTokens.details)
        bar.layoutSubtreeIfNeeded()
        #expect(bar.registeredColumnToolTipTags == colTagsBefore)
        #expect(bar.registeredNameToolTipTags != nameTagsBefore)
        #expect(bar.registeredNameToolTipTags.count >= 2)
        let taggedRegions = bar.registeredToolTipRects
        for i in taggedRegions.indices {
            for j in (i + 1)..<taggedRegions.count {
                #expect(taggedRegions[i].intersection(taggedRegions[j]).isEmpty)
            }
        }
    }

    // Active scrolling defers passive sidebar refreshes and selection-size status scans while letting arriving tag and
    // metadata batches repaint visible rows immediately without re-triggering viewport requests.
    @MainActor
    @Test func scrollingDefersSidebarWhilePublishingMetadataAndTagsImmediately() async throws {
        final class SpyPane: NSViewController, FolderPane {
            weak var host: (any ContentPaneHost)?
            var focusView: NSView { view }
            var scrollPosition: (top: Double, left: Double) = (0, 0)
            var dragView: NSView { view }
            var itemsBackground: PictureBackground { .window }
            var repaintBatches: [Set<DiskPath>] = []
            var refreshCalls = 0
            override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200)) }
            func reload(scrollToTop: Bool) {}
            func refresh(paths: Set<DiskPath>?) { refreshCalls += 1 }
            func repaint(paths: Set<DiskPath>) { repaintBatches.append(paths) }
            func syncRename() {}
            func showNothingMatches(_ shown: Bool) {}
            func showPaneState(_ shown: Bool) {}
            func clipboardMarksChanged() {}
            func flashClipboardMarks() {}
            func dragPlacements(for paths: [String]) -> [DiskPath: FileDragPlacement] { [:] }
        }

        let entry = Self.entry("alpha.txt")
        let metadataJSON: [String: Any] = [
            "path": entry.path.string, "kindLabel": "Plain Text", "createdAt": "2026-10-13T14:30:00.000Z",
            "modifiedAt": "2026-10-13T14:30:00.000Z", "sizeBytes": 128, "sizeStatus": "ready",
        ]
        let loadedMeta = try ISODateForTests.decoder.decode(
            EntryMetadata.self, from: JSONSerialization.data(withJSONObject: metadataJSON))

        var tagReads = 0
        var metaReads = 0
        var loaders = ContentLoaders.placeholder
        loaders.tags = { paths in
            tagReads += 1
            var result: [DiskPath: [FinderTag]] = [:]
            for path in paths { result[path] = [FinderTag(name: "Red", color: .red)] }
            return result
        }
        loaders.metadata = { _, paths, _, _ in
            metaReads += 1
            return paths.map { _ in loadedMeta }
        }
        let sizes = WindowFolderSizes(backend: FakeJobs(), owner: 1)
        let controller = ContentPaneController(mode: .details, folderSizes: sizes, loaders: loaders)
        let spy = SpyPane()
        controller.setPaneForTests(spy)
        var tagBatches: [Set<DiskPath>] = []
        controller.onTagRefresh = { tagBatches.append($0) }
        var scrollIdleCalls = 0
        controller.onScrollIdle = { scrollIdleCalls += 1 }
        controller.show(folder: "/f", entries: [entry], selecting: [entry.path], keepingScroll: false)
        spy.repaintBatches.removeAll()
        spy.refreshCalls = 0

        controller.setActivelyScrolling(true)
        controller.requestViewportMetadata(for: [entry])
        controller.requestViewportTags(for: [entry.path])
        let bothDone = await waitUntil {
            metaReads == 1 && tagReads == 1 && controller.metadata(for: entry.path)?.kindLabel == "Plain Text"
                && controller.tags(for: entry)?.first?.name == "Red"
        }
        #expect(bothDone)
        // Both metadata and tags repaint immediately while scrolling, without calling `refresh(paths:)` (which would
        // bypass the scroll throttle).
        #expect(tagBatches == [[entry.path]])
        #expect(spy.repaintBatches.count == 2)
        #expect(spy.repaintBatches.allSatisfy { $0 == [entry.path] })
        #expect(spy.refreshCalls == 0)

        controller.setActivelyScrolling(false)
        #expect(scrollIdleCalls == 1)

        // User-initiated sidebar changes apply immediately even while a folder pane is actively scrolling; only passive
        // background branch refreshes (`model.isApplyingBranches`) defer until scrolling stops.
        let sidebar = SidebarViewController.withoutDisks()
        sidebar.loadView()
        var branchChildren = ["Alpha"]
        sidebar.model.homePath = "/Users/demo"
        sidebar.model.readChildren = { path, _ in
            guard path == "/Users/demo" else { return [] }
            return branchChildren.map {
                TreePaths.Child(path: "/Users/demo/\($0)", name: $0, isHidden: false, isSymlink: false)
            }
        }
        sidebar.model.placement = .separate
        await sidebar.model.folderOpened("/Users/demo", .other)
        await sidebar.model.loadChildren("/Users/demo", expandOnSuccess: true)
        sidebar.refresh()
        let beforeFavorites = sidebar.sections.rowCount
        var scrolling = true
        sidebar.shouldDeferRefresh = { scrolling }

        // User action (adding a favorite) is NOT deferred while scrolling.
        sidebar.model.favorites = [FavoritePreference(path: "/f", icon: .folder)]
        sidebar.refresh()
        #expect(sidebar.sections.rowCount != beforeFavorites)

        // Background folder-tree branch refresh IS deferred while scrolling, then flushes when idle.
        let beforeTree = sidebar.tree.rowCount
        branchChildren = ["Alpha", "Beta"]
        await sidebar.model.refreshBranches()
        #expect(sidebar.tree.rowCount == beforeTree)
        scrolling = false
        sidebar.flushDeferredRefresh()
        #expect(sidebar.tree.rowCount == beforeTree + 1)

        // Clicking a sidebar tree folder while a deferred branch insertion above it is pending still clicks that exact
        // folder (never cancelling or clicking the shifted-in folder) because the pressed row is anchored before
        // `setSubview` refreshes and mouse-up resolves by stable item identity.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        sidebar.view.frame = NSRect(x: 0, y: 0, width: 260, height: 400)
        window.contentView?.addSubview(sidebar.view)
        sidebar.model.favorites = [FavoritePreference(path: "/f", icon: .folder)]
        sidebar.model.setSubview(.favorites)
        let baseFolders = (1...24).map { String(format: "Folder-%02d", $0) }
        branchChildren = baseFolders
        await sidebar.model.refreshBranches()
        sidebar.refresh()
        sidebar.view.layoutSubtreeIfNeeded()
        // Scroll down so anchoring has plenty of room to keep the target row stationary when rows insert above it.
        sidebar.tree.scrollTop = 90
        sidebar.view.layoutSubtreeIfNeeded()

        var openedPaths: [String] = []
        sidebar.model.openFolder = { path, _ in openedPaths.append(path.string) }
        scrolling = true
        let targetID = TreeItemID.filesystem("/Users/demo/Folder-06")
        let rowBefore = try #require(sidebar.tree.index(ofItem: targetID))
        let visibleOffset = try #require(sidebar.tree.offsetInView(ofItem: targetID))
        #expect(visibleOffset >= 0 && visibleOffset < sidebar.tree.visibleHeight)
        let targetRect = sidebar.tree.outline.rect(ofRow: rowBefore)
        let pointInWindow = sidebar.tree.outline.convert(NSPoint(x: targetRect.midX, y: targetRect.midY), to: nil)

        // Queue two new folders inserted ABOVE "Folder-06" while scrolling is active.
        branchChildren = ["AaFirst", "AaSecond"] + baseFolders
        await sidebar.model.refreshBranches()
        // Deferred: "Folder-06" is still at its original row index until the user clicks.
        #expect(sidebar.tree.index(ofItem: targetID) == rowBefore)

        let down = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: pointInWindow, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        let up = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseUp, location: pointInWindow, modifierFlags: [], timestamp: 0.02,
                windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
        sidebar.tree.outline.mouseDown(with: down)
        // Mouse-down flushed the pending insertion and shifted Folder-06's row index down by 2 while keeping it
        // anchored directly under the pointer.
        #expect(sidebar.tree.index(ofItem: targetID) == rowBefore + 2)
        sidebar.tree.outline.mouseUp(with: up)
        #expect(openedPaths == ["/Users/demo/Folder-06"])

        // Control-clicking an unfocused sidebar while a deferred branch insertion above the clicked row is queued
        // resolves the context menu for the clicked row before focus changes flush the insertion and shift rows.
        window.makeFirstResponder(nil)
        sidebar.recheckFocus()
        sidebar.tree.scrollTop = 0
        sidebar.view.layoutSubtreeIfNeeded()
        let ctrlTargetID = TreeItemID.filesystem("/Users/demo/Folder-03")
        let ctrlRowBefore = try #require(sidebar.tree.index(ofItem: ctrlTargetID))
        let ctrlRect = sidebar.tree.outline.rect(ofRow: ctrlRowBefore)
        let ctrlPoint = sidebar.tree.outline.convert(NSPoint(x: ctrlRect.midX, y: ctrlRect.midY), to: nil)
        var menuPaths: [String] = []
        sidebar.contextMenuProvider = { request in
            menuPaths.append(request.item.path?.string ?? "")
            return nil
        }
        scrolling = true
        branchChildren = ["Aa0", "Aa1", "AaFirst", "AaSecond"] + baseFolders
        await sidebar.model.refreshBranches()
        #expect(sidebar.tree.index(ofItem: ctrlTargetID) == ctrlRowBefore)
        let ctrlDown = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: ctrlPoint, modifierFlags: [.control], timestamp: 0.1,
                windowNumber: window.windowNumber, context: nil, eventNumber: 3, clickCount: 1, pressure: 1))
        sidebar.tree.outline.mouseDown(with: ctrlDown)
        #expect(menuPaths == ["/Users/demo/Folder-03"])
        #expect(sidebar.tree.index(ofItem: ctrlTargetID) == ctrlRowBefore + 2)
    }

    // Details Kind cells show fixed system kinds and already-cached extension kinds on frame 0 without touching disk or
    // Spotlight, while still allowing per-file metadata to override once loaded.
    @Test func instantKindLabelUsesFixedAndCachedKindsWithoutQueryingSystem() throws {
        let folder = Self.entry("Docs", kind: .directory)
        let pdf = Self.entry("report.pdf")
        let unknown = Self.entry("data.xyz99")

        let describerCalls = OSAllocatedUnfairLock(initialState: 0)
        let labeler = KindLabeler(describer: { path in
            describerCalls.withLock { $0 += 1 }
            return path.string.hasSuffix(".pdf") ? "PDF Document" : nil
        })

        // Fixed kinds work immediately with zero describer calls.
        #expect(ListCellText.kindLabel(entry: folder, metadata: nil, kinds: labeler) == "Folder")
        #expect(ListCellText.kindLabel(entry: pdf, metadata: nil, kinds: labeler) == "")
        #expect(describerCalls.withLock { $0 } == 0)

        // Once the extension has been described once, cachedLabel serves future files immediately with no further calls.
        _ = labeler.describe(path: "/f/other.pdf", fileExtension: "pdf")
        #expect(describerCalls.withLock { $0 } == 1)
        #expect(ListCellText.kindLabel(entry: pdf, metadata: nil, kinds: labeler) == "PDF Document")
        #expect(ListCellText.kindLabel(entry: unknown, metadata: nil, kinds: labeler) == "")
        #expect(describerCalls.withLock { $0 } == 1)

        // Loaded per-file metadata always takes precedence.
        let metadataJSON: [String: Any] = [
            "path": pdf.path.string, "kindLabel": "Custom PDF", "createdAt": "2026-10-13T14:30:00.000Z",
            "modifiedAt": "2026-10-13T14:30:00.000Z", "sizeBytes": 128, "sizeStatus": "ready",
        ]
        let metadata = try ISODateForTests.decoder.decode(
            EntryMetadata.self, from: JSONSerialization.data(withJSONObject: metadataJSON))
        #expect(ListCellText.kindLabel(entry: pdf, metadata: metadata, kinds: labeler) == "Custom PDF")
    }

    // Regression tests for Review Cycle 1 findings:
    // 1) Scrolling past an item after `tagsChanged` must not cancel the durable tag read.
    // 2) Overlapping viewport reports keep the running flight instead of duplicating reads.
    // 3) Multi-folder viewport metadata publishes each folder independently without waiting on a slow sibling.
    @MainActor
    @Test func viewportCancellationPreservesDurableOverlappingAndPerFolderReads() async {
        let a = Self.entry("a.txt")
        let b = Self.entry("b.txt")
        let c = Self.entry("c.txt")

        var tagContinuations: [[DiskPath]: CheckedContinuation<[DiskPath: [FinderTag]], Never>] = [:]
        var tagCalls: [[DiskPath]] = []
        var loaders = ContentLoaders.placeholder
        loaders.tags = { paths in
            tagCalls.append(paths)
            return await withCheckedContinuation { continuation in
                tagContinuations[paths] = continuation
            }
        }
        let sizes = WindowFolderSizes(backend: FakeJobs(), owner: 1)
        let controller = ContentPaneController(mode: .icons, folderSizes: sizes, loaders: loaders)
        controller.show(folder: "/f", entries: [a, b, c], selecting: nil, keepingScroll: false)

        // Start viewport tag read for [a, b], then trigger a durable tagsChanged on [a].
        controller.requestViewportTags(for: [a.path, b.path])
        let startedFirst = await waitUntil { tagContinuations[[a.path, b.path]] != nil }
        #expect(startedFirst)
        controller.tagsChanged([a.path])

        // Overlap with [b, c] keeps [a, b] alive and only asks for [c].
        controller.requestViewportTags(for: [b.path, c.path])
        let startedDiff = await waitUntil { tagContinuations[[c.path]] != nil }
        #expect(startedDiff)
        #expect(tagCalls == [[a.path, b.path], [c.path]])

        // Scrolling completely away to [c] still keeps [a, b] alive because [a] has durable tagsChanged demand.
        controller.requestViewportTags(for: [c.path])
        tagContinuations.removeValue(forKey: [a.path, b.path])?.resume(returning: [
            a.path: [FinderTag(name: "Blue", color: .blue)],
            b.path: [],
        ])
        let reReadStarted = await waitUntil { tagContinuations[[a.path]] != nil }
        #expect(reReadStarted)
        tagContinuations.removeValue(forKey: [a.path])?.resume(returning: [
            a.path: [FinderTag(name: "Green", color: .green)]
        ])
        tagContinuations.removeValue(forKey: [c.path])?.resume(returning: [c.path: []])
        let durableDone = await waitUntil { controller.tags(for: a)?.first?.name == "Green" }
        #expect(durableDone)

        // Multi-folder viewport metadata publishes fast folder immediately while slow folder is still pending.
        let fastEntry = try! JSONDecoder().decode(
            DirectoryEntry.self,
            from: JSONSerialization.data(withJSONObject: [
                "path": "/fast/one.txt", "name": "one.txt", "fileExtension": "txt",
                "kind": BrowseyFileSystem.EntryKind.file.rawValue, "isHidden": false, "isSymlink": false,
            ]))
        let slowEntry = try! JSONDecoder().decode(
            DirectoryEntry.self,
            from: JSONSerialization.data(withJSONObject: [
                "path": "/slow/two.txt", "name": "two.txt", "fileExtension": "txt",
                "kind": BrowseyFileSystem.EntryKind.file.rawValue, "isHidden": false, "isSymlink": false,
            ]))
        var metaContinuations: [DiskPath: CheckedContinuation<[EntryMetadata], Never>] = [:]
        var metaLoaders = ContentLoaders.placeholder
        metaLoaders.metadata = { folder, _, _, _ in
            await withCheckedContinuation { continuation in
                metaContinuations[folder] = continuation
            }
        }
        let metaController = ContentPaneController(mode: .details, folderSizes: sizes, loaders: metaLoaders)
        metaController.show(folder: "/root", entries: [fastEntry, slowEntry], selecting: nil, keepingScroll: false)
        metaController.requestViewportMetadata(for: [fastEntry, slowEntry])
        let bothStarted = await waitUntil { metaContinuations["/fast"] != nil && metaContinuations["/slow"] != nil }
        #expect(bothStarted)
        let fastMetaJSON: [String: Any] = [
            "path": fastEntry.path.string, "kindLabel": "Plain Text", "createdAt": "2026-10-13T14:30:00.000Z",
            "modifiedAt": "2026-10-13T14:37:00.000Z", "sizeBytes": 42, "sizeStatus": "ready",
            "permissionMode": 0o100644,
        ]
        let fastMeta = try! ISODateForTests.decoder.decode(
            EntryMetadata.self, from: JSONSerialization.data(withJSONObject: fastMetaJSON))
        metaContinuations.removeValue(forKey: "/fast")?.resume(returning: [fastMeta])
        let fastPublished = await waitUntil { metaController.metadata(for: fastEntry.path)?.kindLabel == "Plain Text" }
        #expect(fastPublished)
        #expect(metaController.metadata(for: slowEntry.path) == nil)
        metaContinuations.removeValue(forKey: "/slow")?.resume(returning: [])
    }

    // Regression test for Review Cycle 2 fixes:
    // 1) A durable `requestTags` call on already-cached paths does not retain stale durable flags that would block
    //    cancelling a later disjoint viewport read after invalidation.
    // 2) A stale tag read returning while `tagsChanged` is awaiting does not consume `tagNamesAwaited` before the
    //    corrective reread arrives.
    @MainActor
    @Test func durableCacheHitsDoNotPinLaterViewportReadsAndAwaitedTagsSurviveStaleAnswers() async {
        let a = Self.entry("a.txt")
        let b = Self.entry("b.txt")
        var continuations: [[DiskPath]: CheckedContinuation<[DiskPath: [FinderTag]], Never>] = [:]
        var loaders = ContentLoaders.placeholder
        loaders.tags = { paths in
            await withCheckedContinuation { continuation in
                continuations[paths] = continuation
            }
        }
        let sizes = WindowFolderSizes(backend: FakeJobs(), owner: 1)
        let controller = ContentPaneController(mode: .icons, folderSizes: sizes, loaders: loaders)
        controller.show(folder: "/f", entries: [a, b], selecting: nil, keepingScroll: false)

        // Populate cache for `a`, then call durable `requestTags` on the cached path (cache hit).
        controller.requestTags(for: [a.path])
        let firstStarted = await waitUntil { continuations[[a.path]] != nil }
        #expect(firstStarted)
        continuations.removeValue(forKey: [a.path])?.resume(returning: [
            a.path: [FinderTag(name: "Blue", color: .blue)]
        ])
        let firstDone = await waitUntil { controller.tags(for: a)?.first?.name == "Blue" }
        #expect(firstDone)

        // Cache-hit durable call must not leave `a` pinned after a subsequent invalidation.
        controller.requestTags(for: [a.path])
        controller.show(folder: "/f", entries: [a, b], selecting: nil, keepingScroll: false, changedPaths: [a.path])
        controller.requestViewportTags(for: [a.path])
        let invalidatedStarted = await waitUntil { continuations[[a.path]] != nil }
        #expect(invalidatedStarted)

        // Scrolling completely away to `b` cancels the disjoint viewport read for `a`.
        controller.requestViewportTags(for: [b.path])
        let bStarted = await waitUntil { continuations[[b.path]] != nil }
        #expect(bStarted)
        continuations.removeValue(forKey: [a.path])?.resume(returning: [
            a.path: [FinderTag(name: "Stale", color: .red)]
        ])
        continuations.removeValue(forKey: [b.path])?.resume(returning: [b.path: []])
        let bDone = await waitUntil { controller.tags(for: b) != nil }
        #expect(bDone)
        // Cancelled answer for `a` was discarded rather than overwriting `a` with "Stale".
        #expect(controller.tags(for: a)?.first?.name == "Blue")
    }
}
