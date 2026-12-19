// What every scroll view's tests check of the system's two scroller styles, and the guard that none forces one
import AppKit
import Foundation
import ObjectiveC
import Testing

@testable import BrowseyAppKit

/// The system's scroll bars as a scroll view's tests see them. A scroller of the legacy style (System Settings ▸
/// Appearance ▸ Show scroll bars: Always, or Automatically with a mouse connected) takes its width from the content
/// while it shows; an overlay one takes none. The system switches every scroll view of the app when the setting changes
/// while it runs: a test does the same with `switchTo`, and then lets the window lay out only what that asked for.
@MainActor
enum ScrollerStyles {
    /// Every scroll view under `view`, itself included, in the order the view tree holds them.
    static func scrollViews(in view: NSView) -> [NSScrollView] {
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView { found.append(scroll) }
            for child in view.subviews { walk(child) }
        }
        walk(view)
        return found
    }

    /// Runs `body` once as each of the system's settings opens the app with: overlay scroll bars, then legacy ones
    /// (Show scroll bars: Always). Every scroll view `body` makes starts with that style, whatever this Mac's setting
    /// is, so a view made with either is checked on any Mac. `body` runs on the main thread without a pause, so no other
    /// test makes a scroll view meanwhile.
    static func eachOpening(_ body: @MainActor (NSScroller.Style) throws -> Void) rethrows {
        for style in [NSScroller.Style.overlay, .legacy] {
            try opening(with: style) { try body(style) }
        }
    }

    /// `body`, with the system's style taken to be `style` (`NSScroller.preferredScrollerStyle`) while it runs.
    static func opening<T>(with style: NSScroller.Style, _ body: () throws -> T) rethrows -> T {
        let selector = #selector(getter: NSScroller.preferredScrollerStyle)
        guard let method = class_getClassMethod(NSScroller.self, selector) else { return try body() }
        let system = method_getImplementation(method)
        let chosen: @convention(block) (AnyObject) -> Int = { _ in style.rawValue }
        method_setImplementation(method, imp_implementationWithBlock(chosen))
        defer { method_setImplementation(method, system) }
        return try body()
    }

    /// Switches every scroll view under `root` to `style`, as the system does when its setting changes, then lays out
    /// what the switch marked for layout, and nothing a test lays out by hand: a view that missed the change shows.
    static func switchTo(_ style: NSScroller.Style, in root: NSView) {
        for scroll in scrollViews(in: root) {
            scroll.scrollerStyle = style
            scroll.tile()
        }
        settle(root)
    }

    /// Lays out what is marked for layout, a few rounds, as a window does over its next turns: a scroller that came
    /// with one round's content narrows the next.
    static func settle(_ root: NSView) {
        for _ in 0..<4 {
            root.layoutSubtreeIfNeeded()
            for scroll in scrollViews(in: root) { scroll.tile() }
        }
        root.layoutSubtreeIfNeeded()
    }

    /// Whether a vertical scroller of the legacy style shows on `scroll`.
    static func showsLegacyScroller(_ scroll: NSScrollView) -> Bool {
        scroll.scrollerStyle == .legacy && scroll.hasVerticalScroller && scroll.verticalScroller?.isHidden == false
    }

    /// What doesn't fit what its scroll view shows: a scroll view that scrolls only up and down whose content isn't
    /// exactly as wide as what it shows (wider scrolls sideways by the scroller and cuts what is at its right; narrower
    /// leaves a gap), and one that scrolls only sideways whose content isn't exactly as tall. One line for each.
    static func misfits(in root: NSView) -> [String] {
        scrollViews(in: root).compactMap { scroll in
            guard let document = scroll.documentView else { return nil }
            let clip = shownSize(scroll)
            let name =
                scroll.accessibilityIdentifier().isEmpty ? "\(type(of: scroll))" : scroll.accessibilityIdentifier()
            if scroll.hasVerticalScroller, !scroll.hasHorizontalScroller,
                abs(document.frame.width - clip.width) > 0.5
            {
                return "\(name): content \(document.frame.width) wide where it shows \(clip.width)"
            }
            if scroll.hasHorizontalScroller, !scroll.hasVerticalScroller,
                abs(document.frame.height - clip.height) > 0.5
            {
                return "\(name): content \(document.frame.height) tall where it shows \(clip.height)"
            }
            return nil
        }
    }

    /// What a scroll view shows of its content: its clip view, less the room the clip keeps at its edges (the Viewer's
    /// line numbers, beside the text).
    static func shownSize(_ scroll: NSScrollView) -> NSSize {
        let clip = scroll.contentView
        let insets = clip.contentInsets
        return NSSize(
            width: clip.bounds.width - insets.left - insets.right,
            height: clip.bounds.height - insets.top - insets.bottom)
    }

    /// What of a scroll view's content reaches past what it shows at the right, in a scroll view that scrolls only up
    /// and down: a row or a label cut under a legacy scroller. One line for each.
    static func overhangs(in scroll: NSScrollView) -> [String] {
        guard let document = scroll.documentView, !scroll.hasHorizontalScroller else { return [] }
        let width = shownSize(scroll).width
        return document.subviews.compactMap { view in
            guard !view.isHidden, view.frame.maxX > width + 0.5 else { return nil }
            return "\(type(of: view)) ends at \(view.frame.maxX) where it shows \(width)"
        }
    }

    /// The views under `root`, itself included, still marked for layout once it was laid out: a view that marks itself
    /// again as it lays out would go on laying out at every pass of the window. One line for each.
    static func stillNeedingLayout(in root: NSView) -> [String] {
        var found: [String] = []
        func walk(_ view: NSView) {
            if view.needsLayout {
                let name = view.accessibilityIdentifier().isEmpty ? "\(type(of: view))" : view.accessibilityIdentifier()
                found.append(name)
            }
            for child in view.subviews { walk(child) }
        }
        walk(root)
        return found
    }

    /// Checks `root` with each style in turn, switched on the same live view as the system switches it: legacy, then
    /// overlay, then legacy again, so a view that sized itself once for one style and never again shows. `scrolls`
    /// says the content outgrows its view, so a legacy scroller must show.
    static func check(_ root: NSView, scrolls: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) {
        check(root, scrolls: scrolls, sourceLocation: sourceLocation) { _ in }
    }

    /// `check`, and `each` checks what more a test asks of the view after each switch.
    static func check(
        _ root: NSView, scrolls: Bool = true, sourceLocation: SourceLocation = #_sourceLocation,
        each: @MainActor (NSScroller.Style) throws -> Void
    ) rethrows {
        for style in [NSScroller.Style.legacy, .overlay, .legacy] {
            switchTo(style, in: root)
            #expect(
                stillNeedingLayout(in: root).isEmpty, "still to lay out: \(stillNeedingLayout(in: root))",
                sourceLocation: sourceLocation)
            let shown = scrollViews(in: root)
            #expect(!shown.isEmpty, "no scroll view", sourceLocation: sourceLocation)
            if scrolls, style == .legacy {
                #expect(
                    shown.contains(where: showsLegacyScroller), "no legacy scroller shows",
                    sourceLocation: sourceLocation)
            }
            #expect(
                misfits(in: root).isEmpty, "\(style == .legacy ? "legacy" : "overlay"): \(misfits(in: root))",
                sourceLocation: sourceLocation)
            try each(style)
        }
    }
}

/// No scroll view forces a style, and every one the app makes is one its tests check with both.
@Suite struct ScrollerStyleGuardTests {
    /// The app's Swift sources, found from this file.
    private static var sources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    }

    private static func swiftFiles() throws -> [(name: String, text: String)] {
        let root = sources
        let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var files: [(String, String)] = []
        for case let url as URL in walker where url.pathExtension == "swift" {
            files.append(
                (
                    url.path.replacingOccurrences(of: root.path + "/", with: ""),
                    try String(contentsOf: url, encoding: .utf8)
                ))
        }
        return files.sorted { $0.0 < $1.0 }
    }

    // The system's setting decides: a scroll view given a style of its own ignores it from launch, and keeps the
    // style it was given until the setting changes, so two windows can differ.
    @Test func noScrollViewIsGivenAStyleOfItsOwn() throws {
        let setting = try Regex(#"scrollerStyle\s*=[^=]"#)
        let forced = try Self.swiftFiles().flatMap { file in
            file.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
                let code = line.split(separator: "//", maxSplits: 1).first.map(String.init) ?? ""
                return code.contains(setting) ? "\(file.name):\(index + 1)" : nil
            }
        }
        #expect(forced.isEmpty, "\(forced)")
    }

    /// Every file that makes a scroll view, each checked with both styles by its own suite. A new one fails this until
    /// it is checked too and named here.
    static let checked: Set<String> = [
        "BrowseyAppKit/Activity/ActivityView.swift",
        "BrowseyAppKit/BatchRename/BatchRenamePreviewView.swift",
        "BrowseyAppKit/Content/CompactList/CompactListViewController.swift",
        "BrowseyAppKit/Content/FilterChoicesPopover.swift",
        "BrowseyAppKit/Content/ItemGrid.swift",
        "BrowseyAppKit/Content/ItemGridPane.swift",
        "BrowseyAppKit/Content/List/ListViewController.swift",
        "BrowseyAppKit/Content/TagsPopover.swift",
        "BrowseyAppKit/CopyPaste/CopyPasteSheetView.swift",
        "BrowseyAppKit/Dialogs/AlertCard.swift",
        "BrowseyAppKit/Dialogs/CommandPaletteBox.swift",
        "BrowseyAppKit/Dialogs/GoToFolderBox.swift",
        "BrowseyAppKit/Help/HelpView.swift",
        "BrowseyAppKit/InfoPanel/ImageMetadataPopover.swift",
        "BrowseyAppKit/InfoPanel/InfoPanelView.swift",
        "BrowseyAppKit/PathBar/PathEditor.swift",
        "BrowseyAppKit/Search/AdvancedSearchBox.swift",
        "BrowseyAppKit/Search/SearchSuggestionsView.swift",
        "BrowseyAppKit/Settings/SettingsView.swift",
        "BrowseyAppKit/Sidebar/FavoriteIconPopover.swift",
        "BrowseyAppKit/Sidebar/SidebarListView.swift",
        "BrowseyAppKit/UndoHistory/UndoHistoryView.swift",
        "BrowseyAppKit/Viewer/Pictures/FilmstripView.swift",
        "BrowseyAppKit/Viewer/ViewerController.swift",
        "BrowseyAppKit/Viewer/ViewerImageView.swift",
        "BrowseyAppKit/Viewer/ViewerMarkdownPreview.swift",
        "BrowseyAppKit/Viewer/ViewerPDFView.swift",
        "BrowseyAppKit/Viewer/ViewerTablePreview.swift",
        "BrowseyAppKit/Viewer/ViewerTextView.swift",
        "BrowseyAppKit/Viewer/ViewerTreePreview.swift",
        "BrowseyAppKit/Windows/FolderViewPopover.swift",
        "BrowseyAppKit/Windows/SavedViewSheet.swift",
        "BrowseyAppKit/Windows/SavedViewsPane.swift",
        "BrowseyAppKit/Windows/ViewsWindow.swift",
        "BrowseyAppKit/Windows/WindowViewOptionsSheet.swift",
    ]

    @Test func everyFileThatMakesAScrollViewIsChecked() throws {
        let making = try Regex(
            #"NSScrollView\(|class \w+: (NSScrollView|PDFView)\b|= \w*ScrollView\(\)|PDFView\(|makeScrollView\(\) ->"#)
        let makers = Set(try Self.swiftFiles().filter { $0.text.contains(making) }.map(\.name))
        #expect(
            makers.subtracting(Self.checked).isEmpty,
            "made and not checked: \(makers.subtracting(Self.checked).sorted())")
        #expect(
            Self.checked.subtracting(makers).isEmpty,
            "checked and not made: \(Self.checked.subtracting(makers).sorted())")
    }
}
