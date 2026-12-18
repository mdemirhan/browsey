// Checks that Markdown's Preview lets go of what it was making as its viewer goes
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// A viewer as the Preview sees it.
@MainActor
private final class PreviewViewer: ViewerMarkdownPreviewHost {
    var showingNumber = 1
    var changes = 0
    let settings = ViewerSettings()
    var currentTheme: ViewerTheme { settings.theme(appAppearance: .light) }
    let timers: any TimerScheduling = TestTimers()
    let previewSource = "# Notes\n"
    let previewFileURL: URL? = URL(fileURLWithPath: "/tmp/notes.md")
}

/// A making held until it is cancelled, and whether it was.
private final class Cancelled: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var held: CheckedContinuation<Void, Never>?
    var value: Bool { lock.withLock { cancelled } }

    /// Waits until cancelled.
    func hold() async {
        await withCheckedContinuation { continuation in
            let goesOn = lock.withLock {
                if cancelled { return true }
                held = continuation
                return false
            }
            if goesOn { continuation.resume() }
        }
    }

    func set() {
        let waiting = lock.withLock {
            cancelled = true
            defer { held = nil }
            return held
        }
        waiting?.resume()
    }
}

@MainActor
struct ViewerMarkdownPreviewTests {
    // A tab closed while its Preview is being made, from the one begun as the Viewer view came up: the making stops,
    // rather than going on off the main thread for a viewer that is gone.
    @Test func aPreviewBeingMadeStopsAsItsViewerGoes() async throws {
        let viewer = PreviewViewer()
        let cancelled = Cancelled()
        // A making that never ends unless cancelled, as a large file's would take its time.
        let making = Task<MarkdownPreview?, Never> {
            await withTaskCancellationHandler {
                await cancelled.hold()
                return nil
            } onCancel: {
                cancelled.set()
            }
        }
        defer { making.cancel() }
        var preview: ViewerMarkdownPreview? = ViewerMarkdownPreview()
        preview?.host = viewer
        preview?.willShow(
            ahead: ViewerPreviewAhead(
                text: viewer.previewSource, theme: viewer.currentTheme, fontSize: viewer.settings.fontSize,
                file: try #require(viewer.previewFileURL), making: making),
            heading: nil)
        preview?.render(keepingWhatShows: false)
        #expect(!cancelled.value)
        preview = nil
        #expect(await waitUntil { cancelled.value })
    }
}
