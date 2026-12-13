// Settings → Previews says what the previews kept on disk take, and clears them
import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct SettingsCachedPreviewsTests {
    private typealias Kit = SettingsTestKit

    // The row says what the previews kept on disk take once it is read, and Clear removes them: the row then says none
    // are kept and Clear is off, as it is while there are none.
    @Test func clearRemovesThePreviewsKeptOnDisk() async throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        recorder.cachedPreviewsBytes = 512_000_000
        let row = try Kit.row("Previews kept on disk", in: controller)
        let clear = try #require(row.control as? SettingsButton)
        #expect(!clear.isEnabled)
        #expect(await waitUntil { clear.isEnabled })
        let size = ByteCountFormatter.string(fromByteCount: 512_000_000, countStyle: .file)
            .replacingOccurrences(of: " ", with: "\u{00A0}")
        #expect(row.descriptionText?.stringValue.hasSuffix("They take \(size).") == true)
        #expect(clear.accessibilityLabel() == "Clear cached previews")

        clear.performClick(nil)
        #expect(!clear.isEnabled)
        #expect(await waitUntil { row.descriptionText?.stringValue.hasSuffix("None are kept now.") == true })
        #expect(recorder.cachedPreviewsCleared == 1)
        #expect(!clear.isEnabled)
        // A click while it is off does nothing.
        clear.performClick(nil)
        await Kit.settle()
        #expect(recorder.cachedPreviewsCleared == 1)
    }

    // With none kept, the row says so and Clear stays off.
    @Test func withNoneKeptClearStaysOff() async throws {
        let (controller, _) = Kit.make(tab: .previews)
        let row = try Kit.row("Previews kept on disk", in: controller)
        #expect(await waitUntil { row.descriptionText?.stringValue.hasSuffix("None are kept now.") == true })
        #expect((row.control as? SettingsButton)?.isEnabled == false)
    }

    // The size keeps its number and unit together, and before it is read the row says only what is kept.
    @Test func theDescriptionSaysWhatIsKeptAndWhatItTakes() {
        let what = SettingsPageView.cachedPreviewsDescription(bytes: nil)
        #expect(what.contains("Previews of a disk that isn’t encrypted stay after you eject it."))
        #expect(SettingsPageView.cachedPreviewsDescription(bytes: 0) == what + " None are kept now.")
        let taken = SettingsPageView.cachedPreviewsDescription(bytes: 2_500_000)
        #expect(taken.hasPrefix(what + " They take 2.5\u{00A0}MB."))
    }
}
