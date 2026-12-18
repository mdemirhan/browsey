import Foundation

/// Which paths a command acts on, from which pane has the keyboard.
public enum ShortcutTargets {
    public struct Selection: Equatable, Sendable {
        public var focusedPane: FocusedPane?
        public var lastFocusedPane: FocusedPane?
        public var contextMenuPaths: [DiskPath]
        public var selectedContentPaths: [DiskPath]
        public var selectedTreePath: DiskPath?
        public var currentPath: DiskPath?

        public init(
            focusedPane: FocusedPane? = nil, lastFocusedPane: FocusedPane? = nil, contextMenuPaths: [DiskPath] = [],
            selectedContentPaths: [DiskPath] = [], selectedTreePath: DiskPath? = nil, currentPath: DiskPath? = nil
        ) {
            self.focusedPane = focusedPane
            self.lastFocusedPane = lastFocusedPane
            self.contextMenuPaths = contextMenuPaths
            self.selectedContentPaths = selectedContentPaths
            self.selectedTreePath = selectedTreePath
            self.currentPath = currentPath
        }
    }

    public static func openInTerminalPaths(_ input: Selection) -> [DiskPath] {
        if !input.contextMenuPaths.isEmpty {
            return input.contextMenuPaths
        }
        let activePane = input.focusedPane ?? input.lastFocusedPane
        if activePane == .tree {
            if let tree = input.selectedTreePath, !tree.string.isEmpty {
                return [tree]
            }
            return input.currentPath.map { [$0] } ?? []
        }
        if !input.selectedContentPaths.isEmpty {
            return input.selectedContentPaths
        }
        return input.currentPath.map { [$0] } ?? []
    }
}
