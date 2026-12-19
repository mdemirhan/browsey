// File ▸ Links & Aliases in a tab: links beside their items or in a folder chosen in the Move To box, relative or not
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
    @Suite struct LinksAndAliasesWindowTests {
        private func open() async throws -> WritingWindow {
            let window = try await WritingWindow.open()
            window.tab.updatePreferences { $0.favorites = [] }
            let store = window.harness.store
            MainWindowController.visitStore = { store }
            return window
        }

        private func path(_ window: WritingWindow, _ relative: String) -> String {
            window.folder.appendingPathComponent(relative).path
        }

        /// What the symbolic link at `relative` holds, nil for none.
        private func held(_ window: WritingWindow, _ relative: String) -> String? {
            try? FileManager.default.destinationOfSymbolicLink(atPath: path(window, relative))
        }

        private func openBox(_ window: WritingWindow, _ command: AppCommand, _ names: [String]) throws -> GoToFolderBox
        {
            window.select(names)
            #expect(window.tab.canPerform(command))
            window.tab.perform(command)
            let box = try #require(window.tab.goToBox)
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            return box
        }

        private func submit(_ box: GoToFolderBox, _ text: String, in window: WritingWindow) {
            if !text.isEmpty { DialogKeys.type(text, into: box) }
            DialogKeys.press(36, "\r", in: window.tab.window)
        }

        // Make Alias In… is the Move To box with its own title and button, Choose… kept, on the folder shown: an alias
        // made in the folder chosen keeps " alias" and leads to the item; the box closes and one Undo takes it away.
        @Test func makeAliasInMakesFindersAliasInTheFolderChosen() async throws {
            let window = try await open()
            let box = try openBox(window, .makeAliasIn, ["note.txt"])
            #expect(box.titleLabel?.stringValue == "Make Alias of \u{201C}note.txt\u{201D} In")
            #expect(box.submitButton.title == "Make Alias")
            #expect(box.browseButton?.title == "Choose\u{2026}")
            submit(box, path(window, "Alpha"), in: window)
            #expect(await waitUntil { window.exists("Alpha/note.txt alias") && !window.tab.isWriteLocked })
            let made = DiskPath(path(window, "Alpha/note.txt alias"))
            #expect(Links.isFinderAlias(made))
            #expect(Links.original(of: made) == DiskPath(path(window, "note.txt")))
            #expect(await waitUntil { window.tab.goToBox == nil })
            window.tab.perform(.undo)
            #expect(await waitUntil { !window.exists("Alpha/note.txt alias") && !window.tab.isWriteLocked })
            #expect(window.exists("note.txt"))
            await window.close()
        }

        // Return at once makes them in the folder shown, the items' own, named and numbered as beside them; nothing is
        // ever replaced.
        @Test func theFolderShownIsTheItemsOwnAndNamesAreNumbered() async throws {
            let window = try await open()
            for expected in ["note.txt symlink", "note.txt symlink 2"] {
                let box = try openBox(window, .makeSymbolicLinkIn, ["note.txt"])
                #expect(box.titleLabel?.stringValue == "Make Symbolic Link to \u{201C}note.txt\u{201D} In")
                #expect(box.submitButton.title == "Make Link")
                submit(box, "", in: window)
                #expect(await waitUntil { held(window, expected) != nil && !window.tab.isWriteLocked })
                #expect(await waitUntil { window.tab.goToBox == nil })
            }
            // The whole path, as Make Symbolic Link holds it.
            #expect(held(window, "note.txt symlink") == path(window, "note.txt"))
            #expect(try String(contentsOfFile: path(window, "note.txt symlink"), encoding: .utf8).isEmpty == false)
            await window.close()
        }

        // Make Relative Symbolic Link In… holds the way from the folder chosen: the link still leads to the item when
        // both are moved together.
        @Test func aRelativeLinkInAnotherFolderHoldsTheWayFromIt() async throws {
            let window = try await open()
            let box = try openBox(window, .makeRelativeSymbolicLinkIn, ["note.txt"])
            #expect(box.titleLabel?.stringValue == "Make Relative Symbolic Link to \u{201C}note.txt\u{201D} In")
            #expect(box.submitButton.title == "Make Relative Link")
            submit(box, path(window, "Alpha"), in: window)
            #expect(await waitUntil { held(window, "Alpha/note.txt symlink") != nil && !window.tab.isWriteLocked })
            #expect(held(window, "Alpha/note.txt symlink") == "../note.txt")
            await window.close()
        }

        // Make Relative Symbolic Link, beside the item, holds its name alone.
        @Test func aRelativeLinkBesideItsItemHoldsItsName() async throws {
            let window = try await open()
            window.select(["note.txt"])
            #expect(window.tab.canPerform(.makeRelativeSymbolicLink))
            window.tab.perform(.makeRelativeSymbolicLink)
            #expect(await waitUntil { held(window, "note.txt symlink") != nil && !window.tab.isWriteLocked })
            #expect(held(window, "note.txt symlink") == "note.txt")
            await window.close()
        }

        // A folder typed that isn't there is offered first, in the box's own words, then made with the link in it.
        @Test func aFolderTypedThatIsntThereIsMadeFirst() async throws {
            let window = try await open()
            let box = try openBox(window, .makeSymbolicLinkIn, ["note.txt"])
            let new = path(window, "Alpha/New")
            submit(box, new, in: window)
            #expect(await waitUntil { box.submitButton.title == "Create Folder and Make Link" })
            #expect(
                box.errorLabel.stringValue
                    == "There\u{2019}s no folder \u{201C}New\u{201D} yet. Create Folder and Make Link makes it, then makes the links."
            )
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(await waitUntil { held(window, "Alpha/New/note.txt symlink") != nil && !window.tab.isWriteLocked })
            await window.close()
        }

        // The hint before any Return names what each box makes, one or several.
        @Test func theHintNamesWhatTheBoxMakes() async throws {
            let window = try await open()
            let box = try openBox(window, .makeRelativeSymbolicLinkIn, ["note.txt"])
            DialogKeys.type(path(window, "Alpha/New"), into: box)
            #expect(
                await waitUntil {
                    box.emptyLabel.stringValue
                        == "No folders match this path. Press Return twice to create the folder \u{201C}New\u{201D} "
                        + "and make the relative link in it."
                })
            await window.close()
        }

        // The longest of the boxes' buttons, a relative link made in a folder made first, fits its title and stays
        // clear of Choose… and Cancel inside the footer.
        @Test func theLongestButtonFitsBesideTheOthers() async throws {
            let window = try await open()
            let box = try openBox(window, .makeRelativeSymbolicLinkIn, ["note.txt"])
            submit(box, path(window, "Alpha/New"), in: window)
            #expect(await waitUntil { box.submitButton.title == "Create Folder and Make Relative Link" })
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            let submit = box.submitButton.frame
            let cancel = box.cancelButton.frame
            let browse = try #require(box.browseButton).frame
            #expect(submit.width >= box.submitButton.preferredWidth)
            #expect(submit.maxX <= box.footer.bounds.maxX)
            #expect(cancel.maxX <= submit.minX)
            #expect(browse.maxX <= cancel.minX)
            await window.close()
        }

        // Retry makes the links left in the folder they were made in, of the kind they were: relative ones relative.
        @Test func retryMakesTheLinksLeftInTheirFolderOfTheirKind() async throws {
            let window = try await open()
            let alpha = DiskPath(path(window, "Alpha"))
            let note = DiskPath(path(window, "note.txt"))
            let started = Date(timeIntervalSince1970: 0)
            var result = WriteOperationResult(
                operationId: "op-1", action: .makeSymbolicLink, status: .failed, targetPath: alpha, startedAt: started,
                finishedAt: started,
                summary: CopyPasteOperationSummary(
                    topLevelItemCount: 1, totalItemCount: 1, completedItemCount: 0, failedItemCount: 1,
                    skippedItemCount: 0, cancelledItemCount: 0, completedByteCount: 0, totalBytes: nil),
                items: [WriteOperationItem(sourcePath: note, destinationPath: nil, status: .failed, error: "No.")],
                error: "No.")
            result.linksAreRelative = true
            let event = WriteOperationEvent(
                operationId: "op-1", action: .makeSymbolicLink, status: .failed, totalItemCount: 1, result: result)
            CopyPasteResultPresenter.shared.retry(event, in: window.tab)
            #expect(await waitUntil { held(window, "Alpha/note.txt symlink") != nil && !window.tab.isWriteLocked })
            #expect(held(window, "Alpha/note.txt symlink") == "../note.txt")
            #expect(held(window, "note.txt symlink") == nil)
            await window.close()
        }

        // Items of the same name from two folders (search results) made into one folder: each its own, numbered,
        // relative ones each holding the way to its own item.
        @Test func itemsOfOneNameFromTwoFoldersAreNumberedInTheFolderChosen() async throws {
            let window = try await open()
            let other = path(window, "Other Shoot")
            try FileManager.default.createDirectory(atPath: other, withIntermediateDirectories: false)
            try "two".write(toFile: other + "/note.txt", atomically: true, encoding: .utf8)
            try FileManager.default.createDirectory(atPath: path(window, "Links"), withIntermediateDirectories: false)
            let items = [DiskPath(path(window, "note.txt")), DiskPath(other + "/note.txt")]
            _ = await window.tab.writeActions?.makeSymbolicLinks(
                items, into: DiskPath(path(window, "Links")), relative: true)
            #expect(await waitUntil { held(window, "Links/note.txt symlink 2") != nil && !window.tab.isWriteLocked })
            #expect(held(window, "Links/note.txt symlink") == "../note.txt")
            #expect(held(window, "Links/note.txt symlink 2") == "../Other Shoot/note.txt")
            await window.close()
        }

        // A relative link to an item on another disk is refused under the field, for a folder there and for one
        // typed that isn't there yet: nothing is made, the folder typed neither; a whole-path one is made.
        @Test(.tags(.diskImage), .diskImages)
        func aRelativeLinkToAnotherDiskIsRefusedInTheBox() async throws {
            try await DiskImage.withVolume(.apfs) { volume in try await refusesAnotherDisk(volume.path) }
        }

        private func refusesAnotherDisk(_ disk: String) async throws {
            let window = try await open()
            let refusal =
                "\u{201C}note.txt\u{201D} is on another disk, so a relative link to it would break once that disk is "
                + "mounted under another name. Use Make Symbolic Link In\u{2026} instead."
            for typed in [disk, disk + "/New"] {
                let box = try openBox(window, .makeRelativeSymbolicLinkIn, ["note.txt"])
                submit(box, typed, in: window)
                #expect(await waitUntil { box.errorLabel.stringValue == refusal })
                #expect(window.tab.goToBox === box)
                box.onClose()
                _ = await waitUntil { window.tab.goToBox == nil }
            }
            #expect(!FileManager.default.fileExists(atPath: disk + "/note.txt symlink"))
            #expect(!FileManager.default.fileExists(atPath: disk + "/New"))
            _ = await window.tab.writeActions?.makeSymbolicLinks(
                [DiskPath(path(window, "note.txt"))], into: DiskPath(disk))
            #expect(
                await waitUntil {
                    FileManager.default.fileExists(atPath: disk + "/note.txt symlink")
                        && !window.tab.isWriteLocked
                })
            await window.close()
        }

        // Nothing is made in the Trash, and nothing of what is in it: the six are off there.
        @Test func noLinkIsMadeInTheTrash() async throws {
            let window = try await open()
            let box = try openBox(window, .makeAliasIn, ["note.txt"])
            submit(box, FavoriteLabel.trashPath(homePath: window.tab.trashHomePath).string, in: window)
            #expect(await waitUntil { box.errorLabel.stringValue == "Aliases can\u{2019}t be made in the Trash." })
            #expect(window.tab.goToBox === box)
            box.onClose()
            await window.close()
        }
    }
}
