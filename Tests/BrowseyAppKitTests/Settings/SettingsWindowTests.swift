import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct SettingsWindowTests {
    typealias Kit = SettingsTestKit

    // MARK: The window

    @Test func isAWindowOf800By600ThatIsOpaqueAndNotFullScreenable() throws {
        let (controller, _) = Kit.make()
        let window = try #require(controller.window)
        #expect(window.title == "Settings")
        #expect(window.contentRect(forFrameRect: window.frame).size == NSSize(width: 800, height: 600))
        #expect(window.contentMinSize == NSSize(width: 680, height: 420))
        #expect(window.collectionBehavior.contains(.fullScreenNone))
        #expect(controller.spec.trafficLights == NSPoint(x: 14, y: 16))
        // The page window's background stands behind the page, so the window is never see-through.
        #expect(window.isOpaque)
        #expect(window.backgroundColor == NSColor(controller.model.theme.pageWindowBackground))
    }

    // The page with each of the system's scroll bars, changed while Settings is open: as wide as the room the
    // padding leaves, and an overlay scroller's gutter, which a legacy one doesn't need as it takes its own room.
    @Test func thePageFollowsTheScrollBarsChangedWhileSettingsIsOpen() throws {
        try ScrollerStyles.eachOpening { _ in
            let (controller, _) = Kit.make(tab: .shortcuts)
            let view = controller.settingsView
            let page = try #require(view.page)
            let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            ScrollerStyles.check(view) { style in
                let shown = view.scroll.contentView.bounds.width
                #expect(shown == view.scroll.bounds.width - (style == .legacy ? scroller : 0))
                let gutter = style == .overlay ? SettingsMetrics.scrollGutter : 0
                let room = shown - gutter - SettingsMetrics.pagePaddingLeft - SettingsMetrics.pagePaddingRight
                #expect(room < SettingsMetrics.pageMaxWidth)
                #expect(page.frame.minX == SettingsMetrics.pagePaddingLeft)
                #expect(page.frame.width == room)
            }
        }
    }

    // A page that fits shows no scroller, so the room it is shown in keeps its size as the style changes: the overlay
    // scroller's gutter still comes and goes with the style.
    @Test func aPageThatFitsFollowsTheScrollBarsChangedWhileSettingsIsOpen() throws {
        try ScrollerStyles.eachOpening { _ in
            let (controller, _) = Kit.make(tab: .general)
            let window = try #require(controller.window)
            window.setContentSize(NSSize(width: window.frame.width, height: 4000))
            let view = controller.settingsView
            view.layoutSubtreeIfNeeded()
            let page = try #require(view.page)
            let document = try #require(view.scroll.documentView)
            #expect(document.frame.height <= view.scroll.contentView.bounds.height)
            ScrollerStyles.check(view, scrolls: false) { style in
                let shown = view.scroll.contentView.bounds.width
                #expect(shown == view.scroll.bounds.width)
                let gutter = style == .overlay ? SettingsMetrics.scrollGutter : 0
                let room = min(
                    SettingsMetrics.pageMaxWidth,
                    shown - gutter - SettingsMetrics.pagePaddingLeft - SettingsMetrics.pagePaddingRight)
                #expect(page.frame.width == room)
            }
        }
    }

    @Test func namesTheSectionOnScreenAboveItWithTheShortcutsSearchBesideTheName() throws {
        let (controller, _) = Kit.make()
        let view = controller.settingsView
        #expect(view.sectionTitles == ["General", "Previews", "Files", "Shortcuts"])
        #expect(texts("settings.title", in: view) == ["General"])
        #expect(views("settings.shortcuts.search", in: view).isEmpty)
        var told: [SettingsTab] = []
        controller.onTabChange = { told.append($0) }
        Kit.click(view.items[3])
        Kit.layout(controller)
        #expect(texts("settings.title", in: view) == ["Shortcuts"])
        #expect(told == [.shortcuts])
        let field = try #require(views("settings.shortcuts.search", in: view).first)
        #expect(field.isDescendant(of: view.header))
        #expect(field.frame.width == 200)
        #expect(view.items.map(\.isCurrent) == [false, false, false, true])
        // Sidebar 196 wide: items 10 in, 52 down, 30 tall and 2 apart; the header is 52 tall.
        #expect(view.sidebar.frame.width == 196)
        #expect(view.items[0].frame == NSRect(x: 10, y: 52, width: 175, height: 30))
        #expect(view.items[1].frame.minY == 84)
        #expect(view.header.frame.height == 52)
    }

    @Test func opensOnTheTabAskedForOrTheOneItWasLeftOn() throws {
        let (pages, _) = PageWindowsTests.make()
        pages.openSettings(tab: .files)
        let first = try #require(pages.settingsWindow)
        #expect(first.activeTab == .files)
        // Asking again shows the open one, switched to the tab asked for.
        pages.openSettings(tab: .shortcuts)
        #expect(pages.settingsWindow === first)
        #expect(first.activeTab == .shortcuts)
        pages.openSettings()
        #expect(first.activeTab == .shortcuts)
        first.settingsView.select(tab: .previews)
        #expect(pages.lastSettingsTab == .previews)
        first.close()
        #expect(pages.settingsWindow == nil)
        // It opens again where it was left, for this session.
        pages.openSettings()
        #expect(pages.settingsWindow?.activeTab == .previews)
        pages.settingsWindow?.close()
        // Help's Customize… opens Settings on Shortcuts.
        pages.openSettingsOnShortcuts()
        #expect(pages.settingsWindow?.activeTab == .shortcuts)
        pages.settingsWindow?.close()
    }

    @Test func showsOnlyTheSidebarAndANoticeWhenThePreferencesDontLoad() throws {
        let (controller, _) = Kit.make(loads: false)
        let view = controller.settingsView
        #expect(view.page == nil)
        #expect(texts("settings.section", in: view).count == 4)
        let notice = try #require(view.noticeText)
        #expect(notice.stringValue == "Couldn’t load settings. Close Settings and try again.")
        Kit.click(view.noticeButton)
        #expect(view.notice == nil)
    }

    @Test func drawsTheLineUnderTheTitleOnlyOnceThePageHasScrolled() throws {
        let (controller, _) = Kit.make(tab: .shortcuts)
        let view = controller.settingsView
        #expect(!view.headerShowsLine)
        view.scroll.contentView.scroll(to: NSPoint(x: 0, y: 40))
        #expect(view.headerShowsLine)
        view.select(tab: .general)
        #expect(!view.headerShowsLine)
    }

    // The page is at most 600 wide, 20 in from the sidebar and 4 under the header; groups are cards. Opened with each
    // of the system's scroll bars.
    @Test func laysOutThePageAndItsGroups() throws {
        try ScrollerStyles.eachOpening { style in
            let (controller, _) = Kit.make()
            let page = try Kit.page(controller)
            let scroll = try #require(
                ScrollerStyles.scrollViews(in: controller.settingsView).first {
                    $0.accessibilityIdentifier() == "settings.content"
                })
            // 800 - 196 = 604 for the pane; the overlay scroll bar's 8 or the legacy one's own width, then 20 and 12
            // of padding: 564 beside an overlay one.
            let bar =
                style == .overlay
                ? 8 : ScrollerStyles.showsLegacyScroller(scroll) ? scroll.legacyScrollerWidth : 0
            #expect(page.frame == NSRect(x: 20, y: 4, width: 604 - bar - 32, height: page.frame.height))
            #expect(style == .legacy || page.frame.width == 564)
            let groups = views("settings.group", in: page).compactMap { $0 as? SettingsSectionView }
            #expect(groups.map { $0.titleText?.stringValue } == ["Appearance", "Behavior"])
            let behavior = try #require(groups.last)
            // A title row of 22, then the card; rows at least 40, 12 in from its sides.
            #expect(behavior.card.frame.minY == 22)
            let rows = behavior.card.rows.compactMap { $0 as? SettingsRowView }
            #expect(rows.count == 7)
            #expect(rows.allSatisfy { $0.frame.height >= 40 && $0.frame.minX == 12 })
            // No line under the last row of a group, whichever row that is.
            #expect(rows.map(\.drawsSeparator) == [true, true, true, true, true, true, false])
        }
    }

    // MARK: General

    @Test func offersAutoLightAndDarkOneAccentAndNothingElseToStyle() throws {
        let (controller, recorder) = Kit.make()
        let view = controller.settingsView
        let options = views("settings.appearance", in: view).compactMap { $0 as? AppearanceOption }
        #expect(options.map(\.title) == ["Auto", "Light", "Dark"])
        #expect(options.map(\.isSelected) == [false, true, false])
        let titles = views("settings.row.title", in: view).compactMap { ($0 as? NSTextField)?.stringValue }
        #expect(
            titles == [
                "Theme", "Accent color", "Reopen windows and tabs when Browsey starts", "New windows and tabs open in",
                "Mark copied and cut items", "Calculate folder sizes automatically",
                "Show available space in every folder", "Close the Viewer when opening another folder",
                "Use more memory, disk and processor for speed",
            ])
        Kit.click(options[2])
        #expect(recorder.saved["theme"] == .string("dark"))
        #expect(options.map(\.isSelected) == [false, false, true])
        // The thumbnail is 56 by 36 in a ring of 2.
        #expect(options[0].frame.size.width == 60)
    }

    // The colour panel opened from the custom swatch closes when its page goes, by another section or the window
    // closing: colours picked in it would reach no swatch.
    @Test func theColorPanelClosesWithItsPageAndItsWindow() throws {
        defer { ColorPanelRelay.shared.picked = nil }
        let (controller, _) = Kit.make()
        // As the panel does, without putting it on screen.
        controller.openColorPicker = { _, picked in ColorPanelRelay.shared.picked = picked }
        func openCustom() throws {
            let swatches = views("settings.accent", in: controller.settingsView).compactMap { $0 as? AccentSwatch }
            let custom: AccentSwatch = try #require(swatches.last)
            Kit.click(custom)
            #expect(ColorPanelRelay.shared.picked != nil)
        }
        try openCustom()
        controller.show(tab: .previews)
        #expect(ColorPanelRelay.shared.picked == nil)
        controller.show(tab: .general)
        try openCustom()
        controller.close()
        #expect(ColorPanelRelay.shared.picked == nil)
    }

    @Test func offersTheAccentsAndACustomColorForAnyOther() throws {
        let preferences = AppPreferences.defaults(theme: .light).with { $0.accent = "#a550a7" }
        let (controller, recorder) = Kit.make(preferences: preferences)
        let swatches = views("settings.accent", in: controller.settingsView).compactMap { $0 as? AccentSwatch }
        #expect(
            swatches.map { $0.accessibilityLabel() ?? "" } == [
                "Accent color System, follows System Settings", "Accent color Blue", "Accent color Purple",
                "Accent color Pink", "Accent color Red", "Accent color Orange", "Accent color Yellow",
                "Accent color Green", "Accent color Graphite", "Accent color Copper", "Accent color Custom",
            ])
        #expect(swatches.filter(\.isSelected).map(\.toolTip) == ["Purple"])
        #expect(swatches.first?.toolTip == "System: follows System Settings")
        #expect(swatches.last?.toolTip == "Custom Color")
        // 15 across, 7 apart: eleven of them.
        #expect(swatches[1].frame.minX - swatches[0].frame.minX == 22)
        let selector = try #require(swatches.first?.superview as? AccentSelector)
        #expect(selector.preferredSize == NSSize(width: 11 * 15 + 10 * 7, height: 15))
        #expect(swatches.last?.frame.maxX == 235)
        Kit.click(swatches[7])
        #expect(recorder.saved["accent"] == .string("#62ba46"))

        // A color that is no preset: the custom swatch is pressed and shows it.
        recorder.pickedColor = "#123ABC"
        Kit.click(swatches.last)
        #expect(recorder.saved["accent"] == .string("#123abc"))
        #expect(swatches.last?.isSelected == true)
        #expect(swatches.last?.customFill == RGBA(hex: "#123abc"))
        // A value that is not #rrggbb is ignored.
        recorder.pickedColor = "red"
        Kit.click(swatches.last)
        #expect(recorder.saved["accent"] == .string("#123abc"))
        // The picker opened on the accent each time.
        #expect(recorder.colorPickerStarts == ["#62ba46", "#123abc"])
    }

    // System comes first and is the accent of a new install: it shows the accent of System Settings with a mark of its
    // own, and the custom color opens on that accent
    @Test func offersTheSystemAccentFirstAndOpensTheCustomColorOnIt() throws {
        let model = AppearanceModel(
            theme: .light, accent: "system", systemPrefersDark: { false }, systemAccent: { "#f7821b" },
            setNativeAppearance: { _ in })
        let (controller, recorder) = Kit.make(model: model)
        let swatches = views("settings.accent", in: controller.settingsView).compactMap { $0 as? AccentSwatch }
        let system = try #require(swatches.first)
        #expect(system.isSystem)
        #expect(system.color == nil)
        #expect(system.systemAccent() == "#f7821b")
        #expect(swatches.filter(\.isSelected) == [system])
        #expect(swatches.last?.customFill == nil)

        // Drawn in the accent of System Settings, with a mark at its center in the color that reads on it.
        func drawn(_ swatch: AccentSwatch) throws -> (CGFloat, CGFloat) -> RGBA? {
            let image = try #require(swatch.bitmapImageRepForCachingDisplay(in: swatch.bounds))
            swatch.cacheDisplay(in: swatch.bounds, to: image)
            let scale = CGFloat(image.pixelsWide) / swatch.bounds.width
            return { x, y in
                image.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB).map {
                    RGBA(red: Double($0.redComponent), green: Double($0.greenComponent), blue: Double($0.blueComponent))
                }
            }
        }
        // The cached bitmap goes through the screen's color profile: near, not exact.
        func near(_ a: RGBA?, _ b: RGBA?) -> Bool {
            guard let a, let b else { return false }
            return abs(a.red - b.red) < 0.03 && abs(a.green - b.green) < 0.03 && abs(a.blue - b.blue) < 0.03
        }
        let pixel = try drawn(system)
        // Off the mark it is the color the Orange swatch is drawn in.
        let orange = try #require(swatches.first { $0.value == "#f7821b" })
        let edge = pixel(7.5, 2.5)
        let preset = try drawn(orange)(7.5, 2.5)
        #expect(near(edge, preset), "\(edge?.hexString ?? "none") \(preset?.hexString ?? "none")")
        let mark = AccentPalette(hex: "#f7821b", appearance: .light).onSolid
        let inner = stride(from: 4.0, through: 11, by: 0.5).flatMap { x in
            stride(from: 4.0, through: 11, by: 0.5).compactMap { y in pixel(x, y) }
        }
        #expect(inner.contains { near($0, mark) }, "\(Set(inner.map(\.hexString)).sorted())")

        recorder.pickedColor = nil
        Kit.click(swatches.last)
        #expect(recorder.colorPickerStarts == ["#f7821b"])
        Kit.click(swatches[1])
        #expect(recorder.saved["accent"] == .string("#007aff"))
        #expect(system.isSelected == false)
        Kit.click(system)
        #expect(recorder.saved["accent"] == .string("system"))
        #expect(system.isSelected)
    }

    // Restore Defaults puts back the theme and the accent only
    @Test func restoresTheDefaultAppearanceWithThePushButton() throws {
        let preferences = AppPreferences.defaults(theme: .dark).with {
            $0.accent = "#e0383e"
            $0.markClipboardItems = false
        }
        let (controller, recorder) = Kit.make(preferences: preferences)
        let restore = try #require(
            Kit.button("Restore the default appearance", in: controller.settingsView) as? SystemButton)
        #expect(restore.title == "Restore Default Appearance")
        Kit.click(restore)
        #expect(recorder.patches == [["theme": .string("auto"), "accent": .string("system")]])
    }

    @Test func changesTheBehaviorWithOneSwitchEach() throws {
        let (controller, recorder) = Kit.make()
        let switches = views("settings.switch", in: controller.settingsView).compactMap { $0 as? SettingsSwitch }
        #expect(
            switches.map { $0.accessibilityLabel() ?? "" } == [
                "Reopen windows and tabs when Browsey starts", "Mark copied and cut items",
                "Show available space in every folder", "Close the Viewer when opening another folder",
            ])
        // On at first but the room left on the disk in every folder, which Finder too shows only when asked.
        #expect(switches.map(\.isOn) == [true, true, false, true])
        #expect(switches.allSatisfy { $0.frame.size == SettingsMetrics.switchSize })
        for control in switches { Kit.click(control) }
        #expect(
            recorder.saved == [
                "restoreSessionOnStartup": .bool(false),
                "markClipboardItems": .bool(false), "showAvailableSpace": .bool(true),
                "leavesViewerInAnotherFolder": .bool(false),
            ])
        let reopen = try Kit.row("Reopen windows and tabs when Browsey starts", in: controller)
        #expect(
            reopen.descriptionText?.stringValue
                == "The windows and tabs that were open when you quit come back. Otherwise one window opens in Home.")
    }

    // Calculate folder sizes automatically is a choice of three, With Info Panel at first: each writes the
    // two keys it is kept in, Never both off; another window's choice of Always is shown.
    @Test func choosesWhenFolderSizesAreCalculatedFromItsPopUp() throws {
        let (controller, recorder) = Kit.make()
        let popup = try Kit.control("Calculate folder sizes automatically", SettingsPopup.self, in: controller)
        #expect(popup.itemTitles == ["With Info Panel", "Always", "Never"])
        #expect(popup.titleOfSelectedItem == "With Info Panel")
        popup.choose("always")
        #expect(recorder.patches.last == ["autoCalculateFolderSizesAlways": .bool(true)])
        popup.choose("never")
        #expect(
            recorder.patches.last
                == ["autoCalculateFolderSizes": .bool(false), "autoCalculateFolderSizesAlways": .bool(false)])
        popup.choose("infoPanel")
        #expect(recorder.patches.last == ["autoCalculateFolderSizes": .bool(true)])
        recorder.current.autoFolderSizeMode = .always
        controller.preferencesChanged(PreferencesChange(keys: [.autoCalculateFolderSizesAlways], senderID: 3))
        #expect(popup.titleOfSelectedItem == "Always")
    }

    @Test func choosesWhereNewWindowsAndTabsOpenFromItsPopUp() async throws {
        let (controller, recorder) = Kit.make()
        let popup = try Kit.control("New windows and tabs open in", SettingsFolderPopup.self, in: controller)
        #expect(popup.itemTitles == ["Current Folder", "Home", "", "Other…"])
        #expect(popup.titleOfSelectedItem == "Current Folder")
        #expect(popup.itemArray[2].isSeparatorItem)
        popup.choose(at: 1)
        #expect(recorder.patches.last == ["newWindowsOpenIn": .string("home")])
        #expect(popup.titleOfSelectedItem == "Home")
        // Choosing what is chosen changes nothing.
        let patches = recorder.patches.count
        popup.choose(at: 1)
        #expect(recorder.patches.count == patches)
        // Other… picks a folder, which then shows by its name above Other….
        recorder.pickedFolder = "/Users/someone/Work"
        popup.choose(at: 3)
        #expect(popup.titleOfSelectedItem == "Home")
        await Kit.settle()
        #expect(recorder.saved["newWindowsOpenIn"] == .string("other"))
        #expect(recorder.saved["newWindowsFolder"] == .string("/Users/someone/Work"))
        #expect(popup.itemTitles == ["Current Folder", "Home", "Work", "", "Other…"])
        #expect(popup.titleOfSelectedItem == "Work")
        #expect(recorder.folderPickerStarts == [nil])
        // Back to Current Folder, the folder kept for Other.
        popup.choose(at: 0)
        #expect(recorder.saved["newWindowsOpenIn"] == .string("currentFolder"))
        #expect(popup.itemTitles == ["Current Folder", "Home", "Work", "", "Other…"])
        // A cancelled picker changes nothing, and starts where the folder chosen is.
        recorder.pickedFolder = nil
        let before = recorder.patches.count
        popup.choose(at: 4)
        await Kit.settle()
        #expect(recorder.patches.count == before)
        #expect(recorder.folderPickerStarts == [nil, "/Users/someone/Work"])
        #expect(popup.titleOfSelectedItem == "Current Folder")
    }

    // MARK: Saving

    @Test func savesEditsAndShowsTheOnesMadeElsewhere() throws {
        let (controller, recorder) = Kit.make()
        // Loading is not written back.
        #expect(recorder.patches.isEmpty)
        let switches = views("settings.switch", in: controller.settingsView).compactMap { $0 as? SettingsSwitch }
        // Each edit changes the app's preferences, with only what it changed.
        Kit.click(switches[1])
        Kit.click(switches[0])
        #expect(recorder.patches == [["markClipboardItems": .bool(false)], ["restoreSessionOnStartup": .bool(false)]])
        // Another window's change is shown and not written back.
        #expect(!switches[2].isOn)
        recorder.current.showAvailableSpace = true
        controller.preferencesChanged(PreferencesChange(keys: [.showAvailableSpace], senderID: 3))
        #expect(switches[2].isOn)
        #expect(recorder.patches.count == 2)
        // The window's own change, told back to it, changes nothing.
        controller.preferencesChanged(PreferencesChange(keys: [.markClipboardItems], senderID: nil))
        #expect(!switches[1].isOn)
        #expect(recorder.patches.count == 2)
    }

    // MARK: Previews

    // Every kind shows its previews at first; a switch turns its kind off or on, the kinds kept in their own order,
    // and Restore Defaults turns every kind on again.
    @Test func eachKindsPreviewsHaveASwitch() throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        let switches = PreviewKind.allCases.compactMap {
            try? Kit.control($0.label, SettingsSwitch.self, in: controller)
        }
        // What the switches do is said first, under the title, above them.
        Kit.layout(controller)
        let note = try #require(views("settings.sectionNote", in: controller.settingsView).first)
        let section = try #require(note.superview as? SettingsSectionView)
        #expect(note.frame.maxY <= section.card.frame.minY)
        #expect(section.titleText.map { $0.frame.maxY <= note.frame.minY } == true)
        let allOn = { switches.allSatisfy { $0.isOn } }
        #expect(switches.count == PreviewKind.allCases.count)
        #expect(allOn())
        Kit.click(try Kit.control("Source code", SettingsSwitch.self, in: controller))
        Kit.click(try Kit.control("Text", SettingsSwitch.self, in: controller))
        #expect(recorder.saved["iconPreviewKindsOff"] == .array([.string("text"), .string("sourceCode")]))
        Kit.click(try Kit.control("Text", SettingsSwitch.self, in: controller))
        #expect(recorder.saved["iconPreviewKindsOff"] == .array([.string("sourceCode")]))
        let restore = try #require(
            Kit.button("Restore Defaults", in: controller.settingsView) as? SystemButton)
        Kit.click(restore)
        #expect(recorder.saved["iconPreviewKindsOff"] == .array([]))
        #expect(allOn())
    }

    // The format on the pictures of Preview Grid and Preview Rows is off at first, as a caption's name says it already;
    // its switch turns it on and off again.
    @Test func theFormatOnPicturesIsASwitchOffAtFirst() throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        let control = try Kit.control("Show the format on pictures", SettingsSwitch.self, in: controller)
        #expect(!control.isOn)
        Kit.click(control)
        #expect(recorder.saved["previewFormatBadges"] == .bool(true))
        Kit.click(control)
        #expect(recorder.saved["previewFormatBadges"] == .bool(false))
    }

    // The Viewer's physical-pixels zoom switch sits at the top of Previews, off at first.
    @Test func viewerZoomPhysicalPixelsSitsAtTheTopOfPreviews() throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        let control = try Kit.control("Use actual screen pixels for zoom", SettingsSwitch.self, in: controller)
        #expect(!control.isOn)
        Kit.click(control)
        #expect(recorder.saved["viewerZoomPhysicalPixels"] == .bool(true))
        Kit.click(control)
        #expect(recorder.saved["viewerZoomPhysicalPixels"] == .bool(false))
    }

    // Show HDR photos in HDR is in the Viewer group, on at first.
    @Test func showHDRPhotosInHDRIsOnAtFirst() throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        let control = try Kit.control("Show HDR photos in HDR", SettingsSwitch.self, in: controller)
        #expect(control.isOn)
        Kit.click(control)
        #expect(recorder.saved["viewerShowsHDR"] == .bool(false))
        Kit.click(control)
        #expect(recorder.saved["viewerShowsHDR"] == .bool(true))
    }

    // Settings → Previews ▸ Auto-Adjust: Whole frame at first, the exposure never written until chosen; Off dims the
    // exposure's choices and shows color and tone on.
    @Test func autoAdjustsChoicesSitUnderTheViewer() throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        let exposure = try Kit.control("Exposure", SettingsPopup.self, in: controller)
        #expect(exposure.itemTitles == ["Faces", "Whole frame", "Off"])
        #expect(exposure.titleOfSelectedItem == "Whole frame")
        let darken = try Kit.control("Darken", SettingsPopup.self, in: controller)
        #expect(darken.titleOfSelectedItem == "Only to save highlights")
        let compensation = try Kit.control("Compensation", SettingsPopup.self, in: controller)
        #expect(compensation.itemTitles == ["−1 EV", "−2/3 EV", "−1/3 EV", "0 EV", "+1/3 EV", "+2/3 EV", "+1 EV"])
        #expect(compensation.titleOfSelectedItem == "0 EV")
        let adjust = try Kit.control("Adjust", SettingsPopup.self, in: controller)
        #expect(adjust.itemTitles == ["RAW", "RAW, JPEG, HEIC and TIFF"])
        let colorAndTone = try Kit.control("Also adjust color and tone", SettingsSwitch.self, in: controller)
        #expect(colorAndTone.isOn && colorAndTone.isEnabled)
        Kit.click(colorAndTone)
        let saved = recorder.saved["viewerAutoAdjust"]?.object
        #expect(saved?["colorAndTone"] == .bool(false) && saved?["exposure"] == nil, "\(String(describing: saved))")
        exposure.choose("off")
        #expect(recorder.saved["viewerAutoAdjust"]?.object?["exposure"] == .string("off"))
        #expect(!compensation.isEnabled && !darken.isEnabled && !colorAndTone.isEnabled && colorAndTone.isOn)
        exposure.choose("faces")
        #expect(compensation.isEnabled && colorAndTone.isEnabled && !colorAndTone.isOn)
    }

    // A switch turned after the exposure was chosen stays as turned, on screen and saved, through the next choice.
    @Test func autoAdjustsSwitchKeepsItsValueAfterTheExposureChanges() throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        try Kit.control("Exposure", SettingsPopup.self, in: controller).choose("faces")
        let faces = try Kit.control(
            "Brighten faces even if the background turns white", SettingsSwitch.self, in: controller)
        Kit.click(faces)
        #expect(recorder.saved["viewerAutoAdjust"]?.object?["facesMayWhitenBackground"] == .bool(true))
        let shown = try Kit.control(
            "Brighten faces even if the background turns white", SettingsSwitch.self, in: controller)
        #expect(shown.isOn)
        try Kit.control("Adjust", SettingsPopup.self, in: controller).choose("rawJPEGAndHEIC")
        #expect(recorder.saved["viewerAutoAdjust"]?.object?["facesMayWhitenBackground"] == .bool(true))
        #expect(recorder.saved["viewerAutoAdjust"]?.object?["pictures"] == .string("rawJPEGAndHEIC"))
    }

    // Auto-Adjust Settings… on the Viewer's bar opens Settings on Previews with the Auto-Adjust section at the top,
    // from another tab, and again from the page scrolled elsewhere.
    @Test func settingsOpensAtAutoAdjust() throws {
        let (controller, _) = Kit.make(tab: .general)
        controller.show(section: .autoAdjust)
        #expect(controller.activeTab == .previews)
        Kit.layout(controller)
        let page = try Kit.page(controller)
        let auto = try #require(
            page.blocks.compactMap { $0 as? SettingsSectionView }.first { $0.titleText?.stringValue == "Auto-Adjust" })
        let clip = try #require(auto.enclosingScrollView?.contentView)
        let top = auto.convert(auto.bounds, to: clip.documentView).minY
        let most = max(0, (clip.documentView?.frame.height ?? 0) - clip.bounds.height)
        let expected = min(top - SettingsMetrics.pagePaddingTop, most)
        #expect(clip.bounds.minY > 0)
        #expect(abs(clip.bounds.minY - expected) < 1)
        clip.scroll(to: .zero)
        controller.show(section: .autoAdjust)
        #expect(abs(clip.bounds.minY - expected) < 1)
    }

    // The Viewer group comes first on the page, then Auto-Adjust, then Preview Grid and Preview Rows, then Icon
    // Previews, 20 apart as every group.
    @Test func theFormatOnPicturesComesAboveTheIconPreviews() throws {
        let (controller, _) = Kit.make(tab: .previews)
        Kit.layout(controller)
        let page = try Kit.page(controller)
        let sections = page.blocks.compactMap { $0 as? SettingsSectionView }
        #expect(
            sections.map { $0.titleText?.stringValue } == [
                "Viewer", "Auto-Adjust", "Preview Grid and Preview Rows", "Icon Previews",
            ])
        #expect(sections[0].frame.minY == 0)
        for index in 1..<sections.count {
            #expect(sections[index].frame.minY == sections[index - 1].frame.maxY + SettingsMetrics.sectionGap)
        }
        let zoom = try Kit.control("Use actual screen pixels for zoom", SettingsSwitch.self, in: controller)
        let format = try Kit.control("Show the format on pictures", SettingsSwitch.self, in: controller)
        let first = try Kit.control(PreviewKind.allCases[0].label, SettingsSwitch.self, in: controller)
        #expect(zoom.isDescendant(of: sections[0]))
        #expect(format.isDescendant(of: sections[2]))
        #expect(first.isDescendant(of: sections[3]))
    }

    // With no row selected (the selection cleared), ⌫, Return and Space act on no row; an arrow selects the first.
    @Test func keysActOnNoRowWhileNoneIsSelected() async throws {
        let preferences = AppPreferences.defaults(theme: .light).with {
            $0.openWithApplications = [
                OpenWithApplication(id: "a", appPath: "/Applications/Zed.app", appName: "Zed"),
                OpenWithApplication(id: "b", appPath: "/Applications/Nova.app", appName: "Nova"),
            ]
        }
        let (controller, recorder) = Kit.make(tab: .files, preferences: preferences)
        let apps = try Kit.list("First in Open With", in: controller)
        let start = Kit.names(apps)
        controller.window?.makeFirstResponder(apps.table)
        apps.table.deselectAll(nil)
        #expect(apps.selectedIndex == nil)
        recorder.pickedApplication = ApplicationSelection(appPath: "/Applications/Other.app", appName: "Other")
        apps.table.keyDown(with: Kit.key(Kit.backspace.0, code: Kit.backspace.1, window: controller.window))
        apps.table.keyDown(with: Kit.key(Kit.returnKey.0, code: Kit.returnKey.1, window: controller.window))
        await Kit.settle()
        #expect(Kit.names(apps) == start)
        #expect(recorder.saved["openWithApplications"] == nil)
        apps.table.keyDown(with: Kit.key(Kit.down.0, code: Kit.down.1, window: controller.window))
        #expect(apps.selectedIndex == 0)
    }

    // A picker that fails says so; a cancelled one changes nothing
    @Test func saysWhenAPickerCouldNotBeShown() async throws {
        let (controller, recorder) = Kit.make(tab: .files)
        recorder.pickerFails = true
        Kit.click(Kit.barButton("Add app to Open With", in: controller.settingsView))
        await Kit.settle()
        #expect(controller.settingsView.noticeText?.stringValue == "Couldn’t choose an app.")
    }

    // MARK: Search results' columns

    // No section has columns (the List's header chooses them) nor a row that sets the options searches start with,
    // which are the ones last chosen in a search field. There is no Browsing section: where favorites show is among the
    // folder tree's options.
    @Test func noSectionHasColumnsNorSearchOptions() throws {
        #expect(SettingsTab.allCases == [.general, .previews, .files, .shortcuts])
        for tab in SettingsTab.allCases {
            let (controller, recorder) = Kit.make(tab: tab)
            let titles = views("settings.row.title", in: controller.settingsView).compactMap {
                ($0 as? NSTextField)?.stringValue
            }
            for gone in ["Search in", "Match as", "Search subfolders", "Typing filters by", "Show favorites", "Sizes"] {
                #expect(!titles.contains(gone), "\(tab) \(gone)")
            }
            // The columns are chosen on the List's header, not here.
            #expect(!Kit.lists(in: controller).contains { $0.label.hasPrefix("Columns") })
            #expect(recorder.saved.isEmpty)
        }
    }

    // MARK: Files

    @Test func rendersAndUpdatesFileOpeningPreferences() throws {
        let (controller, recorder) = Kit.make(tab: .files)
        let titles = views("settings.row.title", in: controller.settingsView).compactMap {
            ($0 as? NSTextField)?.stringValue
        }
        #expect(
            titles == [
                "Double-click a file", "Return", "Open disk images and archives in", "Open or edit at most",
                "Text editor", "Terminal",
            ])
        // Opening Files is a grid: a column for the file views and one for Previews, a row for a double-click and
        // one for Return, and what always opens under it.
        let grid = try #require(
            views("settings.openingGrid", in: controller.settingsView).first as? SettingsOpeningGrid)
        #expect(grid.note.stringValue == "Apps, folders, installers, disk images and scripts always open.")
        #expect(grid.doubleClick[.files]?.value == "open" && grid.doubleClick[.previews]?.value == "viewer")
        #expect(grid.returnKey[.files]?.value == "rename" && grid.returnKey[.previews]?.value == "rename")
        #expect(grid.doubleClick[.files]?.itemTitles == ["Open with Its App", "Show in Viewer"])
        #expect(grid.returnKey[.previews]?.itemTitles == ["Rename", "Show in Viewer"])
        grid.doubleClick[.files]?.choose("viewer")
        grid.returnKey[.previews]?.choose("viewer")
        #expect(grid.doubleClick[.files]?.frame.minX == grid.returnKey[.files]?.frame.minX)
        #expect((grid.doubleClick[.files]?.frame.maxX ?? 0) < (grid.doubleClick[.previews]?.frame.minX ?? 0))
        try Kit.control("Open disk images and archives in", SettingsPopup.self, in: controller).choose("tab")
        let limit = try Kit.control("Open or edit at most", SettingsNumberField.self, in: controller)
        #expect(limit.field.stringValue == "5")
        // Not whole digits: the default; else brought into 1 to 50.
        limit.field.stringValue = "80"
        limit.commit()
        #expect(limit.field.stringValue == "50")
        limit.field.stringValue = "2.5"
        limit.commit()
        #expect(limit.field.stringValue == "5")
        limit.field.stringValue = " 12 "
        limit.commit()
        #expect(
            recorder.saved == [
                "doubleClickAction": .string("viewer"), "previewsReturnKeyAction": .string("viewer"),
                "diskImageOpensIn": .string("tab"),
                "openItemLimit": .number(12),
            ])
    }

    // Typed and left, the limit is committed whatever its number formatter makes of the text.
    @Test func theItemLimitIsCommittedWhenTheFieldIsLeft() throws {
        let (controller, recorder) = Kit.make(tab: .files)
        let window = try #require(controller.window)
        let limit = try Kit.control("Open or edit at most", SettingsNumberField.self, in: controller)
        for (typed, shown) in [("2.5", "5"), ("80", "50"), ("7", "7")] {
            #expect(window.makeFirstResponder(limit.field))
            let editor = try #require(window.firstResponder as? NSTextView)
            editor.string = typed
            #expect(window.makeFirstResponder(nil))
            #expect(limit.field.stringValue == shown)
        }
        #expect(recorder.patches.compactMap { $0["openItemLimit"] } == [.number(50), .number(7)])
    }

    @Test func choosesTheTerminalAppFromItsPopUpOrGoesBackToTheDefault() async throws {
        let (controller, recorder) = Kit.make(tab: .files)
        let terminal = try Kit.control("Terminal", SettingsAppPopup.self, in: controller)
        #expect(terminal.application.appName == "Terminal")
        #expect(terminal.itemTitles == ["Terminal", "", "Choose…"])
        #expect(terminal.titleOfSelectedItem == "Terminal")
        #expect(terminal.itemArray[1].isSeparatorItem)
        recorder.pickedApplication = ApplicationSelection(appPath: "/Applications/iTerm.app", appName: "iTerm")
        terminal.choose(at: 2)
        // The button goes on showing the app in use while the picker is open.
        #expect(terminal.titleOfSelectedItem == "Terminal")
        await Kit.settle()
        #expect(terminal.application.appName == "iTerm")
        #expect(recorder.saved["terminalApp"]?["appName"] == .string("iTerm"))
        #expect(terminal.itemTitles == ["iTerm", "Terminal", "", "Choose…"])
        #expect(terminal.titleOfSelectedItem == "iTerm")
        // Choosing the app in use changes nothing; choosing the default clears the custom app.
        let patches = recorder.patches.count
        terminal.choose(at: 0)
        #expect(recorder.patches.count == patches)
        terminal.choose(at: 1)
        #expect(recorder.saved["terminalApp"] == .null)
        #expect(terminal.application.appName == "Terminal")
        #expect(terminal.itemTitles == ["Terminal", "", "Choose…"])
        // A cancelled picker changes nothing.
        recorder.pickedApplication = nil
        let editor = try Kit.control("Text editor", SettingsAppPopup.self, in: controller)
        editor.choose(at: 2)
        await Kit.settle()
        #expect(editor.application.appName == "TextEdit")
        #expect(editor.titleOfSelectedItem == "TextEdit")
    }

    @Test func editsTheAppsAlwaysInOpenWithByTheirIDs() async throws {
        let apps = [
            OpenWithApplication(id: "a", appPath: "/Applications/Zed.app", appName: "Zed"),
            OpenWithApplication(id: "b", appPath: "/Applications/Gone.app", appName: "Gone"),
        ]
        let preferences = AppPreferences.defaults(theme: .light).with { $0.openWithApplications = apps }
        let recorderMissing: Set<DiskPath> = ["/Applications/Gone.app"]
        let (controller, recorder) = Kit.make(tab: .files, preferences: preferences)
        recorder.missing = recorderMissing
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        await Kit.settle()
        Kit.layout(controller)
        let list = try Kit.list("First in Open With", in: controller)
        #expect(Kit.names(list) == ["Zed", "Gone"])
        #expect(list.rows.map(\.spec.missing) == [false, true])
        #expect(list.rows[1].pathText.stringValue == "Not found · /Applications/Gone.app")
        list.select(1)
        list.move(1, to: 0)
        #expect(recorder.saved["openWithApplications"]?.array?.map { $0["id"] } == [.string("b"), .string("a")])
        recorder.pickedApplication = ApplicationSelection(appPath: "/Applications/Nova.app", appName: "Nova")
        Kit.click(Kit.barButton("Change Gone", in: controller.settingsView))
        await Kit.settle()
        #expect(Kit.names(list) == ["Nova", "Zed"])
        Kit.click(Kit.barButton("Add app to Open With", in: controller.settingsView))
        await Kit.settle()
        #expect(Kit.names(list) == ["Nova", "Zed", "Nova"])
        let ids = recorder.saved["openWithApplications"]?.array?.compactMap { $0["id"]?.string } ?? []
        #expect(ids.count == 3 && Set(ids).count == 3 && ids[2].hasPrefix("open-with-"))
        list.select(0)
        Kit.click(Kit.barButton("Remove Nova", in: controller.settingsView))
        #expect(Kit.names(list) == ["Zed", "Nova"])
    }

    @Test func rowsCountTheirLine() throws {
        let (controller, _) = Kit.make(tab: .files)
        let rows = views("settings.row", in: controller.settingsView).compactMap { $0 as? SettingsRowView }
        let editor = try #require(rows.first { $0.titleText.stringValue == "Text editor" })
        #expect(editor.frame.height == 41)
        #expect(editor.control.frame.minY == 8)
        #expect(editor.titleText.frame.minY == 12.5)
        let terminal = try #require(rows.first { $0.titleText.stringValue == "Terminal" })
        #expect(terminal.frame.height == 40)
    }

    // A list row's name starts its gap after the control before it.
    @Test func aListRowsNameStartsAfterItsLeadingControl() throws {
        let preferences = AppPreferences.defaults(theme: .light).with {
            $0.openWithApplications = [OpenWithApplication(id: "a", appPath: "/Applications/Zed.app", appName: "Zed")]
        }
        let (controller, _) = Kit.make(tab: .files, preferences: preferences)
        let apps = try Kit.list("First in Open With", in: controller)
        let names = views("settings.list.name", in: apps).compactMap { $0 as? FlushTextField }
        let name = try #require(names.first)
        let row = try #require(name.superview as? SettingsListRow)
        let leading = try #require(row.spec.leading)
        #expect(name.frame.minX == leading.frame.maxX + SettingsMetrics.listRowGap)
    }

    // The Files tab, row by row, with its app menu.
    @Test func laysTheFilesTabOutWithItsAppMenuFoundRowByRow() throws {
        let (controller, _) = Kit.make(tab: .files)
        // The number sits right-aligned in a field 48 wide that reads whole numbers.
        let limit = try Kit.control("Open or edit at most", SettingsNumberField.self, in: controller)
        limit.layoutSubtreeIfNeeded()
        #expect(limit.field.alignment == .right)
        #expect(limit.field.frame.minX == 0 && limit.field.frame.width == 48)
        #expect((limit.field.formatter as? NumberFormatter)?.allowsFloats == false)
        // An empty First in Open With is its bar at the top of a row that keeps the 40 every row has; the note
        // comes 6 under that.
        let groups = views("settings.group", in: controller.settingsView).compactMap { $0 as? SettingsSectionView }
        let openWith = try #require(groups.first { $0.titleText?.stringValue == "First in Open With" })
        let list = try Kit.list("First in Open With", in: controller)
        #expect(list.rows.isEmpty)
        #expect(list.frame == NSRect(x: 0, y: 0, width: openWith.card.frame.width, height: 28))
        #expect(openWith.card.frame.height == 40)
        // The bar's controls, + and − as one segmented control, are centred under its top line.
        #expect(list.bar.subviews.count == 2 && list.bar.subviews.first is NSSegmentedControl)
        #expect(list.bar.subviews.allSatisfy { abs($0.frame.midY - 14.5) <= 0.5 })
        // The app menu's items, the chosen one first, with the app's icon.
        let editor = try Kit.control("Text editor", SettingsAppPopup.self, in: controller)
        #expect(editor.itemTitles == ["TextEdit", "", "Choose…"])
        #expect(editor.titleOfSelectedItem == "TextEdit")
        #expect(editor.itemArray[0].image != nil && editor.itemArray[2].image == nil)
    }
}

extension AppPreferences {
    /// These preferences with a change.
    func with(_ change: (inout AppPreferences) -> Void) -> AppPreferences {
        var copy = self
        change(&copy)
        return copy
    }
}
