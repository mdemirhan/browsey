# The paste conflict dialog in plain words

Built 2026-12-14, the compact rows the same day; condensed on 2026-12-16. The full record, with the first version's cards and outcome lines, is in git history at commit 38f234de, as `docs/records/paste-conflict-wording.md`.

When a paste meets items of the same name, the review sheet, the one-file alert, the alert during a paste and the result sheet say what each item is and what each choice does to it, in the same plain words.
How the sheet works today is in [behavior/file-operations.md](../behavior/file-operations.md); the strings are in `CopyPasteReviewWords.swift` and `ReviewSheetText.swift`.

## What the owner asked

The owner, 2026-12-14: Skip, the first choice seen, showed nothing of the files' sizes and dates; "revisit the information and wording of all tabs here - this one is extremely important to get right and it is crucial to use very simple language".
Taken from the list that followed ("Yes, with renames"): the one-file alert shows the same facts; the same words in all four places; a line counting the files of the same name; files that look the same marked so; the Trash warning counting what goes inside folders; Undo named where it can take a Replace back.
Not taken: the default buttons (Return is Keep Both in the one-file alert; the sheet pastes with the choices shown, Skip unless changed).

The "For all conflicts" buttons were renamed (a row's own menu keeps Skip, Keep Both, Replace, Merge): Keep All → Keep Both, Replace Older → Replace if Newer, Replace → Replace All.
Add Missing was first renamed Add New Only, then kept: "add new only might mean look into dates/times", as "New" reads as a date beside Replace if Newer.
The raw values (`skip`, `add_missing`, `keep_all`, `replace_older`, `overwrite`) and the Swift names stay, as they are stored and matched in goldens.

At the checkpoint: the sheet follows the window's width, up to 900 pt, with no drag handle and nothing saved ("Follows the window"); a row's pop-up width is worked out once per set of choices ("Fix it here"); a disk without a Trash is said up front ("Say so up front").
While it was built: the one-file alert is wide (520), as the alert during a paste is.
After the first version landed, the owner asked for compact rows: color what happens; drop "yours" ("everything is mine"), the "larger" tag and the "newer" pill; name the two sides plainly; Keep Both's new name beside the name.

## Words

**A row**, two lines: the glyph and the name, indented by depth ("notes.txt → notes copy.txt" for Keep Both, the new name in blue, each cut in the middle where both don't fit); then "What happens" in a colored word (Adding green, Skipping gray, Keeping both blue, Merging purple, Replacing red) and the two sides under headings over the list, "From “Downloads”" (or "Being pasted", "Being moved" from several folders) and "In “Photos”": a file's size and date, "Folder · N items", "Package · date", "Symbolic link · date".
Only between two plain files: a green ↑ after the newer date, newer by the paste's own tolerance (the one Replace if Newer uses), and a gray "=" on the pasted side where both look the same.

**A third line, only where the word doesn't say it all**, in the row's own verb (a sidecar a move copies says "copied"):

| Case | Line |
|---|---|
| Skip, a folder with new items inside | "Nothing in it is pasted, not even the 3 new items." |
| Skip, a move | "It stays in “Downloads”." (", with the 3 new items in it" for a folder) |
| Left by Replace if Newer | "The one already there is as new or newer." / "Replace if Newer doesn’t compare packages." / "They aren’t the same kind of item." (a move adds where it stays) |
| Keep Both, no name worked out | "Pasted with a new name." ("Moved here with a new name.") |
| Merge | "Adds 4 files and the folder “Day2” to “Photos/Trip” and keeps its 2 other items. 2 with the same name are below." A new folder is named only when it is the only one; "Nothing new goes into …" where nothing is added; what it keeps excludes what a folder inside of the same name says on its own row |
| Replace, a file, link or package | "The one in “Photos” goes to the Trash." |
| Replace, a folder there | "The folder in “Photos” goes to the Trash with its 5 items." then "2 of them aren’t in the one being pasted (“kept.txt” and 1 more)." / "All of them are also in the one being pasted." / "None of them are in …"; "with everything in it" when not counted; "The empty folder in “Photos” goes to the Trash." |
| No Trash on that disk | "… is deleted with its 5 items, as this disk has no Trash. You’ll be asked first." |
| Replace can't be done | after any line: "Can’t replace: it is a disk mounted here." |

**The bar's line**, by button, in the paste's verb; folder parts only where a folder is among the conflicts:

| Button | Line |
|---|---|
| Skip | "Nothing with the same name is pasted. Everything already in “Photos” stays as it is." + "A folder with the same name is left out whole, with what’s new inside it." |
| Add Missing | "Only what “Photos” doesn’t have yet is pasted, inside folders too. Nothing already there changes." |
| Keep Both | "Everything is pasted. Folders with the same name are merged. Where a file’s name is taken, the one being pasted gets a “copy” name. Nothing already there changes." |
| Replace if Newer | "Folders with the same name are merged. A file replaces the one already there only if it is newer, and the older one goes to the Trash." + "Packages are left as they are." where a package clashes |
| Replace All | "Everything with the same name is replaced, and what was there goes to the Trash" + ", a folder with everything in it" + "." |
| No Trash | "… is deleted (this disk has no Trash, and you’ll be asked first)" |
| Mixed | "Set separately for some items below." |

**The message**: "Nothing is replaced unless you choose Replace. The other 2 items will be pasted." then, over the plain files of the same name at any depth, two or more: "Of the 20 files with the same name, 12 look the same, 5 are newer in “Downloads” and 3 are newer in “Photos”" (", counting those inside folders" where some are; "both", "all 5" where all are alike; parts for those that can't be compared or differ only in size; each part only when not zero).

**The footer**: "14 items will be pasted, 5 of them with a “copy” name, 1 folder merged, 3 left out", the first number everything pasted, the first part always with its verb.
Replacing, it counts what goes to the Trash, walking the choices into merged folders (a package is an item): "3 items in “Photos” will go to the Trash, 1 of them a folder with 5 items." then "Undo puts them back." where Undo can take the Replace back (the destination has a Trash, and every moved item is on its disk); without a Trash, "will be deleted … This disk has no Trash, so you’ll be asked first." The button is "Replace 3 and Paste".

**The one-file alert**: the two sides' lines, then "Keep Both pastes it as “IMG_0412 copy.jpg”. Replace moves the one already there to the Trash. Undo puts it back." ("the folder already there with the 5 items in it"; "Replace deletes …, as this disk has no Trash. You’ll be asked first.").

**The alert during a paste**: its "Pasting" card (Copying, Moving, Duplicating, by the operation's mode) first, then "In “Photos” now".

**The result sheet**: "Left out" (was "Skipped"; Batch Rename keeps "Skipped"): "Left out: an item of that name is there (Skip)", "(Add Missing)", "Left out: the one there is as new or newer (Replace if Newer)".

## Speed

Before the change, in a debug build: with 1,000 conflicts (300 shown, then 700 added by "Show all") the main thread was held 2.0 s and then 0.5 s; with 5,000, past the automation's 35 s watchdog.
A sample of the 5,000 run had the main thread sizing each row's pop-up through a SwiftUI layout (`ReviewChoicePopUp.preferredWidth` → `NSButtonCell.cellSize`, 2,593 of 4,336 samples), every row on every layout pass: kept per set of choices since.
What was left was AppKit's constraint engine as each row's frame was set, whose cost grows with the views in the window.
With the first version's cards, at 1,000: opening 0.70 s → 1.38 s, "Show all" 1.64 s → 3.85 s, accepted ("Yes, land it") until a list that makes only the rows on screen; that list was built since ([behavior-measurements.md](behavior-measurements.md)).

## Left

Found by the reviews and QA, not fixed:
- Return does nothing once a "For all conflicts" button has been clicked: the sheet leaves Return to the bar while it has the keyboard, as before the change.
- Add Missing then a click on Paste in an automation scenario pasted nothing, the same on `main`; a unit test choosing it and pressing Return pastes. Not looked into apart.
- The window can't be made narrower than 760 while the sheet is open, as before.
- A package inside a merged folder counts its inner files as new items; a file over a folder inside one counts twice.
- Undo is promised where a merge reaches a nested mount on another disk or one without a Trash: checking would need a Trash question per folder.
- Symbolic links get no "newer" mark, while Replace if Newer compares their dates.
- An unreadable folder on a disk without a Trash: the row says it is deleted after asking, and the paste refuses it (the safe side).
- The alert during a paste calls a package a folder when it can't go to the Trash; a file turned folder mid-copy shows "Package".
