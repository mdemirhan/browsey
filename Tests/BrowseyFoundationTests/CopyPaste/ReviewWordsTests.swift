// What the review says beyond its rows: the count of files of the same name, what goes to the Trash and whether Undo
// brings it back, and the one-file alert's message.
import Foundation
import Testing

@testable import BrowseyFoundation

private let zone = TimeZone(identifier: "America/New_York") ?? .current
private let dates = ReviewDateText(locale: Locale(identifier: "en_US"), timeZone: zone)
private let now = 1_790_000_000_000.0
private let day = 86_400_000.0

private func file(_ size: Int64?, _ mtimeMs: Double?, dev: Int64? = nil) -> ReviewFingerprint {
    ReviewFingerprint(exists: true, kind: .file, size: size, mtimeMs: mtimeMs, dev: dev)
}

private func clash(
    _ id: String, yours: ReviewFingerprint, theirs: ReviewFingerprint, mode: ReviewMode? = nil,
    blocked: String? = nil
) -> ReviewNode {
    ReviewNode(
        id: id, sourcePath: "/src/\(id).txt", destinationPath: "/dest/\(id).txt", sourceKind: yours.kind,
        destinationKind: theirs.kind, conflictClass: yours.kind == theirs.kind ? .fileConflict : .typeMismatch,
        sourceFingerprint: yours, destinationFingerprint: theirs, totalNodeCount: 1, conflictNodeCount: 1,
        keepBothDestinationPath: "/dest/\(id) copy.txt", replaceBlockedReason: blocked, mode: mode)
}

private func folder(
    _ id: String, children: [ReviewNode], inside: Int?, only: Int = 0
) -> ReviewNode {
    let directory = ReviewFingerprint(exists: true, kind: .directory, mtimeMs: now)
    let conflicts = 1 + children.filter { $0.conflictClass != nil }.count
    return ReviewNode(
        id: id, sourcePath: "/src/\(id)", destinationPath: "/dest/\(id)", sourceKind: .directory,
        destinationKind: .directory, conflictClass: .directoryConflict, sourceFingerprint: directory,
        destinationFingerprint: directory, children: children, totalNodeCount: 1 + children.count,
        conflictNodeCount: conflicts, destinationTotalNodeCount: inside,
        destinationOnly: ReviewDestinationOnly(count: only, samplePaths: []))
}

private func report(
    _ nodes: [ReviewNode], _ mode: ReviewMode = .copy, tolerance: Double? = nil, dev: Int64? = nil,
    trash: Bool? = nil
) -> ReviewReport {
    ReviewReport(
        analysisId: "a", mode: mode, destinationDirectoryPath: "/dest", nodes: nodes,
        summary: ReviewReport.Summary(
            totalNodeCount: nodes.count,
            directoryConflictCount: nodes.filter { $0.conflictClass == .directoryConflict }.count),
        newerToleranceMs: tolerance, destinationDev: dev, destinationHasTrash: trash)
}

@Suite struct ReviewWordsTests {
    // Plain files only, at any depth, in parts that add up to the total.
    @Test func countsTheFilesOfTheSameNameByHowTheyCompare() {
        let same = clash("same", yours: file(10, now), theirs: file(10, now - 500))
        let newer = clash("newer", yours: file(10, now), theirs: file(10, now - day))
        let older = clash("older", yours: file(10, now - day), theirs: file(10, now))
        let sizeOnly = clash("size", yours: file(10, now), theirs: file(12, now))
        let undated = clash("undated", yours: file(10, nil), theirs: file(10, now))
        let link = clash(
            "link", yours: ReviewFingerprint(exists: true, kind: .symlink, mtimeMs: now),
            theirs: ReviewFingerprint(exists: true, kind: .symlink, mtimeMs: now))
        let inside = folder("photos", children: [newer, older], inside: 2)
        let counts = CopyPasteReview.sameNameCounts(report([same, inside, sizeOnly, undated, link]))
        #expect(counts.total == 5)
        #expect(counts.same == 1 && counts.newer == 1 && counts.older == 1)
        #expect(counts.sizeOnly == 1 && counts.unknown == 1)
        #expect(
            CopyPasteReview.sameNameLine(counts, from: "Downloads", into: "Photos")
                == "Of the 5 files with the same name, counting those inside folders, 1 looks the same, 1 is newer in \u{201C}Downloads\u{201D}, 1 is newer in \u{201C}Photos\u{201D}, 1 differs only in size and 1 can\u{2019}t be compared."
        )
        // On APFS, half a second is newer, as Replace if Newer takes it.
        #expect(CopyPasteReview.sameNameCounts(report([same], tolerance: 1)).newer == 1)
        // Fewer than two: no line.
        #expect(
            CopyPasteReview.sameNameLine(CopyPasteReview.sameNameCounts(report([same])), from: "A", into: "B") == nil)
        var two = SameNameCounts()
        two.total = 20
        two.same = 12
        two.newer = 5
        two.older = 3
        #expect(
            CopyPasteReview.sameNameLine(two, from: "Downloads", into: "Photos")
                == "Of the 20 files with the same name, 12 look the same, 5 are newer in \u{201C}Downloads\u{201D} and 3 are newer in \u{201C}Photos\u{201D}."
        )
        // From several folders, the pasted side is said by where they come from.
        #expect(
            CopyPasteReview.sameNameLine(two, from: nil, into: "Photos")
                == "Of the 20 files with the same name, 12 look the same, 5 are newer where they come from and 3 are newer in \u{201C}Photos\u{201D}."
        )
        // Two folders of the same name: the pasted side is said by where it comes from.
        #expect(
            CopyPasteReview.sameNameLine(two, from: "Photos", into: "Photos")
                == "Of the 20 files with the same name, 12 look the same, 5 are newer where they come from and 3 are newer in \u{201C}Photos\u{201D}."
        )
        // All of one kind.
        var alike = SameNameCounts()
        alike.total = 2
        alike.same = 2
        #expect(
            CopyPasteReview.sameNameLine(alike, from: "A", into: "B")
                == "Of the 2 files with the same name, both look the same.")
        alike.total = 5
        alike.same = 0
        alike.newer = 5
        #expect(
            CopyPasteReview.sameNameLine(alike, from: "Downloads", into: "Photos")
                == "Of the 5 files with the same name, all 5 are newer in \u{201C}Downloads\u{201D}.")
    }

    // What Replace takes is counted as the summary counts it: into merged folders, a package as one item.
    @Test func countsWhatGoesToTheTrashInsideMergedFoldersToo() {
        let newer = clash("newer", yours: file(10, now), theirs: file(10, now - day))
        let older = clash("older", yours: file(10, now - day), theirs: file(10, now))
        let inner = folder("inner", children: [], inside: 4)
        let photos = folder("photos", children: [newer, older, inner], inside: 9)
        let notes = clash("notes", yours: file(10, now), theirs: file(10, now - day))
        let all = report([photos, notes], tolerance: 1)
        let replaceOlder = CopyPasteReview.policy(for: .replaceOlder, toleranceMs: 1)
        let older2 = CopyPasteReview.trashCount(all, policy: replaceOlder, overrides: [:])
        #expect(older2.items == 2 && older2.folders == 0)
        #expect(
            older2.items == CopyPasteReview.summarize(all, policy: replaceOlder, overrides: [:]).replaced)
        let inside = CopyPasteReview.trashCount(all, policy: replaceOlder, overrides: ["inner": .overwrite])
        #expect(inside.items == 3 && inside.folders == 1 && inside.folderItems == 4)
        let replaceAll = CopyPasteReview.trashCount(
            all, policy: CopyPasteReview.policy(for: .overwrite), overrides: [:])
        #expect(replaceAll.items == 2 && replaceAll.folders == 1 && replaceAll.folderItems == 9)
        // A package there is an item, not a folder of its own items.
        let app = ReviewNode(
            id: "app", sourcePath: "/src/Foo.app", destinationPath: "/dest/Foo.app", sourceKind: .directory,
            destinationKind: .directory, conflictClass: .fileConflict,
            sourceFingerprint: ReviewFingerprint(exists: true, kind: .directory),
            destinationFingerprint: ReviewFingerprint(exists: true, kind: .directory), totalNodeCount: 1,
            conflictNodeCount: 1, destinationTotalNodeCount: 4_312)
        let package = CopyPasteReview.trashCount(
            report([app]), policy: CopyPasteReview.policy(for: .overwrite), overrides: [:])
        #expect(package.items == 1 && package.folders == 0)
    }

    @Test func saysWhatGoesToTheTrashAndWhetherUndoBringsItBack() {
        func line(
            _ items: Int, _ folders: Int, _ inside: Int, known: Bool = true, trash: Bool = true, undo: Bool = true
        )
            -> String
        {
            var count = ReviewTrashCount()
            count.items = items
            count.folders = folders
            count.folderItems = inside
            count.folderItemsKnown = known
            return CopyPasteReview.trashLine(count, destination: "Photos", hasTrash: trash, undoable: undo)
        }
        let photos = "\u{201C}Photos\u{201D}"
        #expect(line(2, 0, 0) == "2 items in \(photos) will go to the Trash. Undo puts them back.")
        #expect(line(1, 0, 0) == "1 item in \(photos) will go to the Trash. Undo puts it back.")
        #expect(line(1, 0, 0, undo: false) == "1 item in \(photos) will go to the Trash.")
        #expect(
            line(3, 1, 5)
                == "3 items in \(photos) will go to the Trash, 1 of them a folder with 5 items. Undo puts them back.")
        #expect(
            line(3, 2, 8)
                == "3 items in \(photos) will go to the Trash, 2 of them folders with 8 items in all. Undo puts them back."
        )
        #expect(
            line(3, 1, 0)
                == "3 items in \(photos) will go to the Trash, 1 of them an empty folder. Undo puts them back.")
        #expect(
            line(3, 1, 0, known: false)
                == "3 items in \(photos) will go to the Trash, 1 of them a folder. Undo puts them back.")
        #expect(line(1, 1, 5) == "1 folder in \(photos) will go to the Trash, with 5 items in it. Undo puts it back.")
        #expect(
            line(2, 2, 8) == "2 folders in \(photos) will go to the Trash, with 8 items in all. Undo puts them back.")
        #expect(line(1, 1, 0) == "1 empty folder in \(photos) will go to the Trash. Undo puts it back.")
        #expect(
            line(1, 1, 0, known: false)
                == "1 folder in \(photos) will go to the Trash, with everything in it. Undo puts it back.")
        #expect(
            line(3, 1, 5, trash: false)
                == "3 items in \(photos) will be deleted, 1 of them a folder with 5 items. This disk has no Trash, so you\u{2019}ll be asked first."
        )
    }

    // Undo can't bring back what a move to another disk replaced, nor anything where there is no Trash.
    @Test func promisesUndoOnlyWhereItCanTakeAReplaceBack() {
        let copied = clash("a", yours: file(10, now, dev: 2), theirs: file(10, now))
        let moved = clash("b", yours: file(10, now, dev: 1), theirs: file(10, now), mode: .cut)
        let movedAcross = clash("c", yours: file(10, now, dev: 2), theirs: file(10, now), mode: .cut)
        #expect(CopyPasteReview.canUndoReplace(report([copied], dev: 1)))
        #expect(CopyPasteReview.canUndoReplace(report([copied, moved], dev: 1)))
        #expect(!CopyPasteReview.canUndoReplace(report([copied, movedAcross], dev: 1)))
        #expect(!CopyPasteReview.canUndoReplace(report([moved], dev: nil)))
        #expect(!CopyPasteReview.canUndoReplace(report([copied], dev: 1, trash: false)))
        // A Cut and Paste of the whole report moves every item.
        let cut = clash("d", yours: file(10, now, dev: 2), theirs: file(10, now))
        #expect(!CopyPasteReview.canUndoReplace(report([cut], .cut, dev: 1)))
    }

    @Test func theOneFileAlertSaysWhatBothAreAndWhatEachButtonDoes() {
        let notes = clash("notes", yours: file(2_100_000, now - day), theirs: file(1_800_000, now - 2 * day))
        let message = CopyPasteReview.singleConflictMessage(
            notes, report: report([notes], dev: 1), action: .paste, now: now, dates: dates)
        let lines = message.components(separatedBy: "\n")
        #expect(lines.first?.hasPrefix("From \u{201C}src\u{201D}: 2.1 MB \u{B7} ") == true)
        #expect(lines.first?.hasSuffix(" \u{B7} newer") == true)
        #expect(lines[1].hasPrefix("In \u{201C}dest\u{201D}: 1.8 MB \u{B7} ") == true)
        #expect(
            lines.last
                == "Keep Both pastes it as \u{201C}notes copy.txt\u{201D}. Replace moves the one already there to the Trash. Undo puts it back."
        )
        // A move to another disk: moves, and no Undo.
        var across = notes
        across.mode = .cut
        across.sourceFingerprint.dev = 2
        let moved = CopyPasteReview.singleConflictMessage(
            across, report: report([across], dev: 1), action: .paste, now: now, dates: dates)
        #expect(moved.hasPrefix("From \u{201C}src\u{201D}: "))
        #expect(
            moved.components(separatedBy: "\n").last
                == "Keep Both moves it as \u{201C}notes copy.txt\u{201D}. Replace moves the one already there to the Trash."
        )
        // No Trash.
        let noTrash = CopyPasteReview.singleConflictMessage(
            notes, report: report([notes], trash: false), action: .paste, now: now, dates: dates)
        #expect(
            noTrash.components(separatedBy: "\n").last
                == "Keep Both pastes it as \u{201C}notes copy.txt\u{201D}. Replace deletes the one already there, as this disk has no Trash. You\u{2019}ll be asked first."
        )
        // Replace can't be done: no Replace sentence, the reason instead.
        let blocked = clash(
            "self", yours: file(10, now), theirs: file(10, now), blocked: "It is the item being copied or moved.")
        let why = CopyPasteReview.singleConflictMessage(
            blocked, report: report([blocked]), action: .paste, now: now, dates: dates)
        #expect(
            why.components(separatedBy: "\n").last
                == "Keep Both pastes it as \u{201C}self copy.txt\u{201D}. Can\u{2019}t replace: It is the item being copied or moved."
        )
        #expect(why.contains("same size and date"))
    }

    // A merged folder's line counts only what is directly inside it: what is only in a folder inside it is that
    // folder's to say, merged or replaced, so a Replace inside it is never promised to stay.
    @Test func aMergedFolderDoesntPromiseWhatAReplaceInsideItTakes() {
        let sub = folder("Trip/Sub", children: [], inside: 2, only: 2)
        let fresh = ReviewNode(
            id: "Trip/new.jpg", sourcePath: "/src/Trip/new.jpg", destinationPath: "/dest/Trip/new.jpg",
            sourceKind: .file, destinationKind: .missing, conflictClass: nil, sourceFingerprint: file(10, now),
            destinationFingerprint: ReviewFingerprint(exists: false, kind: .missing), totalNodeCount: 1,
            conflictNodeCount: 0)
        // Three only there: map.pdf, and the two only in Sub.
        let trip = folder("Trip", children: [sub, fresh], inside: 5, only: 3)
        let keepBoth = CopyPasteReview.policy(for: .keepAll)
        func merged(_ overrides: ReviewOverrides) -> String? {
            CopyPasteReview.rows(
                report([trip]), policy: keepBoth, overrides: overrides, showNewItems: false, now: now, dates: dates
            ).first?.detail
        }
        let line = "Adds 1 file to \u{201C}dest/Trip\u{201D} and keeps its 1 other item. 1 with the same name is below."
        #expect(merged([:]) == line)
        #expect(merged(["Trip/Sub": .overwrite]) == line)
    }

    // A file over a folder, alone: no stray commas, whatever the disk.
    @Test func theOneFileAlertSaysWhatGoesWithAFolderItReplaces() {
        let over = ReviewNode(
            id: "x", sourcePath: "/src/x", destinationPath: "/dest/x", sourceKind: .file, destinationKind: .directory,
            conflictClass: .typeMismatch, sourceFingerprint: file(10, now),
            destinationFingerprint: ReviewFingerprint(exists: true, kind: .directory, mtimeMs: now), totalNodeCount: 1,
            conflictNodeCount: 1, destinationTotalNodeCount: 5, keepBothDestinationPath: "/dest/x copy")
        func last(_ trash: Bool) -> String? {
            CopyPasteReview.singleConflictMessage(
                over, report: report([over], dev: 1, trash: trash), action: .paste, now: now, dates: dates
            ).components(separatedBy: "\n").last
        }
        #expect(
            last(true)
                == "Keep Both pastes it as \u{201C}x copy\u{201D}. Replace moves the folder already there to the Trash with the 5 items in it. Undo puts it back."
        )
        #expect(
            last(false)
                == "Keep Both pastes it as \u{201C}x copy\u{201D}. Replace deletes the folder already there with the 5 items in it, as this disk has no Trash. You\u{2019}ll be asked first."
        )
    }

    // In a move that copies some items (a sidecar a picture left behind still needs), a copied row's chip says it is
    // copied; the column says where they come from.
    @Test func aCopiedItemOfAMoveSaysItIsCopied() {
        let copied = clash("sidecar", yours: file(10, now), theirs: file(10, now - day), mode: .copy)
        let moved = clash("picture", yours: file(10, now), theirs: file(10, now - day), mode: .cut)
        let listed = CopyPasteReview.rows(
            report([copied, moved]), policy: CopyPasteReview.safePolicy, overrides: [:], showNewItems: false, now: now,
            dates: dates, action: .moveTo)
        #expect(listed.map(\.mode) == [.copy, .cut])
        #expect(listed.map { $0.facts.first?.label } == ["From \u{201C}src\u{201D}", "From \u{201C}src\u{201D}"])
        #expect(listed.first?.action == "Skipping" && listed.first?.detail == nil)
    }

    // Where the newer ones are is said by the folder they are in.
    @Test func newerSaysWhichFolder() {
        var counts = SameNameCounts()
        counts.total = 5
        counts.same = 2
        counts.older = 3
        #expect(
            CopyPasteReview.sameNameLine(counts, from: "Downloads", into: "Photos")
                == "Of the 5 files with the same name, 2 look the same and 3 are newer in \u{201C}Photos\u{201D}.")
        counts.older = 1
        counts.total = 3
        #expect(
            CopyPasteReview.sameNameLine(counts, from: "Downloads", into: "Photos")
                == "Of the 3 files with the same name, 2 look the same and 1 is newer in \u{201C}Photos\u{201D}.")
    }
}
