// The in-window alerts on a window that is never shown, with a tab where they need one
import AppKit
import BrowseyFoundation
import BrowseyOperations
import Foundation
import Testing

@testable import BrowseyAppKit
@testable import BrowseyFileSystem

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct AlertTests {
        private func open() async throws -> (ExplorerHarness, MainWindowController, NSWindow) {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            return (harness, tab, try #require(tab.window))
        }

        private func card(_ tab: MainWindowController) async -> AlertCard? {
            _ = await waitUntil { tab.frontAlert != nil }
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            return tab.frontAlert
        }

        // In a browser window, whose content runs under its toolbar, an alert too tall for the middle sits in the middle
        // of the room under the toolbar and the tab bar, so its title shows, with as much space above it as below.
        @Test func aTallAlertStartsUnderTheToolbar() async throws {
            let (harness, tab, window) = try await open()
            window.setFrame(NSRect(x: 0, y: 0, width: 900, height: 300), display: false)
            harness.layout(tab)
            let lines = (1...7).map { "“Holiday photo \($0).jpg” couldn’t be copied because the disk is locked." }
            InWindowAlerts.notice(
                title: "Couldn’t Copy", message: "Some items couldn’t be copied.", detailLines: lines, in: window)
            let alert = try #require(await card(tab))
            let top = WindowChrome.panesTop(window)
            #expect(top > 0)
            #expect(alert.frame.minY > top)
            let content = try #require(window.contentView)
            #expect(alert.frame.maxY < content.bounds.height)
            #expect(abs((alert.frame.minY - top) - (content.bounds.height - alert.frame.maxY)) <= 1)
            alert.press("OK")
            await harness.close()
        }

        // A notice has one OK, focused; a click outside does nothing; Return dismisses it, and the keys typed meanwhile
        // go nowhere.
        @Test func aNoticeHasOneFocusedOKAndClosesOnlyFromIt() async throws {
            let (harness, tab, window) = try await open()
            tab.showNotice(title: "Couldn’t Open", message: "Something went wrong.")
            let alert = try #require(await card(tab))
            #expect(alert.titleLabel.stringValue == "Couldn’t Open")
            #expect(alert.messageLabel?.stringValue == "Something went wrong.")
            #expect(alert.buttons.map(\.title) == ["OK"])
            #expect(window.firstResponder === alert.buttons[0])
            #expect(tab.canPerform(.goEnclosingFolder) == false)
            // A 272 wide card, centred; its buttons 28 tall.
            #expect(alert.frame.width == 272)
            #expect(alert.buttons[0].frame.height == 28)
            try #require(tab.dialogs.first).mouseDown(with: NSEvent())
            #expect(tab.frontAlert === alert)
            DialogKeys.press(0, "a", in: window)
            #expect(tab.frontAlert === alert)
            DialogKeys.press(36, "\r", in: window)
            #expect(await waitUntil { tab.frontAlert == nil })
            await harness.close()
        }

        // Return held down answers no alert: the key coming again would press the default button of an alert that
        // came up while it was held. A Return pressed anew does.
        @Test func returnHeldDownAnswersNoAlert() async throws {
            let (harness, tab, window) = try await open()
            tab.showNotice(title: "Couldn’t Open", message: "Something went wrong.")
            let alert = try #require(await card(tab))
            DialogKeys.press(KeyCode.returnKey, "\r", repeating: true, in: window)
            DialogKeys.press(KeyCode.keypadEnter, "\u{3}", repeating: true, in: window)
            for _ in 0..<5 { await Task.yield() }
            #expect(tab.frontAlert === alert)
            DialogKeys.press(KeyCode.returnKey, "\r", in: window)
            #expect(await waitUntil { tab.frontAlert == nil })
            await harness.close()
        }

        // A rename that failed is told by its reason alone, once, under "Rename", with no "0 of 1 item done".
        @Test func aFailedRenameIsToldByItsReasonAlone() async throws {
            let (harness, tab, _) = try await open()
            let error = "An item named “b.txt” already exists."
            let started = Date(timeIntervalSince1970: 0)
            let result = WriteOperationResult(
                operationId: "write-op-1", action: .rename, status: .failed, targetPath: nil, startedAt: started,
                finishedAt: started.addingTimeInterval(1),
                summary: CopyPasteOperationSummary(
                    topLevelItemCount: 1, totalItemCount: 1, completedItemCount: 0, failedItemCount: 1,
                    skippedItemCount: 0, cancelledItemCount: 0, completedByteCount: 0, totalBytes: nil),
                items: [
                    WriteOperationItem(
                        sourcePath: "/tmp/a.txt", destinationPath: "/tmp/b.txt", status: .failed, error: error)
                ], error: error)
            CopyPasteResultPresenter().present(
                WriteOperationEvent(
                    operationId: "write-op-1", action: .rename, status: .failed, totalItemCount: 1, result: result),
                in: tab)
            let alert = try #require(await card(tab))
            #expect(alert.titleLabel.stringValue == "Rename")
            #expect(alert.buttons.map(\.title) == ["OK"])
            let lines = (alert.content.accessory as? DetailListView)?.rows.map(\.stringValue) ?? []
            let text = ([alert.titleLabel.stringValue, alert.messageLabel?.stringValue ?? ""] + lines).joined(
                separator: "\n")
            #expect(text.components(separatedBy: error).count == 2)
            #expect(!text.contains("of 1 item"))
            await harness.close()
        }
    }
}

/// The alerts themselves, on a window of the app's with no tab in it.
@MainActor
struct AlertCardTests {
    private func window(height: CGFloat = 600) -> ExplorerTabWindow {
        _ = NSApplication.shared
        let window = ExplorerTabWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: height), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: height))
        return window
    }

    private func frontAlert(_ window: NSWindow) -> AlertCard? {
        DialogScrim.front(in: window)?.panel as? AlertCard
    }

    /// Asks `question` in the background; the answer comes once a button, Return or Escape gave it.
    private final class Answer {
        var value: Bool?
    }

    private func ask(_ question: WriteQuestion, in window: NSWindow) -> Answer {
        let answer = Answer()
        Task { @MainActor in answer.value = await InWindowAlerts.confirm(question, in: window) }
        return answer
    }

    private func card(_ window: NSWindow) async -> AlertCard? {
        _ = await waitUntil { self.frontAlert(window) != nil }
        window.contentView?.layoutSubtreeIfNeeded()
        return frontAlert(window)
    }

    // A box of lines shorter than they are, with each of the system's scroll bars, changed while the alert shows: the
    // lines wrap in what the box shows, less a legacy scroller beside them, and none ends under it.
    @Test func theDetailLinesFitBesideEitherScroller() {
        ScrollerStyles.eachOpening { _ in
            let names = (0..<30).map { "A file with a name long enough to wrap in the box \($0).txt" }
            let list = DetailListView(lines: names)
            list.frame = NSRect(x: 0, y: 0, width: 300, height: 90)
            list.layoutSubtreeIfNeeded()
            #expect(list.scrolls)
            let padding = CGFloat(DialogLayout.DetailList.paddingHorizontal)
            ScrollerStyles.check(list) { _ in
                let shown = list.scroll.contentView.bounds.width
                for row in list.rows {
                    #expect(row.frame.minX == padding && row.frame.maxX <= shown - padding, "\(row.frame) in \(shown)")
                    #expect(row.frame.height == ceil(row.height(forWidth: shown - 2 * padding)))
                }
            }
        }
    }

    // An alert that was answered, or whose window closed under it, is let go with its card and buttons.
    @Test func anAlertIsLetGoOnceAnsweredOrItsWindowCloses() async throws {
        for closesWindow in [false, true] {
            let window = window()
            weak var scrim: DialogScrim?
            let answer = ask(LocalWriteRules.trashQuestion(["/folder/Alpha"]), in: window)
            _ = try #require(await card(window))
            scrim = DialogScrim.front(in: window)
            #expect(scrim != nil)
            if closesWindow {
                window.close()
            } else {
                DialogKeys.press(53, "\u{1b}", in: window)
            }
            #expect(await waitUntil { answer.value == false })
            #expect(await waitUntil(timeout: .seconds(2)) { scrim == nil }, "closes the window: \(closesWindow)")
        }
    }

    // The same for the name prompt.
    @Test func aNamePromptIsLetGoOnceClosed() async throws {
        let window = window()
        weak var scrim: DialogScrim?
        var done = false
        Task { @MainActor in
            await InWindowAlerts.askName(.rename("/folder/Alpha"), in: window) { _ in .close }
            done = true
        }
        weak var accessory: TextPromptAccessory?
        accessory = try #require(await card(window)).content.accessory as? TextPromptAccessory
        scrim = DialogScrim.front(in: window)
        #expect(scrim != nil && accessory != nil)
        DialogKeys.press(53, "\u{1b}", in: window)
        #expect(await waitUntil { done })
        #expect(await waitUntil(timeout: .seconds(2)) { scrim == nil })
        #expect(await waitUntil(timeout: .seconds(2)) { accessory == nil })
    }

    // Move to Trash opens with its button focused; Return (or the button) confirms it, and the alert goes at once.
    @Test func moveToTrashIsConfirmedWithReturnAndClosesAtOnce() async throws {
        let window = window()
        let question = LocalWriteRules.trashQuestion(["/folder/Alpha"])
        var answer = ask(question, in: window)
        var alert = try #require(await card(window))
        #expect(alert.buttons.map(\.title) == ["Cancel", "Move to Trash"])
        #expect(alert.defaultButton?.title == "Move to Trash")
        #expect(window.firstResponder === alert.defaultButton)
        #expect(alert.defaultButton?.isDestructive == false)
        DialogKeys.press(36, "\r", in: window)
        #expect(frontAlert(window) == nil)
        #expect(await waitUntil { answer.value == true })
        answer = ask(question, in: window)
        alert = try #require(await card(window))
        alert.press("Move to Trash")
        #expect(frontAlert(window) == nil)
        #expect(await waitUntil { answer.value == true })
    }

    // What can't be undone, and the dot name, open on Cancel.
    @Test func irreversibleQuestionsDefaultToCancel() async throws {
        let window = window()
        for question in [
            LocalWriteRules.deleteImmediatelyQuestion(["/folder/note.txt"]),
            LocalWriteRules.emptyTrashQuestion, LocalWriteRules.dotNameQuestion,
            LocalWriteRules.deleteWithoutTrashQuestion(["/folder/note.txt"]),
        ] {
            let answer = ask(question, in: window)
            let alert = try #require(await card(window))
            #expect(alert.buttons.map(\.title) == [question.confirmLabel, "Cancel"])
            #expect(alert.defaultButton?.title == "Cancel")
            #expect(window.firstResponder === alert.defaultButton)
            #expect(alert.buttons[0].isDestructive == question.destructive)
            DialogKeys.press(36, "\r", in: window)
            #expect(await waitUntil { answer.value == false })
        }
    }

    // Tab goes round the alert's buttons and wraps; Escape answers Cancel.
    @Test func tabStaysInsideTheAlertAndEscapeCancels() async throws {
        let window = window()
        let answer = ask(LocalWriteRules.trashQuestion(["/folder/Alpha"]), in: window)
        let alert = try #require(await card(window))
        #expect(alert.defaultButton?.suppressesFocusRing == true)
        DialogKeys.press(48, "\t", in: window)
        #expect(window.firstResponder === alert.buttons[0])
        #expect(alert.defaultButton?.suppressesFocusRing == false)
        DialogKeys.press(48, "\t", in: window)
        #expect(window.firstResponder === alert.buttons[1])
        DialogKeys.press(48, "\t", modifiers: .shift, in: window)
        #expect(window.firstResponder === alert.buttons[0])
        DialogKeys.press(53, "\u{1b}", in: window)
        #expect(await waitUntil { answer.value == false })
    }

    @Test func theUndoQuestionListsTheNamesWithItsDefault() async throws {
        let window = window()
        let names = (1...7).map { "File \($0).txt" }
        let taken = WindowWriteActions.undoQuestion(.nameTaken(names: names), .undo, .rename)
        var answer = ask(taken, in: window)
        var alert = try #require(await card(window))
        #expect(alert.buttons.map(\.title) == ["Cancel", "Keep Both"])
        #expect(alert.defaultButton?.title == "Keep Both")
        let list = try #require(alert.content.accessory as? DetailListView)
        #expect(list.rows.map(\.stringValue) == Array(names.prefix(5)) + ["and 2 more"])
        DialogKeys.press(36, "\r", in: window)
        #expect(await waitUntil { answer.value == true })
        let changed = WindowWriteActions.undoQuestion(
            .changed(items: [UndoQuestion.ChangedItem(name: "a.txt", putBack: true, replaced: false)]), .undo,
            .trash)
        answer = ask(changed, in: window)
        alert = try #require(await card(window))
        #expect(alert.buttons.map(\.title) == ["Move to Trash", "Cancel"])
        #expect(alert.defaultButton?.title == "Cancel")
        #expect(alert.buttons[0].isDestructive == false)
        #expect(alert.content.accessory == nil)
        DialogKeys.press(53, "\u{1b}", in: window)
        #expect(await waitUntil { answer.value == false })
    }

    // The name prompt selects the whole name, can't submit an empty one, keeps what was typed with the reason under
    // it, and starts again from the name when it opens again.
    @Test func theNamePromptSelectsTheNameAndShowsWhyItWasRefused() async throws {
        let window = window()
        let path = "/folder/Alpha"
        var submitted: [String] = []
        var done = false
        Task { @MainActor in
            await InWindowAlerts.askName(.rename(DiskPath(path)), in: window) { name in
                submitted.append(name)
                return name == "Taken" ? .refuse("An item named “Taken” already exists.") : .close
            }
            done = true
        }
        var alert = try #require(await card(window))
        var prompt = try #require(alert.content.accessory as? TextPromptAccessory)
        #expect(alert.titleLabel.stringValue == "Rename “Alpha”")
        #expect(alert.buttons.map(\.title) == ["Cancel", "Rename"])
        #expect(prompt.holdsKeyboard)
        #expect(prompt.field.currentEditor()?.selectedRange == NSRange(location: 0, length: 5))
        prompt.field.stringValue = "  "
        prompt.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        #expect(alert.defaultButton?.isEnabled == false)
        DialogKeys.press(36, "\r", in: window)
        #expect(submitted.isEmpty)
        prompt.field.stringValue = " Taken "
        prompt.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        DialogKeys.press(36, "\r", in: window)
        #expect(await waitUntil { !prompt.errorLabel.isHidden })
        #expect(submitted == ["Taken"])
        #expect(prompt.errorLabel.stringValue == "An item named “Taken” already exists.")
        #expect(prompt.field.stringValue == " Taken ")
        #expect(frontAlert(window) === alert)
        DialogKeys.press(53, "\u{1b}", in: window)
        #expect(await waitUntil { done })
        // Opened again, it starts from the name.
        done = false
        Task { @MainActor in
            await InWindowAlerts.askName(.newFolder(in: DiskPath(path), initialName: "untitled folder"), in: window) {
                _ in
                .close
            }
            done = true
        }
        alert = try #require(await card(window))
        prompt = try #require(alert.content.accessory as? TextPromptAccessory)
        #expect(alert.titleLabel.stringValue == "New Folder")
        #expect(alert.messageLabel?.stringValue == "In “Alpha”")
        #expect(prompt.field.stringValue == "untitled folder")
        #expect(prompt.field.currentEditor()?.selectedRange == NSRange(location: 0, length: 15))
        // Tab goes round the field and the two buttons.
        DialogKeys.press(48, "\t", in: window)
        #expect(window.firstResponder === alert.buttons[0])
        DialogKeys.press(48, "\t", in: window)
        DialogKeys.press(48, "\t", in: window)
        #expect(prompt.holdsKeyboard)
        alert.press("Create Folder")
        #expect(await waitUntil { done })
    }

    // A name typed through an input method (Japanese, Chinese, Korean input): the keys pressed while it composes are
    // its own. Tab, which chooses among what it offers, doesn't go round the alert's controls; Return, which converts
    // what was typed, submits nothing; and Escape, which cancels it, leaves the prompt up. Once the text is the
    // field's own, Return submits it.
    @Test func theNamePromptLeavesItsKeysToAnInputMethodComposing() async throws {
        let window = window()
        var submitted: [String] = []
        var done = false
        Task { @MainActor in
            await InWindowAlerts.askName(.newFolder(in: "/folder/Alpha", initialName: "untitled folder"), in: window) {
                name in
                submitted.append(name)
                return .close
            }
            done = true
        }
        let alert = try #require(await card(window))
        let prompt = try #require(alert.content.accessory as? TextPromptAccessory)
        try DialogKeys.compose("にほん", in: prompt.field)
        #expect(alert.defaultButton?.isEnabled == true)
        DialogKeys.press(KeyCode.tab, "\t", in: window)
        #expect(!alert.keyboardMoved)
        try DialogKeys.compose("にほん", in: prompt.field)
        DialogKeys.press(KeyCode.returnKey, "\r", in: window)
        for _ in 0..<5 { await Task.yield() }
        #expect(submitted.isEmpty)
        #expect(!done)
        #expect(frontAlert(window) === alert)
        try DialogKeys.compose("にほん", in: prompt.field)
        DialogKeys.press(KeyCode.escape, "\u{1b}", in: window)
        for _ in 0..<5 { await Task.yield() }
        #expect(!done)
        #expect(frontAlert(window) === alert)
        try DialogKeys.compose("日本", in: prompt.field).unmarkText()
        DialogKeys.press(KeyCode.returnKey, "\r", in: window)
        #expect(await waitUntil { done })
        #expect(submitted == ["日本"])
    }

    // Given names, the prompt lists them from a button at the field's end; the one chosen replaces the name, selected,
    // and a message that follows the name follows it whether it is chosen or typed.
    @Test func theNamePromptListsNamesToChooseFromAndItsMessageFollowsTheName() async throws {
        #expect(TextPromptAccessory(text: "", label: "Name", selectsAll: true).namesButton == nil)
        let window = window()
        var prompt = NamePrompt(
            title: "Save Window as Workspace", message: "Downloads", label: "Workspace name", submitLabel: "Save",
            initialName: "Downloads")
        prompt.names = ["Clients", "Photos"]
        prompt.namesLabel = "Saved Workspaces"
        var submitted: [String] = []
        var done = false
        Task { @MainActor in
            await InWindowAlerts.askName(prompt, in: window, message: { "Named \($0)" }) { name in
                submitted.append(name)
                return .close
            }
            done = true
        }
        let alert = try #require(await card(window))
        alert.layoutSubtreeIfNeeded()
        let accessory = try #require(alert.content.accessory as? TextPromptAccessory)
        let button = try #require(accessory.namesButton)
        #expect(button.accessibilityLabel() == "Saved Workspaces")
        #expect(accessory.field.frame.maxX <= button.frame.minX)
        #expect(alert.messageLabel?.stringValue == "Downloads")
        let menu = accessory.namesMenu()
        #expect(menu.items.map(\.title) == ["Clients", "Photos"])

        menu.performActionForItem(at: 1)
        #expect(accessory.field.stringValue == "Photos")
        #expect(accessory.field.currentEditor()?.selectedRange == NSRange(location: 0, length: 6))
        #expect(alert.messageLabel?.stringValue == "Named Photos")
        accessory.field.stringValue = "Clie"
        accessory.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        #expect(alert.messageLabel?.stringValue == "Named Clie")
        DialogKeys.press(36, "\r", in: window)
        #expect(await waitUntil { done })
        #expect(submitted == ["Clie"])
    }

    // The eject questions stack their three buttons, the default on top; Escape cancels.
    @Test func theEjectQuestionsStackTheirButtons() async throws {
        let window = window()
        let presenter = InWindowEjectPresenter(window: { window })
        var which: EjectWhichVolumesAnswer?
        presenter.askWhichVolumes(name: "Data", otherNames: ["Backup"]) { which = $0 }
        var alert = try #require(await card(window))
        #expect(alert.buttons.map(\.title) == ["Eject All", "Eject", "Cancel"])
        #expect(alert.content.isStacked)
        #expect(alert.defaultButton === alert.buttons[0])
        #expect(alert.buttons[0].frame.minY < alert.buttons[1].frame.minY)
        #expect(alert.buttons[0].frame.width == alert.buttons[1].frame.width)
        DialogKeys.press(53, "\u{1b}", in: window)
        #expect(await waitUntil { which == .cancel })
        var busy: EjectBusyAnswer?
        presenter.askBusy(EjectNotice(title: "Busy", message: "In use.")) { busy = $0 }
        alert = try #require(await card(window))
        #expect(alert.buttons.map(\.title) == ["Try Again", "Force Eject", "Cancel"])
        #expect(alert.buttons[1].isDestructive)
        DialogKeys.press(36, "\r", in: window)
        #expect(await waitUntil { busy == .retry })
        presenter.show(EjectNotice(title: "Couldn’t Eject", message: "No."))
        alert = try #require(await card(window))
        #expect(alert.buttons.map(\.title) == ["OK"])
        alert.press("OK")
        #expect(await waitUntil { frontAlert(window) == nil })
    }

    // A long list in a short window: the alert stays inside the window with its buttons in view, and the list scrolls.
    // In a tall window the same list is drawn whole.
    @Test func aLongListScrollsInAShortWindow() async throws {
        let lines = (1...7).map {
            "“Holiday photo \($0).jpg” couldn’t be copied because the disk is locked for writing."
        }
        for height: CGFloat in [600, 300] {
            let window = window(height: height)
            InWindowAlerts.notice(
                title: "Couldn’t Copy", message: "Some items couldn’t be copied.", detailLines: lines, in: window)
            let alert = try #require(await card(window))
            let list = try #require(alert.content.accessory as? DetailListView)
            let room = try #require(window.contentView).bounds.height
            #expect(alert.frame.height <= room, "window \(height)")
            let button = try #require(alert.buttons.first)
            #expect(alert.bounds.contains(button.frame), "window \(height)")
            #expect(list.scrolls == (height < 600), "window \(height)")
            #expect(list.bounds.height >= (list.scrollingHeight(forWidth: list.bounds.width) ?? 0) - 1)
            // The keys scroll it, and only when it scrolls; the default button keeps the keyboard.
            let clip = list.scroll.contentView
            // At its top, on whole points: a list between two was moved onto the screen's pixels, a fraction down.
            #expect(clip.bounds.origin.y == 0, "window \(height)")
            let place = list.convert(list.bounds, to: nil).origin
            #expect(place.y == place.y.rounded() && place.x == place.x.rounded(), "window \(height)")
            DialogKeys.press(119, "\u{F72B}", in: window)
            let end = clip.bounds.origin.y
            #expect((end > 0) == list.scrolls, "window \(height)")
            DialogKeys.press(126, "\u{F700}", in: window)
            if list.scrolls { #expect(clip.bounds.origin.y < end) }
            DialogKeys.press(115, "\u{F729}", in: window)
            #expect(clip.bounds.origin.y == 0)
            #expect(window.firstResponder === alert.defaultButton)
            alert.press("OK")
            #expect(await waitUntil { frontAlert(window) == nil })
        }
    }

    // A few names long enough to wrap over many lines scroll in a short window as many short ones do: the list keeps
    // a few lines of text, not a few names, and the buttons stay in view.
    @Test func aFewLongNamesScrollInAShortWindow() async throws {
        let long = String(repeating: "A very long folder name that goes on ", count: 12)
        let lines = (1...3).map { "“\(long)\($0)” couldn’t be copied." }
        let window = window(height: 300)
        InWindowAlerts.notice(
            title: "Couldn’t Copy", message: "Some items couldn’t be copied.", detailLines: lines, in: window)
        let alert = try #require(await card(window))
        let list = try #require(alert.content.accessory as? DetailListView)
        #expect(alert.frame.height <= (try #require(window.contentView).bounds.height))
        let button = try #require(alert.buttons.first)
        #expect(alert.bounds.contains(button.frame))
        #expect(list.scrolls)
        alert.press("OK")
        #expect(await waitUntil { frontAlert(window) == nil })
    }
}
