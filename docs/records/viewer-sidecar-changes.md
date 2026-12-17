# A sidecar changed reaches the Viewer's stars: hidden sidecars, and search results

Built 2026-12-13; condensed on 2026-12-16. The full record is in git history at commit 38f234de, as `docs/records/viewer-sidecar-changes.md`.

How sidecars are read today is in [behavior/views/sidecars-and-xmp.md](../behavior/views/sidecars-and-xmp.md).

## What was asked

Two bugs QA found on `main`, before and after the sidecar lookup ([sidecar-lookup.md](sidecar-lookup.md), "Left, older than the change"), where a sidecar changed on disk reached the Info panel but not the Viewer's stars:

1. A sidecar hidden by its flag (`chflags hidden`), Hidden Files off: written, changed or removed while its folder is shown, the Viewer's bar kept the old stars. The Previews views showed no stars from a hidden sidecar either.
2. Search results shown: a sidecar changed or written, in the folder searched or a subfolder, didn't reach the Viewer's bar.

Both now show the new stars in the Viewer within a few seconds.

## What was built

1. **The folder read keeps the hidden sidecars aside**: a regular file hidden by its flag with a sidecar's extension is kept in `DirectorySnapshot.hiddenSidecars`, not in `entries`; a listing of several folders (the unified Trash) keeps none (Astra's 1: one disk's hidden XMP would be paired with another disk's picture).
   Only `ListingSidecars.byName` gets them, so folding, the mark, the status bar's count and what writes carry are as before.
   `ContentPaneController.picturesTouched`, a folder read again (`stayed`): the sidecars' times and sizes are compared over `byName`, every stamped one whether the change named it or not (Astra's 3: a read may find a sidecar written after the change it answers). `show(folder:)` computes it where the listing had sidecars before or now by `byName`.
2. **What the Viewer made remembers the listing's sidecars it was read with** (`PictureVersions.sidecarsStamp`): a listing that says otherwise makes it again, so a sidecar edited while its folder wasn't shown is found with nothing looked at on disk.
3. **A picture whose header was read before it was shown looks at its sidecars again where no listing vouches for them** (search results, a share, FAT and exFAT, a tab come back unwatched), after the same 150 ms rest as `checkSavedEdits`, off the main thread (`XMPLookup.summary(ofPicture:)`); where stars or turn differ, it is read again with its zoom kept.
4. **The Viewer's own watch hears its picture's sidecars** (`isSidecarName`), in any folder of a search; it looks only where the listing doesn't vouch (`PictureSlot.sidecarsMayHaveChanged`), so a watched folder isn't read twice.

The first design had the folder read under search results tell the Viewer; it was dropped, as 3 and 4 cover it with no work on the main thread at each read.

## The owner's choice

Asked whether this is the faster design and whether it keeps well, the owner chose it over one rule (look at a kept picture's sidecars at every reuse, 8 to 16 looks a step) and asked for the duplicated checks tidied: one predicate (`PictureVersions.readWith`) for the loader and the slot, `readAgain(lookingBeside:)`, and the rule written once, above `checkSidecarsIfReadBefore`.

## What it costs

- Folder read: one entry per hidden file with a sidecar's extension; none in most folders.
- Viewer, where no listing vouches: the looks by name (8, or 16 on a disk that tells case apart) after a 150 ms rest, off the main thread.
- Measured with `scripts/stalls.sh` (the List, 2,000 JPEGs each with an XMP, half hidden, 3 runs, a quiet Mac): opening, Back, Forward and filtering the same as before (a filter key 57 against 58 ms).

## Left

- A hidden sidecar isn't carried with its picture by a move, copy or Trash, as before (it isn't shown).
- A picture renamed while shown whose hidden XMP stays behind: the pairing is found gone only for a picture listed before and now. Rare.
- Several pictures shown together in search results, one of whose sidecars changes while shown: they show it once shown again.
- The search results' Previews facts keep the walk's sidecars.
- A picture renamed with its sidecar carried keeps the old sidecar's path in its stamp and is made again once.
- A picture first made in search results keeps no stamp, so it is checked at each revisit in its watched folder (a few `lstat`s, off the main thread).
- `PreviewFacts.sidecarsStamp` follows the listing's order: showing hidden files reads again, once, the facts of a picture with a visible and a hidden sidecar.
