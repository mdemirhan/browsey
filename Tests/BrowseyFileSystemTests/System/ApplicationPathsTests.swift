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
        // By bytes: a name starting with a combining mark joins the slash before it into one `Character`, which a
        // test of Characters takes for no slash.
        #expect(!ApplicationPaths.isValidBundlePath("/\u{301}a/../tmp/Evil.app"))
        #expect(ApplicationPaths.isValidBundlePath("/\u{301}a/Zed.app"))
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
        #expect(DiskPath("/").name == "")
        #expect(DiskPath("/").parent.string == "/")
        #expect(DiskPath("/Applications/Zed.app/").name == "Zed.app")
        #expect(DiskPath("/Applications/Zed.app/").parent.string == "/Applications")
        #expect(DiskPath("Zed.app").parent.string == ".")
        #expect(Array(DiskPath("/Applications/\u{301}Zed.app").name.utf8) == Array("\u{301}Zed.app".utf8))
        #expect(DiskPath("/Applications/\u{301}Zed.app").parent.string == "/Applications")
        #expect(DiskPath("/\u{301}").parent.string == "/")
    }

    // An app's path whose first name starts with a combining mark is still a path from the top: by bytes, the mark
    // is the name's, not the slash's.
    @Test func anAppPathWhoseFirstNameStartsWithACombiningMarkIsValid() {
        #expect(ApplicationPaths.isValidBundlePath("/\u{301}Apps/Zed.app"))
        #expect(!ApplicationPaths.isValidBundlePath("/\u{301}Apps/../Zed.app"))
        #expect(ApplicationPaths.isFinder("//System/Library/CoreServices/./Finder.app"))
    }
}
