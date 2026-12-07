import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct FolderSizeCellTests {
    func cell() -> FolderSizeCellView {
        FolderSizeCellView(identifier: "test.cell")
    }

    // Unknown sizes offer Calculate.
    @Test func anUnknownSizeOffersCalculate() throws {
        let panel = cell()
        var calculated = 0
        panel.onCalculate = { calculated += 1 }
        let link = try #require(panel.subviews.compactMap { $0 as? TextLinkView }.first)
        #expect(link.text == "Calculate")
        link.onClick?()
        #expect(calculated == 1)
    }

    // A size that couldn't be calculated says so, why as its tooltip, and offers to try again; gone once it is known.
    @Test func aFailedSizeSaysSoAndOffersToTryAgain() throws {
        let panel = cell()
        var calculated = 0
        panel.onCalculate = { calculated += 1 }
        panel.update(.error(message: "EIO: Input/output error"))
        panel.frame = NSRect(origin: .zero, size: panel.naturalSize)
        panel.layout()
        let failed = try #require(findViews("test.cell.failed", in: panel).first as? NSTextField)
        let link = try #require(panel.subviews.compactMap { $0 as? TextLinkView }.first)
        #expect(!failed.isHidden && failed.stringValue == "Couldn’t Calculate")
        #expect(failed.toolTip == "EIO: Input/output error")
        #expect(!link.isHidden && link.text == "Try Again")
        #expect(link.frame.minX >= failed.frame.maxX)
        link.onClick?()
        #expect(calculated == 1)
        #expect(panel.naturalSize.width > link.naturalWidth)

        panel.update(.idle)
        panel.layout()
        #expect(failed.isHidden && link.text == "Calculate")
    }

    // A size waiting for another folder shows its stop ring dimmed, saying so.
    @Test func aWaitingSizeShowsItsRingDimmed() async throws {
        let view = cell()
        view.update(.calculating(jobID: "j", waiting: true))
        #expect(await waitUntil { Double(view.naturalSize.width) == FolderSizeCellView.stopSide })
        let stop = try #require(view.subviews.compactMap { $0 as? SizeStopRing }.first)
        #expect(stop.looksWaiting && stop.toolTip == "Stop Waiting")
        view.update(.calculating(jobID: "j"))
        #expect(!stop.looksWaiting && stop.toolTip == "Stop Calculating")
    }

    // The cell laid out again while its stop ring shows leaves it as it is: still turning, and still under the
    // pointer that was over it. (Checked within one turn of the main loop: a window that is never shown lets go of
    // its layers' animations when it next draws.)
    @Test func aCellLaidOutAgainKeepsItsRingTurningAndHovered() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = cell()
        let stop = try #require(view.subviews.compactMap { $0 as? SizeStopRing }.first)
        try #require(window.contentView).addSubview(view)
        view.update(.calculating(jobID: "j"))
        #expect(await waitUntil { Double(view.naturalSize.width) == FolderSizeCellView.stopSide })
        view.frame = NSRect(origin: .zero, size: view.naturalSize)
        view.layoutSubtreeIfNeeded()
        #expect(!stop.isHidden)
        // Turning, as when it came on screen, with the pointer over it.
        stop.reducesMotion = { true }
        stop.reducesMotion = { false }
        let entered = try #require(
            NSEvent.enterExitEvent(
                with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, trackingNumber: 0, userData: nil))
        stop.mouseEntered(with: entered)
        #expect(stop.isTurning && stop.showsHover)
        for _ in 0..<2 {
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
        }
        #expect(!stop.isHidden && stop.isTurning && stop.showsHover)
    }

    // The stop ring: a ring that turns about a ✕ that stands still, the size of the refresh button it replaces, which
    // never takes the keyboard. It turns only while it shows: hidden, in a hidden row, or out of its window it stands
    // still and forgets the pointer over it. With Reduce Motion on it stands still, and follows the setting as macOS
    // says it changes.
    @Test func theStopRingTurnsAndStops() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let host = try #require(window.contentView)
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
        host.addSubview(row)
        let ring = SizeStopRing(diameter: 13, identifier: "test.ring")
        var stopped = 0
        ring.onClick = { stopped += 1 }
        ring.reducesMotion = { false }
        ring.frame = NSRect(x: 10, y: 10, width: 14, height: 14)
        row.addSubview(ring)
        #expect(ring.isTurning && !ring.acceptsFirstResponder)
        #expect(ring.accessibilityPerformPress() && stopped == 1)

        // Hidden under the pointer, then shown again: still while hidden, without the hover it had.
        let entered = try #require(
            NSEvent.enterExitEvent(
                with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, trackingNumber: 0, userData: nil))
        ring.mouseEntered(with: entered)
        #expect(ring.showsHover)
        ring.isHidden = true
        #expect(!ring.isTurning && !ring.showsHover)
        ring.isHidden = false
        #expect(ring.isTurning)
        // Its row hidden, and shown again.
        row.isHidden = true
        #expect(!ring.isTurning)
        row.isHidden = false
        #expect(ring.isTurning)
        // Out of its window, and back.
        ring.removeFromSuperview()
        #expect(!ring.isTurning)
        row.addSubview(ring)
        #expect(ring.isTurning)

        // Reduce Motion turned on while it shows, as macOS says it: it stops; turned off, it turns again.
        var reduces = true
        ring.reducesMotion = { reduces }
        #expect(!ring.isTurning)
        reduces = false
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        #expect(ring.isTurning)
        reduces = true
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        #expect(!ring.isTurning)

        let still = SizeStopRing(diameter: 13, identifier: "test.still")
        still.reducesMotion = { true }
        host.addSubview(still)
        #expect(!still.isTurning)
        window.close()
    }

    // The refresh button, hidden under the pointer, shows again without the hover it had.
    @Test func aButtonHiddenUnderThePointerForgetsIt() throws {
        let button = InfoIconButton(
            glyph: .refresh, iconSize: 11, cornerRadius: 0, identifier: "test.refresh", label: "Recalculate")
        let entered = try #require(
            NSEvent.enterExitEvent(
                with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, trackingNumber: 0, userData: nil))
        button.mouseEntered(with: entered)
        #expect(button.showsHover)
        button.isHidden = true
        button.isHidden = false
        #expect(!button.showsHover)
    }

    // A spinner turns in place: about its own center, wherever it is put and however often, and never by the view's
    // own layer, whose anchor and position AppKit sets again with each new frame.
    @Test func aSpinnerTurnsAboutItsOwnCenterWhereverItIsPut() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let host = try #require(window.contentView)
        let spinner = InfoSpinnerView()
        host.addSubview(spinner)
        for frame in [
            NSRect(x: 40, y: 60, width: 12, height: 12), NSRect(x: 120, y: 10, width: 12, height: 12),
            NSRect(x: 5, y: 150, width: 20, height: 20),
        ] {
            spinner.frame = frame
            host.layoutSubtreeIfNeeded()
            #expect(spinner.ringCenter == CGPoint(x: frame.width / 2, y: frame.height / 2))
            let layer = try #require(spinner.layer)
            #expect(layer.animationKeys()?.isEmpty ?? true)
            #expect(CATransform3DIsIdentity(layer.transform))
            #expect(layer.sublayers?.contains { $0.animation(forKey: "spin") != nil } == true)
        }
        window.close()
    }

    // For the first 300 ms Calculate stays as it was, not to be clicked again; then the stop ring stands in its place.
    @Test func aCalculationShowsItsRingOnlyOnceItTakesAMoment() async throws {
        let view = cell()
        var cancelled = 0
        view.onCancel = { cancelled += 1 }
        let link = try #require(view.subviews.compactMap { $0 as? TextLinkView }.first)
        let calculate = view.naturalSize
        view.update(.calculating(jobID: "j"))
        view.layout()
        #expect(view.naturalSize == calculate && !link.isHidden && link.text == "Calculate")
        #expect(view.hitTest(NSPoint(x: 1, y: 1)) == nil)
        #expect(await waitUntil { Double(view.naturalSize.width) == FolderSizeCellView.stopSide })
        view.layout()
        let stop = try #require(view.subviews.compactMap { $0 as? SizeStopRing }.first)
        #expect(!stop.isHidden && link.isHidden && stop.toolTip == "Stop Calculating")
        stop.onClick?()
        #expect(cancelled == 1)
        view.update(.idle)
        view.layout()
        #expect(view.naturalSize.width > 0 && stop.isHidden && !link.isHidden)
        // A failure's Try Again stays the same way.
        view.update(.error(message: "x"))
        view.update(.calculating(jobID: "k"))
        view.layout()
        #expect(link.text == "Try Again" && !link.isHidden)
    }

    // Another item starts from its own state: measured, it shows nothing of the last item's Try Again or Calculate,
    // its error's tooltip neither, through its measurement's first moment, which is counted from it, even where its
    // entry is the same as the last item's.
    @Test func anotherItemShowsNothingOfTheLastOnes() async throws {
        let view = cell()
        let link = try #require(view.subviews.compactMap { $0 as? TextLinkView }.first)
        let failed = try #require(view.subviews.first { $0.accessibilityIdentifier() == "test.cell.failed" })
        let stop = try #require(view.subviews.compactMap { $0 as? SizeStopRing }.first)
        view.update(.error(message: "EIO"))
        view.update(.calculating(jobID: ""), newItem: true)
        view.layout()
        #expect(link.isHidden && failed.isHidden && stop.isHidden && failed.toolTip == nil)
        #expect(view.naturalSize == .zero)
        #expect(await waitUntil { Double(view.naturalSize.width) == FolderSizeCellView.stopSide })
        view.layout()
        #expect(!stop.isHidden)
        // The same entry for another item: the ring goes for the new item's first moment, then comes back.
        view.update(.calculating(jobID: ""), newItem: true)
        view.layout()
        #expect(stop.isHidden && view.naturalSize == .zero)
        #expect(await waitUntil { Double(view.naturalSize.width) == FolderSizeCellView.stopSide })
        // Calculate for the next item, then its own measurement keeps it through the first moment, as for one item.
        view.update(.idle, newItem: true)
        view.update(.calculating(jobID: "j"))
        view.layout()
        #expect(!link.isHidden && link.text == "Calculate")
    }

    // The Info panel's Size value tells its cell when the item changes: from a folder that couldn't be measured to
    // another being measured, nothing of the first shows; the same folder measured again keeps its Try Again.
    @Test func theSizeValueStartsEachItemFromItsOwnState() throws {
        let view = laidOut(InfoPanelSizeView(identifier: "test.size"), width: 200, height: 20)
        let shown = { findViews("test.size.calculate", in: view).map(fieldText) }
        view.update(.error(message: "EIO"), of: .item("/a"))
        view.layoutSubtreeIfNeeded()
        #expect(shown() == ["Try Again"])
        view.update(.calculating(jobID: "j"), of: .item("/a"))
        view.layoutSubtreeIfNeeded()
        #expect(shown() == ["Try Again"])
        view.update(.calculating(jobID: "k"), of: .item("/b"))
        view.layoutSubtreeIfNeeded()
        #expect(shown().isEmpty && findViews("test.size.failed", in: view).isEmpty)
        // A selection is told apart by its items.
        view.update(.error(message: "EIO"), of: .selection(["/a", "/b"]))
        view.update(.calculating(jobID: "k"), of: .selection(["/c", "/d"]))
        view.layoutSubtreeIfNeeded()
        #expect(shown().isEmpty)
        // Something without a size between: the same item after it is a new one.
        view.update(.error(message: "EIO"), of: .item("/a"))
        view.forgetItem()
        view.update(.calculating(jobID: "j"), of: .item("/a"))
        view.layoutSubtreeIfNeeded()
        #expect(shown().isEmpty)
        // Two spellings of one name are two items: the second starts from its own state.
        view.update(.error(message: "EIO"), of: .item(DiskPath("/Caf\u{E9}")))
        view.update(.calculating(jobID: "j"), of: .item(DiskPath("/Cafe\u{301}")))
        view.layoutSubtreeIfNeeded()
        #expect(shown().isEmpty)
    }
}
