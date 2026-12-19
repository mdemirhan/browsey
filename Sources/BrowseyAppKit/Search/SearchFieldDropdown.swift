// The list of what the word at the caret of the toolbar's search field can be: just under the field, lined up with it,
// inside the window. It is there only while the field has the keyboard and the word at the caret has something to
// offer.
import AppKit
import BrowseyFoundation

@MainActor
final class SearchFieldDropdown {
    /// Its shadow is the panel's: one of the view's own would be cut at the panel's edges.
    let view = SearchSuggestionsView(floating: false, identifier: "searchSuggestions")
    /// A window of its own over the window, as the system tab bar is drawn over anything in the window's content: a
    /// list there would start under the tab bar, far from the field.
    private let panel: NSPanel
    /// Gap between the field's bottom and the list, and between the list and the window's edges.
    static let gap = 6.0
    static let minWidth = 300.0
    /// The look the list was last given.
    private var shownTheme: Theme?

    init() {
        // Borderless, it never takes the keyboard from the field, and a click on a row leaves the window active.
        panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = view
    }

    var isShown: Bool { panel.parent != nil }
    var suggestions: SearchQuerySuggestions? { isShown ? view.suggestions : nil }

    /// Shows `suggestions` under `field`, its left edge on the field's, inside the window.
    func show(_ suggestions: SearchQuerySuggestions, under field: NSView) {
        guard let window = field.window else {
            hide()
            return
        }
        view.show(suggestions)
        // The list is made with its pane, and shows in the look the app has now: light or dark and the accent may
        // have changed since, while it was open too.
        let theme = AppearanceModel.shared.theme
        if panel.parent !== window || shownTheme != theme {
            view.applyTheme(theme)
            panel.appearance = window.effectiveAppearance
            shownTheme = theme
        }
        let fieldInWindow = field.convert(field.bounds, to: nil)
        let windowWidth = window.frame.width
        // A short window has the rows scroll.
        let top = fieldInWindow.minY - Self.gap
        let height = view.height(fitting: max(80, top - Self.gap))
        let width = min(
            max(view.preferredWidth(height: height), Self.minWidth, fieldInWindow.width), windowWidth - 2 * Self.gap)
        let x = max(Self.gap, min(fieldInWindow.minX, windowWidth - Self.gap - width))
        let frame = window.convertToScreen(NSRect(x: x, y: top - height, width: width, height: height))
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
            panel.invalidateShadow()
        }
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        view.needsDisplay = true
    }

    func hide() {
        guard isShown else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        // Shown again, the list starts afresh: a row highlighted before it closed isn't one Return would take.
        view.show(nil)
    }
}
