// Checks command availability against the command-availability golden
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFoundation

struct CommandAvailabilityGoldenTests {
    struct Shortcut: Codable, Sendable {
        let actionNoticeOpen: Bool
        let copyPasteModalOpen: Bool
        let focusedPane: String?
        let locationSheetOpen: Bool
        let mainView: String
        let selectedTreeTargetKind: String?
    }

    struct Entry: Codable, Sendable {
        let path: String
        let kind: String
    }

    struct Input: Codable, Sendable {
        let shortcut: Shortcut
        let currentPath: String
        let selectedPaths: [String]
        let entries: [Entry]
        /// Whether the list shows anything. A window gives the rules only the selected entries, so a case says it
        /// apart from them.
        let listShowsItems: Bool
        let selectedEntry: Entry?
        let selectedTreeTargetPath: String?
        let clipboardHasItems: Bool
        let pasteDestinationPath: String?
        let isSearchMode: Bool
        let openItemLimit: Int
        let writeOperationLocked: Bool
        let textEditing: Bool
        let focusedPane: String?
        let lastFocusedPane: String?
        let contextMenuPaths: [String]
        let canGoBack: Bool?
        let canGoForward: Bool?
        let hasCachedSearch: Bool?
        let tabCount: Int?
        let trashPath: String?
        let homePath: String?
        let trashIsEmpty: Bool?
        let ejectTargetPath: String?
    }

    struct Output: Codable, Equatable, Sendable {
        let disabled: [String]
        let newTab: String?
        let favorite: String?
        let showInFinder: [String]
        let calculateSize: [String]
        let openTerminal: [String]
    }

    static func pane(_ name: String?) -> FocusedPane? { name.flatMap { FocusedPane(rawValue: $0) } }

    static func entry(_ entry: Entry) -> CommandEntry {
        CommandEntry(path: DiskPath(entry.path), kind: EntryKind(rawValue: entry.kind) ?? .other)
    }

    static func run(_ input: Input) -> Output {
        let shortcut = ShortcutContext(
            actionNoticeOpen: input.shortcut.actionNoticeOpen, copyPasteModalOpen: input.shortcut.copyPasteModalOpen,
            focusedPane: pane(input.shortcut.focusedPane), locationSheetOpen: input.shortcut.locationSheetOpen,
            mainView: MainView(rawValue: input.shortcut.mainView) ?? .explorer,
            selectedTreeTargetKind: input.shortcut.selectedTreeTargetKind.flatMap {
                SelectedTreeTargetKind(rawValue: $0)
            })
        let context = CommandAvailabilityContext(
            shortcutContext: shortcut, currentPath: input.currentPath.isEmpty ? nil : DiskPath(input.currentPath),
            selectedPathsInViewOrder: input.selectedPaths.map(DiskPath.init),
            activeContentEntries: input.entries.map(entry), listShowsItems: input.listShowsItems,
            hasSelectedEntry: input.selectedEntry != nil,
            selectedTreeTargetPath: input.selectedTreeTargetPath.map(DiskPath.init),
            clipboardHasItems: input.clipboardHasItems,
            pasteDestinationPath: input.pasteDestinationPath.map(DiskPath.init), isSearchMode: input.isSearchMode,
            openItemLimit: input.openItemLimit, writeOperationLocked: input.writeOperationLocked,
            canGoBack: input.canGoBack, canGoForward: input.canGoForward, hasCachedSearch: input.hasCachedSearch,
            tabCount: input.tabCount, trashPath: input.trashPath.map(DiskPath.init),
            // The golden file writes no home as an empty path.
            homePath: input.homePath.flatMap { $0.isEmpty ? nil : DiskPath($0) },
            trashIsEmpty: input.trashIsEmpty, ejectTargetPath: input.ejectTargetPath.map(DiskPath.init))
        let state = ApplicationMenuState.build(
            viewMode: .list, sortBy: .name, foldersFirst: true, hiddenFilesShown: false, folderTreeOpen: true,
            infoPanelOpen: false, favoriteIsSet: false, textEditing: input.textEditing,
            canRun: { CommandAvailability.canRun($0, context) })
        let target = CommandAvailability.TargetContext(context)
        let selection = ShortcutTargets.Selection(
            focusedPane: pane(input.focusedPane), lastFocusedPane: pane(input.lastFocusedPane),
            contextMenuPaths: input.contextMenuPaths.map(DiskPath.init),
            selectedContentPaths: input.selectedPaths.map(DiskPath.init),
            selectedTreePath: input.selectedTreeTargetPath.map(DiskPath.init),
            currentPath: input.currentPath.isEmpty ? nil : DiskPath(input.currentPath))
        return Output(
            // Duplicate Tab and the size commands are left out: the golden never names them. A set, so by name: a
            // command added or moved in the table changes no case.
            disabled: state.disabledCommands.filter { !Self.notInTheGolden.contains($0) }.map(\.rawValue).sorted(),
            newTab: CommandAvailability.newTabTargetPath(target)?.string,
            favorite: CommandAvailability.favoriteTargetPath(target)?.string,
            showInFinder: CommandAvailability.showInFinderPaths(target).map(\.string),
            calculateSize: CommandAvailability.calculateSizePaths(target).map(\.string),
            openTerminal: ShortcutTargets.openInTerminalPaths(selection).map(\.string))
    }

    private static let notInTheGolden: Set<AppCommand> = [.duplicateTab, .increaseSize, .decreaseSize, .resetSize]

    @Test func commandAvailabilityMatchesTheGoldenFile() throws {
        let cases: [GoldenCase<Input, Output>] = try GoldenChanges.load(suite: "command-availability")
        #expect(cases.count == 24)
        Golden.expectMatches(cases) { Self.run($0) }
    }
}
