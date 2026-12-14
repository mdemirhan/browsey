import Foundation
import Testing

@testable import BrowseyFoundation

/// The tests' dates are local dates, in a zone with daylight saving, written as en-US writes them.
private let zone = TimeZone(identifier: "America/New_York") ?? .current
private let dates = ReviewDateText(locale: Locale(identifier: "en_US"), timeZone: zone)

private func local(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Double {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    // The tests number months from 0, January being 0.
    let components = DateComponents(year: year, month: month + 1, day: day, hour: hour, minute: minute)
    return (calendar.date(from: components) ?? Date()).epochMilliseconds
}

private let now = local(2026, 8, 29, 14, 0)
private let jan1 = local(2026, 0, 1, 1, 1)

private func fingerprint(_ kind: ReviewNodeKind, _ size: Int64? = nil, _ mtimeMs: Double? = nil) -> ReviewFingerprint {
    ReviewFingerprint(exists: kind != .missing, kind: kind, size: size, mtimeMs: mtimeMs)
}

private func node(
    _ id: String, _ sourcePath: String, conflictClass: ConflictClass? = nil, destinationPath: String? = nil,
    sourceKind: ReviewNodeKind = .file, destinationKind: ReviewNodeKind? = nil,
    sourceFingerprint: ReviewFingerprint? = nil, destinationFingerprint: ReviewFingerprint? = nil,
    children: [ReviewNode] = [], totalNodeCount: Int = 1, conflictNodeCount: Int? = nil,
    destinationTotalNodeCount: Int? = nil, keepBothDestinationPath: String? = nil,
    destinationOnly: ReviewDestinationOnly? = nil, replaceBlockedReason: String? = nil, renameOnly: Bool = false
) -> ReviewNode {
    let name = CopyPasteReview.leafName(sourcePath)
    let conflict = conflictClass != nil
    return ReviewNode(
        id: id, sourcePath: sourcePath, destinationPath: destinationPath ?? "/dest/\(name)", sourceKind: sourceKind,
        destinationKind: destinationKind ?? (conflict ? .file : .missing), conflictClass: conflictClass,
        sourceFingerprint: sourceFingerprint ?? fingerprint(.file, 1536, now - 60_000),
        destinationFingerprint: destinationFingerprint ?? fingerprint(conflict ? .file : .missing, 10, jan1),
        children: children, totalNodeCount: totalNodeCount, conflictNodeCount: conflictNodeCount ?? (conflict ? 1 : 0),
        destinationTotalNodeCount: destinationTotalNodeCount,
        keepBothDestinationPath: keepBothDestinationPath ?? (conflict ? "/dest/\(name) copy" : nil),
        destinationOnly: destinationOnly, replaceBlockedReason: replaceBlockedReason, renameOnly: renameOnly)
}

private func report(_ nodes: [ReviewNode], _ mode: ReviewMode = .copy, newerToleranceMs: Double? = nil)
    -> ReviewReport
{
    ReviewReport(
        analysisId: "analysis-1", mode: mode, destinationDirectoryPath: "/dest", nodes: nodes,
        summary: ReviewReport.Summary(
            totalNodeCount: nodes.count,
            directoryConflictCount: nodes.filter { $0.conflictClass == .directoryConflict }.count),
        newerToleranceMs: newerToleranceMs)
}

private let notes = node(
    "item-1", "/src/notes.txt", conflictClass: .fileConflict, keepBothDestinationPath: "/dest/notes copy.txt")
private let photoA = node(
    "item-2/a.jpg", "/src/photos/a.jpg", conflictClass: .fileConflict, destinationPath: "/dest/photos/a.jpg",
    sourceFingerprint: fingerprint(.file, 90_000, now - 5000),
    destinationFingerprint: fingerprint(.file, 90_000, now - 5500), keepBothDestinationPath: "/dest/photos/a copy.jpg")
private let photoB = node("item-2/b.jpg", "/src/photos/b.jpg")
private let photos = node(
    "item-2", "/src/photos", conflictClass: .directoryConflict, sourceKind: .directory, destinationKind: .directory,
    sourceFingerprint: fingerprint(.directory), destinationFingerprint: fingerprint(.directory),
    children: [photoA, photoB], totalNodeCount: 3, conflictNodeCount: 2,
    destinationOnly: ReviewDestinationOnly(count: 1, samplePaths: ["d.jpg"]))
private let config = node(
    "item-3", "/src/config", conflictClass: .typeMismatch, destinationKind: .directory,
    destinationFingerprint: fingerprint(.directory), destinationTotalNodeCount: 1,
    destinationOnly: ReviewDestinationOnly(count: 1, samplePaths: ["settings.ini"]))
private let brandNew = node("item-4", "/src/brand new.txt")
private let keepAll = CopyPasteReview.policy(for: .keepAll)

private func rows(
    _ report: ReviewReport, _ policy: CopyPastePolicy, _ overrides: ReviewOverrides = [:], showNewItems: Bool = false
) -> [ReviewRow] {
    CopyPasteReview.rows(
        report, policy: policy, overrides: overrides, showNewItems: showNewItems, now: now, dates: dates)
}

private struct Triple: Equatable {
    var name: String
    var choice: CopyPasteChoice?
    var detail: String
}

@Suite struct CopyPasteReviewTests {
    @Test func skipsEveryConflictByDefaultFoldersIncluded() {
        let all = report([notes, photos, config, brandNew])
        let listed = rows(all, CopyPasteReview.safePolicy)
        #expect(
            listed.map { Triple(name: $0.name, choice: $0.choice, detail: $0.detail) } == [
                Triple(name: "notes.txt", choice: .skip, detail: "Not pasted. The one already there stays."),
                Triple(
                    name: "photos", choice: .skip,
                    detail: "Not pasted, not even the 1 new item inside. The folder already there stays as it is."),
                Triple(name: "config", choice: .skip, detail: "Not pasted. The one already there stays."),
            ])
        let summary = CopyPasteReview.summarize(all, policy: CopyPasteReview.safePolicy, overrides: [:])
        #expect(summary.added == 1 && summary.skipped == 3 && summary.merged == 0)
        #expect(CopyPasteReview.currentAllConflictsChoice(all, CopyPasteReview.safePolicy, [:]) == .skip)
    }

    // Offered where the disks' dates can be compared, before Replace, for a copy or a move.
    @Test func offersReplaceOlderOnlyWhereDatesCanBeCompared() {
        #expect(
            CopyPasteReview.allConflictsChoices(report([notes, photos])) == [.skip, .addMissing, .keepAll, .overwrite])
        #expect(
            CopyPasteReview.allConflictsChoices(report([notes, photos], newerToleranceMs: 1))
                == [.skip, .addMissing, .keepAll, .replaceOlder, .overwrite])
        #expect(
            CopyPasteReview.allConflictsChoices(report([notes], .cut, newerToleranceMs: 1000))
                == [.skip, .keepAll, .replaceOlder, .overwrite])
    }

    // A file newer than the one there replaces it, folders merge, and one that isn't newer says so.
    @Test func replacesTheNewerFilesWithReplaceOlder() {
        // a.jpg is half a second newer: newer on APFS, the same moment on HFS+.
        let hfs = report([notes, photos, config], newerToleranceMs: 1000)
        let policy = CopyPasteReview.policy(for: .replaceOlder, toleranceMs: 1000)
        let listed = rows(hfs, policy)
        #expect(listed.map(\.name) == ["notes.txt", "photos", "a.jpg", "config"])
        #expect(listed.map(\.choice) == [.overwrite, .merge, .skip, .skip])
        #expect(listed[2].detail == "Not pasted: yours isn\u{2019}t newer. The one already there stays.")
        #expect(listed[2].tone == .muted)
        // Half a second apart is no newer on HFS+: the tag says the same as Replace if Newer.
        #expect(listed[2].facts.first?.tag == "same size and date")
        #expect(
            listed[3].detail == "Not pasted: they aren\u{2019}t the same kind of item. The one already there stays.")
        let summary = CopyPasteReview.summarize(hfs, policy: policy, overrides: [:])
        #expect(summary.replaced == 1 && summary.skipped == 2 && summary.merged == 1)
        #expect(CopyPasteReview.currentAllConflictsChoice(hfs, policy, [:]) == .replaceOlder)
        #expect(
            CopyPasteReview.describe(.replaceOlder, hfs)
                == "Folders with the same name are merged. A file replaces the one already there only if yours is newer, and the older one goes to the Trash."
        )
        // Set back to what Replace if Newer chose, a row has no choice of its own.
        let apfs = report([notes, photos, config], newerToleranceMs: 1)
        let exact = CopyPasteReview.policy(for: .replaceOlder, toleranceMs: 1)
        #expect(rows(apfs, exact).map(\.choice) == [.overwrite, .merge, .overwrite, .skip])
        // Newer by APFS's measure, so tagged newer, as Replace if Newer replaces it.
        #expect(rows(apfs, exact)[2].facts.first?.tag == "newer")
        #expect(CopyPasteReview.overrides(setting: .overwrite, for: photoA, policy: exact, overrides: [:]).isEmpty)
        #expect(
            CopyPasteReview.overrides(setting: .skip, for: photoA, policy: exact, overrides: [:])
                == ["item-2/a.jpg": .skip])
    }

    @Test func mergesFoldersAndSkipsFilesThatExistWithAddMissing() {
        let all = report([notes, photos, config, brandNew])
        let policy = CopyPasteReview.policy(for: .addMissing)
        let listed = rows(all, policy)
        #expect(listed.map(\.name) == ["notes.txt", "photos", "a.jpg", "config"])
        #expect(listed.map(\.choice) == [.skip, .merge, .skip, .skip])
        #expect(listed.map(\.depth) == [0, 0, 1, 0])
        let summary = CopyPasteReview.summarize(all, policy: policy, overrides: [:])
        #expect(summary.added == 2 && summary.skipped == 3 && summary.merged == 1)
        #expect(CopyPasteReview.currentAllConflictsChoice(all, policy, [:]) == .addMissing)
    }

    @Test func offersAddMissingOnlyForACopyWithAFolderThatAlreadyExists() {
        #expect(
            CopyPasteReview.allConflictsChoices(report([notes, photos])) == [.skip, .addMissing, .keepAll, .overwrite])
        // Moving only the missing files would split the folder between both places.
        #expect(CopyPasteReview.allConflictsChoices(report([notes, photos], .cut)) == [.skip, .keepAll, .overwrite])
        // Without a folder it would do the same as Skip.
        #expect(CopyPasteReview.allConflictsChoices(report([notes, config])) == [.skip, .keepAll, .overwrite])
    }

    @Test func saysWhatTheForAllConflictsChoiceDoes() {
        let withFolder = report([notes, photos])
        #expect(
            CopyPasteReview.describe(.skip, withFolder)
                == "Nothing with the same name is pasted. Everything already in \u{201C}dest\u{201D} stays as it is. A folder with the same name is left out whole, with what\u{2019}s new inside it."
        )
        #expect(
            CopyPasteReview.describe(.skip, report([notes]), verb: "Move")
                == "Nothing with the same name is moved. Everything already in \u{201C}dest\u{201D} stays as it is.")
        #expect(
            CopyPasteReview.describe(.addMissing, withFolder)
                == "Only what \u{201C}dest\u{201D} doesn\u{2019}t have yet is pasted, inside folders too. Nothing already there changes."
        )
        #expect(
            CopyPasteReview.describe(.keepAll, withFolder)
                == "Everything is pasted. Folders with the same name are merged. Where a file\u{2019}s name is taken, yours gets a \u{201C}copy\u{201D} name. Nothing already there changes."
        )
        #expect(
            CopyPasteReview.describe(.keepAll, report([notes]))
                == "Everything is pasted. Where a name is taken, yours gets a \u{201C}copy\u{201D} name. Nothing already there changes."
        )
        #expect(
            CopyPasteReview.describe(.overwrite, withFolder)
                == "Everything with the same name is replaced, and what was there goes to the Trash, a folder with everything in it."
        )
        // A file over a folder replaces a folder too.
        #expect(
            CopyPasteReview.describe(.overwrite, report([config]))
                == "Everything with the same name is replaced, and what was there goes to the Trash, a folder with everything in it."
        )
        #expect(
            CopyPasteReview.describe(.overwrite, report([notes]))
                == "Everything with the same name is replaced, and what was there goes to the Trash.")
        var noTrash = report([notes])
        noTrash.destinationHasTrash = false
        #expect(
            CopyPasteReview.describe(.overwrite, noTrash)
                == "Everything with the same name is replaced, and what was there is deleted (this disk has no Trash, and you\u{2019}ll be asked first)."
        )
        #expect(CopyPasteReview.describe(nil, withFolder) == "Set separately for some items below.")
    }

    @Test func keepsBothFilesAndMergesFoldersWithKeepAllListingOnlyConflicts() {
        let listed = rows(report([notes, photos, config, brandNew]), keepAll)
        #expect(listed.map(\.name) == ["notes.txt", "photos", "a.jpg", "config"])
        #expect(listed.map(\.choice) == [.keepBoth, .merge, .keepBoth, .keepBoth])
        #expect(listed.map(\.depth) == [0, 0, 1, 0])
        #expect(listed[0].keepBothName == "notes copy.txt")
        #expect(listed[0].detail == "Both kept: yours is pasted as \u{201C}notes copy.txt\u{201D}.")
        #expect(
            listed[0].facts == [
                ReviewFact(label: "Pasting", text: "1.5 KB \u{B7} today, 1:59 PM", tag: "newer and larger"),
                ReviewFact(label: "Already there", text: "10 B \u{B7} Jan 1"),
            ])
        #expect(
            listed[1].detail
                == "Merged: 1 new item goes in, the 1 with the same name is listed below, and the 1 only in the one already there stays."
        )
        #expect(
            listed[1].facts == [
                ReviewFact(label: "Pasting", text: "Folder \u{B7} 2 items"),
                ReviewFact(label: "Already there", text: "Folder"),
            ])
        #expect(
            listed[1].contents == "Inside: 1 new \u{B7} 1 with the same name \u{B7} 1 only in the one already there")
        // Half a second apart is the same time for people, where the disks give no measure of their own.
        #expect(listed[2].facts.first?.tag == "same size and date")
        #expect(listed[2].facts.last?.tag == nil)
        #expect(listed[3].detail == "Both kept: yours is pasted as \u{201C}config copy\u{201D}.")
        #expect(
            listed[3].facts == [
                ReviewFact(label: "Pasting", text: "File \u{B7} 1.5 KB \u{B7} today, 1:59 PM"),
                ReviewFact(label: "Already there", text: "Folder \u{B7} 1 item"),
            ])
        #expect(listed[3].contents == nil)
    }

    @Test func doesntCountWhatIsInAFolderMovedByRenamingItWhichWasntRead() {
        let project = node("item-project", "/src/Project", sourceKind: .directory, renameOnly: true)
        #expect(rows(report([project], .cut), keepAll, showNewItems: true).map(\.detail) == ["New folder"])
    }

    @Test func spellsOutWhatReplaceDeletes() {
        let listed = rows(report([notes, photos, config]), CopyPasteReview.policy(for: .overwrite))
        #expect(listed.map(\.name) == ["notes.txt", "photos", "config"])
        #expect(listed.map(\.tone) == [.danger, .danger, .danger])
        #expect(
            listed.map(\.detail) == [
                "Yours takes its place. The one already there goes to the Trash.",
                "Yours takes its place. The folder already there goes to the Trash with everything in it. \u{201C}d.jpg\u{201D} isn\u{2019}t in yours.",
                "Yours takes its place. The folder already there goes to the Trash with the 1 item in it.",
            ])
    }

    @Test func describesAPackageAsOneItemNeverAsAFolderToMerge() {
        let app = node(
            "item-app", "/src/Foo.app", conflictClass: .fileConflict, sourceKind: .directory,
            destinationKind: .directory, sourceFingerprint: fingerprint(.directory, nil, now - 60_000),
            destinationFingerprint: fingerprint(.directory, nil, jan1), keepBothDestinationPath: "/dest/Foo copy.app")
        let replaced = rows(report([app]), CopyPasteReview.policy(for: .overwrite))[0]
        #expect(replaced.choices == [.keepBoth, .overwrite, .skip])
        #expect(replaced.detail == "Yours takes its place. The one already there goes to the Trash.")
        #expect(
            replaced.facts == [
                ReviewFact(label: "Pasting", text: "Package \u{B7} today, 1:59 PM"),
                ReviewFact(label: "Already there", text: "Package \u{B7} Jan 1"),
            ])
        #expect(replaced.contents == nil)
        let kept = rows(report([app]), keepAll)[0]
        #expect(kept.keepBothName == "Foo copy.app")
        #expect(kept.detail == "Both kept: yours is pasted as \u{201C}Foo copy.app\u{201D}.")
    }

    // Replace if Newer leaves a package that clashes with one there, newer by its outer date or not, and its row says
    // it wasn't compared rather than "Not newer"; the row's own Replace still replaces it, and files beside it are
    // compared as ever.
    @Test func leavesAPackageUncomparedWithReplaceOlder() {
        func package(_ id: String, _ name: String, sourceMs: Double, destinationMs: Double) -> ReviewNode {
            node(
                id, "/src/\(name)", conflictClass: .fileConflict, sourceKind: .directory, destinationKind: .directory,
                sourceFingerprint: fingerprint(.directory, nil, sourceMs),
                destinationFingerprint: fingerprint(.directory, nil, destinationMs))
        }
        let sameDate = package("item-vm", "Work.sparsebundle", sourceMs: jan1, destinationMs: jan1)
        let newerOutside = package("item-app", "Foo.app", sourceMs: now - 60_000, destinationMs: jan1)
        let all = report([sameDate, newerOutside, notes], newerToleranceMs: 1)
        let policy = CopyPasteReview.policy(for: .replaceOlder, toleranceMs: 1)
        let listed = rows(all, policy)
        let notCompared = "Not pasted: Replace if Newer doesn\u{2019}t compare packages. The one already there stays."
        #expect(
            listed.map { Triple(name: $0.name, choice: $0.choice, detail: $0.detail) } == [
                Triple(name: "Work.sparsebundle", choice: .skip, detail: notCompared),
                Triple(name: "Foo.app", choice: .skip, detail: notCompared),
                Triple(name: "notes.txt", choice: .overwrite, detail: listed[2].detail),
            ])
        #expect(listed[0].tone == .muted && listed[1].tone == .muted)
        #expect(listed[2].detail.hasPrefix("Yours takes its place."))
        #expect(listed[0].choices == [.keepBoth, .overwrite, .skip])
        let summary = CopyPasteReview.summarize(all, policy: policy, overrides: [:])
        #expect(summary.replaced == 1 && summary.skipped == 2)
        #expect(CopyPasteReview.currentAllConflictsChoice(all, policy, [:]) == .replaceOlder)
        // The line under the buttons says so too, only where a package clashes, at any depth.
        #expect(
            CopyPasteReview.describe(.replaceOlder, all)
                == "A file replaces the one already there only if yours is newer, and the older one goes to the Trash. Packages are left as they are."
        )
        #expect(
            CopyPasteReview.describe(.replaceOlder, report([notes], newerToleranceMs: 1))
                == "A file replaces the one already there only if yours is newer, and the older one goes to the Trash.")

        // The row's own Replace wins, and the bar then says items were set separately.
        let own = CopyPasteReview.overrides(setting: .overwrite, for: newerOutside, policy: policy, overrides: [:])
        #expect(own == ["item-app": .overwrite])
        let chosen = rows(all, policy, own)
        #expect(chosen.map(\.choice) == [.skip, .overwrite, .overwrite])
        #expect(chosen[1].detail == "Yours takes its place. The one already there goes to the Trash.")
        #expect(chosen[1].tone == .danger)
        #expect(CopyPasteReview.currentAllConflictsChoice(all, policy, own) == nil)
        // A row set to Skip by hand is the person's Skip, not Replace if Newer's.
        #expect(rows(all, policy, ["item-vm": .skip])[0].detail == "Not pasted. The one already there stays.")

        // A move says the package stays where it was, as it says of a file that isn't newer.
        let moved = rows(report([sameDate], .cut, newerToleranceMs: 1), policy)
        #expect(
            moved.map(\.detail) == [
                "Not moved: Replace if Newer doesn\u{2019}t compare packages. Both stay where they are."
            ])

        // Plain Replace still replaces a package whole.
        let replaceAll = CopyPasteReview.policy(for: .overwrite)
        #expect(rows(all, replaceAll).map(\.choice) == [.overwrite, .overwrite, .overwrite])
    }

    @Test func getsSingularPluralAndUnnamedItemsRightInWhatReplaceDeletes() {
        func describe(_ count: Int?, _ only: ReviewDestinationOnly, trash: Bool = true) -> String? {
            var folder = photos
            folder.destinationOnly = only
            folder.destinationTotalNodeCount = count
            var replaced = report([folder])
            replaced.destinationHasTrash = trash
            return rows(replaced, CopyPasteReview.policy(for: .overwrite)).first?.detail
        }
        let lead = "Yours takes its place. The folder already there"
        #expect(
            describe(5, ReviewDestinationOnly(count: 3, samplePaths: ["d.jpg", "raw"]))
                == "\(lead) goes to the Trash with the 5 items in it. 3 of them aren\u{2019}t in yours (\u{201C}d.jpg\u{201D} and 2 more)."
        )
        #expect(
            describe(2, ReviewDestinationOnly(count: 1, samplePaths: []))
                == "\(lead) goes to the Trash with the 2 items in it. 1 of them isn\u{2019}t in yours.")
        #expect(
            describe(1_500, ReviewDestinationOnly(count: 1_500, samplePaths: []))
                == "\(lead) goes to the Trash with the 1,500 items in it. None of them are in yours.")
        #expect(
            describe(1, ReviewDestinationOnly(count: 0, samplePaths: []))
                == "\(lead) goes to the Trash with the 1 item in it. It is also in yours.")
        #expect(
            describe(nil, ReviewDestinationOnly(count: 1_201, samplePaths: ["d.jpg"]))
                == "\(lead) goes to the Trash with everything in it. \u{201C}d.jpg\u{201D} and 1,200 more aren\u{2019}t in yours."
        )
        #expect(
            describe(0, ReviewDestinationOnly(count: 0, samplePaths: []))
                == "Yours takes its place. The empty folder already there goes to the Trash.")
        // A disk without a Trash: deleted, and asked first.
        #expect(
            describe(5, ReviewDestinationOnly(count: 3, samplePaths: ["d.jpg", "raw"]), trash: false)
                == "\(lead) is deleted with the 5 items in it, as this disk has no Trash. 3 of them aren\u{2019}t in yours (\u{201C}d.jpg\u{201D} and 2 more). You\u{2019}ll be asked first."
        )
    }

    @Test func saysWhatMergingKeepsWithOrWithoutASampleName() {
        func describe(_ only: ReviewDestinationOnly) -> String? {
            var folder = photos
            folder.destinationOnly = only
            return rows(report([folder]), keepAll).first?.detail
        }
        #expect(
            describe(ReviewDestinationOnly(count: 3, samplePaths: ["d.jpg"]))
                == "Merged: 1 new item goes in, the 1 with the same name is listed below, and the 3 only in the one already there stay."
        )
        #expect(
            describe(ReviewDestinationOnly(count: 0, samplePaths: []))
                == "Merged: 1 new item goes in and the 1 with the same name is listed below.")
    }

    @Test func fallsBackToTheSafeChoiceWhereReplaceIsntPossibleAndSaysWhy() {
        var blockedFolder = photos
        blockedFolder.replaceBlockedReason = "It contains the item being copied or moved."
        var blockedFile = notes
        blockedFile.id = "item-5"
        blockedFile.replaceBlockedReason = "It is the item being copied or moved."
        let all = report([blockedFolder, blockedFile, config])
        let policy = CopyPasteReview.policy(for: .overwrite)
        let listed = rows(all, policy)
        #expect(listed.map(\.name) == ["photos", "a.jpg", "notes.txt", "config"])
        #expect(listed.map(\.choice) == [.merge, .overwrite, .keepBoth, .overwrite])
        #expect(listed[0].detail.contains("Can’t replace: It contains the item being copied or moved."))
        #expect(listed[2].detail.contains("Can’t replace: It is the item being copied or moved."))
        let summary = CopyPasteReview.summarize(all, policy: policy, overrides: [:])
        #expect(summary.replaced == 2 && summary.merged == 1 && summary.keptBoth == 1)
        // The menu still reads Replace: that is what it does wherever it can.
        #expect(CopyPasteReview.currentAllConflictsChoice(all, policy, [:]) == .overwrite)
    }

    @Test func namesNestedRowsByTheirPathBelowTheSourceFolder() {
        #expect(rows(report([photos]), keepAll).map(\.relativePath) == ["photos", "photos/a.jpg"])
    }

    @Test func appliesPerItemChoicesAndSaysWhereSkippedMovesStay() {
        let listed = rows(report([notes, photos], .cut), keepAll, ["item-1": .skip, "item-2": .keepBoth])
        #expect(
            listed.map { Triple(name: $0.name, choice: $0.choice, detail: $0.detail) } == [
                Triple(
                    name: "notes.txt", choice: .skip,
                    detail: "Not moved: it stays in \u{201C}src\u{201D}. The one already there stays too."),
                Triple(
                    name: "photos", choice: .keepBoth,
                    detail:
                        "Both kept: yours is moved here as \u{201C}photos copy\u{201D}. The folder already there stays as it is."
                ),
            ])
    }

    @Test func saysEachSkippedMoveStaysInItsOwnFolder() {
        let listed = rows(report([notes, photos], .cut), keepAll, ["item-2/a.jpg": .skip])
        #expect(
            listed.first { $0.name == "a.jpg" }?.detail
                == "Not moved: it stays in \u{201C}photos\u{201D}. The one already there stays too.")
        #expect(listed.first { $0.name == "a.jpg" }?.facts.first?.label == "Moving")
    }

    @Test func showsNewItemsOnRequest() {
        let listed = rows(report([notes, brandNew]), keepAll, showNewItems: true)
        #expect(listed.map(\.name) == ["notes.txt", "brand new.txt"])
        #expect(listed.map(\.choice) == [.keepBoth, nil])
    }

    @Test func summarizesWhatTheOperationWillDo() {
        let summary = CopyPasteReview.summarize(
            report([notes, photos, config, brandNew]), policy: keepAll, overrides: ["item-3": .overwrite])
        #expect(
            summary
                == ReviewSummary(
                    topLevelCount: 4, conflictTopLevelCount: 3, newTopLevelCount: 1, added: 2, keptBoth: 2, merged: 1,
                    replaced: 1, skipped: 0))
        #expect(
            CopyPasteReview.formatSummary(summary)
                == "4 items will be pasted, 2 of them with a \u{201C}copy\u{201D} name, 1 folder merged, 1 replaced")
        #expect(
            CopyPasteReview.formatSummary(summary, verb: "Move")
                == "4 items will be moved, 2 of them with a \u{201C}copy\u{201D} name, 1 folder merged, 1 replaced")
        // Nothing new: the first part keeps its verb.
        var copies = summary
        copies.added = 0
        copies.replaced = 0
        #expect(
            CopyPasteReview.formatSummary(copies)
                == "2 items will be pasted with a \u{201C}copy\u{201D} name, 1 folder merged")
        copies.keptBoth = 0
        copies.skipped = 3
        #expect(CopyPasteReview.formatSummary(copies) == "1 folder will be merged, 3 left out")
        var many = summary
        many.added = 12_000
        many.keptBoth = 0
        many.merged = 0
        many.replaced = 0
        #expect(CopyPasteReview.formatSummary(many) == "12,000 items will be pasted")
        var skipped = summary
        skipped.added = 0
        skipped.keptBoth = 0
        skipped.merged = 0
        skipped.replaced = 0
        skipped.skipped = 1
        #expect(CopyPasteReview.formatSummary(skipped) == "1 item will be left out")
    }

    @Test func reportsTheForAllConflictsChoiceOrMixed() {
        let nodes = report([notes, photos, config])
        #expect(CopyPasteReview.currentAllConflictsChoice(nodes, keepAll, [:]) == .keepAll)
        #expect(CopyPasteReview.currentAllConflictsChoice(nodes, CopyPasteReview.safePolicy, [:]) == .skip)
        // Merging a folder and skipping what is inside is Add New Only.
        #expect(
            CopyPasteReview.currentAllConflictsChoice(nodes, CopyPasteReview.safePolicy, ["item-2": .merge])
                == .addMissing)
        #expect(CopyPasteReview.currentAllConflictsChoice(nodes, keepAll, ["item-1": .skip]) == nil)
        // A nested conflict set differently makes it mixed too.
        #expect(CopyPasteReview.currentAllConflictsChoice(nodes, keepAll, ["item-2/a.jpg": .skip]) == nil)
    }

    @Test func goesBackToASingleForAllConflictsValueWhenAnItemIsSetBack() {
        let nodes = report([notes, photos])
        // Choices equal to what "For all conflicts" does are not a difference.
        #expect(
            CopyPasteReview.currentAllConflictsChoice(nodes, keepAll, ["item-1": .keepBoth, "item-2": .merge])
                == .keepAll)
        #expect(
            CopyPasteReview.currentAllConflictsChoice(
                nodes, CopyPasteReview.policy(for: .overwrite), ["item-1": .overwrite]) == .overwrite)
    }

    @Test func formatsDatesRelativeToToday() {
        #expect(dates.format(now - 60_000, now: now) == "today, 1:59 PM")
        #expect(dates.format(now - 86_400_000, now: now) == "yesterday, 2:00 PM")
        #expect(dates.format(jan1, now: now) == "Jan 1")
        #expect(dates.format(local(2025, 5, 3), now: now) == "Jun 3, 2025")
    }

    // The region's order of day and month and its clock, around the app's English words.
    @Test func formatsDatesInTheRegionsFormats() {
        let uk = ReviewDateText(locale: Locale(identifier: "en_GB"), timeZone: zone)
        #expect(uk.format(now - 60_000, now: now) == "today, 13:59")
        #expect(uk.format(jan1, now: now) == "1 Jan")
        #expect(uk.format(local(2025, 5, 3), now: now) == "3 Jun 2025")
        #expect(uk.format(now + 2 * 86_400_000, now: now) == "1 Oct 2026, 14:00")
        #expect(ReviewCount.pluralize(1500, "item") == "1,500 items")
    }

    // Built from local dates, so they hold in any time zone; in one with daylight saving the days around the change
    // are 23 and 25 hours long.
    @Test func countsYesterdayInCalendarDaysAcrossDaylightSavingChanges() {
        let afterFallBack = local(2026, 10, 2, 10, 0)
        #expect(dates.format(local(2026, 10, 1, 0, 30), now: afterFallBack) == "yesterday, 12:30 AM")
        #expect(dates.format(local(2026, 9, 31, 23, 30), now: afterFallBack) == "Oct 31")
        let afterSpringForward = local(2026, 2, 9, 10, 0)
        #expect(dates.format(local(2026, 2, 8, 0, 30), now: afterSpringForward) == "yesterday, 12:30 AM")
        #expect(dates.format(local(2026, 2, 7, 23, 30), now: afterSpringForward) == "Mar 7")
        let newYear = local(2026, 0, 1, 9, 0)
        #expect(dates.format(local(2025, 11, 31, 22, 0), now: newYear) == "yesterday, 10:00 PM")
    }

    @Test func showsADateInTheFutureInFullInsteadOfAsToday() {
        #expect(dates.format(now + 30_000, now: now) == "today, 2:00 PM")
        #expect(dates.format(now + 2 * 3_600_000, now: now) == "Sep 29, 2026, 4:00 PM")
        #expect(dates.format(local(2027, 2, 1, 9, 5), now: now) == "Mar 1, 2027, 9:05 AM")
    }
}
