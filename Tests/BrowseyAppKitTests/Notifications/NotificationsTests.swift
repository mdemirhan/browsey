import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct NotificationsTests {
        func overlay(_ tab: MainWindowController) throws -> NotificationOverlay {
            try #require(tab.notifications)
        }

        func cards(_ overlay: NotificationOverlay) -> [ToastCardView] {
            overlay.subviews.compactMap { $0 as? ToastCardView }.sorted { $0.frame.minY < $1.frame.minY }
        }

        func opened(_ harness: ExplorerHarness) async throws -> MainWindowController {
            let tab = try await harness.open()
            try #require(await waitUntil { tab.content.entries.count >= 4 })
            return tab
        }

        @Test func notificationsStackAtTheBottomRightNewestLowestWithTheirMark() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            let overlay = try overlay(tab)
            overlay.toasts.push(.success, title: "Copied path", message: "note.txt")
            overlay.toasts.push(.info, title: "A window can have up to 25 tabs")
            overlay.layoutSubtreeIfNeeded()
            let shown = cards(overlay)
            #expect(shown.map(\.entry.title) == ["Copied path", "A window can have up to 25 tabs"])
            let metrics = DesignTokens.toast
            for card in shown {
                // 12 from the window's right edge, as wide as the text and no wider than 420.
                #expect(abs(card.frame.maxX - (overlay.bounds.width - metrics.rightInset)) < 0.5)
                #expect(card.frame.width <= metrics.maxWidth)
                #expect(card.hitTest(NSPoint(x: 5, y: 5)) == nil)
            }
            // Six apart, and the newest at the bottom, 10 above the path bar.
            #expect(abs(shown[1].frame.minY - shown[0].frame.maxY - metrics.stackGap) < 0.5)
            let bar = tab.content.contentShell.pathBarRow
            let barTop = overlay.convert(bar.bounds, from: bar).minY
            #expect(abs(shown[1].frame.maxY - (barTop - BottomStack.gapAbove)) < 0.5)
            // The mark: a disc for each kind, and the text one line.
            let icon = try #require(shown[0].subviews.compactMap { $0 as? ToastIconView }.first)
            #expect(icon.frame.size == NSSize(width: metrics.iconSize, height: metrics.iconSize))
            #expect(icon.kind == .success)
            #expect(overlay.hitTest(NSPoint(x: overlay.bounds.midX, y: overlay.bounds.midY)) == nil)
            await harness.close()
        }

        // The sign is cut out of the disc, so what is behind the card (its glass) shows through it, in both appearances.
        @Test func theSignIsCutOutOfItsDisc() throws {
            for appearance in [ThemeAppearance.light, .dark] {
                let icon = ToastIconView(theme: Theme(appearance: appearance, accentHex: "#007AFF"))
                icon.kind = .success
                icon.frame = NSRect(x: 0, y: 0, width: 32, height: 32)
                let image = try #require(icon.bitmapImageRepForCachingDisplay(in: icon.bounds))
                icon.cacheDisplay(in: icon.bounds, to: image)
                let scale = CGFloat(image.pixelsWide) / icon.bounds.width
                func alpha(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
                    image.colorAt(x: Int(x * scale), y: Int(y * scale))?.alphaComponent ?? -1
                }
                // The tick's corner (7.1, 10.4 on the 16-point square), and the disc left of it.
                #expect(alpha(14.2, 20.8) < 0.1)
                #expect(alpha(6, 16) > 0.9)
            }
        }

        // A title wider than the card can be (a long name in a narrow window) is shortened in the middle, the card
        // inside the window; a title that fits stays whole, the detail after it shortened first.
        @Test func aLongTitleIsShortenedInTheMiddleAndTheCardStaysInTheWindow() throws {
            let metrics = DesignTokens.toast
            func card(_ title: String, message: String? = nil, action: String? = nil) -> ToastCardView {
                let entry = Toasts.entry(
                    id: "t", kind: .success, title: title, message: message, now: 0, actionTitle: action)
                return ToastCardView(entry: entry, theme: AppearanceModel.shared.theme)
            }
            func title(of card: ToastCardView) throws -> ThemedText {
                try #require(identified("toast.title", in: card).first as? ThemedText)
            }
            let name = String(repeating: "A long name of a file ", count: 6) + "end.txt"
            for window in [CGFloat(320), 500, 1200] {
                for action in [nil, "Show"] as [String?] {
                    let long = card("Saved \u{201C}\(name)\u{201D} in \u{201C}Downloads\u{201D}", action: action)
                    let size = long.fittingSize(availableWidth: window)
                    #expect(Double(size.width) <= min(metrics.maxWidth, Double(window) - metrics.windowMargin) + 0.5)
                    long.frame = NSRect(origin: .zero, size: size)
                    long.layoutSubtreeIfNeeded()
                    let field = try title(of: long)
                    #expect(field.lineBreakMode == .byTruncatingMiddle)
                    // As it is drawn: the text's own paragraph shortens it too, or the field would cut it off.
                    let paragraph = field.attributedStringValue.attribute(.paragraphStyle, at: 0, effectiveRange: nil)
                    #expect((paragraph as? NSParagraphStyle)?.lineBreakMode == .byTruncatingMiddle)
                    #expect(field.frame.maxX <= long.bounds.width)
                    #expect(field.frame.width < field.naturalWidth)
                }
            }
            // A short title stays whole; the detail after it gives way.
            let short = card("Copied path", message: String(repeating: "a detail long enough ", count: 10))
            let size = short.fittingSize(availableWidth: 500)
            short.frame = NSRect(origin: .zero, size: size)
            short.layoutSubtreeIfNeeded()
            let field = try title(of: short)
            #expect(field.frame.width == field.naturalWidth)
            #expect(Double(size.width) <= Double(500) - metrics.windowMargin + 0.5)
            // Laid out narrower than its button needs (a window shrinking under it), the title takes no room rather
            // than a width below none.
            let squeezed = card("Saved \u{201C}\(name)\u{201D}", action: "Show in Folder")
            squeezed.frame = NSRect(x: 0, y: 0, width: 60, height: 40)
            squeezed.layoutSubtreeIfNeeded()
            #expect(try title(of: squeezed).frame.width == 0)
        }

        // (each goes after four seconds: ToastTimersTests; no more than three show: BrowseyFoundation's ToastsTests; the
        // cards follow the entries here and in the stack test)
        // Notifications always show, but for the capture tool's pictures: a scenario's `notificationsEnabled`, no
        // setting, keeps them off in its window.
        @Test func aCaptureScenarioKeepsNotificationsOffAndThoseShowingGo() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            let overlay = try overlay(tab)
            overlay.toasts.push(.info, title: "Showing")
            let window = try #require(tab.window)
            let prefs: [String: Scenario.PrefValue] = ["notificationsEnabled": .bool(false)]
            let outcome = AutomationPrefs.apply(
                prefs, context: AutomationPrefs.Context(controller: tab, window: window, prefs: prefs))
            #expect(outcome.status == .ok)
            #expect(overlay.toasts.entries.isEmpty)
            #expect(overlay.toasts.push(.info, title: "Not shown") == nil)
            #expect(cards(overlay).isEmpty)
            #expect(PreferenceKey(rawValue: "notificationsEnabled") == nil)
            await harness.close()
        }

        // A tab past the window's limit of 25
        @Test func theTabLimitNoticeIsAnInfoToastInTheWindow() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            harness.windows.showNotice(.tabLimit, tab.window)
            let overlay = try overlay(tab)
            #expect(overlay.toasts.entries.map(\.title) == ["A window can have up to 25 tabs"])
            #expect(overlay.toasts.entries.first?.kind == .info)
            await harness.close()
        }

        @Test func theProgressCardComesAfterTheDelayAndShowsWhatRunsAndStops() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            let overlay = try overlay(tab)
            let model = overlay.progress
            model.delayMs = 40
            var stopped = 0
            model.onStop = { stopped += 1 }
            model.state = WriteOperationCardState(
                action: .moveTo, stage: .running, completedItemCount: 1, totalItemCount: 4, completedByteCount: 500,
                totalBytes: 1_000, currentSourcePath: "/a/report.pdf")
            // An operation over in a moment shows no card.
            #expect(model.isVisible == false)
            #expect(await waitUntil { model.isVisible })
            overlay.layoutSubtreeIfNeeded()
            let card = try #require(overlay.subviews.compactMap { $0 as? ProgressCardView }.first)
            #expect(!card.isHidden)
            let metrics = DesignTokens.progressCard
            #expect(abs(card.frame.width - metrics.width) < 0.5)
            #expect(abs(card.frame.maxX - (overlay.bounds.width - metrics.rightInset)) < 0.5)
            let bar = tab.content.contentShell.pathBarRow
            #expect(abs(card.frame.maxY - (overlay.convert(bar.bounds, from: bar).minY - BottomStack.gapAbove)) < 0.5)
            func text(_ id: String) -> String? {
                var found: String?
                func walk(_ view: NSView) {
                    if view.accessibilityIdentifier() == id, let field = view as? NSTextField {
                        found = field.stringValue
                    }
                    view.subviews.forEach(walk)
                }
                walk(card)
                return found
            }
            #expect(text("progressCard.title") == "Moving…")
            #expect(text("progressCard.percent") == "50%")
            #expect(text("progressCard.detailLabel") == "Current item:")
            #expect(text("progressCard.detailValue") == "report.pdf")
            #expect(text("progressCard.meta") == "1 of 4 items · 500 B of 1.0 KB")
            // A notification rests above the card.
            overlay.toasts.push(.info, title: "On top")
            overlay.layoutSubtreeIfNeeded()
            let toast = try #require(cards(overlay).first)
            #expect(abs(toast.frame.maxY - (card.frame.minY - BottomStack.gapBetween)) < 0.5)
            // Stop.
            let stop = try #require(card.subviews.compactMap { $0 as? SmallPushButton }.first)
            stop.perform()
            #expect(stopped == 1)
            model.state = nil
            #expect(card.isHidden)
            await harness.close()
        }
    }
}

@MainActor
struct ProgressCardModelTests {
    @Test func anOperationOverBeforeTheDelayShowsNoCard() {
        let model = ProgressCardModel()
        var changes = 0
        model.onChange = { changes += 1 }
        model.delayMs = 5_000
        model.state = WriteOperationCardState(action: .trash, stage: .starting)
        model.state = nil
        #expect(model.isVisible == false)
        #expect(model.text == nil)
        #expect(changes == 0)
    }
}
