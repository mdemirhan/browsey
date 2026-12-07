import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct OpensWithPopupViewTests {
    // With no app it reads None.
    @Test func opensWithReadsNoneWithNoApp() {
        let row = OpensWithPopupView()
        row.kindLabel = "Plain Text"
        row.app = nil
        #expect(findViews("infoPanel.opensWith.name", in: row).map(fieldText) == ["None"])
        #expect(row.accessibilityLabel() == "Opens with no app: change the app for every Plain Text")
        row.app = InfoOpenApp(path: "/Applications/Zed.app", name: "Zed")
        #expect(findViews("infoPanel.opensWith.name", in: row).map(fieldText) == ["Zed"])
        #expect(row.accessibilityLabel() == "Opens with Zed: change the app for every Plain Text")
    }
}
