// New Folder's next free name: the number after a name's trailing " N", and the first name free from there
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing
import os

@testable import BrowseyOperations

@Suite struct NewFolderNumberingTests {
    /// The name before its number, and the number to try first.
    private struct Numbered: Equatable {
        var base: String
        var first: Int

        init(_ base: String, _ first: Int) {
            self.base = base
            self.first = first
        }
    }

    private func numbered(_ name: String) -> Numbered {
        let (base, first) = WriteCoordinator.numberedBase(name)
        return Numbered(base, first)
    }

    // A plain name counts from 2; one ending in " N" counts on from N, its number as written (leading zeros dropped).
    @Test func aNameEndingInANumberCountsOnFromIt() {
        #expect(numbered("untitled folder") == Numbered("untitled folder", 2))
        #expect(numbered("untitled folder 2") == Numbered("untitled folder", 3))
        #expect(numbered("Photos 2024") == Numbered("Photos", 2025))
        #expect(numbered("Take 0") == Numbered("Take", 1))
        #expect(numbered("Take 007") == Numbered("Take", 8))
        #expect(numbered("café 9") == Numbered("café", 10))
    }

    // Only a space before the digits makes them the name's number: digits run on to the name, a name of digits alone,
    // a number before the end, and one after another kind of space, are all the name.
    @Test func onlyASpaceBeforeTheDigitsMakesThemANumber() {
        #expect(numbered("Draft2") == Numbered("Draft2", 2))
        #expect(numbered("2024") == Numbered("2024", 2))
        #expect(numbered("Folder 2 copy") == Numbered("Folder 2 copy", 2))
        #expect(numbered("Folder\u{A0}2") == Numbered("Folder\u{A0}2", 2))
        #expect(numbered("Folder\t2") == Numbered("Folder\t2", 2))
    }

    // A newline right before the number is no space: the name is counted from 2. A space after a newline is, and
    // the newline stays in the name counted on.
    @Test func aNewlineBeforeTheNumberIsNoSpace() {
        #expect(numbered("notes\n3") == Numbered("notes\n3", 2))
        #expect(numbered("notes\n 3") == Numbered("notes\n", 4))
    }

    // A number too long to count on from is part of the name, which counts from 2: one past what an Int holds, and
    // one so near its end that the 10,000 names tried after it would pass it.
    @Test func aVeryLongNumberIsPartOfTheName() {
        let near = Int.max - 10_002
        #expect(numbered("x \(near)") == Numbered("x", near + 1))
        #expect(numbered("x \(near + 1)") == Numbered("x \(near + 1)", 2))
        #expect(numbered("x \(Int.max)") == Numbered("x \(Int.max)", 2))
        #expect(numbered("x 99999999999999999999") == Numbered("x 99999999999999999999", 2))
    }

    /// A disk on which `taken` are there and nothing else is.
    private func disk(taken: Set<DiskPath>) -> TestLocalFileSystem {
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.lstatImpl = { path in
            guard taken.contains(path) else { throw OperationError("missing") }
            return Stats.directory()
        }
        return fileSystem
    }

    // The first free name from the one after the name's number: "untitled folder 2" and 3 taken give 4; a name with
    // no number free at 2 gives 2.
    @Test func theFirstFreeNameFromTheNextNumberIsTaken() throws {
        let parent: DiskPath = "/Users/demo/Work"
        let fileSystem = disk(taken: [
            parent.appending("untitled folder"), parent.appending("untitled folder 2"),
            parent.appending("untitled folder 3"),
        ])
        #expect(
            try WriteCoordinator.nextFreeFolderPath(parent, "untitled folder", fileSystem)
                == parent.appending("untitled folder 4"))
        #expect(
            try WriteCoordinator.nextFreeFolderPath(parent, "untitled folder 2", fileSystem)
                == parent.appending("untitled folder 4"))
        #expect(try WriteCoordinator.nextFreeFolderPath(parent, "Draft2", fileSystem) == parent.appending("Draft2 2"))
    }

    // With the 10,000 names after it all taken, it gives up and says the name is taken.
    @Test func tenThousandNamesTakenIsGivingUp() throws {
        let parent: DiskPath = "/Users/demo/Work"
        let fileSystem = disk(taken: Set((2..<10_002).map { parent.appending("Full \($0)") }))
        #expect(throws: WriteCoordinatorError("An item named \u{201C}Full\u{201D} already exists.")) {
            try WriteCoordinator.nextFreeFolderPath(parent, "Full", fileSystem)
        }
        #expect(
            try WriteCoordinator.nextFreeFolderPath(parent, "Full 10000", fileSystem) == parent.appending("Full 10002"))
    }
}
