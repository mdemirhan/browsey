# Review fixes and the Date menu rebuilt (2026-12-12)

Built and landed 2026-12-12; condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan is in git history at commit 38f234de, as `docs/plans/review-fixes-and-date-menu.md`.

The fixes agreed by three reviewers (Claude Opus 5.5, Gemini 4 Neon High, GPT 6.3 Astra High) of the ten commits from `0d3e0737` to `7cd09d92`, and the Date menu as the owner settled it the same day.
Numbers (#1, F1) are the review's.

## Fixes

- **Clipboard (#1, #2).** A child left off because its folder is on the clipboard is reported so only while that folder is still on it; after Use These replaced the folder it is reported as left off, unnamed, and not added, as adding it would need the clash check run again. When an absorption falls through and names clash, Don't Add marks the item being added to rename on paste, Use These marks the child; either is named in the toast ([behavior/file-operations.md](../behavior/file-operations.md)).
- **Folder sizes: the arena cache stays.** Why, with its numbers, is at the head of `FolderSizeCache.swift` and in [folder-size-cache/](folder-size-cache/README.md) (#32, #33).
- **A window coming back reads its folders as a tab coming back does.** It read the heaviest refresh there is (`FolderWatches.firstRead`): listing, details and previews all thrown away. It now reads the folder again and draws only what changed, as `BrowserPane.cameBack` does; every way a paused window resumes takes that one path, and ⌘R stays a full refresh, as the person asked for everything ([behavior/windows-and-panes.md](../behavior/windows-and-panes.md)). With it: the pane's reconciliation flag cleared by the read that answered it (F1, F3); a late time comparison never overwriting a newer baseline (#8); `FolderChangeGate` keeping `DiskPath` (#9); a test of a minimized window pausing and resuming (#6).
- **The Date filter's data (#11, #18–#23, #26, #27).** The time zone counts for Date Taken only; a full invalidation drops the pane's Date Taken answers; saved values this build doesn't understand are kept as read and match nothing; Last Opened is taken from a listing only when it was read grouped by it; an empty saved date field is Date Modified.
- **The date field is the pane's** (the owner, 2026-12-12): kept with the pane, its tab and tab views, taken by a new tab with the choices empty (#12).

## Date Taken is only when it was taken

The decision of 2026-12-12 in [decisions.md](../decisions.md).
A picture's is its EXIF `DateTimeOriginal`, else `DateTimeDigitized`; a movie's is its capture date read with AVFoundation from the header only (`com.apple.quicktime.creationdate`, else the movie header's creation time), never downloading a file in iCloud.
Anything else has none, and sorts last, groups as "No Date Taken" and is left by Batch Rename's date taken.
#25 went with it, as grouping and filtering read one value.

## The Date menu

How it works is in [behavior/names-and-search.md](../behavior/names-and-search.md).
What was settled, and why:

- **Recent rows** (Today, Yesterday, Previous 7 Days, Previous 30 Days) are Finder's and 3.x's groups, so 3.x's saved choices of them are these rows.
- **The calendar's top level** is Days when the dated items fall on 14 days or fewer, else Months when in 18 months or fewer, else Years. No weeks and no hours (the owner, 2026-12-12).
- **A tree**: a year opens to months, a month to days; a level of one row is passed through. The tree is worked out from all the folder's items, never from what is typed, so typing changes counts, not rows. Which rows are open is never saved.
- **Choices are rules on periods, in or out**; the deepest rule among an item's year, month and day decides. So "2022 except June" means the same in every folder.
- **A choice past the saved list's bound is refused with a message**, not cut at the next launch (#35).
- **Speed**: dates are grouped by day once per listing, with no `Calendar` call per item; nothing is read while the menu is closed and nothing chosen; a filter key never reads a date. A CPU-time test guards the grouping.

## Not done

#15, #17, #24, #30 and #34 were left as they are; #36 was withdrawn; #7 was already fixed by `f309039f`.
