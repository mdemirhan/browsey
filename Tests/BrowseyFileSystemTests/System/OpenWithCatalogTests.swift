import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyFileSystem

@Suite struct OpenWithCatalogTests {
    @Test func listsTheAppsThatCanOpenATextFileWithItsDefaultAmongThem() throws {
        try withTemporaryDirectory { root in
            let file = root.appending("notes.txt")
            try Data("hello".utf8).write(to: file)
            let result = OpenWithCatalog().lookup(paths: [file.path].map(DiskPath.init), appPaths: [])

            #expect(result.kinds.count == 1)
            #expect(result.kinds.first?.contentType == "public.plain-text")
            #expect(result.kinds.first?.name != nil)
            #expect(result.kinds.first?.isFolder == false)
            // TextEdit ships with every Mac and opens plain text.
            #expect(result.apps.map(\.bundleId).contains("com.apple.TextEdit"))
            let defaultApp = try #require(result.defaultApp)
            #expect(result.apps.map(\.path).contains(defaultApp.path))
            #expect(!defaultApp.path.string.hasSuffix("/"))
            #expect(!defaultApp.name.hasSuffix(".app"))
        }
    }

    @Test func namesAFoldersKindAsAFolder() throws {
        try withTemporaryDirectory { root in
            let result = OpenWithCatalog().lookup(paths: [root.path].map(DiskPath.init), appPaths: [])
            #expect(result.kinds.count == 1)
            #expect(result.kinds.first?.contentType == "public.folder")
            #expect(result.kinds.first?.isFolder == true)
        }
    }

    @Test func givesTheKindsOfAMixedSelectionOnceEach() throws {
        try withTemporaryDirectory { root in
            try Data("a".utf8).write(to: root.appending("a.txt"))
            try Data("b".utf8).write(to: root.appending("b.txt"))
            try FileManager.default.createDirectory(at: root.appending("folder"), withIntermediateDirectories: false)
            let result = OpenWithCatalog().lookup(
                paths: ([root.appending("a.txt").path, root.appending("b.txt").path, root.appending("folder").path])
                    .map(DiskPath.init),
                appPaths: [])
            #expect(result.kinds.map(\.contentType) == ["public.plain-text", "public.folder"])
        }
    }

    @Test func describesTheAppsAtThePathsGivenAndNilWhereThereIsNone() throws {
        try withTemporaryDirectory { root in
            let result = OpenWithCatalog().lookup(
                paths: [],
                appPaths: (["/System/Applications/TextEdit.app", root.appending("Missing.app").path]).map(DiskPath.init)
            )
            #expect(result.defaultApp == nil)
            #expect(result.apps.isEmpty)
            #expect(result.kinds.isEmpty)
            try #require(result.appInfo.count == 2)
            let textEdit = try #require(result.appInfo[0])
            #expect(textEdit.path == "/System/Applications/TextEdit.app")
            #expect(textEdit.name == "TextEdit")
            #expect(textEdit.bundleId == "com.apple.TextEdit")
            #expect(textEdit.version != nil)
            #expect(result.appInfo[1] == nil)
        }
    }

    // What is known about an app is kept until forgotten: an app that appears where there was none shows only after
    // the cache is cleared, as when the window comes forward.
    @Test func remembersAnAppPathUntilTheCacheIsForgotten() throws {
        try withTemporaryDirectory { root in
            let catalog = OpenWithCatalog()
            let appPath = root.appending("Later.app").path
            #expect(catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo == [nil])

            try FileManager.default.createDirectory(atPath: appPath, withIntermediateDirectories: false)
            #expect(catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo == [nil])

            catalog.forget()
            let info = try #require(
                catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo.first ?? nil)
            #expect(info.path == DiskPath(appPath))
            #expect(info.name == "Later")
        }
    }

    // An app updated while Browsey runs (its Info.plist rewritten, or the bundle replaced) shows its new version and
    // bundle id once the catalog forgets, not the first ones read for that path.
    @Test func anAppUpdatedWhileTheAppRunsShowsItsNewVersion() throws {
        try withTemporaryDirectory { root in
            let appPath = root.appending("Updated.app").path
            func install(version: String, id: String) throws {
                let contents = appPath + "/Contents"
                try FileManager.default.createDirectory(atPath: contents, withIntermediateDirectories: true)
                let plist: [String: Any] = [
                    "CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundlePackageType": "APPL",
                ]
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: URL(fileURLWithPath: contents + "/Info.plist"))
            }
            try install(version: "1.0", id: "app.example.updated")
            let catalog = OpenWithCatalog()
            let first = try #require(
                catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo.first ?? nil)
            #expect(first.version == "1.0" && first.bundleId == "app.example.updated")
            // Rewritten in place.
            try install(version: "2.0", id: "app.example.updated")
            catalog.forget()
            let second = try #require(
                catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo.first ?? nil)
            #expect(second.version == "2.0")
            // The whole bundle replaced, as an installer does.
            try FileManager.default.removeItem(atPath: appPath)
            try install(version: "3.1", id: "app.example.renamed")
            catalog.forget()
            let third = try #require(
                catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo.first ?? nil)
            #expect(third.version == "3.1" && third.bundleId == "app.example.renamed")
        }
    }

    // What the app reads is forgotten when a window comes forward, so an app installed while Browsey was in the
    // background shows.
    // Its own center: AppKit's views listen on the default one, and a test isn't on the main thread (a bundle crash).
    @Test func theAppsCatalogForgetsWhenAWindowComesForward() throws {
        try withTemporaryDirectory { root in
            let center = NotificationCenter()
            let catalog = OpenWithCatalog()
            catalog.forgetsWhenAWindowComesForward(center: center)
            let appPath = root.appending("Later.app").path
            #expect(catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo == [nil])
            try FileManager.default.createDirectory(atPath: appPath, withIntermediateDirectories: false)
            #expect(catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo == [nil])

            center.post(name: NSWindow.didBecomeKeyNotification, object: nil)
            let info = try #require(
                catalog.lookup(paths: [], appPaths: [appPath].map(DiskPath.init)).appInfo.first ?? nil)
            #expect(info.name == "Later")
        }
    }

    @Test func answersTheSameForATypeAskedAboutAgainRememberedOrNot() throws {
        try withTemporaryDirectory { root in
            try Data("a".utf8).write(to: root.appending("a.txt"))
            try Data("b".utf8).write(to: root.appending("b.txt"))
            let catalog = OpenWithCatalog()
            let first = catalog.lookup(paths: [root.appending("a.txt").path].map(DiskPath.init), appPaths: [])
            let remembered = catalog.lookup(paths: [root.appending("b.txt").path].map(DiskPath.init), appPaths: [])
            catalog.forget()
            let askedAgain = catalog.lookup(paths: [root.appending("b.txt").path].map(DiskPath.init), appPaths: [])
            #expect(remembered == first)
            #expect(askedAgain == first)
        }
    }

    // Only refusals are tried, each with an app that isn't there: a change would reach every app on the Mac
    // running the tests.
    private let missingApp = "/Applications/Browsey Test Missing.app"

    @Test func refusesToChangeWhatOpensFolders() async {
        let error = await #expect(throws: OpenWithCatalog.SetDefaultFailure.self) {
            try await OpenWithCatalog().setDefaultApplication(
                appPath: DiskPath(missingApp), contentType: "public.folder")
        }
        #expect(error?.message == "Folders, apps and packages keep the app they open in.")
    }

    @Test func refusesAKindMacOSDoesntKnow() async {
        let error = await #expect(throws: OpenWithCatalog.SetDefaultFailure.self) {
            try await OpenWithCatalog().setDefaultApplication(appPath: DiskPath(missingApp), contentType: "")
        }
        #expect(error?.message == "That kind of file isn’t known to macOS.")
    }

    // macOS's own words where it gave some; never "The operation couldn’t be completed. (OSStatus error …)".
    @Test func aRefusalIsASentence() {
        #expect(
            OpenWithCatalog.refusal(NSError(domain: NSOSStatusErrorDomain, code: -10814)) == "macOS refused the change."
        )
        #expect(
            OpenWithCatalog.refusal(
                NSError(domain: NSOSStatusErrorDomain, code: -54, userInfo: [NSLocalizedDescriptionKey: "Not allowed."])
            )
                == "Not allowed.")
    }
}

struct SettingTheDefaultAppTests {
    // macOS that doesn't answer is given up on at the time limit: the call doesn't wait for it, as it doesn't stop when
    // asked to.
    @Test func givesUpOnMacOSAtTheTimeLimitWithoutWaitingForIt() async {
        let catalog = OpenWithCatalog()
        let answered = OSAllocatedUnfairLock(initialState: false)
        // macOS answers once the test is over, and isn't stopped meanwhile.
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        @Sendable func hang() { _ = release.wait(timeout: .now() + 10) }
        catalog.setDefaultInSystem = { _, _ in
            await BlockingWork.run { hang() }
            answered.withLock { $0 = true }
        }
        catalog.setDefaultTimeLimit = .milliseconds(100)

        await #expect(throws: OpenWithCatalog.SetDefaultFailure(message: "macOS didn’t answer.")) {
            try await catalog.setDefaultApplication(
                appPath: "/Applications/TextEdit.app", contentType: "public.plain-text")
        }
        #expect(!answered.withLock { $0 })
    }
}
