// The build's version and commit come from the app's Info.plist
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFileSystem

@Suite struct AboutInfoTests {
    @Test func readsTheCommitTheBuildRecordedAndDoesWithoutOne() {
        #expect(BuildInfo.commit(from: nil) == nil)
        #expect(BuildInfo.commit(from: [:]) == nil)
        #expect(BuildInfo.commit(from: ["BrowseyCommit": NSNull()]) == nil)
        #expect(BuildInfo.commit(from: ["BrowseyCommit": ""]) == nil)
        #expect(BuildInfo.commit(from: ["BrowseyCommit": "df11088"]) == "df11088")
    }

    @Test func readsTheVersionTheBuildRecordedAndDoesWithoutOne() {
        #expect(BuildInfo.version(from: nil) == nil)
        #expect(BuildInfo.version(from: ["BrowseyCommit": "df11088"]) == nil)
        #expect(
            BuildInfo.version(from: [
                "CFBundleShortVersionString": "0.1.0", "BrowseyVersion": "0.1.0+dev.4", "BrowseyCommit": "df11088",
            ]) == "0.1.0+dev.4")
    }

    @Test func namesAMacOSVersionTheWayMacOSDoes() {
        #expect(
            AboutInfoReader.versionString(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
                == "27.0.0")
        let info = AboutInfoReader.read(
            info: ["BrowseyVersion": "0.2.0", "BrowseyCommit": "abc1234"],
            systemVersion: OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0),
            architecture: "Apple silicon")
        #expect(
            info
                == AboutInfo(version: "0.2.0", commit: "abc1234", macosVersion: "27.0", architecture: "Apple silicon"))
        // A run with no Info.plist has the placeholder version and no commit.
        let bare = AboutInfoReader.read(info: nil)
        #expect(bare.version == BuildInfo.fallbackVersion)
        #expect(bare.commit == nil)
    }
}
