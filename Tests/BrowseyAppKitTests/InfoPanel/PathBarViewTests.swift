import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct PathBarViewTests {
    func bar(_ path: String, width: Double) -> PathBarView {
        let view = PathBarView()
        view.segments = PathBarModel.segments(path)
        return laidOut(view, width: width, height: 27)
    }

    // 20 tall segments, labels, the last one active.
    @Test func segmentsAreTwentyTall() throws {
        let view = bar("/Users/demo/Projects", width: 600)
        let segments = findViews("pathBar.segment", in: view)
        #expect(segments.map(fieldText) == ["Macintosh HD", "Users", "demo", "Projects"])
        #expect(segments.allSatisfy { $0.frame.height == 20 })
        #expect(findViews("pathBar.separator", in: view).count == 3)
        #expect(findViews("pathBar.separator", in: view).first?.frame.size == NSSize(width: 16, height: 22))
        #expect(segments.first?.toolTip == "/")
    }

    // A deep path in a narrow bar collapses behind "…", which expands it.
    @Test func aDeepPathCollapsesAndTheEllipsisExpandsIt() throws {
        let view = bar("/Users/demo/a/b/c/d/e/Projects", width: 260)
        let collapsed = findViews("pathBar.segment", in: view).map(fieldText)
        #expect(collapsed.contains("…") && collapsed.last == "Projects")
        let ellipsis = try #require(findViews("pathBar.segment", in: view).first { fieldText($0) == "…" })
        #expect(ellipsis.accessibilityLabel()?.hasPrefix("Show ") == true)
        #expect(ellipsis.toolTip?.hasSuffix("More Folders") == true)
        view.setExpanded(true)
        view.layoutSubtreeIfNeeded()
        let all = findViews("pathBar.segment", in: view).map(fieldText)
        #expect(all.count == 9 && !all.contains("…"))
    }

    // The separators are buttons, each labelled "Folders in <parent>" for the folder before it.
    @Test func separatorsAreFolderButtons() {
        let view = bar("/Users/demo", width: 400)
        let labels = findViews("pathBar.separator", in: view).compactMap { $0.accessibilityLabel() }
        #expect(labels == ["Folders in Macintosh HD", "Folders in Users"])
        view.hasFolderMenus = false
        view.segments = []
        view.segments = PathBarModel.segments("/Users/demo")
        view.layoutSubtreeIfNeeded()
        #expect(findViews("pathBar.separator", in: view).isEmpty)
    }

    // A double click on a segment edits the path: the single click it began with doesn't navigate.
    @Test func aDoubleClickEditsThePathInsteadOfNavigating() async throws {
        func up(_ count: Int) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                    context: nil, eventNumber: 0, clickCount: count, pressure: 0))
        }
        func segment(_ view: PathBarView) throws -> PathSegmentView {
            try #require(
                findViews("pathBar.segment", in: view).first { fieldText($0) == "demo" } as? PathSegmentView)
        }
        let view = bar("/Users/demo/Projects", width: 600)
        var navigated: [String] = []
        var edits = 0
        view.onNavigate = { navigated.append($0) }
        view.onEdit = { edits += 1 }
        let demo = try segment(view)
        demo.onClick?(try up(1).modifierFlags)
        demo.onClick?(try up(2).modifierFlags)
        demo.onDoubleClick?()
        #expect(edits == 1)

        // A click on another bar, made after: once it has navigated, the first click's moment has long passed.
        let other = bar("/Users/demo/Projects", width: 600)
        var otherNavigated: [String] = []
        other.onNavigate = { otherNavigated.append($0) }
        try segment(other).onClick?(try up(1).modifierFlags)
        #expect(await waitUntil { otherNavigated == ["/Users/demo"] })
        #expect(navigated.isEmpty)
        #expect(edits == 1)
    }

    // A click navigates after 250 ms; command-click opens a new tab at once.
    @Test func aSingleClickNavigatesAfterTheDelay() async throws {
        let view = bar("/Users/demo/Projects", width: 600)
        var navigated: [String] = []
        view.onNavigate = { navigated.append($0) }
        let segment = try #require(
            findViews("pathBar.segment", in: view).first { fieldText($0) == "demo" } as? PathSegmentView)
        let event = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0,
                clickCount: 1, pressure: 0))
        segment.onClick?(event.modifierFlags)
        #expect(navigated.isEmpty)
        #expect(await waitUntil { navigated == ["/Users/demo"] })
        var tabs: [String] = []
        view.onOpenInNewTab = { tabs.append($0) }
        let command = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseUp, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0,
                context: nil,
                eventNumber: 0, clickCount: 1, pressure: 0))
        segment.onClick?(command.modifierFlags)
        #expect(tabs == ["/Users/demo"])
    }
}
