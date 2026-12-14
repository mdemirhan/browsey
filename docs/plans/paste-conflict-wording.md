# The paste conflict dialog in plain words

When a paste meets items of the same name, the review sheet, the one-file alert, the alert during a paste and the result sheet show what each item is and what each choice does to it, in the same plain words, whatever choice is selected.

## What the owner asked

The owner, 2026-12-14:

> In a copy/paste with conflicts, the first option is skip. skip doesnt show any info on what the file differences are (size and date). Other options show this, but since the first thing the user will see is Skip, it should provide necessary information like others. Also revisit the information and wording of all tabs here - this one is extremely important to get right and it is crucial to use very simple language so that the user understand what they do and what they replace or skip with what.

A mock of the sheet as it is and as proposed was shown ("this looks great"), then a list of further changes, of which the owner took the first six ("Yes, with renames"):

1. The one-file alert shows the same size-and-date lines.
2. The same words in all four places a conflict shows: the sheet, the one-file alert, the alert during a paste, the result sheet.
3. A line that counts the files of the same name above the list: "Of the 20 files with the same name, 12 look the same, 5 of yours are newer and 3 are older."
4. Files that look the same are marked so.
5. The Trash warning counts what goes inside folders.
6. Undo is named beside the Trash where it can take a Replace back.

Left as they are (item 7 of the list, not taken): the default buttons. Return in the one-file alert is Keep Both; in the sheet it pastes with the choices shown, Skip unless changed.

The renames, of the "For all conflicts" buttons only (a row's own menu keeps Skip, Keep Both, Replace, Merge):

| Today | Now |
|---|---|
| Skip | Skip |
| Add Missing | Add New Only |
| Keep All | Keep Both |
| Replace Older | Replace if Newer |
| Replace | Replace All |

The raw values (`skip`, `add_missing`, `keep_all`, `replace_older`, `overwrite`) and the Swift names stay, as they are stored and matched in goldens.

## Scenarios

The examples paste five items from "Downloads" into "Photos": "IMG_0412.jpg" (yours 2.1 MB today, 14:02; the one there 1.8 MB, Dec 3), "notes.txt" (yours 4 KB, Nov 20; the one there 6 KB, yesterday 18:40), the folder "Trip" (15 items in yours, 5 in the one there: 12 new, 3 of the same name, 2 only in the one there), and two new items.

1. **Skip shows what the files are.** The sheet opens with Skip selected. "IMG_0412.jpg" reads, under its name: "Pasting 2.1 MB · today, 14:02 · newer and larger", "Already there 1.8 MB · Dec 3", then "Not pasted. The one already there stays." Choosing Keep Both or Replace changes only the last line.
2. **A folder says what is inside both.** "Trip" reads "Pasting Folder · 15 items", "Already there Folder · 5 items", "Inside: 12 new · 3 with the same name · 2 only in the one already there". With Skip: "Not pasted, not even the 12 new items inside. The folder already there stays as it is."
3. **Replace says what is lost.** "Trip" with Replace: "Yours takes its place. The folder already there goes to the Trash with all 5 items in it, including 2 only it has (“map.pdf” and 1 more)." in red. The footer: "3 items in “Photos” will go to the Trash, 1 of them a folder with 5 items. Undo puts them back."
4. **The "For all conflicts" buttons say what they do.** Skip, Add New Only, Keep Both, Replace if Newer, Replace All, each with the line under the bar (see "Words"), naming the folder pasted into.
5. **The count line.** With two or more files of the same name, the message ends "Of the 20 files with the same name, 12 look the same, 5 of yours are newer and 3 are older."
6. **Files that look the same.** "Pasting 1.8 MB · Dec 3 · same size and date".
7. **The one-file alert.** "“IMG_0412.jpg” already exists in “Photos”", then the two lines of scenario 1, then "Keep Both pastes yours as “IMG_0412 copy.jpg”. Replace moves the one already there to the Trash. Undo puts it back." Buttons as today: Cancel, Replace, Keep Both (Return).
8. **A move.** The lines say "Moving" for "Pasting"; Skip reads "Not moved: it stays in “Downloads”. The one already there stays too."; the footer says "moved".
9. **The alert during a paste.** Its two cards read "Pasting" (or Copying, Moving, Duplicating) first, then "In “Photos” now", as in the sheet's order.
10. **The result sheet.** Items left read "Left out: an item of that name is there (Skip)", "(Add New Only)", "Left out: the one there is as new or newer (Replace if Newer)", under "Left out".
11. **Undo is named only where it can take the Replace back**: not for a move to another disk, nor where the folder pasted into is on a disk without a Trash.

What stays as it is: what every choice does to files; which choices are offered where (Add New Only only for copies with a folder conflict, Replace if Newer only where dates compare); the defaults; the keys; "Show all" after 300 rows; a new item's row ("New · 13 bytes, today", "Adds" or "Moves").

## Words

A row of a conflict has, under its name (and the "in a/b" line of a row nested deeper than the indent):

- **Two fact lines**, the same for every choice. The label ("Pasting", "Copying", "Moving", "Duplicating"; "Already there") in the secondary color, the facts after it in the primary.
  - A file: size and date. A symbolic link: "Symbolic link · date". A package: "Package · date". A folder: "Folder · N items" (yours: `totalNodeCount − 1`; the one there: `destinationTotalNodeCount`, left out when unknown).
  - After the facts, on the side it applies to: "newer", "larger", "newer and larger", by more than a second and by any byte; on the pasting line "same size and date" when both match. No word when dates or sizes are missing.
- **A contents line**, for a folder over a folder: "Inside: 12 new · 3 with the same name · 2 only in the one already there", each part only when not zero.
- **The outcome line**, by choice. Copy wording; a move says "moved" and adds where it stays.

| Case | Outcome |
|---|---|
| Skip, any item | "Not pasted. The one already there stays." Move: "Not moved: it stays in “Downloads”. The one already there stays too." |
| Skip, folder with new items inside | "Not pasted, not even the 12 new items inside. The folder already there stays as it is." |
| Left by Replace if Newer, not newer | "Not pasted: yours isn’t newer. The one already there stays." |
| Left by Replace if Newer, a package | "Not pasted: Replace if Newer doesn’t compare packages. The one already there stays." |
| Left by Replace if Newer, a clash of kinds | "Not pasted: one is a folder and the other isn’t. The one already there stays." |
| Keep Both | "Both kept: yours is pasted as “IMG_0412 copy.jpg”." (the "→ new name" after the row's name goes, as the line says it) |
| Keep Both, folder | "Both kept: yours is pasted as “Trip copy”. The folder already there stays as it is." |
| Merge | "Merged: the 12 new items go in, the 3 with the same name are listed below, and the 2 only in the one already there stay." (parts only when not zero) |
| Replace, file, link or package | "Yours takes its place. The one already there goes to the Trash." red |
| Replace, folder there | "Yours takes its place. The folder already there goes to the Trash with all 5 items in it, including 2 only it has (“map.pdf” and 1 more)." / "…with all 5 items in it, all of them also in yours." / "…with everything in it." when not counted / "The empty folder already there goes to the Trash." |
| Replace can't be done | the outcome, then "Can’t replace: it is a disk mounted here." as today |

The bar's line, by choice ("folders" parts only where a folder is among the conflicts):

| Button | Line |
|---|---|
| Skip | "Nothing with the same name is pasted, and everything in “Photos” stays as it is. A folder with the same name is left out whole, with what’s new inside it." |
| Add New Only | "Only what “Photos” doesn’t have yet is pasted, inside folders too. Nothing already there changes." |
| Keep Both | "Everything is pasted. Where a name is taken, yours gets a “copy” name. Folders with the same name are merged. Nothing already there changes." |
| Replace if Newer | "Folders with the same name are merged. A file replaces the one already there only if yours is newer, and the older one goes to the Trash." (+ "Packages are left as they are." as today) |
| Replace All | "Everything with the same name is replaced. What was there goes to the Trash, a folder with everything in it." |
| (mixed) | "Set separately for some items below." |

A move says "moved" for "pasted"; the verb follows the action as the title does.

The footer: "14 items will be pasted, 5 with a “copy” name, 1 folder merged, 3 left out" (the parts as today, "added" → "pasted" or "moved", "kept as copies" → "with a “copy” name", "skipped" → "left out"). Replacing: "3 items in “Photos” will go to the Trash, 1 of them a folder with 5 items." then " Undo puts them back." where scenario 11 allows; the button stays "Replace 3 and Paste".

The message: "Nothing is replaced unless you choose Replace. The other 2 items will be pasted." then the count line of scenario 5 when two or more file-like conflicts (files, links, packages; at any depth, merged or not) exist. Its parts: look the same (size and date within a second), newer, older, and "N others differ only in size" or "can’t be compared" (no date) when any; each part only when not zero.

## Design

- `CopyPasteReview.rows` takes the action (`CopyLikeAction`, default `.paste`) and gives each conflict row `facts` (two `ReviewFact`s: label, text, tag), `contents` (String?) and `detail` (the outcome, as before) with its tone. A new item's row keeps its detail and has no facts. `describe` and `formatSummary` take the verb as `ReviewSheetText` already does.
- `ReviewSheetText` gains the count line (`CopyPasteReview.sameNameCounts`, one walk of the report) and the Trash count (replaced top-level items, and for each replaced folder there its `destinationTotalNodeCount`), and an `undoable` input for scenario 11.
- `ReviewFingerprint` gains `dev` (optional), taken from the analysis's `NodeFingerprint`, which already has it (`CopyPasteDialogs.swift`). The sheet's presenter works out `undoable`: the coordinator's `canBeTrashed(in:)` for the destination folder, and every moved top-level item on the destination's disk (`dev`).
- `ReviewRowView` draws the two fact lines and the contents line as one label of fixed lines between the name and the outcome; its height is the sum of its lines. Tags in the medium weight.
- The one-file alert's message is built by `ReviewSheetText.singleConflictMessage` from the same facts (the alert stays plain text on glass, as Finder's is).
- `RuntimeConflictText` puts the "Pasting" card first and labels it by `CopyLikeVerb` ("Pasting", not "Being pasted").
- `CopyPasteResultText`: "Left out" for the paste's section label and its reasons, with the new names.
- Help (`HelpTopics.swift`), the guide's copy-and-move page, `docs/features.md`, `docs/app-store-listing.md` and `docs/behavior/file-operations.md` ("Replace Older" heading and lines) take the new names. Comments that name a button take the new name; identifiers and golden case names don't change. Release notes are history and keep the old names.

## Parts

1. The review model's words: facts, contents, outcomes, bar lines, footer, count line, Trash count, `dev`. `copy-paste-review.json` and the tests of the review model.
2. The sheet's row view and layout; the presenter's `undoable`. The sheet's look and dialog tests.
3. The one-file alert, the alert during a paste, the result sheet. Their tests and goldens (`help-content.json` with Help).
4. Help, the guide, features, behavior, App Store listing.

Each part builds, passes its tests and is committed.

### The goldens

`copy-paste-review.json` has 77 cases of about five variants each, whose rows' `detail` and the `formatted` lines all change, and gain `facts` and `contents`. They are kept by hand: a script of my own rules, written from the "Words" above and not from the new code, rewrites each old expected value from the case's inputs and old expected value; every case where the code then differs is looked at by hand, and a sample of 15 cases is read through whole. That is editing by hand done in bulk, not regenerating: the script never runs the app's code. `help-content.json` (32 lines) is edited by hand.

## Speed

Rows get taller (three to five lines from two) and carry one more label. "Show all" on a paste of 5,000 conflicts is timed before and after on this Mac (the main thread's time to show the rows, from an automation scenario), and the sheet's scrolling looked at. A cost someone would notice goes to the owner.

## Checks

- Unit tests and goldens of each part; `scripts/ci.sh` full before review.
- Hand checks in `build/checks/paste-conflict-wording/`: the sheet with each "For all" choice, files and folders, a move, a paste of both, light and dark, a narrow window, "Show all"; the one-file alert; the alert during a paste; the result sheet.
- No `*GUITests` suite reaches these dialogs.
- QA agent from the scenarios.

## Owner's answers

(at the checkpoint)

## Review findings

(as they come)

## What was checked

(as it is done)
