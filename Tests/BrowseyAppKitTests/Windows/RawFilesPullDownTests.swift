// The RAW Files pull-down of Folder View and Tab View Options dims what the Viewer's own menu dims
import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct RawFilesPullDownTests {
    // Under Embedded JPEG Only no RAW is rendered: Use Saved Edits is dimmed, and Auto-Adjust too unless it adjusts
    // JPEGs, HEICs and TIFFs, as the Viewer's menu has it.
    @Test func autoAdjustStaysOnUnderEmbeddedJPEGOnlyWhileItAdjustsOtherPictures() throws {
        let pullDown = ViewOptionsControls.rawFilesPullDown(width: 200, id: "rawFiles") { _ in }
        let first = RawFilesShow.allCases.count + 2
        var options = RawFilesOptions()
        options.show = .embeddedOnly
        func enabled(adjustsNonRaw: Bool) throws -> (savedEdits: Bool, autoAdjust: Bool) {
            ViewOptionsControls.show(options, in: pullDown, adjustsNonRaw: adjustsNonRaw)
            return (
                try #require(pullDown.item(at: first)).isEnabled, try #require(pullDown.item(at: first + 1)).isEnabled
            )
        }
        #expect(try enabled(adjustsNonRaw: false) == (false, false))
        #expect(try enabled(adjustsNonRaw: true) == (false, true))
        // Its title names Auto there when it is on, as the item it ticks says.
        options.autoAdjust = true
        _ = try enabled(adjustsNonRaw: true)
        #expect(pullDown.item(at: 0)?.title == "JPEG Only · Auto" && pullDown.toolTip == "JPEG Only · Auto")
        _ = try enabled(adjustsNonRaw: false)
        #expect(pullDown.item(at: 0)?.title == "JPEG Only")
        options.autoAdjust = false
        options.show = RawFilesShow.allCases.first { $0 != .embeddedOnly }!
        #expect(try enabled(adjustsNonRaw: false) == (true, true))
    }
}
