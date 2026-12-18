import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

// One at a time: each opens a menu, which AppKit tracks one at a time.
@MainActor
@Suite(.serialized) struct PathFolderMenuViewTests {
    private func open(
        active: DiskPath?, request: @escaping @MainActor (DiskPath) async throws -> [PathbarFolder]
    ) async throws -> AppMenu {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let separator = PathSeparatorView(isButton: true)
        separator.frame = NSRect(x: 100, y: 100, width: 16, height: 16)
        window.contentView?.addSubview(separator)
        let controller = PathFolderMenuController()
        let presenter = AppMenuPresenter()
        return try await AppMenuPresenter.withOwn(presenter) {
            controller.toggle(from: separator, parent: "/src", active: active, request: request)
            _ = await waitUntil { presenter.menu?.rows.first?.title != "Loading…" && presenter.isOpen }
            return try #require(presenter.menu)
        }
    }

    // A path bar laid out again while a slow list loads (the window resized) replaces the separator the menu opened
    // from: the menu closes when the folders come, instead of staying on "Loading…".
    @Test func aMenuWhoseSeparatorWentClosesInsteadOfStayingOnLoading() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        var separator: PathSeparatorView? = PathSeparatorView(isButton: true)
        separator?.frame = NSRect(x: 100, y: 100, width: 16, height: 16)
        window.contentView?.addSubview(try #require(separator))
        let controller = PathFolderMenuController()
        let presenter = AppMenuPresenter()
        var answer: CheckedContinuation<Void, Never>?
        try await AppMenuPresenter.withOwn(presenter) {
            controller.toggle(from: try #require(separator), parent: "/src", active: nil) { _ in
                await withCheckedContinuation { answer = $0 }
                return [PathbarFolder(path: "/src/lib", name: "lib")]
            }
            #expect(await waitUntil { presenter.menu?.rows.first?.title == "Loading…" })
            autoreleasepool {
                separator?.removeFromSuperview()
                separator = nil
            }
            answer?.resume()
            #expect(await waitUntil { presenter.menu == nil })
            #expect(!controller.isOpen)
        }
    }

    // The folders at that level, the one on the path ticked.
    @Test func theFolderOnThePathIsTicked() async throws {
        let folders = ["components", "lib", "pages"].map { PathbarFolder(path: "/src/\($0)", name: $0) }
        let menu = try await open(active: "/src/components") { _ in folders }
        #expect(menu.identifier == "pathBarMenu")
        #expect(menu.rows.map(\.title) == ["components", "lib", "pages"])
        #expect(menu.rows.filter { $0.checked == true }.map(\.title) == ["components"])
        #expect(menu.markedIndex == 0)
        #expect(menu.rows.map(\.tooltip) == folders.map(\.path.string))
    }

    // Two folders whose names differ only in how an accent is encoded, which a disk can keep apart: the one on the
    // path is ticked by its bytes, choosing its twin opens the twin, and choosing it opens nothing.
    @Test func theTwinOfTheFolderOnThePathIsAFolderOfItsOwn() async throws {
        let composed = DiskPath("/src/caf\u{E9}")
        let decomposed = DiskPath("/src/cafe\u{301}")
        let folders = [
            PathbarFolder(path: composed, name: "caf\u{E9}"), PathbarFolder(path: decomposed, name: "cafe\u{301}"),
        ]
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let separator = PathSeparatorView(isButton: true)
        separator.frame = NSRect(x: 100, y: 100, width: 16, height: 16)
        window.contentView?.addSubview(separator)
        let controller = PathFolderMenuController()
        var opened: [[UInt8]] = []
        controller.onNavigate = { opened.append(Array($0.string.utf8)) }
        let presenter = AppMenuPresenter()
        try await AppMenuPresenter.withOwn(presenter) {
            for (index, expected) in [(1, [Array(decomposed.string.utf8)]), (0, [])] {
                opened = []
                controller.toggle(from: separator, parent: "/src", active: composed) { _ in folders }
                #expect(await waitUntil { presenter.menu?.rows.count == 2 && presenter.isOpen })
                let menu = try #require(presenter.menu)
                #expect(
                    menu.rows.filter { $0.checked == true }.map { Array(($0.tooltip ?? "").utf8) }
                        == [Array(composed.string.utf8)])
                menu.items[index].action()
                #expect(opened == expected)
                #expect(!controller.isOpen)
            }
        }
    }

    // Notes for an empty folder, and for the folders left out.
    @Test func notesStandInForMissingFolders() async throws {
        let empty = try await open(active: nil) { _ in [] }
        #expect(empty.rows.map(\.title) == ["No Folders"])
        #expect(empty.rows.map(\.enabled) == [false])
        #expect(empty.markedIndex == nil)
        let many = (0..<400).map { PathbarFolder(path: "/src/\($0)", name: "\($0)") }
        let limited = try await open(active: "/src/200") { _ in many }
        #expect(limited.rows.count == 302)
        #expect(limited.rows.first?.enabled == false && limited.rows.last?.enabled == false)
        #expect(limited.rows.first?.title.hasSuffix("above") == true)
        #expect(limited.rows.last?.title.hasSuffix("below") == true)
        #expect(limited.items[limited.markedIndex ?? 0].title == "200")
    }

    // The folders that replace "Loading…" keep the menu's bottom 6 pt over the button, and a list too tall for that
    // opens with the ticked folder at the button.
    @Test func aSlowFoldersListIsPlacedForItsOwnHeight() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let host = try #require(window.contentView)
        let separator = PathSeparatorView(isButton: true)
        separator.frame = NSRect(x: 100, y: 100, width: 16, height: 16)
        host.addSubview(separator)
        let buttonTop = host.bounds.height - 116
        for count in [3, 300] {
            let controller = PathFolderMenuController()
            let presenter = AppMenuPresenter()
            let (slow, answer) = AsyncStream<Void>.makeStream()
            let folders = (0..<count).map { PathbarFolder(path: "/src/\($0)", name: "\($0)") }
            try await AppMenuPresenter.withOwn(presenter) {
                controller.toggle(from: separator, parent: "/src", active: "/src/1") { _ in
                    for await _ in slow {}
                    return folders
                }
                #expect(await waitUntil { presenter.isOpen })
                let menu = try #require(presenter.menu)
                #expect(menu.rows.map(\.title) == ["Loading…"])
                answer.finish()
                #expect(await waitUntil { menu.rows.first?.title != "Loading…" })
                let place = try #require(presenter.place)
                #expect(controller.isOpen && presenter.menu === menu)
                if count == 3 {
                    #expect(place.positioning == nil)
                    #expect(abs(place.top + menu.size.height - (buttonTop - InfoMetrics.folderMenuGap)) < 1)
                    let standIn = host.subviews.first { $0.accessibilityIdentifier() == "pathBarMenu" }
                    #expect(abs((standIn?.frame.minY ?? 0) - (116 + InfoMetrics.folderMenuGap)) < 1)
                } else {
                    #expect(abs(place.top - buttonTop) < 1)
                    #expect(place.positioning == menu.markedIndex && place.positioning != nil)
                }
                controller.close()
            }
        }
    }

    @Test func aFolderThatCantBeReadSaysSo() async throws {
        struct Failure: Error {}
        let menu = try await open(active: nil) { _ in throw Failure() }
        #expect(menu.rows.map(\.title) == ["Can’t Read This Folder"])
    }
}
