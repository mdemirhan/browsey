// One tab's Activity list under the ring at the end of its toolbar's title
import AppKit
import BrowseyFoundation

/// One tab's Activity list: it opens under the title's ring, follows what runs while open, and closes on Escape or a
/// press outside it. What ends while it is open keeps its row, so it stays open with nothing left running.
@MainActor
final class TabActivity {
    private weak var tab: (any ToolbarListHost)?
    private(set) var view: ActivityView?
    private var list: ToolbarListPopover?
    private var observer: NSObjectProtocol?
    private let center: ActivityCenter

    init(tab: any ToolbarListHost, center: ActivityCenter = .shared) {
        self.tab = tab
        self.center = center
    }

    var isOpen: Bool { view != nil }

    func toggle(from button: NSView) {
        if isOpen {
            close()
        } else {
            open(from: button)
        }
    }

    private func open(from button: NSView) {
        center.refresh()
        guard let tab, let window = tab.window, !center.items.isEmpty else { return }
        tab.closeClipboardList()
        tab.closeUndoHistoryList()
        AppMenuPresenter.shared.close()
        let view = ActivityView(items: center.items)
        view.onStop = { [center] item in center.stop(item) }
        view.outcome = { [center] item in center.outcome(of: item) }
        self.view = view
        let list = ToolbarListPopover(
            content: view, size: view.listSize, key: { [weak self] event in self?.key(event) ?? false },
            dismiss: { [weak self] in self?.close() })
        self.list = list
        list.show(from: button, in: window)
        observer = NotificationCenter.default.addObserver(
            forName: ActivityCenter.changed, object: center, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.changed() } }
    }

    func close() {
        guard view != nil else { return }
        view = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        list?.close()
        list = nil
    }

    /// What runs changed: the list shows it, each row where it was.
    private func changed() {
        guard let view else { return }
        view.update(center.items)
        view.layoutSubtreeIfNeeded()
        list?.setSize(view.listSize)
    }

    /// Escape closes the list; the other keys go on to the window.
    private func key(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53, event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else {
            return false
        }
        close()
        return true
    }
}
