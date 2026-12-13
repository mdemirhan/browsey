# A sidecar changed reaches the Viewer's stars: hidden sidecars, and search results

Landed on `main` 2026-12-13. Small, critical (the folder read, a path whose speed people feel; what the Viewer keeps of each picture).

## What was asked

Two bugs QA found on `main`, before and after the sidecar lookup (`docs/records/sidecar-lookup.md`, "Left, older than the change"), where a sidecar changed on disk reaches the Info panel but not the Viewer's stars:

1. A sidecar hidden by its flag (`chflags hidden`), Hidden Files off: written, changed or removed while its folder is shown, Info follows but the Viewer's bar keeps the old stars, after 12 s and after leaving the folder and coming back. The Previews views show no stars from a hidden sidecar either.
2. Search results shown: a sidecar changed or written (`Gamma.xmp` 5→1 in the folder searched, a new `y/Zeta.xmp` in a subfolder) reaches Info but not the Viewer's bar.

Done: both cases show the new stars in the Viewer within a few seconds.

## Scenarios

Reproduced in a debug build (`build/qa/s4b`, `build/qa/s5`, the QA scenes):

1. Folder `S4`, Hidden Files off, `E.jpg` with no sidecar, Viewer on `D.jpg` (E made ahead). Another app writes `E.xmp` (4 stars) and hides it. Stepping to E shows ★★★★ in the bar. (Today: none, Info ★★★★.)
2. Viewer on `F.jpg`, its hidden `F.xmp` 1→5 stars. The bar shows ★★★★★ within a few seconds, F still shown. (Today: ★.)
3. Viewer on `B.jpg`; its hidden `B.jpg.xmp` (★★) removed. The bar shows no stars. (Today: ★★.)
4. Preview Grid of `S4`: A, B, C, F show their hidden sidecars' stars. (Today: none.) Nothing else changes in how they show: the hidden sidecars aren't shown, folded (no mark on their pictures, not counted in the status bar) nor carried by a move, copy or Trash of their pictures, as today.
5. Search `ext:jpg` in `S5`, Viewer on `Gamma.jpg` (★★★★★, `Gamma.xmp` in `S5`, the folder searched). `Gamma.xmp` → ★. The bar shows ★ within a few seconds, Gamma still shown. (Today: ★★★★★.)
6. Same search; `Zeta.jpg` in `S5/y` viewed before (no stars); another app writes `y/Zeta.xmp` (★★). Stepping back to Zeta shows ★★. (Today: none.)

What stays: a folder of thousands opens and scrolls as fast (the extra work is per hidden file with a sidecar's extension, none in most folders); a picture kept from before in a watched folder of this Mac's own disks is shown with no look at its sidecars, as today.

## The design

Revised after Astra's review (below); what the first design had and why it changed is in the table.

### 1. The folder read keeps the hidden sidecars aside (fixes 1–4)

- `ExplorerListing`, Hidden Files off: a regular file hidden by its flag, not by its name, with a sidecar's extension (`SidecarIndex.extensions`) is made an entry (path, name, extension, time and size from the folder read's `lstat`, nothing more read) and kept in `DirectorySnapshot.hiddenSidecars`, not in `entries`. It replaces `leftOutHiddenSidecar: Bool?`. Nil (a read that doesn't say: archives, search, other readers) is taken as some left out and not kept; **a listing of several folders (the unified Trash) keeps none** (Astra's 1: one disk's hidden XMP would be paired with another disk's picture, and its facts kept on this Mac's disk).
- `holdsEverySidecar` is `hiddenSidecars != nil && listsSeveralFolders == false`: a folder with hidden sidecars now holds them all, so its listing stands for the looks again (`ListingSidecars.answersLookups`), where the sidecar lookup had such a folder looked in by name.
- `ListingSidecars.init(_:hidden:…)` pairs the listing and the hidden ones together (`SidecarIndex` over both names), but only `byName` gets the hidden ones: `byPicture`, `picturesOf` and `folded` are of the listing alone, so folding, the mark, the status bar's count, `carried` (writes) and the narrowing of shared XMPs are as today. With no hidden ones it runs as before (Astra's 6). `byName` is what the Previews views' facts are read and stamped with (`sidecarFiles(for:)`), what the Viewer, Info and All Metadata are given (`listedSidecars(of:)`), and so what a hidden sidecar's stars reach.
- `ContentPaneController.picturesTouched`, a folder read again (`stayed`): the sidecars' times and sizes are compared over `byName` (each picture's, the hidden ones among them), **every stamped one, whether the change named it or not** (Astra's 3: a read may find a sidecar written after the change it answers, whose own change then finds it as it was read); one with no time and size (a link) only where the change named it. A pairing that came or went is compared over both `byPicture` and `byName`. `show(folder:)` computes it where the listing had sidecars before or now by `byName`, as a folder whose only sidecars are hidden has an empty `byPicture`.

### 2. What the Viewer made remembers the listing's sidecars it was read with (Astra's 2)

`PictureVersions.sidecarsStamp`: the paths, times and sizes of the listing's sidecars the header was read with (nil where it looked beside the picture). `PictureLoader.load(…, sidecars:)` given a listing that says otherwise takes the picture as changed on disk and makes it again; so does `keptOtherwise`. A sidecar edited while its folder wasn't shown is found as the picture is next asked for with the folder's new listing, with nothing looked at on disk.

### 3. A picture whose header was read before it was shown looks at its sidecars again where no listing vouches for them (fixes 6; Astra's 4)

`PictureVersions.headerReadAt`, and the slot's `showBegan`: a picture shown whose header was read before it was asked for (kept from before, made ahead, or a job already running when it was asked for, Astra's 4), where the pane's listing doesn't pair it with the sidecars it was read with (no listing: search results, a share, FAT and exFAT, a tab come back unwatched; a stamp that differs; a name like `IMG.ARW.JPG` the listing leaves unpaired), has its sidecars looked at again after the same 150 ms rest as `checkSavedEdits`, off the main thread at utility priority (`XMPLookup.summary(ofPicture:)`). Where the stars or turn differ from the header's, it is read again (`readAgain`), its zoom kept, with its sidecars looked for beside it, not taken from the pane's listing, which may not have them yet. Stepping on before the rest reads nothing; where the listing vouches nothing is looked at.

### 4. The Viewer's own watch hears its picture's sidecars (fixes 5; Astra's 5)

The Viewer already watches the folder of the file shown (`TextViewerController.watch`), for the file itself. A change whose name is a sidecar's extension after the file's whole name or its name without its extension (`isSidecarName`) has the picture shown look at its sidecars at once (the check of 3, no rest). This covers a result in any folder of a search, the folder searched being the pane's or not (Astra's 5: Show Last Search Results, a scope widened to Home), and a hidden sidecar. Several shown are left to their listing and to 3.

The first design's part 2 (the folder read again under search results tells the Viewer) is dropped: 3 and 4 cover what it did and more, with no work on the main thread at each read of that folder.

## What it costs

- Folder read: one entry made per hidden file with a sidecar's extension, from what the read already has; none in most folders. Pairing: their names go through `SidecarIndex` with the listing's; a folder with none pairs as before.
- Viewer, where no listing vouches and the header was read before the picture was shown, after resting 150 ms, off the main thread: the looks by name (8 on a disk that ignores case, 16 where it tells case apart, each a round trip on a share), a `stat` of each found and of the picture, and a `.pp3` read again as `XMPLookup.summary` reads it. Info reads the same at each selection. On this Mac's own disks, nothing in a watched folder.
- The Viewer's watch: a name compared per event in the folder of the file shown, on the main thread; a look only for a sidecar's name.

## Left as it is

- A hidden sidecar isn't carried with its picture by a move, copy or Trash, as today (it isn't shown, and the user doesn't see it go).
- A picture renamed while shown whose hidden XMP stays behind (Astra): what was made of it moves with it (`PictureLoader.move`); the folder read that follows finds the pairing gone only for a picture listed before and now. Rare, left.
- Several pictures shown together in search results, one of whose sidecars changes while shown: they show it once shown again.
- The search results' Previews facts keep the walk's sidecars, as today.

## Astra's review of the design (gpt-6.3-astra, high)

| # | Finding | Checked in the code | Done | Real, contrived or wrong |
|---|---|---|---|---|
| 1 | Unified Trash: a hidden XMP on one disk paired with another disk's picture, its facts kept on this Mac (blocker) | Read: `ExplorerListing` reads every Trash into one listing; `PreviewFactsDiskStore` keeps facts by the picture's folder | A listing of several folders keeps no hidden sidecars | Real, rare |
| 2 | A sidecar edited while its folder wasn't shown: the picture kept, the new listing stands for the looks, no check | Read: `show(folder:)` compares only the same folder; the loader checks only the file's date | The loader remembers the listing's sidecars a header was read with (`sidecarsStamp`); test | Real, occasional (older than the change) |
| 3 | A read finds a sidecar written after the change it answers; its own change then finds nothing | Read: `picturesTouched` compared only named sidecars | Every stamped sidecar compared; test | Real, occasional |
| 4 | A picture being made ahead when stepped to: its header arrives after `hearingKept` | Read: `PictureLoader.schedule` joins the running job | The check goes by when the header was read, not by `hearingKept` | Real, uncommon |
| 5 | The folder under the results isn't always the folder searched | Read: `SearchSession` roots may differ from the pane's folder | The Viewer's own watch hears its picture's sidecars; part 2 dropped; test | Real, uncommon |
| 6 | Speed: the pairing copies the listing and filters each picture's sidecars; the check's looks underestimated | Read | No hidden sidecars: as before; hidden ones paired by name, no copy of the listing; the costs written above | Real, small |
| — | A picture renamed whose hidden XMP stays behind | Read | Left (above) | Real, rare |
| — | `IMG.ARW.JPG` with a hidden `IMG.ARW.xmp`: the listing vouches though the looks found it | Read | The check takes such a name as not vouched (`XMPLookup.listingSays`) | Real, rare |
| — | Kept folder's narrowing vs a fresh pairing compared | Read | Moot: part 2 dropped | — |
| — | "Rating" said to include the label | Read: `XMPRating` | The check compares stars (with Rejected) and turn; wording fixed | Wording |
| — | A second `forget` beside `readAgain` | Read | Not added | Free |

## The owner's choice after the design

Asked whether this is the faster design and whether it keeps well, the owner chose it over one rule (look at a kept picture's sidecars at every reuse, 8–16 looks a step) and asked for the duplicated checks tidied: one predicate (`PictureVersions.readWith`) for the loader and the slot, `readAgain(lookingBeside:)` in place of a field read once, and the rule written once, above `checkSidecarsIfReadBefore`.

## Neon's review of the code (gemini-4-neon-high)

No blockers.

| # | Finding | Checked in the code | Done | Real, contrived or wrong |
|---|---|---|---|---|
| 1 | A sidecar changed beside the picture shown in a watched folder: the viewer's watch and the folder read each read it again (two decodes, two renderings of a RAW) | Read: `FolderWatches` settles 250 ms after the viewer's watch | The viewer's watch looks only where the listing doesn't vouch (`PictureSlot.sidecarsMayHaveChanged`); its test makes the listing not vouch | Real, likely, low |
| 2 | `PictureVersions.stamp` follows the listing's order: another sort, or hidden files shown, makes a picture with two sidecars again | Read | The stamp is of the sidecars in any order; test | Real, uncommon, low |
| 3 | A picture renamed with its sidecar carried keeps the old sidecar's path in its stamp: made again once | Read | Left: costs more than the one rendering | Real, uncommon |
| 4 | Space in search results or on a share: the picture opened is checked once more after it shows | Read | Left: off the main thread, one check | Real, harmless |
| 5 | A picture first made in search results keeps no stamp: checked at each revisit in its watched folder | Read | Left: a few `lstat`s off the main thread | Real, rare |
| — | Two panes, a job begun with an older listing, joined before its header is read: not checked | Read | The check also runs where the listing says otherwise, whenever the header was read (one condition) | Contrived, guard free |
| — | `watchBegun` not cleared as another file is watched | Read | Cleared in `watch` | Harmless, free |
| — | `isSidecarName` takes `name` as already set aside | Read | Sets both aside | Harmless, free |
| — | `picturesTouched` compares the pairing twice where there are no hidden sidecars | Read | Left | Harmless |
| — | `moved(to:)` leaves the check's state as it was | Read | Left: the check ends on its show count | Harmless |
| — | `PreviewFacts.sidecarsStamp` follows the order too: hidden files shown re-reads the facts of a picture with a visible and a hidden sidecar once | Read | Left: once, rare | Real, rare |

## Checked

- Reproduced on `main` before the change: `build/qa/s4b` (Viewer's bar keeps E none, F ★, A ★★★, B ★★ while Info has the new; the grid shows no hidden sidecar's stars) and `build/qa/s5` (Gamma's bar ★★★★★ against Info's ★; Zeta's none against ★★).
- After: both scenes in a debug build: Gamma ★ while shown, Zeta ★★ stepped to, E ★★★★, F ★★★★★ while shown, A ★, B none, the same after leaving the folder and coming back; the grid shows A ★, C ★★★★ (a hidden `.pp3`), E ★★★★, F ★★★★★, with no mark on them.
- Tests, each failing with its fix switched off (the listing's hidden sidecars not kept, the comparison of named sidecars only, the loader's stamp, the check, the watch): `aListingKeepsAsideTheSidecarsHiddenByTheirFlag`, `hiddenSidecarsArePairedOnlyForWhatIsRead`, `aHiddenSidecarChangedOrOneNotNamedTouchesItsPicture`, `aPictureAskedWithItsListingsChangedSidecarsIsReadAgain`, `aSidecarHiddenByItsFlagReachesTheViewerAsItChanges`, `aSidecarNoOneToldOfIsFoundAsItsPictureIsShownAgain`, `aSidecarWrittenBesideThePictureShownIsHeardByTheViewer`; and the unified Trash keeps none (`theTrashListsWhatIsOnEveryDiskUnderItsOwnPath`).
- Speed (`scripts/stalls.sh`, the List, 3 runs each, a folder of 2,000 JPEGs each with an XMP, half of them hidden by their flag), against the commit this branch began from, on a quiet Mac (no other build or test running, load average under 3): opening, going back in, Back, Forward and filtering the same (a filter key 57 against 58 ms, five keys at once 35 against 37 ms). Runs made earlier while other sessions built showed filter keys 11 ms slower; the main thread's samples then showed the same work per key on both (`ListViewController.reload`) and no XMP, facts or pairing read on any thread while a filter was typed. The scrolling frame times weren't measured: nothing that draws changed.
- Full `scripts/ci.sh` before the review fixes: 8,326 tests in passing runs, none failing, build, format, `url-paths`, `old-name`, `key-window`; the affected suites again after Neon's fixes and after the rebase on `main`.
