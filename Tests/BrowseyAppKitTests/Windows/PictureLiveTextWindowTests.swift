import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// Live Text: the text of the picture shown found once, shown over it, selected, copied, turned with it.
    @MainActor
    @Suite struct PictureLiveTextWindowTests: PictureViewerWindowKit {
        // MARK: Live Text

        /// A share of the picture as it is drawn now, turned and zoomed (`x` and `y` from its top left), as a point of
        /// the text over it.
        private func textPoint(_ slot: PictureSlot, _ x: CGFloat, _ y: CGFloat) -> NSPoint {
            let text = slot.panel.text
            let drawn = text.convert(slot.imageView.pictureRect, from: slot.imageView)
            return NSPoint(x: drawn.minX + x * drawn.width, y: drawn.minY + y * drawn.height)
        }

        /// Counts the text looked for, and the turns it was looked for at, finding it as the app does.
        private func countingReader(_ slot: PictureSlot) -> TextReaderCalls {
            let calls = TextReaderCalls()
            slot.textReader = { image, quarters in
                calls.turns.append(quarters)
                return await PictureTextReader.analyze(image, quarters: quarters)
            }
            return calls
        }

        /// The boxes of the shapes VisionKit draws in `text`'s overlay, in `text`'s points: a selection's highlight
        /// among them.
        private func drawnShapes(in text: PictureTextView) -> [NSRect] {
            guard let host = text.layer else { return [] }
            var boxes: [NSRect] = []
            func walk(_ layer: CALayer) {
                guard !layer.isHidden else { return }
                if let shape = layer as? CAShapeLayer, let path = shape.path, !path.isEmpty {
                    boxes.append(layer.convert(path.boundingBoxOfPath, to: host))
                }
                for sublayer in layer.sublayers ?? [] { walk(sublayer) }
            }
            for sublayer in host.sublayers ?? [] { walk(sublayer) }
            return boxes
        }

        private func text(_ slot: PictureSlot) -> PictureTextView { slot.panel.text }

        // T turns Live Text on: the text of the picture shown is found on the Mac, once, and shown over it, the lines
        // under the pointer taking presses and the rest of the picture not. Off, nothing shows and nothing is found;
        // on again, what was found shows again without looking anew. A picture with no text shows none, and Select All
        // has nothing to select there.
        @Test func liveTextFindsTheTextOfThePictureShownOnce() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY"], to: harness.folder.appending("1.jpg"))
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .blue, to: harness.folder.appending("2.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let calls = countingReader(slot)
            // Off at first: nothing is looked for, nothing shows.
            await timers.advanceAndDrain(.milliseconds(400))
            #expect(calls.turns.isEmpty && slot.panel.text.isHidden)
            #expect(viewer.pictureCommandApplies(.viewerLiveText))
            #expect(tab.viewerSelectAll(in: tab.activePane) == .pictureArea(choosesTool: true))
            try press("t", 17, in: tab)
            // Still finding the text: nothing to select yet, and the menu's Select All dimmed.
            #expect(tab.viewerSelectAll(in: tab.activePane) == ViewerSelectAll.nothing)
            #expect(tab.menuState.disabledCommands.contains(.editSelectAll))
            #expect(viewer.settings.pictureTools.pointer == .liveText)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.pictureText != nil })
            let text = try #require(slot.pictureText)
            #expect(text.contains("HARBOR STREET MARKET") && text.contains("OPEN EVERY SATURDAY"))
            #expect(!slot.panel.text.isHidden && tab.viewerSelectAll(in: tab.activePane) == .pictureText)
            let liveText = viewer.pictureBar.map { $0.on.contains(.liveText) && $0.enabled.contains(.liveText) }
            #expect(liveText == true)
            // The first line, at the picture's top left, takes a press; its empty foot doesn't, and goes to the
            // picture (the hit falls through to it). VisionKit puts the text where the picture is drawn at its next
            // layout, after the overlay is told (`setContentsRectNeedsUpdate`), which a run with the main thread busy
            // reaches a turn or two after the text is found: until then the text is placed over the whole overlay.
            #expect(
                await waitUntil {
                    slot.panel.text.takesPress(at: textPoint(slot, 0.2, 0.1))
                        && !slot.panel.text.takesPress(at: textPoint(slot, 0.8, 0.85))
                })
            #expect(
                slot.panel.text.hitTest(slot.panel.convert(textPoint(slot, 0.8, 0.85), from: slot.panel.text)) == nil)
            // Off: nothing shows. On again: shown again, not looked for again.
            try press("t", 17, in: tab)
            #expect(slot.panel.text.isHidden && slot.pictureText == nil)
            #expect(tab.viewerSelectAll(in: tab.activePane) == .pictureArea(choosesTool: true))
            try press("t", 17, in: tab)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.pictureText != nil })
            #expect(calls.turns == [0])
            // A picture with no text: looked at once, and nothing shows.
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "2.jpg")) && slot.drawn != nil })
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { calls.turns.count == 2 && !slot.isReadingText })
            #expect(slot.pictureText == nil && slot.panel.text.isHidden)
            #expect(tab.viewerSelectAll(in: tab.activePane) == ViewerSelectAll.nothing)
        }

        // The text found follows the picture as it turns: found again for the turn it shows at, its first line, at
        // the picture's top left upright, at the top right of the picture turned right; turned back, what was found
        // upright shows again without looking anew.
        @Test func liveTextTurnsWithThePicture() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY"], to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let calls = countingReader(slot)
            try press("t", 17, in: tab)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.pictureText != nil })
            try press("r", 15, in: tab)
            #expect(await waitUntil { slot.imageView.rotation.quarters == 1 })
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { calls.turns == [0, 1] && slot.pictureText != nil })
            // Upright, the first line runs along the top from the left; turned right it runs down the right side, once
            // VisionKit has placed it at its next layout.
            #expect(
                await waitUntil {
                    slot.panel.text.takesPress(at: textPoint(slot, 0.88, 0.2))
                        && !slot.panel.text.takesPress(at: textPoint(slot, 0.2, 0.2))
                })
            #expect(slot.pictureText?.contains("HARBOR STREET MARKET") == true)
            try press("R", 15, .shift, in: tab)
            #expect(await waitUntil { slot.imageView.rotation.quarters == 0 && slot.pictureText != nil })
            #expect(await waitUntil { slot.panel.text.takesPress(at: textPoint(slot, 0.2, 0.1)) })
            await timers.advanceAndDrain(.milliseconds(300))
            #expect(calls.turns == [0, 1])
        }

        // Live Text is the picture's shown alone: in Compare and over several its button is gone, its key and menu
        // item don't apply, nothing shows and nothing is looked for; back on one picture, its text shows again.
        @Test func liveTextIsOffInCompareAndOverSeveral() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET"], to: harness.folder.appending("1.jpg"))
                try TestPictures.writeTextJPEG(lines: ["NEXT MARKET"], to: harness.folder.appending("2.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let calls = countingReader(slot)
            try press("t", 17, in: tab)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.pictureText != nil })
            // Compare's candidate looks for none either.
            viewer.pictures.candidate.textReader = { _, quarters in
                calls.turns.append(10 + quarters)
                return nil
            }
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing })
            #expect(!viewer.pictureCommandApplies(.viewerLiveText))
            #expect(tab.viewerSelectAll(in: tab.activePane) == .items)
            #expect(viewer.pictureBar?.enabled.contains(.liveText) == false && slot.panel.text.isHidden)
            #expect(viewer.pictures.candidate.panel.text.isHidden)
            // Esc ends Compare and shows the two together: still none.
            try press("\u{1b}", 53, in: tab)
            #expect(await waitUntil { viewer.showsSeveral })
            #expect(!viewer.pictureCommandApplies(.viewerLiveText))
            #expect(viewer.pictureBar?.enabled.contains(.liveText) == false)
            #expect(viewer.pictures.severalSlots.allSatisfy { $0.panel.text.isHidden })
            for each in viewer.pictures.severalSlots {
                each.textReader = { _, quarters in
                    calls.turns.append(20 + quarters)
                    return nil
                }
                each.updateLiveText()
            }
            await timers.advanceAndDrain(.milliseconds(300))
            #expect(calls.turns == [0], "nothing is looked for in Compare or over several")
            // One picture again: its text shows again (its picture drawn anew, found again).
            tab.activePane.content.select(paths: [DiskPath(real(harness, "1.jpg"))])
            #expect(
                await waitUntil {
                    !viewer.showsSeveral && viewer.path == DiskPath(real(harness, "1.jpg")) && slot.drawn != nil
                })
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.pictureText != nil && !slot.panel.text.isHidden })
            #expect(viewer.pictureCommandApplies(.viewerLiveText))
        }

        // Select All with Live Text selects every line found, nothing else changing: the pane's selection, the tool, the
        // zoom; Copy then copies them as plain text. Esc clears the selection first; ⌘A again selects them again. Copy
        // (⌘C) with no text selected copies the picture as it does without Live Text.
        @Test func selectAllWithLiveTextSelectsEveryLineForCopy() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY", "CLOSED ON SUNDAY"],
                    to: harness.folder.appending("1.jpg"))
                try TestPictures.writeJPEG(width: 600, height: 400, color: .blue, to: harness.folder.appending("2.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            viewer.pictures.pasteboard = board
            let pane = tab.activePane
            // While Live Text is finding the text (held here until let go): nothing to select, the item dimmed, ⌘A
            // beeping and leaving Live Text the tool.
            let gate = TextGate()
            gate.isOpen = false
            slot.textReader = { image, quarters in
                await gate.pass()
                return await PictureTextReader.analyze(image, quarters: quarters)
            }
            try press("t", 17, in: tab)
            #expect(await waitUntil { slot.isReadingText })
            #expect(tab.viewerSelectAll(in: pane) == ViewerSelectAll.nothing)
            #expect(tab.menuState.disabledCommands.contains(.editSelectAll))
            #expect(!tab.selectAllInViewer(of: pane))
            #expect(viewer.settings.pictureTools.pointer == .liveText && !slot.panel.area.isActive)
            gate.isOpen = true
            #expect(await waitUntil { slot.pictureText != nil })
            let selected = pane.content.selection
            let scale = slot.imageView.scale
            // The keyboard on the viewer itself, as after a click on its bar: Select All gives it to the picture, so
            // Copy then copies what it selected.
            tab.window?.makeFirstResponder(viewer.view)
            tab.perform(.editSelectAll)
            #expect(slot.panel.text.hasSelection)
            #expect(slot.panel.text.selectedText.contains("HARBOR STREET MARKET"))
            #expect(slot.panel.text.selectedText.contains("OPEN EVERY SATURDAY"))
            #expect(slot.panel.text.selectedText.contains("CLOSED ON SUNDAY"))
            #expect(pane.content.selection == selected && viewer.settings.pictureTools.pointer == .liveText)
            #expect(slot.imageView.scale == scale && !slot.panel.area.isActive)
            #expect(viewer.copiesWhatIsSelected)
            tab.perform(.editCopy)
            let text = try #require(board.string(forType: .string))
            #expect(text.contains("HARBOR STREET MARKET") && text.contains("CLOSED ON SUNDAY"))
            #expect(text.split(whereSeparator: \.isNewline).count == 3, "\(text)")
            // Esc clears the selection, Live Text staying on; ⌘A selects it all again.
            try press("\u{1b}", 53, in: tab)
            #expect(!slot.panel.text.hasSelection && tab.viewerInView === viewer)
            #expect(viewer.settings.pictureTools.pointer == .liveText && slot.pictureText != nil)
            tab.perform(.editSelectAll)
            #expect(slot.panel.text.hasSelection)
            try press("\u{1b}", 53, in: tab)
            // No text selected: ⌘C copies the file, as over any picture (the window's Copy, not the viewer's), and the
            // canvas's own Copy, should it be sent there, the picture.
            #expect(!slot.panel.text.hasSelection && !viewer.copiesWhatIsSelected)
            NSApp.sendAction(#selector(NSText.copy(_:)), to: slot.imageView.keyboardView, from: nil)
            #expect(board.canReadObject(forClasses: [NSImage.self]) && board.string(forType: .string) == nil)
            // A picture with no text, Live Text on: nothing to select, and ⌘A leaves the tool and the selection be.
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(
                await waitUntil {
                    viewer.path == DiskPath(real(harness, "2.jpg")) && slot.drawn != nil && !slot.isReadingText
                })
            #expect(tab.viewerSelectAll(in: pane) == ViewerSelectAll.nothing)
            #expect(tab.menuState.disabledCommands.contains(.editSelectAll))
            tab.perform(.editSelectAll)
            #expect(pane.content.selection.paths == [DiskPath(real(harness, "2.jpg"))])
            #expect(viewer.settings.pictureTools.pointer == .liveText && !slot.panel.area.isActive)
        }

        // Live Text looks for one picture's text at a time: stepping on, resting on each picture past Live Text's rest,
        // while a look is held, the next looks wait, each later one taking the place of the one before unbegun; once the
        // look held ends, only the picture on screen is looked at.
        @Test func liveTextLooksAtOnePictureAtATimeAndOnlyTheLatestWaits() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let names = ["1.jpg", "2.jpg", "3.jpg", "4.jpg"]
            let colors: [TestPictures.Color] = [.red, .green, .blue, .red]
            let tab = try await tab(harness, last: "4.jpg") {
                for (name, color) in zip(names, colors) {
                    try TestPictures.writeJPEG(
                        width: 600, height: 400, color: color, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let gate = TextGate()
            gate.isOpen = false
            let looks = TextLooks()
            slot.textReader = { image, _ in
                looks.started(image)
                await gate.pass()
                looks.ended()
                return nil
            }
            try press("t", 17, in: tab)
            #expect(await waitUntil { looks.images.count == 1 })
            for (index, name) in names.enumerated().dropFirst() {
                try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
                #expect(await waitUntil { viewer.path == DiskPath(real(harness, name)) && slot.drawn != nil })
                // Past its rest: its look is asked for, and waits.
                #expect(await waitUntil { slot.textLooksAsked == index + 1 })
            }
            #expect(looks.images.count == 1 && looks.mostAtOnce == 1)
            gate.isOpen = true
            #expect(await waitUntil { !slot.isReadingText && looks.inFlight == 0 })
            // The first picture's, then the last's: the two between were dropped unbegun.
            #expect(looks.images.count == 2 && looks.mostAtOnce == 1)
            #expect(looks.images.last === slot.drawn?.image)
        }

        // A look for text begun for a picture stepped past is stopped (VisionKit ends a look whose task is cancelled):
        // the next picture's starts at once, rather than once the look nobody wants is done.
        @Test func aLookForAPictureSteppedPastIsStopped() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try TestPictures.writeJPEG(width: 600, height: 400, color: .red, to: harness.folder.appending("1.jpg"))
                try TestPictures.writeJPEG(width: 600, height: 400, color: .blue, to: harness.folder.appending("2.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let looks = TextLooks()
            var cancelled = 0
            // A look that runs until its task is cancelled, as a long one would, and says so.
            slot.textReader = { image, _ in
                looks.started(image)
                while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
                cancelled += 1
                looks.ended()
                return nil
            }
            try press("t", 17, in: tab)
            #expect(await waitUntil { looks.images.count == 1 })
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "2.jpg")) && slot.drawn != nil })
            // The first look ends as the picture is left; the second picture's begins, one at a time.
            #expect(await waitUntil { cancelled == 1 && looks.images.count == 2 })
            #expect(looks.mostAtOnce == 1)
            #expect(looks.images.last === slot.drawn?.image)
        }

        // Live Text turned off and on while a look runs: the look stopped finds nothing to keep, even when it comes back
        // after the same picture's look is asked for again, which then runs in its turn rather than being taken for
        // done with nothing found.
        @Test func aLookStoppedAndAskedAgainForTheSamePictureRunsAgain() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(width: 600, height: 400, color: .red, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let looks = TextLooks()
            var stopped = 0
            slot.textReader = { image, _ in
                looks.started(image)
                defer { looks.ended() }
                guard looks.images.count == 1 else { return nil }
                // The first look runs until stopped, then comes back only once the look asked again waits.
                while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
                stopped += 1
                while !slot.isReadingText { try? await Task.sleep(for: .milliseconds(10)) }
                return nil
            }
            try press("t", 17, in: tab)
            #expect(await waitUntil { looks.images.count == 1 })
            try press("t", 17, in: tab)
            try press("t", 17, in: tab)
            #expect(await waitUntil { stopped == 1 && looks.images.count == 2 })
            #expect(looks.mostAtOnce == 1)
            #expect(await waitUntil { !slot.isReadingText })
        }

        // A RAW's text found in its embedded JPEG stays over it while the RAW rendered in its place is looked at, the
        // two the same shape, so the outlines don't blink off and on; turned, the text of the turn before doesn't show
        // meanwhile.
        @Test func theEmbeddedJPEGsTextStaysWhileTheRawRenderedIsLookedAt() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "d.dng") {
                try TestPictures.writeDNG(
                    width: 600, height: 400, raw: .green, embedded: .red, embeddedWidth: 300,
                    to: harness.folder.appending("d.dng"))
            }
            tab.activePane.changeOwnSettings { $0.rawFiles.show = .embeddedOnly }
            let viewer = try open(real(harness, "d.dng"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && slot.badge == .embedded })
            // The text looked for is a picture of text's, whichever picture is drawn, held at the gate while it is shut.
            let text = try #require(TestPictures.textPicture(lines: ["HARBOR STREET MARKET"]))
            let gate = TextGate()
            slot.textReader = { _, quarters in
                await gate.pass()
                return await PictureTextReader.analyze(text, quarters: quarters)
            }
            try press("t", 17, in: tab)
            #expect(await waitUntil { slot.pictureText != nil })
            let embedded = try #require(slot.panel.text.analysis)
            gate.isOpen = false
            #expect(viewer.runPictureCommand(.viewerRawPreview))
            #expect(await waitUntil { slot.badge == .raw(.nothing) && gate.looks == 2 })
            #expect(slot.panel.text.analysis === embedded && !slot.panel.text.isHidden)
            gate.isOpen = true
            #expect(await waitUntil { slot.panel.text.analysis !== embedded && slot.pictureText != nil })
            // Turned: none meanwhile, then the turn's own.
            gate.isOpen = false
            try press("r", 15, in: tab)
            #expect(await waitUntil { slot.imageView.rotation.quarters == 1 && gate.looks == 3 })
            #expect(slot.panel.text.analysis == nil && slot.panel.text.isHidden)
            gate.isOpen = true
            #expect(await waitUntil { slot.pictureText != nil })
        }

        // Text selected in the picture: ⌘C copies it (the viewer's Copy, not the window's file Copy), Esc clears it
        // and goes back no further, the next Esc leaving the Viewer view; a press on the picture away from the text
        // clears it too.
        @Test func selectedTextIsCopiedAndClearedByEscOrAPress() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY"], to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            let text = slot.panel.text
            #expect(await waitUntil { slot.drawn != nil })
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            viewer.pictures.pasteboard = board
            try press("t", 17, in: tab)
            #expect(await waitUntil { slot.pictureText != nil })
            text.selectLines([0])
            #expect(text.hasSelection && text.selectedText.contains("HARBOR STREET MARKET"))
            #expect(viewer.copiesWhatIsSelected && viewer.performEdit(.editCopy))
            #expect(board.string(forType: .string)?.contains("HARBOR STREET MARKET") == true)
            #expect(board.string(forType: .string)?.contains("SATURDAY") == false)
            // The text view's own Copy, for the keyboard in the text: the selection too.
            board.clearContents()
            #expect(NSApp.sendAction(#selector(NSText.copy(_:)), to: text, from: nil))
            #expect(board.string(forType: .string)?.contains("HARBOR STREET MARKET") == true)
            // Esc: the selection only.
            try press("\u{1b}", 53, in: tab)
            #expect(!text.hasSelection && tab.activePane.viewer === viewer && !viewer.copiesWhatIsSelected)
            // A press on the picture's empty foot reaches the picture, not the text (the window a test has takes no
            // mouse events, so the picture's press is made as its canvas makes it), and clears the selection.
            text.selectLines([1])
            #expect(text.hasSelection, "\(text.text.debugDescription)")
            let window = try #require(tab.window)
            let drawn = slot.imageView.pictureRect
            let foot = slot.imageView.convert(
                NSPoint(x: drawn.minX + drawn.width * 0.8, y: drawn.minY + drawn.height * 0.9), to: nil)
            let pressed = window.contentView?.superview?.hitTest(foot)
            #expect(pressed.map { !$0.isDescendant(of: text) } == true)
            #expect(pressed.map { $0.isDescendant(of: slot.imageView) } == true)
            slot.imageView.onPress()
            #expect(!text.hasSelection)
            // The next Esc goes on: out of the Viewer view.
            try press("\u{1b}", 53, in: tab)
            #expect(await waitUntil { tab.activePane.viewer == nil || tab.activePane.viewer?.view.window == nil })
        }

        // A drag over the text leaves the keyboard in VisionKit's own selection view, which has a Copy of its own: ⌘C
        // still copies the text selected, every press, by the picture's Copy, never the file.
        @Test func copyWithTheKeyboardInVisionKitsSelectionCopiesTheTextEveryTime() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY"], to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            let text = slot.panel.text
            #expect(await waitUntil { slot.drawn != nil })
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            viewer.pictures.pasteboard = board
            try press("t", 17, in: tab)
            #expect(await waitUntil { slot.pictureText != nil })
            text.selectLines([1])
            #expect(text.hasSelection)
            // VisionKit's view that takes the keyboard as its text is dragged over, and has a Copy of its own.
            func views(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views(in:)) }
            let selectionView = try #require(
                views(in: text).first { $0.acceptsFirstResponder && $0.responds(to: #selector(NSText.copy(_:))) })
            let window = try #require(tab.window)
            #expect(window.makeFirstResponder(selectionView))
            for _ in 0..<3 {
                board.clearContents()
                tab.perform(.editCopy)
                #expect(board.string(forType: .string)?.contains("OPEN EVERY SATURDAY") == true)
                #expect(board.string(forType: .string)?.contains("HARBOR") == false)
            }
            #expect(tab.services.clipboard.contents == .empty)
        }

        // A right-click on the text has the viewer's menu, not VisionKit's: Copy over the turns and the file's items,
        // the file's Copy named Copy File beside it; a right-click away from the text, the turns and the file's items.
        @Test func aRightClickOnTheTextHasTheViewersMenuWithCopyOverTheSelection() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY"], to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            let text = slot.panel.text
            #expect(await waitUntil { slot.drawn != nil })
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            viewer.pictures.pasteboard = board
            try press("t", 17, in: tab)
            #expect(await waitUntil { slot.pictureText != nil && text.takesPress(at: textPoint(slot, 0.2, 0.1)) })
            let window = try #require(tab.window)
            // The menu a right-click on the first line gets, asked of the views under it as AppKit asks them.
            func menuOnTheText(at place: NSPoint, onText: Bool = true) throws -> NSMenu? {
                let point = text.convert(place, to: nil)
                let event = try #require(
                    NSEvent.mouseEvent(
                        with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                var view = window.contentView?.superview?.hitTest(point)
                #expect(view.map { $0.isDescendant(of: text) } == onText)
                while let each = view {
                    if let menu = each.menu(for: event) { return menu }
                    view = each.superview
                }
                return nil
            }
            func titles(_ menu: NSMenu?) -> [String] {
                menu?.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title) ?? []
            }

            text.selectLines([0])
            let selected = try #require(try menuOnTheText(at: textPoint(slot, 0.2, 0.1)))
            #expect(titles(selected).first == "Copy Selected Text")
            #expect(titles(selected).contains("Copy File"))
            #expect(titles(selected).contains("Rotate Left") && titles(selected).contains("Move to Trash"))
            #expect(
                !titles(selected).contains {
                    $0.contains("Google") || $0.hasPrefix("Look Up") || $0.hasPrefix("Translate")
                }, "\(titles(selected))")
            // Its Copy copies the text selected.
            let copy = try #require(selected.items.first)
            #expect(NSApp.sendAction(try #require(copy.action), to: copy.target, from: copy))
            #expect(board.string(forType: .string)?.contains("HARBOR STREET MARKET") == true)

            // With none selected, the word under the pointer is selected first, as in any text on a Mac, and leads.
            #expect(text.clearSelection())
            let onAWord = try #require(try menuOnTheText(at: textPoint(slot, 0.2, 0.1)))
            #expect(text.hasSelection && !text.selectedText.isEmpty)
            #expect(titles(onAWord).first == "Copy Selected Text" && titles(onAWord).contains("Copy File"))
            // Away from the text, the picture's menu: the turns and the file's items, the file's Copy its own.
            #expect(text.clearSelection())
            let away = try #require(try menuOnTheText(at: textPoint(slot, 0.8, 0.85), onText: false))
            #expect(titles(away).first == "Rotate Left", "\(titles(away))")
            #expect(titles(away).contains("Copy") && !titles(away).contains("Copy File"))
        }

        // With the keyboard in text a press selected, the Viewer's keys still act, and once the text goes (Live Text
        // off, another file), the keyboard is the picture's again, not lost from the viewer.
        @Test func theKeyboardComesBackFromTheTextAsItGoes() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try TestPictures.writeTextJPEG(lines: ["HARBOR STREET MARKET"], to: harness.folder.appending("1.jpg"))
                try TestPictures.writeTextJPEG(lines: ["NEXT MARKET"], to: harness.folder.appending("2.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            let text = slot.panel.text
            let window = try #require(tab.window)
            #expect(await waitUntil { slot.drawn != nil })
            try press("t", 17, in: tab)
            #expect(await waitUntil { slot.pictureText != nil })
            // The keyboard in the overlay, as a press on its text leaves it.
            let overlay = try #require(text.subviews.first)
            window.makeFirstResponder(overlay)
            #expect(viewer.keyboardInPictureText)
            try press("t", 17, in: tab)
            #expect(viewer.settings.pictureTools.pointer != .liveText && text.isHidden)
            #expect(window.firstResponder === slot.imageView.keyboardView)
            // On again, in the text again, and a step to the next file: the keyboard stays the viewer's.
            try press("t", 17, in: tab)
            #expect(await waitUntil { slot.pictureText != nil })
            window.makeFirstResponder(overlay)
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "2.jpg")) })
            #expect(window.firstResponder === slot.imageView.keyboardView)
            try press(arrow(NSLeftArrowFunctionKey), 123, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "1.jpg")) && slot.pictureText != nil })
            // Space pages the picture zoomed in, with the keyboard in the text as on the picture.
            #expect(viewer.zoom(to: 2))
            slot.imageView.move(middle: CGPoint(x: 0.5, y: 0.2))
            let top = slot.imageView.place.middle.y
            window.makeFirstResponder(overlay)
            #expect(viewer.keyboardInPictureText)
            let space = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
            #expect(viewer.pagesKey(space), "Space taken by the viewer with the keyboard in the text")
            #expect(
                await waitUntil { abs(slot.imageView.place.middle.y - top) > 0.05 },
                "\(top) \(slot.imageView.place.middle)")
        }

        // The same file read again (its sidecar's stars changed, say) keeps the text found and shown, a selection in
        // it too, rather than blinking off and looking again; a scroll over the text moves the picture under it.
        @Test func aReadAgainKeepsTheTextAndAScrollOverItMovesThePicture() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY"], to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            let text = slot.panel.text
            #expect(await waitUntil { slot.drawn != nil })
            let calls = countingReader(slot)
            try press("t", 17, in: tab)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.pictureText != nil })
            let shown = try #require(text.analysis)
            text.selectLines([0])
            let drawnBefore = try #require(slot.drawn?.image)
            slot.readAgain()
            #expect(text.analysis === shown && !text.isHidden && text.hasSelection)
            #expect(await waitUntil { slot.isReadNow && slot.drawn?.image !== drawnBefore })
            await timers.advanceAndDrain(.milliseconds(400))
            // Read and drawn again: the same text, its selection too, not looked for anew.
            #expect(text.analysis === shown && text.hasSelection && calls.turns == [0])
            // Turned while it is read again: the text found upright doesn't lie across the picture turned.
            let drawnSecond = try #require(slot.drawn?.image)
            slot.readAgain()
            try press("r", 15, in: tab)
            #expect(slot.imageView.rotation.quarters == 1 && text.analysis == nil && text.isHidden)
            try press("R", 15, .shift, in: tab)
            // Read again again before the first was drawn: what was found is kept through both.
            slot.readAgain()
            #expect(await waitUntil { slot.isReadNow && slot.drawn?.image !== drawnSecond })
            await timers.advanceAndDrain(.milliseconds(400))
            // Upright again: what was found upright shows again, not looked for anew.
            #expect(text.analysis === shown)
            #expect(calls.turns == [0])
            // Zoomed in, a scroll over the first line moves the picture.
            #expect(viewer.zoom(to: 1))
            slot.imageView.move(middle: CGPoint(x: 0.3, y: 0.12))
            let before = slot.imageView.place.middle
            let line = textPoint(slot, 0.3, 0.1)
            let inWindow = text.convert(line, to: nil)
            #expect(text.takesPress(at: line))
            let scroll = try systemWheelCGEvent(.pixel, wheelCount: 2, -120)
            scroll.location = CGPoint(x: inWindow.x, y: inWindow.y)
            let event = try #require(NSEvent(cgEvent: scroll))
            // To the view over the line, VisionKit's, as the window sends a scroll: it passes it on to the picture.
            let window = try #require(tab.window)
            let over = try #require(window.contentView?.superview?.hitTest(inWindow))
            #expect(over.isDescendant(of: text))
            over.scrollWheel(with: event)
            #expect(await waitUntil { slot.imageView.place.middle != before })
        }

        // A selection is drawn on the text selected wherever the picture is: fitted, zoomed in the middle, moved off
        // the middle while zoomed, zoomed further at a corner, at the most zoom, with the window resized, and turned.
        // VisionKit draws a selection as though the picture were in the middle of its overlay, so the overlay is kept
        // about the picture's middle, covering the view: its contents rect in its middle, mapping back to where the
        // picture is drawn, and the lines taking presses where they are drawn.
        @Test func aSelectionIsDrawnOnTheTextWhereverThePictureIs() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY"], to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            let text = slot.panel.text
            #expect(await waitUntil { slot.drawn != nil })
            try press("t", 17, in: tab)
            #expect(await waitUntil { slot.pictureText != nil })

            /// A box of the picture upright, as shares from its top left, where it is drawn now in `text`.
            func upright(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 0, _ height: CGFloat = 0) -> NSRect {
                text.convert(
                    slot.imageView.rect(ofUprightShare: CGRect(x: x, y: y, width: width, height: height)),
                    from: slot.imageView)
            }

            func check(_ state: String, lineInView: Bool = true) async {
                let drawn = text.convert(slot.imageView.pictureRect, from: slot.imageView)
                let frame = text.overlayFrame
                let contents = text.contentsRect
                // About the picture's middle, covering the view.
                #expect(frame.contains(text.bounds), "\(state): \(frame) \(text.bounds)")
                #expect(abs(contents.midX - 0.5) < 0.0001 && abs(contents.midY - 0.5) < 0.0001, "\(state): \(contents)")
                // Mapping back to where the picture is drawn, from where the overlay is.
                let mapped = NSRect(
                    x: frame.minX + contents.minX * frame.width, y: frame.minY + contents.minY * frame.height,
                    width: contents.width * frame.width, height: contents.height * frame.height)
                #expect(
                    abs(mapped.minX - drawn.minX) < 0.01 && abs(mapped.minY - drawn.minY) < 0.01
                        && abs(mapped.width - drawn.width) < 0.01 && abs(mapped.height - drawn.height) < 0.01,
                    "\(state): \(mapped) \(drawn)")
                // The first line takes a press where it is drawn, in view; the empty foot doesn't.
                if lineInView {
                    let onLine = [0.08, 0.12, 0.16].map { NSPoint(x: upright($0, 0.1).midX, y: upright($0, 0.1).midY) }
                        .filter { text.bounds.insetBy(dx: 2, dy: 2).contains($0) }
                    #expect(!onLine.isEmpty && onLine.allSatisfy { text.takesPress(at: $0) }, "\(state): \(onLine)")
                }
                let foot = upright(0.8, 0.85)
                #expect(!text.takesPress(at: NSPoint(x: foot.midX, y: foot.midY)), "\(state)")
                // The first line selected, its highlight is drawn on it: a shape that wasn't there before it was
                // selected (so not a line's outline), no taller across the line than a few lines, whose middle is on
                // the line.
                text.clearSelection()
                let before = drawnShapes(in: text)
                text.selectLines([0])
                #expect(text.selectedText == "HARBOR STREET MARKET", "\(state)")
                let line = upright(0.03, 0.04, 0.8, 0.13)
                let across = slot.imageView.rotation.quarters % 2 == 0 ? \NSRect.height : \NSRect.width
                let drawnOn = await waitUntil {
                    self.drawnShapes(in: text).contains { shape in
                        !before.contains {
                            abs($0.minX - shape.minX) < 0.5 && abs($0.minY - shape.minY) < 0.5
                                && abs($0.width - shape.width) < 0.5 && abs($0.height - shape.height) < 0.5
                        }
                            && shape[keyPath: across] > 0 && shape[keyPath: across] < 3 * line[keyPath: across]
                            && line.contains(NSPoint(x: shape.midX, y: shape.midY))
                    }
                }
                #expect(drawnOn, "\(state): \(line) \(drawnShapes(in: text))")
            }

            await check("fitted")
            // Fitted, the picture is in the middle of the view: the overlay is the view (within 1 pt for AppKit's
            // backing-pixel alignment of the centered clip view when the fitted size is fractional).
            #expect(abs(text.overlayFrame.width - text.bounds.width) <= 1)
            #expect(abs(text.overlayFrame.height - text.bounds.height) <= 1)
            #expect(viewer.zoom(to: 1))
            // Zoomed in the middle: the first line, near the top, is out of view.
            await check("zoomed", lineInView: false)
            // Off the middle: the picture's top left corner in view.
            slot.imageView.move(middle: CGPoint(x: 0.2, y: 0.1))
            #expect(abs(text.convert(slot.imageView.pictureRect, from: slot.imageView).midY - text.bounds.midY) > 50)
            await check("moved")
            #expect(viewer.zoom(to: 3))
            slot.imageView.move(middle: CGPoint(x: 0.15, y: 0.1))
            await check("zoomed further")
            #expect(viewer.zoom(to: 16))
            slot.imageView.move(middle: CGPoint(x: 0.12, y: 0.1))
            await check("at the most zoom")
            // The window resized while zoomed off the middle.
            #expect(viewer.zoom(to: 3))
            slot.imageView.move(middle: CGPoint(x: 0.15, y: 0.1))
            let window = try #require(tab.window)
            let size = window.frame.size
            window.setContentSize(NSSize(width: size.width - 160, height: size.height - 90))
            window.layoutIfNeeded()
            await check("resized")
            // Turned right, its text found again for the turn, zoomed and moved off the middle.
            try press("r", 15, in: tab)
            #expect(await waitUntil { slot.imageView.rotation.quarters == 1 && slot.pictureText != nil })
            // Kept at 3×, the first line, along the right side, is out of view.
            await check("turned", lineInView: false)
            #expect(viewer.zoom(to: 2))
            // Upright (0.15, 0.1) shows at the top right turned right.
            slot.imageView.move(middle: CGPoint(x: 0.9, y: 0.15))
            await check("turned and moved")
        }

        // An animation (a GIF of several frames) has no Live Text: its text would be its first frame's over every
        // frame. T beeps and the item is dimmed.
        @Test func anAnimationHasNoLiveText() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "a.gif") {
                try TestPictures.writeGIF(
                    width: 200, height: 150, colors: [.red, .blue], to: harness.folder.appending("a.gif"))
            }
            let viewer = try open(real(harness, "a.gif"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            tab.updatePreferences { $0.textViewerSettings.pictureTools.pointer = .liveText }
            var settings = viewer.settings
            settings.pictureTools.pointer = .liveText
            viewer.settings = settings
            #expect(slot.isAnimated && !slot.showsLiveText)
            #expect(!viewer.pictureCommandApplies(.viewerLiveText))
            await timers.advanceAndDrain(.milliseconds(300))
            #expect(!slot.isReadingText && text(slot).isHidden)
            #expect(viewer.liveTextBarIfMade?.isHidden != false)
        }

        // A step through pictures with Live Text on looks for the text of the one stopped on only, as Scores does.
        @Test func aQuickStepFindsTextOnlyInThePictureStoppedOn() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "4.jpg") {
                for name in ["1.jpg", "2.jpg", "3.jpg", "4.jpg"] {
                    try TestPictures.writeTextJPEG(lines: ["MARKET \(name)"], to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let calls = countingReader(slot)
            try press("t", 17, in: tab)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.pictureText != nil })
            for _ in 0..<3 { try press(arrow(NSRightArrowFunctionKey), 124, in: tab) }
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "4.jpg")) && slot.drawn != nil })
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.pictureText?.contains("4") == true })
            await timers.advanceAndDrain(.milliseconds(300))
            #expect(calls.turns == [0, 0], "the pictures passed before the rest aren't looked at")
        }

        // The Live Text banner shows while Live Text is on (scanning, line count with Copy All Text, or no text),
        // copies all text found on click, hides on non-pictures, and turns Live Text off from its close button.
        @Test func liveTextBannerShowsStatusCopiesAllTextAndCloses() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "note.txt") {
                try TestPictures.writeTextJPEG(
                    lines: ["HARBOR STREET MARKET", "OPEN EVERY SATURDAY"], to: harness.folder.appending("1.jpg"))
                try TestPictures.writeTextJPEG(
                    lines: ["SINGLE LINE SIGN"], to: harness.folder.appending("2.jpg"))
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .blue, to: harness.folder.appending("3.jpg"))
                try "hello".write(to: harness.folder.appending("note.txt"), atomically: true, encoding: .utf8)
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            slot.imageView.pasteboard = pasteboard

            // Off at first: banner not yet created.
            #expect(viewer.liveTextBarIfMade == nil)

            // T turns Live Text on: banner appears in scanning state, then updates with lines and Copy All Text.
            try press("t", 17, in: tab)
            let bar = try #require(viewer.liveTextBarIfMade)
            #expect(!bar.isHidden && bar.status == .scanning && !bar.copyButtonShown && bar.statusText == "Scanning…")
            #expect(await waitUntil { slot.pictureText != nil })
            #expect(!bar.isHidden && bar.status == .found(lines: 2) && bar.copyButtonShown && !bar.isShowingCopied)
            #expect(bar.statusText == "2 lines" && bar.closeShortcut == "T")

            // Copy All Text copies the full transcript without needing a selection and confirms Copied.
            bar.pressCopyAll()
            let copied = pasteboard.string(forType: .string) ?? ""
            #expect(copied.contains("HARBOR STREET MARKET") && copied.contains("OPEN EVERY SATURDAY"))
            #expect(bar.isShowingCopied && bar.copyLink.title == "Copied")

            // Single-line picture: singular "1 line" status and Copied state resets.
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "2.jpg")) && slot.pictureText != nil })
            #expect(!bar.isHidden && bar.status == .found(lines: 1) && bar.statusText == "1 line")
            #expect(bar.copyButtonShown && !bar.isShowingCopied && bar.copyLink.title == "Copy All Text")

            // Picture with no text: No text status with no Copy All Text link.
            let calls = countingReader(slot)
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "3.jpg")) && slot.drawn != nil })
            #expect(await waitUntil { calls.turns.count == 1 && !slot.isReadingText })
            #expect(!bar.isHidden && bar.status == .noText && !bar.copyButtonShown && !bar.isShowingCopied)
            #expect(bar.statusText == "No text")

            // Stepping to a non-picture clears and hides the banner; stepping back restores it.
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "note.txt")) && viewer.isText })
            #expect(bar.isHidden && bar.status == nil)
            try press(arrow(NSLeftArrowFunctionKey), 123, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "3.jpg")) && bar.status == .noText })
            #expect(!bar.isHidden)

            // Close button turns Live Text off, hides the banner, and restores the open-hand cursor.
            bar.pressClose()
            #expect(viewer.settings.pictureTools.pointer == PointerTool.none)
            #expect(bar.isHidden && bar.status == nil)
            #expect(slot.imageView.cursor === NSCursor.openHand)
            #expect(viewer.pictureBar?.on.contains(.liveText) == false)
        }

        // The Live Text banner shares PaneBannerBar styling and theme accent with the filter bar, lays out cleanly
        // even when narrow, and hides in Compare and with several shown.
        @Test func liveTextBannerFollowsAccentAndHidesInCompareAndSeveral() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .blue, to: harness.folder.appending("1.jpg"))
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .red, to: harness.folder.appending("2.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            let window = try #require(tab.window)
            #expect(await waitUntil { slot.drawn != nil })
            window.layoutIfNeeded()

            try press("t", 17, in: tab)
            let bar = try #require(viewer.liveTextBarIfMade)
            #expect(await waitUntil { bar.status == .noText })
            window.layoutIfNeeded()
            #expect(!bar.isHidden && bar.frame.height == CGFloat(ViewerLiveTextBar.height))
            #expect(ViewerLiveTextBar.height == ListFilterBarView.height)

            // Banner follows Browsey's theme accent identically to the filter bar (never macOS controlAccentColor).
            let previousAccent = AppearanceModel.shared.accent
            defer { AppearanceModel.shared.apply(accent: previousAccent) }
            AppearanceModel.shared.apply(accent: "#ff2d78")
            let expectedAccent = AccentPalette(hex: "#ff2d78", appearance: ChromeColors.appearance(of: bar))
            #expect(bar.washColor == expectedAccent.softBg)
            #expect(bar.edgeColor == expectedAccent.border)
            #expect(bar.copyLink.theme.accent.solid == expectedAccent.solid)

            // Narrow width keeps trailing controls inside bounds without overlapping.
            let narrow = ViewerLiveTextBar(frame: NSRect(x: 0, y: 0, width: 220, height: ViewerLiveTextBar.height))
            narrow.show(.found(lines: 28))
            narrow.layoutSubtreeIfNeeded()
            #expect(narrow.bounds.contains(narrow.closeButton.frame))
            #expect(narrow.bounds.contains(narrow.copyLink.frame))
            #expect(narrow.copyLink.frame.maxX <= narrow.closeButton.frame.minX)

            // Compare and Several hide Live Text and its banner; returning to one picture brings it back.
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing })
            #expect(bar.isHidden)
            try press("c", 8, in: tab)
            #expect(await waitUntil { !viewer.isComparing && viewer.showsSeveral })
            #expect(bar.isHidden)
            tab.activePane.content.select(paths: [DiskPath(real(harness, "1.jpg"))])
            #expect(await waitUntil { !viewer.showsSeveral && !bar.isHidden })
        }

        // Jumping to a far picture that isn't preloaded keeps the banner visible in Scanning state while it loads,
        // instead of flickering off and back on.
        @Test func liveTextBannerStaysVisibleWhileUncachedPictureLoads() async throws {
            guard PictureTextReader.isSupported else { return }
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "5.jpg") {
                for name in ["1.jpg", "2.jpg", "3.jpg", "4.jpg", "5.jpg"] {
                    try TestPictures.writeTextJPEG(lines: ["SIGN \(name)"], to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            try press("t", 17, in: tab)
            let bar = try #require(viewer.liveTextBarIfMade)
            #expect(await waitUntil { bar.status == .found(lines: 1) })

            // Jump straight to 5.jpg (beyond read-ahead): banner stays shown as Scanning before 5.jpg is drawn.
            tab.activePane.content.select(paths: [DiskPath(real(harness, "5.jpg"))])
            #expect(viewer.path == DiskPath(real(harness, "5.jpg")))
            #expect(!bar.isHidden && bar.status == .scanning)
            #expect(await waitUntil { slot.drawn != nil && bar.status == .found(lines: 1) })
            #expect(!bar.isHidden)
        }
    }
}

/// Holds each look for text while it is shut, counting the looks.
@MainActor
private final class TextGate {
    var isOpen = true
    private(set) var looks = 0
    func pass() async {
        looks += 1
        while !isOpen { try? await Task.sleep(for: .milliseconds(20)) }
    }
}

/// The pictures Live Text looked at, in order, and how many it looked at at once.
@MainActor
private final class TextLooks {
    private(set) var images: [CGImage] = []
    private(set) var inFlight = 0
    private(set) var mostAtOnce = 0

    func started(_ image: CGImage) {
        images.append(image)
        inFlight += 1
        mostAtOnce = max(mostAtOnce, inFlight)
    }

    func ended() { inFlight -= 1 }
}

/// The turns the text of a picture was looked for at, in order.
@MainActor
private final class TextReaderCalls {
    var turns: [Int] = []
}
