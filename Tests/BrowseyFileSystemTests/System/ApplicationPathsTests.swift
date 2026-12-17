import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyFileSystem

@Suite struct ApplicationPathsTests {
    @Test func namesTerminalWhenNoTerminalIsChosen() {
        #expect(SystemActions.terminalApplicationName(nil) == "Terminal")
    }

    @Test func namesTheChosenTerminalByItsName() {
        let chosen = ApplicationSelection(appPath: "/Applications/iTerm.app", appName: "iTerm")
        #expect(SystemActions.terminalApplicationName(chosen) == "iTerm")
    }

    @Test func namesTheChosenTerminalByItsBundleWhenTheNameIsBlank() {
        let chosen = ApplicationSelection(appPath: "/Applications/iTerm.app", appName: "  ")
        #expect(SystemActions.terminalApplicationName(chosen) == "iTerm")
    }

    @Test func namesTerminalWhenTheChosenOneHasNoUsableValues() {
        let chosen = ApplicationSelection(appPath: "  ", appName: "")
        #expect(SystemActions.terminalApplicationName(chosen) == "Terminal")
    }

    @Test func acceptsAbsolutePathsToAppBundles() {
        #expect(ApplicationPaths.isValidBundlePath("/Applications/Zed.app"))
        #expect(ApplicationPaths.isValidBundlePath("/Applications/Visual Studio Code.app"))
    }

    @Test func rejectsRelativePathsAndBareApplicationNames() {
        #expect(!ApplicationPaths.isValidBundlePath("Finder"))
        #expect(!ApplicationPaths.isValidBundlePath("Applications/Zed.app"))
        #expect(!ApplicationPaths.isValidBundlePath(""))
    }

    @Test func rejectsPathsWithParentDirectoryParts() {
        #expect(!ApplicationPaths.isValidBundlePath("/Applications/../tmp/Evil.app"))
        #expect(!ApplicationPaths.isValidBundlePath("/Applications/Safari.app/../../usr/bin/say"))
    }

    @Test func rejectsAbsolutePathsThatAreNotAppBundles() {
        #expect(!ApplicationPaths.isValidBundlePath("/usr/bin/say"))
        #expect(!ApplicationPaths.isValidBundlePath("/Applications/Zed.app/Contents/MacOS/zed"))
    }

    @Test func refusesATerminalOverrideThatIsNotAnAbsoluteAppBundlePath() async {
        let result = await SystemActions.openInTerminal(
            path: "/Users/demo", terminalApp: ApplicationSelection(appPath: "Applications/iTerm.app", appName: "iTerm"))
        #expect(!result.ok)
        #expect(result.error?.contains("Invalid application path") == true)
        #expect(result.terminalName == "iTerm")
    }

    @Test func derivesTheDisplayNameFromTheAppBundlePath() {
        #expect(ApplicationPaths.displayName("/Applications/Visual Studio Code.app") == "Visual Studio Code")
        #expect(ApplicationPaths.displayName("Finder") == "Finder")
    }

    // "/" has no name and is its own folder. A mark after the slash is the name's first scalar, not part of the slash.
    @Test func splitsAPathAtItsLastSlash() {
        #expect(ApplicationPaths.basename("/") == "")
        #expect(ApplicationPaths.dirname("/") == "/")
        #expect(ApplicationPaths.basename("/Applications/Zed.app/") == "Zed.app")
        #expect(ApplicationPaths.dirname("/Applications/Zed.app/") == "/Applications")
        #expect(ApplicationPaths.dirname("Zed.app") == ".")
        #expect(Array(ApplicationPaths.basename("/Applications/\u{301}Zed.app").utf8) == Array("\u{301}Zed.app".utf8))
        #expect(ApplicationPaths.dirname("/Applications/\u{301}Zed.app") == "/Applications")
        #expect(ApplicationPaths.dirname("/\u{301}") == "/")
    }
}
