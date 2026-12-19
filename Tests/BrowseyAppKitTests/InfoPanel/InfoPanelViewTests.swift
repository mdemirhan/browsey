import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct InfoPanelViewTests {
    static let file = InfoItem(
        path: "/Users/demo/notes.md", name: "notes.md", fileExtension: "md", kind: .file,
        kindLabel: "Markdown document",
        createdAt: ISODateForTests.date("2026-03-01T09:00:00.000Z"),
        modifiedAt: ISODateForTests.date("2026-03-02T10:30:00.000Z"), sizeBytes: 2000,
        sizeStatus: .ready,
        permissionMode: 0o644)

    func display(
        _ item: InfoItem = file, pending: Bool = false,
        app: InfoOpenApp? = InfoOpenApp(path: "/Applications/Zed.app", name: "Zed")
    )
        -> InfoPanelDisplay
    {
        let content = InfoPanelModel.itemContent(
            item: item, pending: pending, volume: nil, isVolumeRoot: false, hasFolderSize: false, folderSize: nil,
            opensWith: .available, dates: DateText(locale: Locale(identifier: "en_US"), timeZone: .gmt))
        return InfoPanelDisplay(
            body: .item(
                .init(
                    item: item, content: content, folderSize: nil, openApp: app)),
            wantsSpinner: pending)
    }

    func panel(_ display: InfoPanelDisplay) -> InfoPanelView {
        let view = InfoPanelView()
        view.show(display)
        return laidOut(view, width: 320, height: 700)
    }

    // An item's rows in a panel too short for them, opened with each of the system's scroll bars and changed while the
    // panel shows: as wide as what the panel shows, less a legacy scroller beside them, none under it.
    @Test func theRowsFollowTheScrollBarsChangedWhileThePanelShows() throws {
        try ScrollerStyles.eachOpening { _ in
            let view = InfoPanelView()
            view.show(display())
            _ = laidOut(view, width: 320, height: 220)
            let scroll = try #require(ScrollerStyles.scrollViews(in: view).first)
            ScrollerStyles.check(view) { _ in
                #expect(ScrollerStyles.overhangs(in: scroll).isEmpty, "\(ScrollerStyles.overhangs(in: scroll))")
            }
        }
    }

    // The same rows for the same item change in place; for its accent twin, another item, they are built anew.
    @Test func anItemsAccentTwinIsShownAnew() {
        var composed = Self.file
        composed.path = "/Users/demo/caf\u{E9}.md"
        var decomposed = Self.file
        decomposed.path = "/Users/demo/cafe\u{301}.md"
        // Another file: its own time.
        decomposed.modifiedAt = ISODateForTests.date("2026-03-03T10:30:00.000Z")
        let view = panel(display(composed))
        let labels = findViews("infoPanel.row.label", in: view)
        #expect(!labels.isEmpty)
        view.show(display(composed))
        #expect(zip(findViews("infoPanel.row.label", in: view), labels).allSatisfy { $0 === $1 })
        view.show(display(decomposed))
        #expect(!zip(findViews("infoPanel.row.label", in: view), labels).contains { $0 === $1 })
    }

    // A link's Original row is updated in place as its item's values change, where it leads with it: to the twin of
    // what it led to, spelled otherwise, which a disk can keep as another item, a click shows that twin.
    @Test func theOriginalLinkLeadsWhereTheLinkNowLeads() throws {
        let composed = DiskPath("/Users/demo/caf\u{E9}.md")
        let decomposed = DiskPath("/Users/demo/cafe\u{301}.md")
        var item = Self.file
        item.kind = .symlinkFile
        item.original = .found(composed)
        let view = panel(display(item))
        var shown: [[UInt8]] = []
        view.onShowOriginal = { shown.append(Array($0.string.utf8)) }
        let link = try #require(findViews("infoPanel.original", in: view).first as? TextLinkView)
        link.onClick?()

        item.original = .found(decomposed)
        view.show(display(item))
        let updated = try #require(findViews("infoPanel.original", in: view).first as? TextLinkView)
        #expect(updated === link)
        #expect(Array((updated.toolTip ?? "").utf8) == Array(decomposed.string.utf8))
        updated.onClick?()
        #expect(shown == [Array(composed.string.utf8), Array(decomposed.string.utf8)])
    }

    // Mode's tooltip is its whole text, number and letters, as built and after its value changes where it is.
    @Test func modeKeepsItsWholeTooltipWhenItChanges() throws {
        let view = InfoPanelView()
        view.show(display())
        _ = laidOut(view, width: 320, height: 700)
        func mode(_ start: String) -> NSTextField? {
            findViews("infoPanel.row.value", in: view).compactMap { $0 as? NSTextField }
                .first { $0.stringValue.hasPrefix(start) }
        }
        #expect(mode("644")?.toolTip == "644 · rw-r--r--")
        var changed = Self.file
        changed.permissionMode = 0o600
        view.show(display(changed))
        _ = laidOut(view, width: 320, height: 700)
        #expect(mode("600")?.stringValue == "600 · rw-------")
        #expect(mode("600")?.toolTip == "600 · rw-------")
    }

    // The header, the hero, Open, the rows and the actions.
    @Test func aFileIsDescribedFromTheHeaderToTheQuickActions() throws {
        let view = panel(display())
        let header = try #require(findViews("infoPanel.header", in: view).first)
        #expect(header.frame.height == 32)
        #expect(fieldText(try #require(findViews("infoPanel.title", in: view).first)) == "Info")
        #expect(findViews("infoPanel.close", in: view).first?.frame.size == NSSize(width: 24, height: 24))
        #expect(findViews("infoPanel.popOut", in: view).first?.frame.size == NSSize(width: 24, height: 24))
        #expect(fieldText(try #require(findViews("infoPanel.name", in: view).first)) == "notes.md")
        #expect(
            fieldText(try #require(findViews("infoPanel.subtitle", in: view).first)) == "Markdown document · 2.0 KB")
        let icon = try #require(findViews("infoPanel.heroIcon", in: view).first)
        #expect(icon.frame.size == NSSize(width: 104, height: 104))
        let open = try #require(findViews("infoPanel.open", in: view).first)
        #expect(fieldText(open) == "Open in Zed")
        #expect(open.frame.height == 24)
        #expect(findViews("infoPanel.openWith", in: view).first?.frame.width == 26)
        let labels = findViews("infoPanel.row.label", in: view).map(fieldText)
        // More starts folded.
        #expect(
            labels == [
                "Kind", "Opens with", "Size", "Where", "Created", "Modified", "Last opened", "Added", "Lines",
                "Encoding", "Line endings", "Owner", "Group", "Everyone", "Mode",
            ])
        let titles = findViews("infoPanel.section.title", in: view).map(fieldText)
        #expect(titles == ["General", "Dates", "Text", "Sharing & Permissions", "More"])
        #expect(findViews("infoPanel.row.value", in: view).map(fieldText).contains("644 · rw-r--r--"))
    }

    // A RAW turned by its sidecar, the file itself unchanged: the hero's picture is asked for again by the new turn
    // the content says, and drawn turned.
    @Test func theHerosPictureIsDrawnAgainByANewTurn() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "turned.dng")
        try TestPictures.writeDNG(width: 900, height: 600, raw: .green, embedded: .green, embeddedWidth: 450, to: url)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let item = InfoItem(
            path: DiskPath(url.path), name: "turned.dng", fileExtension: "dng", kind: .file, kindLabel: "DNG image",
            createdAt: attributes[.creationDate] as? Date, modifiedAt: attributes[.modificationDate] as? Date,
            sizeBytes: (attributes[.size] as? NSNumber)?.int64Value, sizeStatus: .ready, permissionMode: 0o644)
        func shown(turn: UInt8?) -> InfoPanelDisplay {
            var content = InfoPanelModel.itemContent(
                item: item, pending: false, volume: nil, isVolumeRoot: false, hasFolderSize: false, folderSize: nil,
                opensWith: .available)
            content.pictureTurn = turn
            return InfoPanelDisplay(
                body: .item(.init(item: item, content: content, folderSize: nil, openApp: nil)), wantsSpinner: false)
        }
        let view = panel(shown(turn: nil))
        let hero = try #require(findViews("infoPanel.heroIcon", in: view).first as? InfoIconView)
        #expect(await waitUntil(timeout: .seconds(60)) { hero.picture != nil })
        let upright = try #require(hero.picture?.image.size)
        #expect(upright.width > upright.height, "\(upright)")
        try Data(
            """
            <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about="" xmlns:tiff="http://ns.adobe.com/tiff/1.0/" tiff:Orientation="6"/>
            </rdf:RDF></x:xmpmeta>
            """.utf8
        ).write(to: folder.url.appending(path: "turned.xmp"))
        view.show(shown(turn: 6))
        #expect(
            await waitUntil(timeout: .seconds(60)) {
                hero.picture.map { $0.image.size.height > $0.image.size.width } == true
            }, "\(String(describing: hero.picture?.image.size))")
    }

    // Owner is who and what it may do on one line, shortened to the panel's width: in words where they fit, in
    // letters with the name cut short in a narrow panel. Its whole text is its tooltip.
    @Test func ownerIsOneLineThatShortensToThePanel() throws {
        var details = InfoDetails()
        details.owner = .init(user: "a.very.long.account.name", group: "staff", isYou: true)
        let content = InfoPanelModel.itemContent(
            item: Self.file, pending: false, volume: nil, isVolumeRoot: false, hasFolderSize: false, folderSize: nil,
            opensWith: .available, dates: DateText(locale: Locale(identifier: "en_US"), timeZone: .gmt),
            details: .read(details))
        let shown = InfoPanelDisplay(
            body: .item(.init(item: Self.file, content: content, folderSize: nil, openApp: nil)), wantsSpinner: false)
        func owner(width: Double) throws -> NSTextField {
            let view = InfoPanelView()
            view.show(shown)
            let values = findViews("infoPanel.row.value", in: laidOut(view, width: width, height: 900))
            return try #require(
                values.compactMap { $0 as? NSTextField }.first {
                    $0.stringValue.contains("rw") || $0.stringValue.contains("Read & Write")
                })
        }
        let wide = try owner(width: 420)
        #expect(wide.stringValue == "a.very.long.account.name (you) · Read & Write")
        let narrow = try owner(width: 260)
        #expect(narrow.stringValue.hasSuffix("\u{2026} (you) · rw"))
        #expect(narrow.toolTip == "a.very.long.account.name (you) · Read & Write")
        #expect(narrow.frame.minX >= 16)
    }

    // A list in More, one item a line, takes its lines however short they are: none is cut off.
    @Test func moreListsTakeTheirLines() throws {
        var details = InfoDetails()
        details.more.attributes = ["com.apple.metadata:kMDItemWhereFroms", "com.apple.quarantine"]
        let content = InfoPanelModel.itemContent(
            item: Self.file, pending: false, volume: nil, isVolumeRoot: false, hasFolderSize: false, folderSize: nil,
            opensWith: .available, dates: DateText(locale: Locale(identifier: "en_US"), timeZone: .gmt),
            details: .read(details))
        let shown = InfoPanelDisplay(
            body: .item(.init(item: Self.file, content: content, folderSize: nil, openApp: nil)), wantsSpinner: false)
        // More open, for this test alone: it runs without waiting, so no other test sees it.
        InfoSectionFolds.reset()
        if InfoSectionFolds.isFolded(.more) { InfoSectionFolds.toggle(.more) }
        defer { InfoSectionFolds.reset() }
        let view = InfoPanelView()
        view.show(shown)
        let laid = laidOut(view, width: 320, height: 2000)
        let field = try #require(
            findViews("infoPanel.row.value", in: laid).compactMap { $0 as? NSTextField }
                .first { $0.stringValue == "Downloaded from\nQuarantined" })
        let line = try #require(field.font).boundingRectForFont.height
        #expect(field.frame.height >= 2 * line * 0.9)
    }

    // A long Where is cut at its start within its row: it never reaches over its label or past the panel's edge,
    // and the field is no wider than its row gives it.
    @Test func aLongWhereStaysInItsRow() throws {
        var deep = Self.file
        deep.path =
            DiskPath(
                "/Users/demo/" + Array(repeating: "a folder with a long name", count: 6).joined(separator: "/")
                    + "/x.md")
        let view = panel(display(deep))
        let field = try #require(findViews("infoPanel.where", in: view).first)
        let labels = findViews("infoPanel.row.label", in: view)
        let label = try #require(labels.first { fieldText($0) == "Where" })
        let fieldFrame = field.convert(field.bounds, to: view)
        let labelFrame = label.convert(label.bounds, to: view)
        #expect(fieldFrame.minX >= labelFrame.maxX, "\(fieldFrame) over \(labelFrame)")
        #expect(fieldFrame.maxX <= view.bounds.width, "\(fieldFrame)")
    }

    // A folder only says Open.
    @Test func aFolderOnlySaysOpen() throws {
        var folder = Self.file
        folder.kind = .directory
        let view = panel(display(folder, app: nil))
        #expect(fieldText(try #require(findViews("infoPanel.open", in: view).first)) == "Open")
    }

    /// `measuredBefore`: the folder's last measurement while it is measured again, as the controller keeps it.
    func folderDisplay(_ entry: FolderSizeEntry, measuredBefore: FolderSizeEntry? = nil) -> InfoPanelDisplay {
        var folder = Self.file
        folder.path = "/Users/demo/notes"
        folder.kind = .directory
        folder.kindLabel = "Folder"
        let content = InfoPanelModel.itemContent(
            item: folder, pending: false, volume: nil, isVolumeRoot: false, hasFolderSize: true, folderSize: entry,
            measuredBefore: measuredBefore, opensWith: .hidden,
            dates: DateText(locale: Locale(identifier: "en_US"), timeZone: .gmt))
        return InfoPanelDisplay(
            body: .item(
                .init(
                    item: folder, content: content, folderSize: entry, folderSizeBefore: measuredBefore, openApp: nil)),
            wantsSpinner: false)
    }

    /// The tops of the rows every item has in the same places: General and Dates, before the section of what it is.
    func rowTops(_ view: NSView) -> [Double] {
        Array(findViews("infoPanel.row.label", in: view).map { Double($0.frame.minY) }.prefix(8))
    }

    // Every row is in the same place for an unmeasured folder, a measured one and a file.
    @Test func theRowsStayInPlaceWhileAFolderIsMeasuredAndFromAFileToAFolder() async throws {
        let file = panel(display())
        let fileRows = findViews("infoPanel.row.label", in: file).map(fieldText)
        #expect(fileRows.prefix(3) == ["Kind", "Opens with", "Size"])

        let idle = panel(folderDisplay(.idle))
        #expect(findViews("infoPanel.row.label", in: idle).map(fieldText).prefix(3) == ["Kind", "Contains", "Size"])
        #expect(rowTops(idle) == rowTops(file))
        #expect(findViews("infoPanel.folderSize.calculate", in: idle).count == 1)
        #expect(findViews("infoPanel.folderSize.size", in: idle).isEmpty)

        let failed = panel(folderDisplay(.error(message: "x")))
        #expect(rowTops(failed) == rowTops(file))

        let measured = panel(
            folderDisplay(.ready(sizeBytes: 140_000, diskBytes: 143_000, fileCount: 2, folderCount: 1)))
        #expect(rowTops(measured) == rowTops(file))
        #expect(findViews("infoPanel.row.value", in: measured).map(fieldText).contains("2 files, 1 folder"))
        #expect(
            fieldText(try #require(findViews("infoPanel.folderSize.size", in: measured).first))
                == "140 KB (143 KB on disk)")
        #expect(findViews("infoPanel.folderSize.items", in: measured).isEmpty)
        #expect(findViews("infoPanel.folderSize.refresh", in: measured).count == 1)
        #expect(findViews("infoPanel.folderSize.calculate", in: measured).isEmpty)

        // The same panel, as the measurement goes on: the stop ring keeps to the one line.
        let live = panel(folderDisplay(.idle))
        live.show(folderDisplay(.calculating(jobID: "j")))
        live.layoutSubtreeIfNeeded()
        #expect(rowTops(live) == rowTops(file))
        #expect(
            await waitUntil {
                live.layoutSubtreeIfNeeded()
                return findViews("infoPanel.folderSize.stop", in: live).count == 1
            })
        #expect(rowTops(live) == rowTops(file))
        live.show(folderDisplay(.ready(sizeBytes: 140_000, diskBytes: 143_000, fileCount: 2, folderCount: 1)))
        live.layoutSubtreeIfNeeded()
        #expect(rowTops(live) == rowTops(file))
        #expect(findViews("infoPanel.folderSize.stop", in: live).isEmpty)

        // Measured again, the same folder keeps its size, as the model keeps its last measurement: its subtitle,
        // Contains and Size's Copy stay, and the rows are the same rows, changed in place; after a moment the stop
        // ring takes the refresh button's place, and the size doesn't move.
        let sizeField = try #require(findViews("infoPanel.folderSize.size", in: live).first)
        let sizeFrame = sizeField.convert(sizeField.bounds, to: nil)
        let ready = FolderSizeEntry.ready(sizeBytes: 140_000, diskBytes: 143_000, fileCount: 2, folderCount: 1)
        let subtitle = { fieldText(try #require(findViews("infoPanel.subtitle", in: live).first)) }
        let labels = findViews("infoPanel.row.label", in: live)
        #expect(try subtitle() == "Folder · 140 KB")
        let again = folderDisplay(.calculating(jobID: "k"), measuredBefore: ready)
        live.show(again)
        live.layoutSubtreeIfNeeded()
        #expect(fieldText(sizeField) == "140 KB (143 KB on disk)" && !sizeField.isHidden)
        #expect(try subtitle() == "Folder · 140 KB")
        #expect(findViews("infoPanel.row.value", in: live).map(fieldText).contains("2 files, 1 folder"))
        #expect(zip(findViews("infoPanel.row.label", in: live), labels).allSatisfy { $0 === $1 })
        if case .item(let item) = again.body {
            let size = item.content.sections.flatMap(\.rows).first { $0.label == "Size" }
            #expect(size?.copyText == InfoText.sizeWithDisk(140_000, 143_000))
        }
        // The model with no measurement kept (another folder, or none before): a dash, as before any.
        let fresh = folderDisplay(.calculating(jobID: "k"))
        if case .item(let item) = fresh.body {
            #expect(item.content.subtitle == "Folder")
            #expect(
                item.content.sections.flatMap(\.rows).first { $0.label == "Contains" }?.value
                    == .text(InfoPanelModel.pending))
        }
        #expect(findViews("infoPanel.folderSize.refresh", in: live).count == 1)
        #expect(
            await waitUntil {
                live.layoutSubtreeIfNeeded()
                return findViews("infoPanel.folderSize.measuringAgain", in: live).count == 1
                    && findViews("infoPanel.folderSize.refresh", in: live).isEmpty
            })
        #expect(
            sizeField.convert(sizeField.bounds, to: nil) == sizeFrame
                && fieldText(sizeField) == "140 KB (143 KB on disk)")
        live.show(folderDisplay(.ready(sizeBytes: 150_000, diskBytes: 152_000, fileCount: 2, folderCount: 1)))
        live.layoutSubtreeIfNeeded()
        #expect(findViews("infoPanel.folderSize.measuringAgain", in: live).isEmpty)
        #expect(fieldText(sizeField) == "150 KB (152 KB on disk)")
    }

    // Size has the size and disk size, and the counts are in the Contains row beside its label.
    @Test func aReadyFolderShowsItsSizeAndWhatItContains() throws {
        let view = panel(
            folderDisplay(.ready(sizeBytes: 1_048_576, diskBytes: 1_572_864, fileCount: 43016, folderCount: 3)))
        let size = fieldText(try #require(findViews("infoPanel.folderSize.size", in: view).first))
        #expect(size.contains("1.0 MB") && size.contains("on disk"))
        let label = try #require(findViews("infoPanel.row.label", in: view).first { fieldText($0) == "Contains" })
        let value = try #require(
            findViews("infoPanel.row.value", in: view).first { fieldText($0) == "43,016 files, 3 folders" })
        #expect(value.frame.minY < label.frame.maxY && label.frame.minY < value.frame.maxY)
        let refresh = try #require(findViews("infoPanel.folderSize.refresh", in: view).first)
        #expect(refresh.accessibilityLabel() == "Recalculate folder size")
    }

    // The measured Size row recalculates from its one line.
    @Test func theMeasuredSizeRecalculates() throws {
        let view = panel(folderDisplay(.ready(sizeBytes: 1000, diskBytes: 1000, fileCount: 1, folderCount: 0)))
        var recalculated = 0
        view.onRecalculate = { recalculated += 1 }
        let refresh = try #require(findViews("infoPanel.folderSize.refresh", in: view).first as? InfoIconButton)
        refresh.onClick?()
        #expect(recalculated == 1)
    }

    // Several items with folders among them have Contains above Size.
    @Test func severalItemsWithFoldersHaveAContainsRow() {
        let summary = InfoSelection(count: 2, folderCount: 1, fileCount: 1, totalBytes: nil, parentPath: "/Users/demo")
        let selection = InfoPanelDisplay(
            body: .selection(
                .init(
                    paths: ["/Users/demo/a", "/Users/demo/b.txt"], summary: summary,
                    sections: InfoPanelModel.selectionContent(
                        summary, facts: .init(), hasFolderSize: true, folderSize: .idle),
                    folderSize: .idle)),
            wantsSpinner: false)
        #expect(
            findViews("infoPanel.row.label", in: panel(selection)).map(fieldText) == [
                "Contains", "Size", "Where", "Created", "Modified", "Mode",
            ])
    }

    // Several items are summed up, with no Open button.
    @Test func severalItemsAreSummedUp() throws {
        let summary = InfoSelection(count: 4, folderCount: 1, fileCount: 3, totalBytes: 4000, parentPath: "/Users/demo")
        let selection = InfoPanelDisplay(
            body: .selection(
                .init(
                    paths: ["/Users/demo/a", "/Users/demo/b", "/Users/demo/c", "/Users/demo/d"], summary: summary,
                    sections: InfoPanelModel.selectionContent(
                        summary, facts: .init(), hasFolderSize: false, folderSize: nil), folderSize: nil)
            ),
            wantsSpinner: false)
        let view = panel(selection)
        #expect(fieldText(try #require(findViews("infoPanel.name", in: view).first)) == "4 items")
        #expect(
            fieldText(try #require(findViews("infoPanel.subtitle", in: view).first)) == "1 folder and 3 files · 4.0 KB")
        #expect(findViews("infoPanel.open", in: view).isEmpty)
        #expect(
            findViews("infoPanel.row.label", in: view).map(fieldText) == [
                "Size", "Where", "Created", "Modified", "Mode",
            ])
    }

    // With nothing to show the panel says so.
    @Test func theEmptyPanelSaysWhatToDo() throws {
        let view = panel(InfoPanelDisplay(body: .empty, wantsSpinner: false))
        #expect(
            fieldText(try #require(findViews("infoPanel.empty", in: view).first))
                == "Select a file or folder to show its info.")
        let blank = panel(InfoPanelDisplay(body: .blank, wantsSpinner: false))
        #expect(findViews("infoPanel.empty", in: blank).isEmpty && findViews("infoPanel.name", in: blank).isEmpty)
    }

    // The spinner shows only after 300 ms, and goes with the wait.
    @Test func theSpinnerShowsOnlyAfterAMoment() async throws {
        let view = panel(display(pending: true))
        #expect(findViews("infoPanel.spinner", in: view).isEmpty)
        #expect(await waitUntil { findViews("infoPanel.spinner", in: view).count == 1 })
        view.show(display(pending: false))
        #expect(findViews("infoPanel.spinner", in: view).isEmpty)
    }

    // Values still on their way keep their rows with a dash.
    @Test func pendingValuesKeepTheirRows() throws {
        var item = Self.file
        item.createdAt = nil
        item.modifiedAt = nil
        item.permissionMode = nil
        item.sizeBytes = nil
        let view = panel(display(item, pending: true))
        let values = findViews("infoPanel.row.value", in: view).map(fieldText)
        #expect(values.filter { $0 == "—" }.count >= 4)
    }

    // A volume root shows Capacity, Available and Used, and no Edit… for its permissions.
    @Test func aVolumeRootShowsItsCapacity() throws {
        var root = Self.file
        root.kind = .directory
        root.path = "/"
        root.name = "Macintosh HD"
        let content = InfoPanelModel.itemContent(
            item: root, pending: false, volume: InfoVolume(totalBytes: 1_000_000_000, availableBytes: 400_000_000),
            isVolumeRoot: true, hasFolderSize: false, folderSize: nil, opensWith: .hidden)
        let state = InfoPanelDisplay(
            body: .item(
                .init(
                    item: root, content: content, folderSize: nil, openApp: nil, )),
            wantsSpinner: false)
        let view = panel(state)
        let labels = findViews("infoPanel.row.label", in: view).map(fieldText)
        #expect(labels.contains("Capacity") && labels.contains("Available") && labels.contains("Used"))
        #expect(!labels.contains("Size"))
        // Its permissions can't be edited from here; a file's can.
        #expect(findViews("infoPanel.permissions.edit", in: view).isEmpty)
        #expect(findViews("infoPanel.permissions.edit", in: panel(display())).count == 1)
    }

    // The Open button keeps the icon of the shown item's app, however late the previous item's app icon arrives.
    @Test func aLateIconForThePreviousItemsAppDoesNotReplaceTheCurrentOne() async throws {
        let old = "/Applications/Old.app"
        let current = "/Applications/Current.app"
        let source = HeldAppIcons(
            [
                old: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),
                current: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1),
            ],
            held: [old])
        let store = FileIconStore(source: source, pressure: MemoryPressure())
        let view = InfoPanelView()
        view.iconStore = store
        view.show(display(app: InfoOpenApp(path: DiskPath(old), name: "Old")))
        view.show(display(app: InfoOpenApp(path: DiskPath(current), name: "Current")))
        let button = try #require(findViews("infoPanel.openGroup", in: view).first as? SplitOpenButton)
        #expect(await waitUntil { isBlue(button.appIcon) })
        source.letGo(old)
        #expect(
            await waitUntil {
                if case .missing = store.lookup(IconRequest.app(path: DiskPath(old))) { return false }
                return true
            })
        await settle()
        #expect(isBlue(button.appIcon))
    }

    // A header button's tooltip covers the button once it is placed: the tooltip is one of the view's tracking areas,
    // sized when it is set (before the button is), and the button's own hover area replaces only its own.
    @Test func aHeaderButtonKeepsItsTooltipOncePlaced() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 900), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let view = panel(display())
        window.contentView?.addSubview(view)
        let button = try #require(findViews("infoPanel.popOut", in: view).first as? InfoIconButton)
        button.updateTrackingAreas()
        #expect(button.toolTip == InfoPanelHeader.popOutLabel)
        #expect(button.trackingAreas.contains { $0.owner !== button && $0.rect == button.bounds })
        #expect(button.trackingAreas.contains { $0.owner === button })
        let close = try #require(findViews("infoPanel.close", in: view).first)
        #expect(close.trackingAreas.contains { $0.owner !== close && $0.rect == close.bounds })
    }
}

/// Draws each app's icon in a colour of its own; the icons of `held` paths wait until let go.
private final class HeldAppIcons: IconSource, @unchecked Sendable {
    private let colors: [String: NSColor]
    private let gates: [String: DispatchSemaphore]

    init(_ colors: [String: NSColor], held: [String]) {
        self.colors = colors
        gates = Dictionary(uniqueKeysWithValues: held.map { ($0, DispatchSemaphore(value: 0)) })
    }

    func letGo(_ path: String) { gates[path]?.signal() }

    func icon(atPath path: DiskPath) -> NSImage? {
        guard let color = colors[path.string] else { return nil }
        gates[path.string]?.wait()
        return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
    }
}

/// Whether an icon as the panel draws it is the blue one.
@MainActor
private func isBlue(_ image: NSImage?) -> Bool {
    guard let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let color = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB) else {
        return false
    }
    return color.blueComponent > 0.5 && color.redComponent < 0.5
}
