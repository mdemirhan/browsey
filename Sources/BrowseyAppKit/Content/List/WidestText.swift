// The widest of many texts in one font, measured off the main thread on several cores
import AppKit
import CoreText
import os

/// How wide the widest of `texts` is in `font`, as `NSString.size(withAttributes:)` measures each on one line: Size All
/// Columns to Fit and a separator's double-click measure every row's value of a column, tens of thousands in a large
/// folder, which took a second on the main thread. The texts are measured through Core Text, whose functions may be
/// called from any thread, in pieces on as many cores as there are.
struct WidestText: @unchecked Sendable {
    // Unchecked: the font is a `CTFont`, which is immutable, and Core Text may use it from any thread; the texts are
    // values.
    private let font: CTFont
    let texts: [String]

    init(_ texts: some Collection<String>, font: NSFont) {
        self.font = font as CTFont
        // A text that comes back (a kind, a size, a date) is measured once.
        self.texts = Array(Set(texts))
    }

    /// The width of `text` on one line, as `NSString.size(withAttributes: [.font: font])` gives it.
    static func width(_ text: String, font: CTFont) -> Double {
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [.font: font]) as CFAttributedString)
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    /// The widest; 0 with no texts.
    func widest() -> Double {
        let pieces = min(texts.count, max(1, ProcessInfo.processInfo.activeProcessorCount))
        guard pieces > 1 else { return widest(piece: 0, of: 1) }
        let widest = OSAllocatedUnfairLock(initialState: 0.0)
        DispatchQueue.concurrentPerform(iterations: pieces) { piece in
            let mine = self.widest(piece: piece, of: pieces)
            widest.withLock { $0 = max($0, mine) }
        }
        return widest.withLock { $0 }
    }

    /// The widest of every `pieces`th text from the `piece`th.
    private func widest(piece: Int, of pieces: Int) -> Double {
        var widest = 0.0
        for index in stride(from: piece, to: texts.count, by: pieces) {
            widest = max(widest, Self.width(texts[index], font: font))
        }
        return widest
    }
}
