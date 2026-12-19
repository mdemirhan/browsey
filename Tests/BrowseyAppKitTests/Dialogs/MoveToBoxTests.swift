// The Move To box of a windowless tab with the app's file operations
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct MoveToBoxTests {
        private func open() async throws -> WritingWindow {
            let window = try await WritingWindow.open()
            window.tab.updatePreferences { $0.favorites = [] }
            let store = window.harness.store
            MainWindowController.visitStore = { store }
            return window
        }

        private func close(_ window: WritingWindow) async {
            await window.close()
        }

        private func openMove(_ window: WritingWindow, _ names: [String]) throws -> GoToFolderBox {
            window.select(names)
            window.tab.perform(.moveSelection)
            let box = try #require(window.tab.goToBox)
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            return box
        }

        private func submit(_ box: GoToFolderBox, _ text: String, in window: WritingWindow) {
            DialogKeys.type(text, into: box)
            DialogKeys.press(36, "\r", in: window.tab.window)
        }

        /// The folder as the box shows it: from "~", ending in "/".
        private func shown(_ path: String) -> String {
            Places.abbreviate(DiskPath(path), homePath: DiskPath(FileManager.default.homeDirectoryForCurrentUser.path))
                + "/"
        }

        // Move To opens no tab: no hint of ⌘↩, Move says Move with ⌘ held, and ⌘↩ moves nothing.
        @Test func commandOpensNoTabFromMoveTo() async throws {
            let window = try await open()
            let group = try #require(window.tab.group)
            let box = try openMove(window, ["note.txt"])
            DialogKeys.type("~/", into: box)
            #expect(!box.hintLabel.stringValue.contains("⌘↩"))
            DialogKeys.hold(.command, in: window.tab.window)
            #expect(box.submitButton.title == "Move")
            DialogKeys.type(window.folder.appendingPathComponent("Alpha").path, into: box)
            DialogKeys.press(36, "\r", modifiers: .command, in: window.tab.window)
            #expect(!box.state.submitting && window.tab.goToBox === box && group.tabs.count == 1)
            #expect(FileManager.default.fileExists(atPath: window.folder.appendingPathComponent("note.txt").path))
            box.onClose()
            await close(window)
        }

        // ⇧⌘M opens Move To on the folder shown, all of it selected; Return there says the item is in it already;
        // Choose… fills the field from the picker; Move moves, the box closes and the folder is remembered.
        @Test func movesIntoTheFolderChosen() async throws {
            let window = try await open()
            var pickedFrom: [String?] = []
            let alpha = window.folder.appendingPathComponent("Alpha").path
            MainWindowController.pickDirectory = { path, _ in
                pickedFrom.append(path?.string)
                return DiskPath(alpha)
            }
            let box = try openMove(window, ["note.txt"])
            #expect(box.titleLabel?.stringValue == "Move \u{201C}note.txt\u{201D} To")
            #expect(box.field.accessibilityLabel() == "Destination folder")
            #expect(box.submitButton.title == "Move")
            #expect(box.field.stringValue == shown(window.folder.path))
            let editor = try #require(box.field.currentEditor())
            #expect(editor.selectedRange == NSRange(location: 0, length: (box.field.stringValue as NSString).length))
            #expect(box.submitButton.isEnabled)
            #expect(box.browseButton?.title == "Choose…")
            #expect(box.rowViews.first(where: \.isSelected) == nil)
            #expect(window.tab.focusedPane == nil)
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(
                await waitUntil { box.errorLabel.stringValue == "\u{201C}note.txt\u{201D} is already in this folder." })
            #expect(window.exists("note.txt"))
            #expect(window.tab.goToBox === box)
            try #require(box.browseButton).perform()
            #expect(await waitUntil { box.field.stringValue == alpha })
            #expect(pickedFrom == [window.tab.folderPath.string])
            #expect(box.submitButton.isEnabled)
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(await waitUntil { window.exists("Alpha/note.txt") })
            #expect(!window.exists("note.txt"))
            #expect(await waitUntil { window.tab.goToBox == nil })
            #expect(window.harness.store.destinations().map(\.path) == [DiskPath(alpha)])
            await close(window)
        }

        // A destination typed through an input method (Japanese, Chinese, Korean input): Return and Escape while it
        // composes are its own, so nothing moves and the box stays. Once the text is the field's own, Return moves.
        @Test func returnAndEscapeAreTheInputMethodsWhileItComposes() async throws {
            let window = try await open()
            let box = try openMove(window, ["note.txt"])
            let alpha = window.folder.appendingPathComponent("Alpha").path
            try DialogKeys.compose(alpha, in: box.field)
            DialogKeys.press(KeyCode.returnKey, "\r", in: window.tab.window)
            for _ in 0..<5 { await Task.yield() }
            #expect(!box.state.submitting)
            #expect(window.exists("note.txt"))
            #expect(window.tab.goToBox === box)
            try DialogKeys.compose(alpha, in: box.field)
            DialogKeys.press(KeyCode.escape, "\u{1b}", in: window.tab.window)
            #expect(window.tab.goToBox === box)
            try DialogKeys.compose(alpha, in: box.field).unmarkText()
            DialogKeys.press(KeyCode.returnKey, "\r", in: window.tab.window)
            #expect(await waitUntil { window.exists("Alpha/note.txt") })
            #expect(await waitUntil { window.tab.goToBox == nil })
            await close(window)
        }

        // A folder typed that isn't there, in one that is, says before any Return how two make it. Typed on to another
        // path, the hint goes with the text it was for. (Where the first Return would refuse to make the folder, the
        // hint, which asks the same check, never shows: those refusals are tested with the Return.)
        @Test func aFolderThatCanBeMadeSaysHowBeforeReturn() async throws {
            let window = try await open()
            let box = try openMove(window, ["note.txt", "Alpha"])
            let made =
                "No folders match this path. Press Return twice to create the folder \u{201C}Nowhere\u{201D} and "
                + "move the 2 items into it."
            DialogKeys.type(window.folder.appendingPathComponent("Nowhere").path, into: box)
            #expect(await waitUntil { box.emptyLabel.stringValue == made && !box.emptyLabel.isHidden })
            #expect(box.submitButton.title == "Move")
            #expect(!window.exists("Nowhere"))
            DialogKeys.type(window.folder.appendingPathComponent("Nowhere/Deeper").path, into: box)
            #expect(await waitUntil { box.emptyLabel.stringValue == "No folders match this path" })
            DialogKeys.type(window.folder.appendingPathComponent("Alpha/Inside").path, into: box)
            #expect(await waitUntil { box.emptyLabel.stringValue == "No folders match this path" })
            await close(window)
        }

        // A folder that isn't there, in one that is, is offered to be made: the button says Create Folder and Move, and the
        // next Return makes it and moves the item into it. Typing something else takes the offer back.
        @Test func makesAFolderThatIsNotThereYet() async throws {
            let window = try await open()
            let box = try openMove(window, ["note.txt"])
            let nowhere = window.folder.appendingPathComponent("Nowhere").path
            submit(box, nowhere, in: window)
            #expect(await waitUntil { box.submitButton.title == "Create Folder and Move" })
            #expect(
                box.errorLabel.stringValue
                    == "There\u{2019}s no folder \u{201C}Nowhere\u{201D} yet. "
                    + "Create Folder and Move makes it, then moves the items.")
            #expect(!window.exists("Nowhere"))
            DialogKeys.type(nowhere + "2", into: box)
            #expect(box.submitButton.title == "Move")
            #expect(box.errorLabel.isHidden)
            submit(box, nowhere, in: window)
            #expect(await waitUntil { box.submitButton.title == "Create Folder and Move" })
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(await waitUntil { window.exists("Nowhere/note.txt") })
            #expect(await waitUntil { window.tab.goToBox == nil })
            #expect(!window.exists("note.txt"))
            await close(window)
        }

        // A text edited in the Viewer view is asked about before Create Folder and Move makes its folder: Cancel leaves no
        // folder, the box and the edits; Don't Save makes it and moves the file.
        @Test func asksAboutEditsBeforeMakingTheFolder() async throws {
            let window = try await open()
            window.select(["note.txt"])
            window.tab.perform(.viewAsViewer)
            #expect(await waitUntil { window.tab.viewerInView?.isText == true })
            let viewer = try #require(window.tab.viewerInView)
            viewer.setEditing(true)
            viewer.textView.insertText("more ", replacementRange: NSRange(location: 0, length: 0))
            // As the strip's right-click Move To… does: the keyboard in the text keeps the list's keys from it.
            window.tab.openMoveDialog([try #require(viewer.path)], try #require(window.tab.writeActions))
            let box = try #require(window.tab.goToBox)
            let nowhere = window.folder.appendingPathComponent("Nowhere").path
            submit(box, nowhere, in: window)
            #expect(await waitUntil { box.submitButton.title == "Create Folder and Move" })
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(await waitUntil { window.tab.frontAlert != nil })
            #expect(!window.exists("Nowhere"), "nothing made while it asks")
            try #require(window.tab.frontAlert?.buttons.first { $0.title == "Cancel" }).performClick(nil)
            #expect(await waitUntil { window.tab.frontAlert == nil })
            #expect(!window.exists("Nowhere"))
            #expect(await waitUntil { window.tab.goToBox === box && !box.state.submitting })
            #expect(viewer.isDirty)
            #expect(box.submitButton.title == "Create Folder and Move")
            #expect(box.field.currentEditor() != nil, "the field has the keyboard again")
            box.submitButton.performClick(nil)
            #expect(await waitUntil { window.tab.frontAlert != nil })
            try #require(window.tab.frontAlert?.buttons.first { $0.title == "Don\u{2019}t Save" }).performClick(nil)
            #expect(await waitUntil { window.exists("Nowhere/note.txt") })
            #expect(await waitUntil { window.tab.goToBox == nil })
            await close(window)
        }

        // A destination that is a file, or in a folder that isn't there, keeps the box open with the reason.
        @Test func refusesADestinationThatIsNotAFolder() async throws {
            let window = try await open()
            let box = try openMove(window, ["note.txt"])
            submit(box, window.folder.appendingPathComponent("Nowhere/Deeper").path, in: window)
            #expect(await waitUntil { box.errorLabel.stringValue == "Destination must be an existing folder." })
            #expect(window.tab.goToBox === box)
            #expect(box.cancelButton.isEnabled)
            submit(box, window.folder.appendingPathComponent("note.txt").path, in: window)
            #expect(await waitUntil { !box.state.submitting })
            #expect(box.errorLabel.stringValue == "Destination must be an existing folder.")
            #expect(window.exists("note.txt"))
            await close(window)
        }

        // What the analysis refuses (moving into the folder the item is in, a folder into itself, an item gone
        // meanwhile) is said under the field and the box stays.
        @Test func keepsTheBoxOpenWhenTheAnalysisRefuses() async throws {
            let window = try await open()
            var box = try openMove(window, ["note.txt"])
            submit(box, window.folder.path, in: window)
            #expect(await waitUntil { !box.errorLabel.isHidden })
            #expect(window.tab.goToBox === box)
            DialogKeys.press(53, "\u{1b}", in: window.tab.window)
            box = try openMove(window, ["Alpha"])
            submit(box, window.folder.appendingPathComponent("Alpha/Inner").path, in: window)
            #expect(await waitUntil { !box.errorLabel.isHidden })
            #expect(window.exists("Alpha/Inner"))
            DialogKeys.press(53, "\u{1b}", in: window.tab.window)
            box = try openMove(window, ["note.txt"])
            try FileManager.default.removeItem(at: window.folder.appendingPathComponent("note.txt"))
            submit(box, window.folder.appendingPathComponent("Beta").path, in: window)
            #expect(await waitUntil { !box.errorLabel.isHidden })
            #expect(window.tab.goToBox === box)
            await close(window)
        }

        // A folder that isn't there yet, typed inside the item being moved or in the Trash, is refused before it is
        // offered to be made: made first, it was left behind when the move was then refused.
        @Test func makesNoFolderInsideTheItemMovedOrInTheTrash() async throws {
            let window = try await open()
            var box = try openMove(window, ["Alpha"])
            submit(box, window.folder.appendingPathComponent("Alpha/New").path, in: window)
            #expect(
                await waitUntil {
                    box.errorLabel.stringValue == "\u{201C}Alpha\u{201D} can\u{2019}t be moved into itself."
                })
            #expect(box.submitButton.title == "Move")
            DialogKeys.press(36, "\r", in: window.tab.window)
            await settle()
            #expect(!window.exists("Alpha/New"))
            DialogKeys.press(53, "\u{1b}", in: window.tab.window)
            if window.tab.goToBox != nil { DialogKeys.press(53, "\u{1b}", in: window.tab.window) }

            let trash = window.folder.appendingPathComponent(".Trash")
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            window.tab.trashHomePath = DiskPath(window.folder.path)
            box = try openMove(window, ["note.txt"])
            submit(box, trash.appendingPathComponent("New").path, in: window)
            #expect(await waitUntil { box.errorLabel.stringValue == "Items can\u{2019}t be moved into the Trash." })
            #expect(box.submitButton.title == "Move")
            #expect(!window.exists(".Trash/New") && window.exists("note.txt"))
            await close(window)
        }

        // With another operation running the start is refused under the field; the list's commands wait while the box
        // is up.
        @Test func saysAnotherOperationRunsAndTheListWaits() async throws {
            let window = try await open()
            let box = try openMove(window, ["note.txt"])
            #expect(!window.tab.canPerform(.trashSelection))
            #expect(!window.tab.canPerform(.duplicateSelection))
            let session = try #require(window.tab.group.map { window.operations.session(for: $0) })
            session.applyCard(WriteOperationCardState(action: .copyTo, stage: .running, targetPath: "/x"))
            submit(box, window.folder.appendingPathComponent("Alpha").path, in: window)
            #expect(await waitUntil { box.errorLabel.stringValue == WriteDialogs.busyMessage })
            #expect(window.exists("note.txt"))
            session.applyCard(nil)
            DialogKeys.press(53, "\u{1b}", in: window.tab.window)
            // Busy before it opens: the notice, and no box.
            session.applyCard(WriteOperationCardState(action: .copyTo, stage: .running, targetPath: "/x"))
            window.tab.perform(.moveSelection)
            #expect(window.tab.goToBox == nil)
            #expect(window.recorder.shown.map(\.title) == ["Couldn’t Move"])
            session.applyCard(nil)
            await close(window)
        }

        // A quoted destination folder path (single or double quotes) moves the item into that folder.
        @Test func movesIntoAQuotedDestinationPath() async throws {
            let window = try await open()
            let destination = window.folder.appendingPathComponent("Archive (2026)")
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            let box = try openMove(window, ["note.txt"])
            submit(box, "'\(destination.path)'", in: window)
            #expect(await waitUntil { window.exists("Archive (2026)/note.txt") })
            #expect(!window.exists("note.txt"))
            #expect(await waitUntil { window.tab.goToBox == nil })
            await close(window)
        }

        // An escaped trailing space picks the spaced sibling instead of trimming to the unspaced twin.
        @Test func escapedTrailingSpaceMovesIntoSpacedSibling() async throws {
            let window = try await open()
            let plain = window.folder.appendingPathComponent("report")
            let spaced = window.folder.appendingPathComponent("report ")
            try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: spaced, withIntermediateDirectories: true)
            let box = try openMove(window, ["note.txt"])
            submit(box, plain.path + "\\ ", in: window)
            #expect(await waitUntil { window.exists("report /note.txt") })
            #expect(!window.exists("report/note.txt"))
            #expect(await waitUntil { window.tab.goToBox == nil })
            await close(window)
        }

        // Create Folder and Move preserves a trailing space protected by quotes in the created folder's exact bytes.
        @Test func createAndMovePreservesTrailingSpaceInQuotedFolderName() async throws {
            let window = try await open()
            let spaced = window.folder.appendingPathComponent("Archive ").path
            let box = try openMove(window, ["note.txt"])
            submit(box, "'\(spaced)'", in: window)
            #expect(await waitUntil { box.state.createsFolder && box.submitButton.title == "Create Folder and Move" })
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(await waitUntil { window.exists("Archive /note.txt") })
            #expect(!window.exists("Archive/note.txt"))
            #expect(await waitUntil { window.tab.goToBox == nil })
            #expect(window.harness.store.destinations().contains { Array($0.path.string.utf8) == Array(spaced.utf8) })
            await close(window)
        }

        // Move To resolves ".." after a directory symlink on disk instead of collapsing it lexically.
        @Test func moveToResolvesDotDotThroughDirectorySymlinkOnDisk() async throws {
            let window = try await open()
            let work = window.folder.appendingPathComponent("work")
            let archiveSubdir = window.folder.appendingPathComponent("archive/subdir")
            let realInbox = window.folder.appendingPathComponent("archive/Inbox")
            let lexicalInbox = window.folder.appendingPathComponent("work/Inbox")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: archiveSubdir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: realInbox, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: lexicalInbox, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                atPath: work.appendingPathComponent("link").path, withDestinationPath: archiveSubdir.path)

            let box = try openMove(window, ["note.txt"])
            submit(box, "'\(work.path)/link/../Inbox'", in: window)
            #expect(await waitUntil { window.exists("archive/Inbox/note.txt") })
            #expect(!window.exists("work/Inbox/note.txt"))
            #expect(await waitUntil { window.tab.goToBox == nil })
            await close(window)
        }

        // Confirming Create Folder and Move creates the exact offered destination even if an unescaped twin appears before
        // confirmation.
        @Test func confirmingCreateAndMoveKeepsOfferedLiteralDestination() async throws {
            let window = try await open()
            let literal = window.folder.appendingPathComponent("New\\ Folder")
            let unescapedTwin = window.folder.appendingPathComponent("New Folder")
            let box = try openMove(window, ["note.txt"])
            submit(box, literal.path, in: window)
            #expect(await waitUntil { box.state.createsFolder && box.submitButton.title == "Create Folder and Move" })
            // Another process creates the unescaped twin before confirmation.
            try FileManager.default.createDirectory(at: unescapedTwin, withIntermediateDirectories: true)
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(await waitUntil { window.exists("New\\ Folder/note.txt") })
            #expect(!window.exists("New Folder/note.txt"))
            #expect(await waitUntil { window.tab.goToBox == nil })
            await close(window)
        }

        // Unresolved ".." after a directory symlink never collapses lexically into an existing sibling tree.
        @Test func moveToRejectsUnresolvedDotDotThroughSymlinkWhenSiblingExists() async throws {
            let window = try await open()
            let work = window.folder.appendingPathComponent("work")
            let archiveSubdir = window.folder.appendingPathComponent("archive/2025")
            let archiveInbox = window.folder.appendingPathComponent("archive/Inbox")
            let siblingExports = window.folder.appendingPathComponent("work/Exports/Final")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: archiveSubdir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: archiveInbox, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: siblingExports, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                atPath: work.appendingPathComponent("current").path, withDestinationPath: archiveSubdir.path)

            let box = try openMove(window, ["note.txt"])
            // Missing intermediate folder under archive, existing sibling tree under work: must refuse, not redirect.
            submit(box, "\(work.path)/current/../Exports/Final", in: window)
            #expect(await waitUntil { !box.state.submitting && box.state.error != nil })
            #expect(window.exists("note.txt"))
            #expect(!window.exists("work/Exports/Final/note.txt"))

            // ".." after a missing intermediate directory must also be refused instead of collapsing into archive/Inbox.
            submit(box, "\(work.path)/current/../Missing/../Inbox", in: window)
            #expect(await waitUntil { !box.state.submitting && box.state.error != nil })
            #expect(window.exists("note.txt"))
            #expect(!window.exists("archive/Inbox/note.txt"))

            // ".." or "." after a regular file must be rejected rather than resolving the file as parent and
            // collapsing into the containing folder.
            let report = window.folder.appendingPathComponent("archive/report.txt")
            try Data("report".utf8).write(to: report)
            submit(box, "\(report.path)/..", in: window)
            #expect(await waitUntil { !box.state.submitting && box.state.error != nil })
            #expect(window.exists("note.txt"))
            #expect(!window.exists("archive/note.txt"))
            submit(box, "\(report.path)/.", in: window)
            #expect(await waitUntil { !box.state.submitting && box.state.error != nil })
            #expect(window.exists("note.txt"))
            // An ELOOP symlink loop must be rejected rather than resetting the symlink limit per prefix component.
            let loopA = window.folder.appendingPathComponent("loopA")
            let loopB = window.folder.appendingPathComponent("loopB")
            try FileManager.default.createSymbolicLink(atPath: loopA.path, withDestinationPath: loopB.path)
            try FileManager.default.createSymbolicLink(atPath: loopB.path, withDestinationPath: loopA.path)
            submit(box, loopA.path, in: window)
            #expect(await waitUntil { !box.state.submitting && box.state.error != nil })
            #expect(window.exists("note.txt"))
            box.onClose()
            await close(window)
        }

        // Choosing a folder whose name ends in a space via Choose… preserves that exact folder on a second Choose…
        // press and moves into it rather than a trimmed sibling.
        @Test func chooseFolderPreservesTrailingSpaceOverTrimmedSibling() async throws {
            let window = try await open()
            let plain = window.folder.appendingPathComponent("Exports")
            let spaced = window.folder.appendingPathComponent("Exports ")
            try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: spaced, withIntermediateDirectories: true)
            var pickedFrom: [String?] = []
            MainWindowController.pickDirectory = { path, _ in
                pickedFrom.append(path?.string)
                return pickedFrom.count == 1 ? DiskPath(spaced.path) : nil
            }
            let box = try openMove(window, ["note.txt"])
            try #require(box.browseButton).perform()
            #expect(await waitUntil { box.state.text == spaced.path })
            // A second Choose… starts at the exact picked folder with its trailing space intact.
            try #require(box.browseButton).perform()
            try #require(await waitUntil { pickedFrom.count == 2 })
            #expect(pickedFrom.dropFirst().first == spaced.path)
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(await waitUntil { window.exists("Exports /note.txt") })
            #expect(!window.exists("Exports/note.txt"))
            #expect(await waitUntil { window.tab.goToBox == nil })
            await close(window)
        }

        // Closing the Move To box while destination validation is in flight cancels the move before starting a write.
        @Test func dismissingMoveToBoxDuringValidationCancelsWrite() async throws {
            let window = try await open()
            let dest = window.folder.appendingPathComponent("Alpha")
            let box = try openMove(window, ["note.txt"])
            submit(box, dest.path, in: window)
            // Dismiss immediately before the async validation task reaches start().
            box.onClose()
            #expect(window.tab.goToBox == nil)
            // The check of the folder ends cancelled and the box is no longer busy; a move started would leave it busy.
            #expect(await waitUntil { !box.state.submitting })
            await drainMainQueue()
            #expect(window.exists("note.txt"))
            #expect(!window.exists("Alpha/note.txt"))
            await close(window)
        }
    }
}
