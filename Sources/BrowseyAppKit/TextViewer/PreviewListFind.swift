import AppKit
import BrowseyFoundation

/// Finds in the table of a CSV file's Preview or the tree of a JSON file's: the cells or the values that hold what is
/// looked for, without regard to case or accents, each marked, the one shown selected and brought into view. The
/// search runs off the main thread, as a table of a million rows takes seconds to go through; a search asked for since
/// takes its place.
@MainActor
final class PreviewListFind<Match: Hashable & Sendable>: ViewerFinding {
    /// What looks, given what is looked for, and when to stop: made from what the view shows now, nil with nothing.
    typealias Search = @Sendable (_ query: String, _ isCancelled: @Sendable () -> Bool) -> [Match]?

    private let search: () -> Search?
    /// The match shown brought into view, and the marks drawn again.
    private let reveal: (Match) -> Void
    private let repaint: () -> Void
    private(set) var matches: [Match] = []
    private(set) var marked: Set<Match> = []
    private(set) var matchIndex: Int?
    private(set) var isFinding = false
    var matchCount: Int { matches.count }
    var onFindChange: () -> Void = {}
    private var searching: Task<Void, Never>?
    /// What was looked for last, to look for again in what is shown next (an edit, or the next file).
    private(set) var query: String?

    init(search: @escaping () -> Search?, reveal: @escaping (Match) -> Void, repaint: @escaping () -> Void) {
        self.search = search
        self.reveal = reveal
        self.repaint = repaint
    }

    /// The match shown, if any.
    var shown: Match? { matchIndex.map { matches[$0] } }

    func find(_ text: String) {
        stopFinding()
        guard !text.isEmpty, let search = search() else {
            onFindChange()
            return
        }
        query = text
        isFinding = true
        onFindChange()
        let cancel = ReadCancel()
        searching = Task { [weak self] in
            let found = await withTaskCancellationHandler {
                await BlockingWork.runUnlessCancelled { search(text, { cancel.isCancelled }) }
            } onCancel: {
                cancel.cancel()
            }
            guard let self, !Task.isCancelled, let found = found ?? nil else { return }
            self.matches = found
            self.marked = Set(found)
            self.matchIndex = found.isEmpty ? nil : 0
            self.isFinding = false
            self.repaint()
            if let shown = self.shown { self.reveal(shown) }
            self.onFindChange()
        }
    }

    func stepMatch(forward: Bool) {
        guard !matches.isEmpty else {
            NSSound.beep()
            return
        }
        matchIndex = matchIndex.map { ($0 + (forward ? 1 : -1) + matches.count) % matches.count } ?? 0
        repaint()
        if let shown { reveal(shown) }
        onFindChange()
    }

    func stopFinding() {
        searching?.cancel()
        searching = nil
        let hadMarks = !marked.isEmpty
        matches = []
        marked = []
        matchIndex = nil
        isFinding = false
        query = nil
        if hadMarks { repaint() }
    }

    /// What is shown changed (an edit, read again): what was looked for is looked for in it.
    func contentChanged() {
        guard let query else { return }
        find(query)
    }

    /// Whether `text` holds `query` as find looks for it.
    nonisolated static func holds(_ text: String, _ query: String) -> Bool {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
