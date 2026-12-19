// Checks the way a relative symbolic link holds to its original, and where the Aliases and Symbolic Links commands run
import BrowseyFoundation
import Testing

@Suite struct RelativeLinkTests {
    private func way(_ original: String, from folder: String) -> String {
        RelativeLink.text(to: DiskPath(original), from: DiskPath(folder))
    }

    @Test func theWayIsTheShortestFromTheLinksFolder() {
        #expect(way("/Users/demo/Shoot/IMG_0001.CR3", from: "/Users/demo/Shoot") == "IMG_0001.CR3")
        #expect(way("/Users/demo/Shoot/Raw/IMG_0001.CR3", from: "/Users/demo/Shoot") == "Raw/IMG_0001.CR3")
        #expect(way("/Users/demo/Shoot/Raw/IMG_0001.CR3", from: "/Users/demo/Shoot/Selects") == "../Raw/IMG_0001.CR3")
        #expect(way("/Users/demo/a.txt", from: "/Users/demo/Shoot/Selects/Best") == "../../../a.txt")
        #expect(way("/Volumes/Disk/a.txt", from: "/") == "Volumes/Disk/a.txt")
        // A folder's link made inside that folder leads up to it, never out and back in by its name: renamed or copied,
        // the folder is still where the link leads.
        #expect(way("/Users/demo/Shoot", from: "/Users/demo/Shoot") == ".")
        #expect(way("/Users/demo/Shoot", from: "/Users/demo/Shoot/Selects") == "..")
        #expect(way("/Users/demo/Shoot", from: "/Users/demo/Shoot/Selects/Best") == "../..")
    }

    // Two folders whose names differ only in how an accent is stored are two folders, as the disk keeps them: the way
    // goes up out of one and into the other, never taking one for the other.
    @Test func twoSpellingsOfAFolderAreTwoFolders() {
        let composed = "/dir/caf\u{E9}"
        let decomposed = "/dir/cafe\u{301}"
        #expect(way(decomposed + "/a.txt", from: composed) == "../cafe\u{301}/a.txt")
        #expect(way(composed + "/a.txt", from: decomposed) == "../caf\u{E9}/a.txt")
        // A name that starts with a combining mark keeps it, rather than gluing it to the slash before it.
        #expect(way("/dir/\u{301}x/a.txt", from: "/dir") == "\u{301}x/a.txt")
    }
}

@Suite struct LinkCommandsAvailabilityTests {
    private func context(_ selected: [String], search: Bool) -> CommandAvailabilityContext {
        var context = CommandAvailabilityContext(
            shortcutContext: ShortcutContext(focusedPane: .content), currentPath: "/Users/demo",
            homePath: "/Users/demo")
        context.selectedPathsInViewOrder = selected.map(DiskPath.init)
        context.isSearchMode = search
        return context
    }

    // The "In…" commands make their links in one folder chosen for them all, so they take search results from several
    // folders, which have no one folder beside them for the others'.
    @Test func theInCommandsTakeItemsFromSeveralFolders() {
        let several = context(["/Users/demo/a/one.txt", "/Users/demo/b/one.txt"], search: true)
        for command in [AppCommand.makeAliasIn, .makeSymbolicLinkIn, .makeRelativeSymbolicLinkIn] {
            #expect(CommandAvailability.canRun(command, several))
        }
        for command in [AppCommand.makeAlias, .makeSymbolicLink, .makeRelativeSymbolicLink] {
            #expect(!CommandAvailability.canRun(command, several))
        }
        let one = context(["/Users/demo/a/one.txt"], search: false)
        for command in [
            AppCommand.makeAlias, .makeAliasIn, .makeSymbolicLink, .makeRelativeSymbolicLink, .makeSymbolicLinkIn,
            .makeRelativeSymbolicLinkIn,
        ] {
            #expect(CommandAvailability.canRun(command, one))
        }
    }

    // Nothing is made of what is in the Trash, which goes once it is emptied.
    @Test func noneRunsInTheTrash() {
        let trashed = context(["/Users/demo/.Trash/one.txt"], search: false)
        for command in [
            AppCommand.makeAlias, .makeAliasIn, .makeSymbolicLink, .makeRelativeSymbolicLink, .makeSymbolicLinkIn,
            .makeRelativeSymbolicLinkIn,
        ] {
            #expect(!CommandAvailability.canRun(command, trashed))
        }
    }
}
