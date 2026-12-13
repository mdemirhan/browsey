// Settings → Previews says what the previews kept on disk take, and clears them
import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct SettingsCachedPreviewsTests {
    private typealias Kit = SettingsTestKit
    private typealias Known = SettingsPageView.CachedPreviews

    private func description(_ row: SettingsRowView) -> String { row.descriptionText?.stringValue ?? "" }

    // The row says what the previews kept on disk take once it is read, and Clear removes them: the row says so while
    // they go, with Clear off, then that none are kept, Clear off as while there are none.
    @Test func clearRemovesThePreviewsKeptOnDisk() async throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        recorder.cachedPreviewsBytes = 512_000_000
        let gate = AsyncGate()
        recorder.cachedPreviewsClearGate = gate
        let row = try Kit.row("Previews kept on disk", in: controller)
        let clear = try #require(row.control as? SettingsButton)
        #expect(!clear.isEnabled)
        #expect(description(row) == SettingsPageView.cachedPreviewsDescription(.reading))
        #expect(await waitUntil { clear.isEnabled })
        #expect(description(row) == SettingsPageView.cachedPreviewsDescription(.taking(512_000_000)))
        #expect(clear.accessibilityLabel() == "Clear cached previews")

        clear.performClick(nil)
        #expect(!clear.isEnabled)
        #expect(description(row) == SettingsPageView.cachedPreviewsDescription(.clearing))
        // Settings back in front meanwhile reads nothing over it.
        controller.settingsView.page?.readCachedPreviewsSize()
        await Kit.settle()
        #expect(description(row) == SettingsPageView.cachedPreviewsDescription(.clearing))
        gate.open()
        #expect(await waitUntil { description(row) == SettingsPageView.cachedPreviewsDescription(.taking(0)) })
        #expect(recorder.cachedPreviewsCleared == 1)
        #expect(!clear.isEnabled)
        // A click while it is off does nothing.
        clear.performClick(nil)
        await Kit.settle()
        #expect(recorder.cachedPreviewsCleared == 1)
        // Previews kept since, seen as Settings comes back to the front.
        recorder.cachedPreviewsBytes = 1_000
        controller.settingsView.page?.readCachedPreviewsSize()
        #expect(await waitUntil { clear.isEnabled })
    }

    // A clear that leaves some says so, with what is left, and Clear stays on to try again; a size that can't be read
    // says so, and Clear is on.
    @Test func aClearThatLeavesSomeSaysSo() async throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        recorder.cachedPreviewsBytes = 4_000_000
        recorder.cachedPreviewsLeft = 1_000_000
        let row = try Kit.row("Previews kept on disk", in: controller)
        let clear = try #require(row.control as? SettingsButton)
        #expect(await waitUntil { clear.isEnabled })
        clear.performClick(nil)
        let left = SettingsPageView.cachedPreviewsDescription(.taking(1_000_000, clearFailed: true))
        #expect(await waitUntil { description(row) == left })
        #expect(left.contains("Some couldn’t be removed."))
        #expect(clear.isEnabled)

        // A clear that fails with nothing left it can count still says so, and Clear stays on.
        recorder.cachedPreviewsLeft = 0
        clear.performClick(nil)
        #expect(
            await waitUntil {
                description(row) == SettingsPageView.cachedPreviewsDescription(.taking(0, clearFailed: true))
            })
        #expect(description(row).hasSuffix("Some couldn’t be removed."))
        #expect(clear.isEnabled)

        recorder.cachedPreviewsBytes = nil
        controller.settingsView.page?.readCachedPreviewsSize()
        // The last clear left some, which is still said.
        #expect(
            await waitUntil {
                description(row) == SettingsPageView.cachedPreviewsDescription(.unknown(clearFailed: true))
            })
        #expect(clear.isEnabled)
    }

    // A clear that left some is said until one doesn't, on the page made again after another tab was chosen too, and a
    // page made while a clear goes on says so until it is done.
    @Test func aFailedClearIsSaidOnThePageMadeAgain() async throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        recorder.cachedPreviewsBytes = 4_000
        recorder.cachedPreviewsLeft = 0
        let gate = AsyncGate()
        recorder.cachedPreviewsClearGate = gate
        let clear = try #require(try Kit.row("Previews kept on disk", in: controller).control as? SettingsButton)
        #expect(await waitUntil { clear.isEnabled })
        clear.performClick(nil)
        #expect(await waitUntil { recorder.cachedPreviewsClearing })
        controller.settingsView.select(tab: .general)
        controller.settingsView.select(tab: .previews)
        Kit.layout(controller)
        let row = try Kit.row("Previews kept on disk", in: controller)
        #expect(description(row) == SettingsPageView.cachedPreviewsDescription(.clearing))
        gate.open()
        let failed = SettingsPageView.cachedPreviewsDescription(.taking(0, clearFailed: true))
        #expect(await waitUntil { description(row) == failed })
        controller.settingsView.page?.readCachedPreviewsSize()
        await Kit.settle()
        #expect(description(row) == failed)
        #expect((row.control as? SettingsButton)?.isEnabled == true)
    }

    // The page opening and Settings coming to the front at once read the size once; a later look reads it again.
    @Test func theSizeIsReadOnceAtATime() async throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        recorder.cachedPreviewsBytes = 1_000
        controller.settingsView.page?.readCachedPreviewsSize()
        controller.settingsView.page?.readCachedPreviewsSize()
        let clear = try #require(try Kit.row("Previews kept on disk", in: controller).control as? SettingsButton)
        #expect(await waitUntil { clear.isEnabled })
        #expect(recorder.cachedPreviewsReads == 1)
        controller.settingsView.page?.readCachedPreviewsSize()
        #expect(await waitUntil { recorder.cachedPreviewsReads == 2 })
    }

    // None on disk yet with some being written (a write waiting on a share, say): the row says so and Clear is on, as
    // they will be kept.
    @Test func noneOnDiskYetWithSomeBeingWrittenKeepsClearOn() async throws {
        let (controller, recorder) = Kit.make(tab: .previews)
        recorder.cachedPreviewsWriting = true
        let row = try Kit.row("Previews kept on disk", in: controller)
        let writing = SettingsPageView.cachedPreviewsDescription(.writing)
        #expect(await waitUntil { description(row) == writing })
        #expect(writing.hasSuffix(" Some are being kept now."))
        #expect((row.control as? SettingsButton)?.isEnabled == true)
    }

    // With none kept, the row says so and Clear stays off.
    @Test func withNoneKeptClearStaysOff() async throws {
        let (controller, _) = Kit.make(tab: .previews)
        let row = try Kit.row("Previews kept on disk", in: controller)
        #expect(await waitUntil { description(row).hasSuffix("None are kept now.") })
        #expect((row.control as? SettingsButton)?.isEnabled == false)
    }

    // The size keeps its number and unit together, in this Mac's own format; before it is read the row says only what
    // is kept.
    @Test func theDescriptionSaysWhatIsKeptAndWhatItTakes() {
        let what = SettingsPageView.cachedPreviewsDescription(.reading)
        #expect(what.contains("Previews of a disk that isn’t encrypted stay after you eject it."))
        #expect(SettingsPageView.cachedPreviewsDescription(.taking(0)) == what + " None are kept now.")
        let size = ByteCountFormatter.string(fromByteCount: 2_500_000, countStyle: .file)
            .replacingOccurrences(of: " ", with: "\u{00A0}")
        #expect(!size.contains(" "))
        #expect(SettingsPageView.cachedPreviewsDescription(.taking(2_500_000)) == what + " They take \(size).")
        #expect(
            SettingsPageView.cachedPreviewsDescription(.taking(2_500_000, clearFailed: true))
                == what + " Some couldn’t be removed. They take \(size).")
        #expect(SettingsPageView.cachedPreviewsDescription(.clearing) == what + " Clearing…")
        #expect(SettingsPageView.cachedPreviewsDescription(.unknown()) == what + " Their size can’t be read.")
    }
}
