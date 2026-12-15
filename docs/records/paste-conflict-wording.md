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
| Add Missing | Add Missing |
| Keep All | Keep Both |
| Replace Older | Replace if Newer |
| Replace | Replace All |

Add Missing was first renamed Add New Only, then kept as it was (the owner, 2026-12-14: "add new only might mean look into dates/times"): beside Replace if Newer, "New" reads as a date.

The raw values (`skip`, `add_missing`, `keep_all`, `replace_older`, `overwrite`) and the Swift names stay, as they are stored and matched in goldens.

## Scenarios

The examples paste five items from "Downloads" into "Photos": "IMG_0412.jpg" (yours 2.1 MB today, 14:02; the one there 1.8 MB, Dec 3), "notes.txt" (yours 4 KB, Nov 20; the one there 6 KB, yesterday 18:40), the folder "Trip" (15 items in yours, 5 in the one there: 12 new, 3 of the same name, 2 only in the one there), and two new items.

1. **Skip shows what the files are.** The sheet opens with Skip selected. "IMG_0412.jpg" reads, under its name: "Pasting 2.1 MB · today, 14:02 · newer and larger", "Already there 1.8 MB · Dec 3", then "Not pasted. The one already there stays." Choosing Keep Both or Replace changes only the last line.
2. **A folder says what is inside both.** "Trip" reads "Pasting Folder · 15 items", "Already there Folder · 5 items", "Inside: 12 new · 3 with the same name · 2 only in the one already there". With Skip: "Not pasted, not even the 12 new items inside. The folder already there stays as it is."
3. **Replace says what is lost.** "Trip" with Replace: "Yours takes its place. The folder already there goes to the Trash with the 5 items in it. 2 of them aren’t in yours (“map.pdf” and 1 more)." in red. The footer: "3 items in “Photos” will go to the Trash, 1 of them a folder with 5 items. Undo puts them back."
4. **The "For all conflicts" buttons say what they do.** Skip, Add Missing, Keep Both, Replace if Newer, Replace All, each with the line under the bar (see "Words"), naming the folder pasted into.
5. **The count line.** With two or more files of the same name, the message ends "Of the 20 files with the same name, 12 look the same, 5 of yours are newer and 3 are older." (plain files only).
6. **Files that look the same.** "Pasting 1.8 MB · Dec 3 · same size and date".
7. **The one-file alert.** "“IMG_0412.jpg” already exists in “Photos”", then the two lines of scenario 1, then "Keep Both pastes yours as “IMG_0412 copy.jpg”. Replace moves the one already there to the Trash. Undo puts it back." Buttons as today: Cancel, Replace, Keep Both (Return).
8. **A move.** The lines say "Moving" for "Pasting"; Skip reads "Not moved: it stays in “Downloads”. The one already there stays too."; the footer says "moved".
9. **The alert during a paste.** Its two cards read "Pasting" (or Copying, Moving, Duplicating) first, then "In “Photos” now", as in the sheet's order.
10. **The result sheet.** Items left read "Left out: an item of that name is there (Skip)", "(Add Missing)", "Left out: the one there is as new or newer (Replace if Newer)", under "Left out".
11. **Undo is named only where it can take the Replace back**: not for a move to another disk, nor where the folder pasted into is on a disk without a Trash.

What stays as it is: what every choice does to files; which choices are offered where (Add Missing only for copies with a folder conflict, Replace if Newer only where dates compare); the defaults; the keys; "Show all" after 300 rows; a new item's row ("New · 13 bytes, today", "Adds" or "Moves").

## Words

A row of a conflict has, under its name (and the "in a/b" line of a row nested deeper than the indent):

- **Two fact lines**, the same for every choice. The label ("Pasting", "Copying", "Moving", "Duplicating", by the row's own action as a paste of both decides it; "Already there") in the secondary color, the facts after it in the primary. They wrap where the row is narrow, as the outcome does.
  - A file: size and date. A symbolic link: "Symbolic link · date". A package: "Package · date". A folder: "Folder · N items" (yours: `totalNodeCount − 1`; the one there: `destinationTotalNodeCount`, left out when unknown), no date.
  - **Tags only between two plain files** (`fileConflict`, both `file`): after the facts, on the side it applies to, "newer", "larger", "newer and larger"; on the pasting line "same size and date" when both match. Newer means later by more than the paste's own tolerance (`newerToleranceMs`, the one Replace if Newer uses; a second where dates aren't compared), so a tag and Replace if Newer never disagree. Larger means more bytes. No tag where a size or date is missing.
- **A contents line**, for a folder over a folder (`directoryConflict` only): "Inside: 12 new · 3 with the same name · 2 only in the one already there", each part only when not zero.
- **The outcome line**, by choice, in the row's verb ("pasted", "copied", "moved", "duplicated"). Every outcome is gated by `conflictClass`, never by `sourceKind`.

| Case | Outcome |
|---|---|
| Skip, any item | "Not pasted. The one already there stays." Move: "Not moved: it stays in “Downloads”. The one already there stays too." |
| Skip, folder over folder with new items inside | "Not pasted, not even the 12 new items inside. The folder already there stays as it is." Move: "Not moved: it stays in “Downloads”, with the 12 new items inside. The folder already there stays as it is." |
| Left by Replace if Newer, not newer | "Not pasted: yours isn’t newer. The one already there stays." Move: "Not moved: yours isn’t newer. Both stay where they are." |
| Left by Replace if Newer, a package | "Not pasted: Replace if Newer doesn’t compare packages. The one already there stays." Move: "Not moved: … Both stay where they are." |
| Left by Replace if Newer, a clash of kinds | "Not pasted: they aren’t the same kind of item. The one already there stays." Move as above. |
| Keep Both | "Both kept: yours is pasted as “IMG_0412 copy.jpg”." Move: "Both kept: yours is moved here as “IMG_0412 copy.jpg”." Without a name worked out: "Both kept: yours is pasted with a new name." The "→ new name" after the row's name goes, as the line says it. |
| Keep Both, folder over folder | as Keep Both, then "The folder already there stays as it is." |
| Merge | "Merged: 12 new items go in, the 3 with the same name are listed below, and the 2 only in the one already there stay." Singular where one ("the 1 with the same name is listed below"); parts only when not zero. The new items are counted as the choices make them: a folder inside set to Skip or Replace takes its own new items with it. |
| Replace, file, link or package | "Yours takes its place. The one already there goes to the Trash." red |
| Replace, a folder there (folder over folder, or a file or link over a folder) | "Yours takes its place. The folder already there goes to the Trash with the 5 items in it." then, where some are only there and yours is a folder: "2 of them aren’t in yours (“map.pdf” and 1 more)." / where none are: "All of them are also in yours." / count unknown: "…goes to the Trash with everything in it." / empty: "Yours takes its place. The empty folder already there goes to the Trash." |
| Replace can't be done | after any outcome above, Replace if Newer's included: " Can’t replace: it is a disk mounted here." |

The bar is two rows: "For all conflicts:" and the buttons, then the line saying what the selected one does, with "Show 2 new items" at that line's right (the line wraps before it). Where the buttons don't fit beside the label, the label goes above them.

The bar's line, by choice; "folder" parts only where a folder is among the conflicts (a file over a folder counts for Replace All):

| Button | Line |
|---|---|
| Skip | "Nothing with the same name is pasted. Everything already in “Photos” stays as it is." + "A folder with the same name is left out whole, with what’s new inside it." |
| Add Missing | "Only what “Photos” doesn’t have yet is pasted, inside folders too. Nothing already there changes." |
| Keep Both | "Everything is pasted." + "Folders with the same name are merged." + "Where a file’s name is taken, yours gets a “copy” name. Nothing already there changes." |
| Replace if Newer | "Folders with the same name are merged." + "A file replaces the one already there only if yours is newer, and the older one goes to the Trash." (+ "Packages are left as they are." as today) |
| Replace All | "Everything with the same name is replaced, and what was there goes to the Trash" + ", a folder with everything in it" + "." |
| (mixed) | "Set separately for some items below." |

Each in the paste's verb ("pasted", "copied", "moved").

The footer: "14 items will be pasted, 5 of them with a “copy” name, 1 folder merged, 3 left out", the first number everything pasted (QA found "14 … , 5 with a “copy” name" read as 14 in all). The first part always has its verb: "5 items will be pasted with a “copy” name" when only those are pasted. ("added" → the paste's verb, "kept as copies" → "with a “copy” name", "skipped" → "left out".)

Replacing, the footer counts what goes to the Trash, walking the choices as the summary does (inside merged folders, stopping at what is replaced): "3 items in “Photos” will go to the Trash." then, for the replaced folders among them (a package is an item, not a folder), "1 of them a folder with 5 items" / "2 of them folders with 8 items in all" / "1 of them an empty folder" / "1 of them a folder" when a count is unknown; then " Undo puts them back." where scenario 11 allows. The button stays "Replace 3 and Paste".

The message: "Nothing is replaced unless you choose Replace. The other 2 items will be pasted." then the count line of scenario 5, over the plain files of the same name at any depth (both `file`, `fileConflict`), when there are two or more: "Of the 20 files with the same name, 12 look the same, 5 of yours are newer, 2 are older and 1 can’t be compared." Look the same: equal size and dates within the tolerance. Newer and older: by the tolerance. Can't be compared: a date missing, or equal dates and different sizes ("differ only in size" when that is all there is of it). Each part only when not zero; the parts add up to the total.

## Design

- `CopyPasteReview.rows` takes the action (`CopyLikeAction`, default `.paste`) and gives each conflict row `facts` (two `ReviewFact`s: label, text, tag), `contents` (String?) and `detail` (the outcome, as before) with its tone. A new item's row keeps its detail and has no facts. `describe` and `formatSummary` take the verb as `ReviewSheetText` already does.
- `CopyPasteReview.trashCount(report, policy, overrides)` walks as `summarize` does; `sameNameCounts(report)` walks every conflict. `ReviewSheetText` takes both, and `undoable`.
- The analysis puts two facts of the destination folder on its report, worked out where it already reads the destination's `dev` (`ReportBuilder.build`), off the main thread: `destinationDev` and `destinationHasTrash` (`canBeTrashed(in:)`'s check, `makeDiskHasTrash`). `ReviewReport` takes both; `ReviewFingerprint` gains `dev`. Undo can take a Replace back when the destination has a Trash and every moved top-level item (`node.mode ?? report.mode == .cut`) has a known `dev` equal to `destinationDev`; else no Undo sentence.
- `ReviewRowView` draws the two facts as `ReviewFactCard`s (`ReviewFactCards.swift`), the contents as a wrapping label, and the outcome after its symbol (`ReviewOutcomeLook`).
- The one-file alert's message is built by `ReviewSheetText.singleConflictMessage(node, action:, mode:, undoable:, now:, dates:)` from the same facts: the two lines, then "Keep Both pastes yours as “x copy.jpg”." and, unless Replace can't be done, "Replace moves the one already there to the Trash." (a folder there: "…the folder already there, with the 5 items in it, …") and "Undo puts it back." where allowed. In the paste's verb. The alert stays plain text on glass, as Finder's is.
- `RuntimeConflictText` puts the "Pasting" card first, labelled by the operation's verb as the event's mode makes it (a Cut and Paste says "Moving"), and its facts say "Symbolic link" and "Package" as the sheet does.
- `CopyPasteResultText`: the paste's section "Skipped" becomes "Left out", with its reasons and its summary sentence in the same words; Batch Rename keeps "Skipped".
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

Rows get taller (three to five lines from two) and carry one more label. "Show all" is timed before and after on this Mac (the main thread's blocks from `BROWSEY_STALLS_LOG`, in the debug app, from an automation scenario), and the sheet's scrolling looked at. A cost someone would notice goes to the owner.

Before, in today's debug build: with 1,000 conflicts (300 shown, then 700 added by "Show all"), the main thread is held 2.0 s and then 0.5 s; with 5,000 it is held past the automation's 35 s watchdog. After, with the cards, in the debug build at 1,000 conflicts (three runs each): opening the sheet (300 rows) 0.70 s before and 1.38 s after; "Show all" 1.64 s before and 3.85 s after. The cards add views to each row, and the cost of each view grows with the rows already there (below). A paste with a few conflicts, the ordinary case, shows nothing of it. For the owner, with a list that makes only the rows on screen as the fix, apart from this change.

A sample of the 5,000 run (8 s) has the main thread in `CopyPasteSheetView.panelSize` → `listHeight` → `ReviewRowView.height(forWidth:)` → `trailingWidth` → `ReviewChoicePopUp.preferredWidth` → `NSButtonCell.cellSize`, which on this macOS sizes the pop-up through a SwiftUI layout: 2,593 of 4,336 samples. Every row asks for it on every layout pass, and each pass of the sheet lays out every row. The pop-ups of rows with the same choices are as wide as each other, so the width can be worked out once per set of choices and kept. This is found outside the change, and the change makes each row heavier: a question for the checkpoint. With the pop-up's width kept, a sample of the 5,000 run has the main thread in AppKit's constraint engine as each row's frame is set (`NSISEngine` `_coreReplaceMarker`, 2,756 of 4,995 samples), whose cost grows with the views already in the window: the remaining cost, which only a list that makes the rows on screen takes away.

## Resizing the sheet

Asked by the owner during the design: "make this dialog resizable. is that a lot of work, or the layout should just work fine with of course min size limits?"

The sheet is a panel drawn inside the window (`DialogPanelView`, placed by `DialogScrim`), not a window of its own: 680 wide or the window's width less 48, and as tall as its content up to the window's height less 60 above and 24 below. Its height already follows the window. No panel of the app can be dragged to resize today. Two ways, for the checkpoint:

- **The sheet follows the window**: wider with a wider window, up to a limit, and taller as now. Every part of it is laid out from its width already (rows wrap, the bar wraps), so it is a change of `panelSize` and a minimum width for the bar's five buttons. Small.
- **The sheet's edges drag**, as a resizable system sheet's do: a new control for the in-window panels (pointer shapes, tracking, a minimum size), and the size kept for next time is a new saved value, which is the owner's to place (the pane's or the app's). Larger, and new to the app.

## Checks

- Unit tests and goldens of each part; `scripts/ci.sh` full before review.
- Hand checks in `build/checks/paste-conflict-wording/`: the sheet with each "For all" choice, files and folders, a move, a paste of both, light and dark, a narrow window, "Show all"; the one-file alert; the alert during a paste; the result sheet.
- No `*GUITests` suite reaches these dialogs.
- QA agent from the scenarios.

## Owner's answers

At the checkpoint, 2026-12-14:

- **Resizing: "Follows the window."** The sheet is as wide as the window less 48, up to 900 pt (680 today); the bar's label goes above the buttons where both don't fit. No drag handle and nothing saved.
- **Show all: "Fix it here."** A row's pop-up width is worked out once for each set of choices and titles, and kept by the sheet.
- **No Trash: "Say so up front."** Where the folder pasted into is on a disk without a Trash (`destinationHasTrash` false), what Replace takes is said to be deleted, and that the person is asked first, wherever "goes to the Trash" would be said:
  - a row: "Yours takes its place. The one already there is deleted, as this disk has no Trash. You’ll be asked first." (a folder: "The folder already there is deleted with the 5 items in it, as …");
  - the footer: "3 items in “Photos” will be deleted, 1 of them a folder with 5 items. This disk has no Trash, so you’ll be asked first.";
  - the bar's lines of Replace if Newer and Replace All: "…is deleted (this disk has no Trash, and you’ll be asked first)";
  - the one-file alert: "Replace deletes the one already there, as this disk has no Trash. You’ll be asked first."
- The golden's update as the checkpoint said it (a script of the plan's rules over the old expected values, every distinct new value read by hand): no objection.

While it was built, 2026-12-14:

- **The one-file alert is wide**: "in this replace dialog with a single item, can it be made wider? it is very thin and lines keep wrapping so quickly." It takes the wide form (520, opaque), as the alert during a paste does.
- **A row's facts are two cards with their tags beside their labels**: after mocks of three layouts and a fourth, "the challenge with option a is to see which one is newer requires me looking into two lines and distinguish pasting vs already there. with this, it is visible quickly." Each card is the label ("Pasting", "Already there") with its tags as small pills beside it ("newer", "larger" in green, "same size and date" in gray), then what the item is. The two sit side by side while each has 170 pt, else one above the other. The outcome line has a symbol and a color by its choice: Replace red with a trash can, Merge a blue merge symbol over the text's own color (words in the accent read as a link), Keep Both green, what is left out gray. The glyph and the choice are centered on the cards ("the icon and button placement/alignment looks odd for the top folder").

At the report, 2026-12-14: the slower sheet with hundreds of conflicts (opening 0.7 s → 1.4 s, "Show all" 1.6 s → 3.9 s at 1,000 in the debug build) is accepted, "Yes, land it", until a list that builds only the rows on screen is made apart.

## Review findings

Design, by Gemini Neon (`design-neon`, 2026-12-14). Each was read against the code before the plan changed.

| # | Finding | Level | Confirmed | Done |
|---|---|---|---|---|
| 1 | The renamed buttons and "Show 2 new items" don't fit one row of 632 pt: the link draws over "Replace All" and takes its clicks | blocker | read: the bar is one row that never wraps (`ReviewBarView.layout`) | bar in two rows, the link beside the line; label above the buttons where they don't fit |
| 2 | The Trash count missed what is replaced inside merged folders, and called a package a folder | blocker | read: `summarize` walks into merges, `destinationTotalNodeCount` is set for packages | walk as `summarize`; packages are items; every wording case written out |
| 3 | Tags and the count line on links, packages and folders compare dates with no size, or dates that mean nothing | should fix | read | plain files only; buckets add up |
| 4 | The report has no `dev` for the destination folder; the one-file alert lacked verb, Undo and blocked Replace | should fix | read: `dev` is local to `ReportBuilder.build`; the alert drops Replace when blocked | `destinationDev` and `destinationHasTrash` on the report; the alert takes all of them |
| 5 | Facts as fixed lines clip at depth or in narrow windows | should fix | read | one wrapping label |
| 6 | "5 items will be with a “copy” name" | should fix | read: `formatSummary` builds the lead from the first part | the first part keeps its verb |
| 7 | Outcomes keyed on `sourceKind` say "folder" of a file or a package; "one is a folder" of a link over a file | should fix | read | gated by `conflictClass`; "they aren’t the same kind of item" |
| 8 | A 1 s tag disagrees with Replace if Newer's tolerance (1 ms on APFS, 2 s on SMB) | owner's choice (Neon) | read | the tolerance of the paste, as Replace if Newer: no cost to anyone, so not asked |
| 9 | The golden rewritten by a script of rules from the plan | owner's choice (Neon) | — | the script reads only the old expected values and inputs; every distinct pattern of new value is read by hand, not a sample (Neon's way a); in the checkpoint |
| 10 | "goes to the Trash" on a disk known to have none | owner's choice | read: the alert during the paste asks before deleting | in the checkpoint |
| 11 | Replace of a folder with none of its items in yours repeats the count; no empty-folder "Yours takes its place" | should fix | read | rewritten |
| 12 | A Cut and Paste labels the card "Pasting"; cards say "Folder" of a package | should fix | read: `CopyLikeVerb(event.action)` | by the event's mode; kinds as the sheet |
| 13 | "Left out" must not change Batch Rename; the summary sentence and the other reasons too | should fix | read | scoped |
| 14 | Move wording for every outcome; Keep Both without a name | should fix | — | written out |
| 15 | "Can’t replace" dropped after Replace if Newer's outcomes | should fix | read: `leftByReplaceOlder` bypasses `describeRow` | after every outcome |
| 16 | Merge's counts static when a folder inside is set to Skip or Replace; singular | should fix | read | counted from the choices |
| 17 | Bar wording: Replace All's folder part for a file over a folder; Skip's "already in"; Keep Both's order | can wait | — | taken |
| 18 | The one-file alert is 272 pt wide; fact lines may wrap | can wait | — | looked at in the hand checks |
| 19 | A package inside a merged folder counts its inner files as new items; a file over a folder inside one counts twice | can wait, older than the change | read | left, in the report |
| 20 | `canBeTrashed` on the main thread does `realpath` | can wait | read | worked out in the analysis, off the main thread |
| 21 | An accessibility id for the facts label | can wait | — | `reviewSheet.row.facts` |
| 22 | The guide's picture keeps the old names until it is taken again | can wait | — | in the report: the owner's run |

Code, by Gemini Neon (`code-neon`, the first run cut off by a network outage and resumed in the same conversation). No blockers.

| # | Finding | Level | Confirmed | Done |
|---|---|---|---|---|
| 1 | The review waits for the Trash question without hearing a stop: Cancel looks dead on a share that holds the answer up | should fix | test (`ReviewTrashQuestionTests`), failed before the fix | `TrashAnswer.value(stoppingOn:)` |
| 2 | A merged folder says what is only in it stays, when a folder inside it is set to Replace (also found by QA) | should fix | test, failed before | counts less what a Replace inside takes |
| 3 | ",," in the one-file alert replacing a folder on a disk without a Trash | should fix | test, failed before | rewritten |
| 4 | A sidecar a move copies says "Moving" beside its "Copy" chip | should fix | test, failed before | `rowVerb` |
| 5 | Speed: rows laid out twice, cards rebuilt on every choice | can wait | timed: no change to opening or Show all at 1,000 | frames set only when they change, a row's height kept per width, a card left alone when its facts are the same; kept for choice changes and resizes |
| 6 | "3 are older" says nothing of whose with none newer | should fix | test, failed before | "of yours" with the first of newer and older |
| 7 | At the narrowest cards, a label and two tags overflow | can wait | read | cards stack below 205 pt each |
| 8 | Undo promised where a merge reaches a nested mount on another disk or without a Trash | can wait / owner | read | left: rare, and checking would need a Trash question per folder |
| 9 | Symbolic links get no "newer" tag while Replace if Newer compares their dates | can wait | read | left, rare |
| 10 | An unreadable folder on a disk without a Trash: the row says it is deleted after asking, the paste refuses it | can wait | read | left: the paste is the safe side |
| 11 | The alert during a paste calls a package a folder when it can't go to the Trash; a file turned folder mid-copy shows "Package" | can wait, older than the change in part | read | left, rare |
| 12 | The behavior page said "two lines" | can wait | read | rewritten |

QA agent (cut off once by the outage; the second read the first's runs and ran the rest), real problems:

| Finding | Confirmed | Done |
|---|---|---|
| Add Missing, then a click on Paste in a scenario, pastes nothing and the sheet stays | the same on `main`'s build (`check-app-before`); a unit test (`addMissingPastesWhatIsntThereYet`) choosing it and pressing Return pastes | not this change's: in the report, to look into apart |
| Return does nothing once a "For all conflicts" button has been clicked | read: `CopyPasteReviewSheet` leaves Return to the bar when it has the keyboard, as before | not this change's: in the report |
| A merged folder's line with a Replace inside | as Neon 2 | fixed |
| The window can't be made narrower than 760 while the sheet is open | the same on `main`'s build | not this change's |
| "6 items will be pasted, 8 with a “copy” name" reads as 6 in all | read | "14 items will be pasted, 8 of them with a “copy” name"; golden footers moved by the script's rule |
| Polish: names cut at the end; "Of the 2 … 2 look the same"; the count includes files inside folders unsaid | read | middle truncation; "both"/"all 5"; "counting those inside folders" |

## What was checked

- Unit tests and goldens of every part, scoped runs after each; `scripts/ci.sh --affected` once (two failures it found were fixed: the Undo tests that count the Trash questions, and a paste test comparing the report).
- Hand checks in `build/checks/paste-conflict-wording/` (`sheet`, `sheet-dark`, `move`, `one-file`), every run in the background with snapshots: each "For all" choice, light and dark, 700 and 1,500 wide, a move, the one-file alert, the cards' alignment. Not driven: the alert during a paste, a disk without a Trash.
- QA: 22 runs (`qa-*`, `qa2-*`).
- Speed, debug build, 1,000 conflicts, three runs each: opening the sheet 0.70 s on `main`, 1.38 s with the cards; "Show all" 1.64 s and 3.9 s.

## Compact rows (2026-12-14)

What the owner asked after the first version landed: keep listing only the conflicts by default; color what happens to each item; make the rows much more compact; drop "yours" ("everything is mine"); drop the "larger" tag and the "newer" pill; name the two sides plainly; keep room for long names; put Keep Both's new name beside the name. The sheet stays inside the window, capped at 900 pt.

- **Two lines a row.** The glyph and the name (indented by depth), then "What happens" in a colored word (Adding green, Skipping gray, Keeping both blue, Merging purple, Replacing red) and the two sides under headings over the list: "From “Downloads”" ("Being pasted" or "Being moved" from several folders) and "In “Photos”". A green ↑ follows the newer date, a gray "=" the pasted side where both look the same. The columns stop at the widest choice of the list, so every row lines up with the headings; only the name indents.
- **A third line only where the word doesn't say it all:** a merge ("Adds 4 files and the folder “Day2” to “Photos/Trip” and keeps its 2 other items. 2 with the same name are below.", counting what it adds directly inside it, a new folder named only when it is the only one, and what it keeps as everything only there, nested items included, less what a folder inside of the same name says on its own row (a package on both sides is one item, nothing inside it counted)), what Replace takes, in red ("The folder in “Photos” goes to the Trash with its 5 items. 2 of them aren’t in the one being pasted (“kept.txt” and 1 more)."), what Skip leaves of a folder ("Nothing in it is pasted, not even the 3 new items."), why Replace if Newer leaves an item ("The one already there is as new or newer."), where a moved item left out stays ("It stays in “Downloads”."), why Replace isn't offered.
- **Keep Both's new name follows the name**, "notes.txt → notes copy.txt", the new one in blue. The two share the line: each whole where both fit, else the shorter whole up to half and the longer the rest, both cut in the middle.
- **No "yours":** the bar says "the one being pasted gets a “copy” name" and "only if it is newer"; the count line "5 are newer in “Downloads” and 3 are newer in “Photos”"; the one-file alert "Keep Both pastes it as …" over "From “Downloads”:" and "In “Photos”:" lines.
- The goldens' rows were rewritten for this by a script of their own that applies these rules to each case's inputs and never runs the app's code.
