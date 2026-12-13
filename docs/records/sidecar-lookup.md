# A picture's sidecars from its folder's listing, and fewer looks for the rest

Small, critical (a path whose speed people feel: the Viewer and the Info panel on every picture shown), made while the owner was away.

## What the owner asked

After the outside reviews' C11 (`docs/records/outside-reviews-2026-12-12.md`), `ListedSidecars` was built: a second copy of a folder's sidecar names, read once and trusted only on APFS and HFS+ for plain ASCII names, so a look for a picture's sidecars checked the folder once instead of up to 28 names.
Measured on this Mac, a look at a name that isn't there takes about 2 µs, so the 28 cost about 60 µs a picture where `ListedSidecars` works, and it does nothing on a share, where each look is a round trip and the cost is felt.
The owner, having read that:

- "just drop cos and acr in that case. keep srt."
- "pass the listing in where the caller has one, remove listedsidecars, and shrink probes"
- the listing passed is the one that exists, no new copies ("if you pass the listing, you are not making any new copies, right? just passing something that already exist?").

## Where the 28 came from

For a picture `IMG.ARW`, `XMPLookup` looked at each of 7 extensions (`xmp`, then `pp3`, `aae`, `dop`, `on1`, `cos`, `acr`), by 2 names (`IMG.ARW.ext` and `IMG.ext`), each in 2 spellings (`ext`, `EXT`): 7 × 2 × 2.

## The design

1. **`cos` and `acr` are no longer read.**
   `OtherSidecars.pictureExtensions` and `OtherSidecars.editingApp` lose them, so the Info panel no longer says a picture was edited in Capture One or Camera Raw from such a file beside it (an XMP's own `CreatorTool` still says so, and the RAW badge's (C1) from Capture One's `CaptureOne/Settings…` folder is untouched).
   **They stay sidecars that fold** (`SidecarIndex.extensions`): folding reads nothing from disk, and a Lightroom `.acr` folded into its RAW goes with it when the RAW is moved, copied or put in the Trash; unfolded, it would be left behind.
   `srt` stays as it is (folded into its movie, its flight log read for the movie's place).

2. **Each sidecar is looked for under the name its app gives it** (`OtherSidecars`, one table for every look):
   - XMP: both, `IMG.ARW.xmp` (darktable) and `IMG.xmp` (Lightroom, Bridge, Capture One);
   - `pp3`: both, though RawTherapee writes the whole name, `IMG.ARW.pp3` (RawPedia: "kitty.raw.pp3"): the Previews views' facts read a profile paired by either, and the Viewer and the Rating filter should say the same (Astra's 8);
   - `dop`: the whole name, `IMG.ARW.dop` (DxO);
   - `aae`: the name without its extension, `IMG.AAE` (Photos);
   - `on1`: both, as what ON1 writes isn't documented.

3. **The capital spelling is looked for only on a disk that tells case apart.**
   `pathconf(_PC_CASE_SENSITIVE)` of the picture's folder, asked at each look (one call that reads none of the disk's files; kept by folder at first, until Astra's 7 showed a disk mounted in place of another taken for it): a disk that ignores case finds `IMG.XMP` asked for as `IMG.xmp` (the name on disk is still read back, as now), and one that doesn't say is taken to tell case apart, both spellings looked for.
   The looks for one picture go from 28 to 8 on a disk that ignores case (16 where it tells case apart), and from 4 to 2 for the XMP alone (a RAW's turn, saved edits, All Metadata).

4. **A caller that has the folder's listing passes the picture's sidecars from it**, and nothing is looked for on disk.
   The pane's pairing (`ListingSidecars.byName`, made once off the main thread as the folder is read) already holds each picture's sidecars as `[DirectoryEntry]`; the array is passed as it is (copy-on-write: no element is copied), and `XMPLookup` takes from it the ones it reads, by the same table, in the order the looks find them.
   `ContentPaneController.listedSidecars(of:)` gives it, or nil, and the lookup looks on disk as in 2–3, where the listing can't say:
   - search results (paired from what the search found, not the whole folder);
   - a picture not listed in, or not of, the folder shown (Get Info on another item, a file just made that the listing hasn't caught up with, the unified Trash's other disks: Astra's 3);
   - a pairing that can't stand for the looks, `ListingSidecars.answersLookups` false: `none` (no pairing made for the listing), search results', and one made by `make` unless the folder is on this Mac's own APFS or HFS+ disk whose disk says whether it tells case apart (`XMPLookup.listingAnswers`: not a share, whose watch may not hear another Mac's changes; not FAT or exFAT, which keep two spellings of an accent apart: Astra's 2 and 6), and its read left out no file with a sidecar's extension hidden by its flag (`DirectorySnapshot.leftOutHiddenSidecar`: the hidden XMP's choice below);
   - a picture whose name without its extension is a picture's (`IMG.ARW.JPG`), whose `IMG.ARW.xmp` the listing leaves unpaired (Astra's 4).

   Taken from the listing, a sidecar must be in the picture's own folder and a file there now, not a link (one `lstat` for each sidecar found, none for those not there: Astra's 5); its extension is taken in any case, as the listing pairs it.
   A folder read again that finds a picture's sidecars changed has the loader forget the picture whether or not a Viewer shows it (`MainWindowController.sidecarsChanged`), so one being opened with the listing before is made again (Astra's 1).

   Passed:
   - the Viewer: its picture's header (rating, label, turn) and a RAW's saved edits, through `PictureLoader.load(…, sidecars:)` into the job;
   - the Info panel: `InfoDetailsReader.read(_:cancel:sidecars:)`;
   - All Metadata: `ImageMetadataReader.read(_:sidecars:)`.

   Left to the looks (2–3), which have only a path: the turn of a RAW's picture in the Icons view, the filmstrip and Info's picture (the shared thumbnail service, two looks a RAW), Convert Images, and the Viewer in search results.

5. **`ListedSidecars` and its tests are removed**, and `docs/behavior/views.md` says how the looks go now.

## Why the listing is enough

- **A sidecar added or changed after the folder was read**: the folder is read again when it changes (its watch), and a picture whose sidecars came, went or changed is drawn again in every view of the window (the Viewer forgets what it made of it, the Info panel reads it again), as the Previews views' facts already are, which take their sidecars from the same listing. Until then the Viewer and Info show what they showed, as the Previews views do.
- **A sidecar removed**: its file is stat'ed as it is read (`XMPLookup.cachedSidecar`), and one gone says nothing.
- **Names**: the pairing compares names as the folder's disk does, whatever their case and however an accent is encoded, which the name-by-name looks and `ListedSidecars` (plain ASCII only) didn't.
- **A shared XMP** (`IMG.xmp` beside `IMG.ARW` and `IMG.JPG`): `byName` is the pairing before any sidecar is narrowed by what it says it is for, as the looks find it; the readers narrow it themselves, as now.

## What changes for someone using the app

- The Info panel no longer says "edited in Capture One" from a `.cos` beside a picture, or "edited in Camera Raw" from an `.acr`; an XMP that names the app still says so.
- A DxO file named after the picture without its extension (`IMG.dop`, which DxO doesn't write), or a Photos file named after the whole name (`IMG.HEIC.AAE`), no longer says in Info that its app edited the picture.
- A folder with a sidecar hidden by its flag, while Hidden Files is off, is looked in by name, as before: its hidden XMP's stars and turn show as they did.
- Nothing else: the Viewer, the Info panel and All Metadata show what they showed, found with one look a sidecar found in a folder of this Mac's own disks, and fewer looks in search results, on shares and on FAT and exFAT.

## Decisions made while the owner was away

- **"Drop cos and acr" is read as "no longer read"; they still fold.** Folding costs no look, and an `.acr` left behind by a move loses Lightroom's heavy edits from the RAW they belong to. Easy to change later: remove them from `SidecarIndex.extensions`.
- **A folder whose read left out a sidecar hidden by its flag is looked in by name** (Astra's choice, taken): the folder read notes it (`DirectorySnapshot.leftOutHiddenSidecar`, one check of the hidden items it skips), so the Viewer, Info, the filmstrip's turn and Convert Images say the same. The Previews views' stars and folding still go by the listing, hidden sidecars left out, as before this change.
- **The case check is asked at each look**, not kept for a minute or per disk ("ask case-sensitivity once per disk" was the owner's): one call that reads no file of the disk, and nothing to go stale when another disk is mounted at the same place (Astra's 7). Revert: `XMPLookup.found`'s `pathconf`.
- **`on1` and `pp3` are looked for by both names**: ON1's naming isn't documented, and a `.pp3` paired by either is read by the Previews views' facts.
- **The listing stands for the looks only on this Mac's own APFS and HFS+ disks**: on a share each picture still costs its looks (8 in place of 28), as the listing there can be stale (Astra's 2).
- **A mixed-case extension (`IMG.XmP`) is taken from the listing as the listing pairs it**, on a disk that tells case apart too, where a look by name finds only `.xmp` and `.XMP` (Astra's owner's choice): as folding and the Previews views take it.

## Astra's review of the design (gpt-6.3-astra, high)

| # | Finding | Checked in the code | Done | Real, contrived or wrong |
|---|---|---|---|---|
| 1 | A picture opened as its folder is read again keeps the listing of before: no viewer yet to hear the change, and the shared loader keys by path | Read: `sidecarsChanged` told installed viewers only | The loader forgets the picture on any such change; a job carries its listing, one asked again after a forget looks by name | Real, occasional |
| 2 | A share's listing says "none" while another Mac wrote an XMP the watch didn't hear | Read: `checkForMissedChanges` exists for that | The listing stands for the looks only on this Mac's own APFS and HFS+ | Real |
| 3 | The unified Trash pairs names across disks' Trash folders | Read: `ExplorerListing` reads several folders into one listing | A picture not of the folder shown, and a sidecar not in its picture's folder, aren't taken from the listing | Real, rare |
| 4 | `IMG.ARW.JPG` with `IMG.ARW.xmp`: the listing leaves it unpaired, the looks found it | Read: `SidecarsTests` keeps it unpaired | Such a picture is looked for by name | Real, uncommon |
| 5 | A listed link, or a file gone since the read, is read | Read: the looks took regular files only | A listed sidecar must be a regular file now (`lstat`) | Real, rare |
| 6 | A share that doesn't say its case, or a disk that keeps two spellings of an accent, pairs another picture's sidecar | Read: `NameKeys` decomposes accents | Covered by 2: such disks are looked in by name | Real, rare |
| 7 | A case answer kept a minute outlives the disk it was for | Read | Asked at each look | Contrived (a disk swapped within a minute), guard free |
| 8 | Previews' facts read a `IMG.pp3` the Viewer wouldn't | Read: `PreviewFacts.readsContents` | `.pp3` looked for by both names | Real, rare |
| — | Hidden XMP: the Viewer would ignore a turn the filmstrip and Convert Images keep | Read | The folder read notes a hidden sidecar left out; such a folder is looked in by name | Real, rare (the owner's choice, taken) |
| — | `IMG.XmP` on a disk that tells case apart | Read | Left as the listing pairs it | Contrived (the owner's choice, taken) |
| — | Saved edits don't check `SidecarForExtension` | Older than the change | Left; in the report | Real, rare |
| — | iCloud download with an unchanged stamp; tied XMPs' order in Previews | Older than the change | Left; in the report | — |

## Neon's review of the code (gemini-4-neon-high)

No blockers.

| # | Finding | Checked in the code | Done | Real, contrived or wrong |
|---|---|---|---|---|
| 1 | The unified Trash: the pairing of several Trash folders' names as one folder's can drop a picture's own sidecar named after its whole name | Read: `SidecarIndex` keeps the first picture of a whole name | A listing of several folders doesn't stand for the looks (`DirectorySnapshot.listsSeveralFolders`); test | Real, rare |
| 2 | A tab come back to the front, or a window shown again, trusts a listing its folder wasn't watched for, until it is read again; the shared loader keeps what it made of it | Read: `cameBack` reads again after drawing, and a tab sent back drops that read | `folderWasUnwatched` sets `answersLookups` false until the folder is read again; test fails without it | Real, uncommon |
| 3 | A picture's waiting work joined by an asker with other sidecars keeps the first's | Read | Sidecars that differ are looked for beside the picture; test fails without it | Real, rare |
| 4 | Two panes on one folder: the Viewer of the pane that hasn't read the folder again yet is asked anew with its listing of before | Read | Left: its own read follows at once and makes it again | Real, harmless |
| 5 | `scene.blend` beside `scene.blend.png` and `scene.blend.xmp`: the listing leaves the XMP unpaired | Read | Left: as the folding has it | Contrived |
| — | A hard-linked sidecar under two names counted twice from the listing | Read | Taken once, as by name | Contrived, free |
| — | A comment naming `.acr` as read | Read | Fixed | — |
| — | `pathconf` asked twice for a folder with sidecars | Read | Left | Harmless |
| — | A folder read again under search results doesn't tell the loader its pictures' sidecars changed | Older than the change | Left; in the report | Real, rare |

## Checked

- `scripts/ci.sh`, full, on the commit landed: 8,320 tests in passing runs, none failing, 54 skipped (GUI, large-file and release-only suites, as every run skips them); the build with no warnings, format, `url-paths`, `old-name`, `key-window`.
  A first full run failed one test, `PictureToolsWindowTests.aSidecarChangedReachesAPictureViewedBeforeAndOneMadeAhead`: it called the viewer's `sidecarsChanged` before the folder was read again, an order the app never takes; it now tells the window the folder changed.
- New tests, each failing without what it checks where that could be shown: the looks under each app's names, a disk that ignores case looked in once, the listing's sidecars standing for the looks (order, own folder, links, files gone, names), an exported picture looked for by name, a disk of this Mac's standing for the looks, a hidden sidecar left out noted by the listing, the unified Trash listing several folders, the pane's listed sidecars (and none once unwatched, until read again), the loader carrying them through each step and dropping them when two askers differ.
- By hand (`build/checks/sidecar-lookup/`, a debug build, before and after the review's fixes): stars and label in Info and the Viewer from a sidecar named after the stem (A, ★★★★ Green) and after the whole name (D, ★); a sidecar written while the Viewer showed its picture (B, none, then ★★★); one hidden by its flag (C, ★★★★★).
- QA (Claude Opus 5.5, in the built app, scripted runs only, `build/qa/`): eight scenarios, all passed, compared pixel for pixel with `main` before the change where they could be: every sidecar kind and name, a sidecar written, changed, rewritten at the same size and removed while shown or beside the picture shown, the Viewer opened 0–400 ms after an XMP was written (10 tries), hidden XMPs, search results, 1,200 JPEGs with XMPs beside half (grid scrolling 1.3 ms median a frame, 4.4 ms at worst), two panes and two windows, names with accents in both encodings and spaces. Only the Info panels of the four files no longer read (`.dop` by its stem, `.cos`, `.acr`, `.AAE` by the whole name) differed from `main`.
- Speed: a look at a name that isn't there measured 2.3 µs on this Mac's disk; a picture's looks by name go from 28 to 8 (16 on a disk that tells case apart), and none in a folder of this Mac's own disks but one at each sidecar found. A folder read asks the mount table, `statfs` and `pathconf` once more (this Mac's disks only), off the main thread. Not measured with `scripts/stalls.sh`: nothing on the main thread changed but a dictionary lookup a picture.

## Left, older than the change

- A sidecar hidden by its flag written, changed or removed while its folder is shown reaches Info but not the Viewer's stars, and the Previews views show no stars from a hidden sidecar (QA, the same on `main`). Fixed since: `docs/records/viewer-sidecar-changes.md`.
- A sidecar changed while search results are shown reaches Info but not the Viewer's stars (QA, the same on `main`). Fixed since, as above.
- Saved edits didn't check `photoshop:SidecarForExtension` (Astra): fixed after the change landed, at the owner's word, with a test.
- A folder read again under search results doesn't tell the loader its pictures' sidecars changed (Neon). Covered since by the Viewer's check of a picture where no listing vouches, as above.
