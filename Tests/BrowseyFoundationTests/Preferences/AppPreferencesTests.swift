import Foundation
import Testing

@testable import BrowseyFoundation

struct AppPreferencesTests {
    // Calculate folder sizes automatically is one choice kept in two keys: the one a 3.3 build reads, and Always beside
    // it. Each of the four pairs a file can hold reads as a choice; each choice writes both, Never both off, so a 3.3
    // build turning the setting on again gives "while the Info panel is open", not Always; and through the edits the
    // windows make, both keys are written.
    @Test func folderSizesAutomaticallyIsOneChoiceInTwoKeys() throws {
        func read(_ preferences: String) throws -> AppPreferences {
            let text = "{\"preferences\": {\(preferences)}}"
            return try #require(try AppStateReader.read(data: Data(text.utf8), defaults: .defaults()).preferences)
        }
        // A file written by 3.3, with the one key, or none.
        #expect(try read("").autoFolderSizeMode == .infoPanel)
        #expect(try read(#""autoCalculateFolderSizes": true"#).autoFolderSizeMode == .infoPanel)
        #expect(try read(#""autoCalculateFolderSizes": false"#).autoFolderSizeMode == .never)
        // Both keys: Always only with the first on.
        #expect(
            try read(#""autoCalculateFolderSizes": true, "autoCalculateFolderSizesAlways": true"#).autoFolderSizeMode
                == .always)
        let off = try read(#""autoCalculateFolderSizes": false, "autoCalculateFolderSizesAlways": true"#)
        #expect(off.autoFolderSizeMode == .never)
        // Read as it is, not set right: 3.3 turning it on again from here gives Always back, as chosen last.
        #expect(off.autoCalculateFolderSizesAlways)
        var preferences = AppPreferences.defaults()
        for (mode, pair) in [
            (AutoFolderSizeMode.always, (true, true)), (.never, (false, false)), (.infoPanel, (true, false)),
        ] {
            preferences.autoFolderSizeMode = mode
            #expect(preferences.autoCalculateFolderSizes == pair.0, "\(mode)")
            #expect(preferences.autoCalculateFolderSizesAlways == pair.1, "\(mode)")
        }
        var edited = EditedPreferences(.defaults())
        edited.autoFolderSizeMode = .always
        #expect(edited.preferences.autoFolderSizeMode == .always)
        #expect(edited.written == [.autoCalculateFolderSizesAlways])
        edited.autoFolderSizeMode = .never
        #expect(edited.preferences.autoCalculateFolderSizes == false)
        #expect(edited.preferences.autoCalculateFolderSizesAlways == false)
        #expect(Set(edited.written) == [.autoCalculateFolderSizes, .autoCalculateFolderSizesAlways])
    }

    @Test func clampsNumericPreferencesAndRoundsToWholePixels() {
        #expect(AppPreferenceLimits.clampPaneWidth(279.6, 200...320) == 280)
        #expect(AppPreferenceLimits.clampPaneWidth(99.2, 200...320) == 200)
        #expect(AppPreferenceLimits.clampOpenItemLimit(0.3) == 1)
        #expect(AppPreferenceLimits.clampOpenItemLimit(51.2) == 50)
    }

    @Test func clampsDetailColumnWidthsUsingPerColumnLimits() {
        #expect(AppPreferenceLimits.clampDetailColumnWidth(.name, 999.8) == 1000)
        #expect(AppPreferenceLimits.clampDetailColumnWidth(.size, 10) == DetailColumnKey.size.widthLimits.lowerBound)
        #expect(
            AppPreferenceLimits.clampDetailColumnWidth(.permissions, 400)
                == DetailColumnKey.permissions.widthLimits.upperBound)
        #expect(AppPreferenceLimits.clampSearchColumnWidth(.folder, 10) == 80)
        #expect(AppPreferenceLimits.clampSearchColumnWidth(.folder, 4000) == 1000)
    }

    // A new install follows the accent of System Settings; Blue, the app's own, is the first color offered
    @Test func defaultsToTheSystemAccentAndOffersBlueFirst() {
        let options = AppPreferenceLimits.accentOptions
        #expect(options[0].value == "#007aff")
        #expect(options[0].label == "Blue")
        #expect(AppPreferenceLimits.blueAccent == "#007aff")
        #expect(AppPreferenceLimits.defaultAccent == "system")
        #expect(AppPreferences.defaults().accent == AppPreferenceLimits.defaultAccent)
        #expect(!options.map(\.value).contains(AppPreferenceLimits.systemAccent))
        #expect(Set(options.map(\.value)).count == options.count)
        #expect(options.count == 9)
    }

    @Test func shipsExpectedDefaultsForThePersistedPreferenceShape() {
        let defaults = AppPreferences.defaults()
        #expect(defaults.theme == .auto)
        #expect(defaults.accent == "system")
        #expect(defaults.viewMode == .icons)
        #expect(defaults.searchViewMode == .details)
        #expect(defaults.sortBy == .name)
        #expect(defaults.sortDirection == .asc)
        #expect(defaults.foldersFirst)
        #expect(!defaults.singleClickExpandTreeItems)
        #expect(defaults.terminalApp == nil)
        #expect(defaults.openWithApplications == [])
        #expect(
            defaults.detailColumns
                == DetailColumnVisibility(modified: true, size: true, kind: true, created: false, permissions: false))
        #expect(
            defaults.detailColumnWidths
                == DetailColumnWidths(name: 320, modified: 152, size: 108, kind: 148, created: 152, permissions: 108))
        #expect(
            defaults.detailColumnOrder == [
                .modified, .created, .lastOpened, .added, .dateTaken, .size, .kind, .category, .tags, .permissions,
            ])
        // The Category column is there to choose, hidden until it is; it starts narrower than Kind.
        #expect(!defaults.detailColumns.category && !defaults.searchColumns.category)
        #expect(defaults.detailColumnWidths.category == 120 && defaults.searchColumnWidths.category == 120)
        #expect(
            defaults.searchColumns
                == SearchColumnVisibility(
                    folder: true, modified: true, size: true, kind: false, created: false, permissions: false))
        #expect(
            defaults.searchColumnOrder == [
                .folder, .modified, .created, .lastOpened, .added, .dateTaken, .size, .kind, .category, .tags,
                .permissions,
            ])
        #expect(defaults.searchColumnWidths.name == 300)
        #expect(defaults.searchColumnWidths.folder == 240)
        #expect(defaults.restoreSessionOnStartup)
        #expect(defaults.newWindowsOpenIn == .currentFolder)
        #expect(defaults.newWindowsFolder == nil)
        #expect(defaults.markClipboardItems)
        #expect(defaults.autoCalculateFolderSizes)
        // Folder sizes are measured by themselves while the Info panel is open, as before Always.
        #expect(defaults.autoFolderSizeMode == .infoPanel)
        #expect(!defaults.propertiesOpen)
        #expect(defaults.folderTreeOpen)
        #expect(defaults.topToolbarItems == ToolbarItems.defaultTopItems)
        #expect(
            defaults.defaultTextEditor
                == ApplicationSelection(appPath: "/System/Applications/TextEdit.app", appName: "TextEdit"))
        #expect(defaults.diskImageOpensIn == .window)
        #expect(defaults.returnKeyAction == .rename)
        #expect(defaults.openItemLimit == 5)
        #expect(defaults.includeHidden == false)
        #expect(defaults.searchPatternMode == .text)
        #expect(defaults.searchMatchScope == .name)
        #expect(defaults.searchRecursive)
        #expect(defaults.searchSkipGitFolders)
        #expect(defaults.searchResultsSortBy == .path)
        #expect(defaults.searchResultsSortDirection == .asc)
        #expect(defaults.treeWidth == 280)
        #expect(defaults.inspectorWidth == 320)
        #expect(defaults.openTabs == [])
        #expect(defaults.activeTabIndex == 0)
        #expect(defaults.treeRootPath == nil)
        #expect(defaults.lastVisitedPath == nil)
        #expect(defaults.lastVisitedFavoritePath == nil)
        #expect(defaults.favorites == [])
        #expect(defaults.favoritesPlacement == .integrated)
        #expect(defaults.favoritesExpanded)
        #expect(defaults.locationsExpanded)
        #expect(!defaults.favoritesInitialized)
        #expect(defaults.shortcutOverrides == [:])
    }

    @Test func resolvesAutoToLightOrDarkFromTheMacOSAppearance() {
        #expect(AppPreferenceLimits.resolveEffectiveTheme(.auto, systemPrefersDark: false) == .light)
        #expect(AppPreferenceLimits.resolveEffectiveTheme(.auto, systemPrefersDark: true) == .dark)
        #expect(AppPreferenceLimits.resolveEffectiveTheme(.dark, systemPrefersDark: false) == .dark)
        #expect(AppPreferenceLimits.resolveEffectiveTheme(.light, systemPrefersDark: true) == .light)
    }

    @Test func savedColumnOrdersDropUnknownOrDuplicateKeysAndAppendNewColumns() {
        let order = JSONNode.array(["size", "size", "name", "bogus", "modified"].map(JSONNode.string) + [.number(5)])
        #expect(
            AppPreferenceLimits.normalizeDetailColumnOrder(order) == [
                .size, .modified, .created, .lastOpened, .added, .dateTaken, .kind, .category, .tags, .permissions,
            ])
        #expect(AppPreferenceLimits.normalizeDetailColumnOrder(nil) == AppPreferenceLimits.defaultDetailColumnOrder)
        #expect(
            AppPreferenceLimits.normalizeDetailColumnOrder(.string("size"))
                == AppPreferenceLimits.defaultDetailColumnOrder)
        let search = JSONNode.array(["kind", "folder"].map(JSONNode.string))
        #expect(
            AppPreferenceLimits.normalizeSearchColumnOrder(search) == [
                .kind, .folder, .modified, .created, .lastOpened, .added, .dateTaken, .size, .category, .tags,
                .permissions,
            ])
    }

    @Test func acceptsAnAccentAsSixHexDigitsAndWritesItInLowerCase() {
        #expect(AppPreferenceLimits.normalizeAccentColor(" #ABCDEF ") == "#abcdef")
        #expect(AppPreferenceLimits.normalizeAccentColor("#12345") == nil)
        #expect(AppPreferenceLimits.normalizeAccentColor("#1234567") == nil)
        #expect(AppPreferenceLimits.normalizeAccentColor("123456") == nil)
        #expect(AppPreferenceLimits.normalizeAccentColor("#12345g") == nil)
        #expect(AppPreferenceLimits.normalizeAccentColor("system") == nil)
    }

    // A saved accent is System or a color; a saved color is kept as it is, Blue included
    @Test func acceptsTheSystemAccentOrAColor() {
        #expect(AppPreferenceLimits.normalizeAccent("system") == "system")
        #expect(AppPreferenceLimits.normalizeAccent(" System ") == "system")
        #expect(AppPreferenceLimits.normalizeAccent("#007AFF") == "#007aff")
        #expect(AppPreferenceLimits.normalizeAccent(" #ABCDEF ") == "#abcdef")
        for rejected in ["", "systemblue", "sys tem", "auto", "#12345", "blue"] {
            #expect(AppPreferenceLimits.normalizeAccent(rejected) == nil, "\(rejected)")
        }
    }

    @Test func aWindowKeepsNineteenSessionKeysOfItsOwn() {
        #expect(WindowSession.keys.count == 19)
        #expect(PreferenceKey.openTabs.isWindowSessionKey)
        // The List's column widths are each pane's, kept in its tab, not the window's.
        #expect(!PreferenceKey.detailColumnWidths.isWindowSessionKey)
        #expect(!PreferenceKey.searchColumnWidths.isWindowSessionKey)
        #expect(!PreferenceKey.theme.isWindowSessionKey)
        let encoded = (try? JSONNode.of(AppPreferences.defaults().windowSession))?.object ?? [:]
        #expect(Set(encoded.keys) == Set(WindowSession.keys.map(\.rawValue)))
        // Every preference key is listed.
        let preferenceKeys = (try? JSONNode.of(AppPreferences.defaults()))?.object ?? [:]
        #expect(Set(preferenceKeys.keys) == Set(PreferenceKey.allCases.map(\.rawValue)))
        #expect(PreferenceKey.allCases.count == 92)
    }

    // Every kind shows its previews at first, as in Finder; the kinds turned off are read back known ones only, each
    // once, and a value that isn't a list is none.
    @Test func theKindsWithoutPreviewsAreReadKnownOnesOnce() throws {
        #expect(AppPreferences.defaults().iconPreviewKindsOff.isEmpty)
        let read = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"iconPreviewKindsOff": ["text", "comics", "sourceCode", "text", 4]}"#.utf8)),
            defaults: .defaults())
        #expect(read.iconPreviewKindsOff == [.text, .sourceCode])
        let wrong = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"iconPreviewKindsOff": "text"}"#.utf8)), defaults: .defaults())
        #expect(wrong.iconPreviewKindsOff.isEmpty)
        #expect(!PreferenceKey.iconPreviewKindsOff.isWindowSessionKey)
    }

    // The Compact List's width is kept within 160…600; a missing one is the default.
    @Test func theCompactListWidthIsKeptWithinItsLimits() throws {
        #expect(AppPreferences.defaults().compactListWidth == 292)
        func read(_ json: String) throws -> Int {
            PreferencesSanitizer.sanitize(try JSONNode.parse(Data(json.utf8)), defaults: .defaults()).compactListWidth
        }
        #expect(try read(#"{"compactListWidth": 9000}"#) == 600)
        #expect(try read(#"{"compactListWidth": 12.4}"#) == 160)
        #expect(try read(#"{"compactListWidth": "wide"}"#) == 292)
        // A retired name is not read.
        #expect(try read(#"{"compactListWidths": {"standard": 200}}"#) == 292)
        #expect(!PreferenceKey.compactListWidth.isWindowSessionKey)
        #expect(PreferenceKey.retired.isSuperset(of: ["compactListWidths", "searchCompactListWidths", "density"]))
    }

    // The Icons view's icon size goes from 32 to 128 in steps of 8; a missing one is 64.
    @Test func theIconSizeIsKeptInStepsWithinItsLimits() throws {
        #expect(AppPreferences.defaults().iconSize == 64)
        let read = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"iconSize": 99}"#.utf8)), defaults: .defaults())
        #expect(read.iconSize == 96)
        let retired = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"iconSizes": {"standard": 96}}"#.utf8)), defaults: .defaults())
        #expect(retired.iconSize == 64)
        let named = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"iconSize": 500, "searchIconSize": 40}"#.utf8)), defaults: .defaults())
        #expect(named.iconSize == 128 && named.searchIconSize == 40)
        #expect(PreferenceKey.retired.isSuperset(of: ["iconSizes", "searchIconSizes"]))
        #expect(AppPreferenceLimits.clampIconSize(75.9) == 72)
        #expect(AppPreferenceLimits.clampIconSize(76) == 80)
        // The slider's column width goes in steps of 40, within 160 to 600.
        #expect(AppPreferenceLimits.stepCompactListWidth(279) == 280)
        #expect(AppPreferenceLimits.stepCompactListWidth(299.9) == 280)
        #expect(AppPreferenceLimits.stepCompactListWidth(300) == 320)
        #expect(AppPreferenceLimits.stepCompactListWidth(150) == 160)
        #expect(AppPreferenceLimits.stepCompactListWidth(615) == 600)
        #expect(!PreferenceKey.iconSize.isWindowSessionKey)
    }

    @Test func previewSizesAreKeptPerLayoutFrom64To512InStepsOf8() throws {
        #expect(AppPreferences.defaults().previewPointSizes == PreviewSizes(grid: 160, rows: 192))
        #expect(AppPreferences.defaults().searchPreviewSizes == .defaults)
        let read = PreferencesSanitizer.sanitize(
            try JSONNode.parse(
                Data(
                    #"{"previewPointSizes": {"grid": 300, "rows": 3}}"#
                        .utf8)),
            defaults: .defaults())
        #expect(read.previewPointSizes.grid == 304)
        #expect(read.previewPointSizes.rows == 64)
        let numbers = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"previewPointSizes": {"grid": 300, "rows": 9000}}"#.utf8)),
            defaults: .defaults())
        #expect(numbers.previewPointSizes == PreviewSizes(grid: 304, rows: 512))
        #expect(!PreferenceKey.previewPointSizes.isWindowSessionKey)
        // A retired name is not read.
        let counted = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"previewCounts": {"standard": 4, "finder": 1}}"#.utf8)), defaults: .defaults())
        #expect(counted.previewPointSizes == .defaults)
        #expect(PreferenceKey.retired.isSuperset(of: ["previewCounts", "searchPreviewCounts"]))
    }

    // A layout's size the file doesn't have, or has wrongly, is the other layout's, then the default.
    @Test func aMissingLayoutsSizeIsTheOtherLayoutsThenTheDefault() throws {
        let read = PreferencesSanitizer.sanitize(
            try JSONNode.parse(
                Data(
                    #"{"previewPointSizes": {"grid": 240, "rows": null}}"#
                        .utf8)),
            defaults: .defaults())
        #expect(read.previewPointSizes.grid == 240)
        #expect(read.previewPointSizes.rows == 240)
        let rowsOnly = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"previewPointSizes": {"rows": 400}}"#.utf8)),
            defaults: .defaults())
        #expect(rowsOnly.previewPointSizes == PreviewSizes(grid: 400, rows: 400))
        // What is no record at all is the default.
        let none = PreferencesSanitizer.sanitize(
            try JSONNode.parse(Data(#"{"previewPointSizes": 300}"#.utf8)), defaults: .defaults())
        #expect(none.previewPointSizes == .defaults)
    }

    // Written as each layout's own, and read back the same.
    @Test func previewSizesAreWrittenPerLayout() throws {
        var preferences = AppPreferences.defaults()
        preferences.previewPointSizes.rows = 320
        let node = preferences.node(.previewPointSizes)
        #expect(node.object?["grid"]?.number == 160)
        #expect(node.object?["rows"]?.number == 320)
        #expect(PreviewSizes.sanitize(node, .defaults) == preferences.previewPointSizes)
    }

    // Each preview view's captions are read part by part, one the file doesn't know as it first is. Each view's
    // background is its own, Window at first.
    @Test func thePreviewsLookAndTheBackgroundAreReadPartByPart() throws {
        let defaults = AppPreferences.defaults()
        #expect(defaults.previewLooks == PreviewLooks.defaults)
        #expect(defaults.previewLooks.rows == PreviewLook(caption: .name, captionPlace: .under))
        #expect(defaults.previewLooks.grid.background == .window && defaults.previewLooks.rows.background == .window)
        let read = PreferencesSanitizer.sanitize(
            try JSONNode.parse(
                Data(
                    #"{"previewLooks": {"grid": {"caption": "nope", "captionPlace": "over", "background": "neutralGrey"}}, "searchPreviewLooks": 3}"#
                        .utf8)), defaults: .defaults())
        #expect(read.previewLooks.grid == PreviewLook(caption: .name, captionPlace: .over, background: .neutralGrey))
        #expect(read.previewLooks.rows == PreviewLooks.defaults.rows)
        #expect(read.searchPreviewLooks == defaults.searchPreviewLooks)
        let own = PreferencesSanitizer.sanitize(
            try JSONNode.parse(
                Data(
                    #"{"previewLooks": {"grid": {"background": "neutralGrey"}, "rows": {"background": "pink"}}}"#
                        .utf8)), defaults: .defaults())
        #expect(own.previewLooks.grid.background == .neutralGrey && own.previewLooks.rows.background == .window)
        let rows = PreferencesSanitizer.sanitize(
            try JSONNode.parse(
                Data(
                    #"{"viewMode": "previewRows", "previewLooks": {"rows": {"caption": "details"}}, "previewSidecars": {"grid": "files"}}"#
                        .utf8)), defaults: .defaults())
        #expect(rows.viewMode == .previewRows)
        #expect(rows.previewLooks.rows.caption == .details && rows.previewLooks.grid == PreviewLooks.defaults.grid)
        #expect(rows.previewSidecars == PreviewSidecars(grid: .files, rows: .fold))
        #expect(!PreferenceKey.previewLooks.isWindowSessionKey)
        #expect(PreferenceKey.retired.contains("pictureBackground"))
    }

    @Test func filesRoundTripWithTheSameJSONKeys() throws {
        var preferences = AppPreferences.defaults(theme: .dark)
        preferences.terminalApp = ApplicationSelection(appPath: "/Applications/iTerm.app", appName: "iTerm")
        preferences.openTabs = [
            OpenTabPreference(
                path: "/Users/me", treeRootPath: nil, favoritePath: nil, viewMode: .list, searchViewMode: .details,
                sortBy: .size, sortDirection: .desc, includeHidden: true, foldersFirst: false, favoritesExpanded: true,
                locationsExpanded: false)
        ]
        let state = AppState(
            preferences: preferences,
            windows: [
                StoredExplorerWindow(
                    id: "window-1", bounds: StoredWindowState(x: 5, width: 900, height: 700, maximized: true),
                    session: preferences.windowSession)
            ])
        let data = try JSONEncoder().encode(state)
        let read = try AppStateReader.read(data: data, defaults: .defaults(theme: .dark))
        #expect(read == state)
        // Missing values are written as null.
        let json = try #require(try JSONNode.parse(data).object?["preferences"]?.object)
        #expect(json["treeRootPath"] == JSONNode.null)
        #expect(json["terminalApp"]?.object?["appName"] == JSONNode.string("iTerm"))
        #expect(json["openTabs"]?.array?.first?.object?["favoritePath"] == JSONNode.null)
    }
}
