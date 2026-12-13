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
   - `pp3`: the whole name, `IMG.ARW.pp3` (RawPedia: "kitty.raw.pp3");
   - `dop`: the whole name, `IMG.ARW.dop` (DxO);
   - `aae`: the name without its extension, `IMG.AAE` (Photos);
   - `on1`: both, as what ON1 writes isn't documented.

3. **The capital spelling is looked for only on a disk that tells case apart.**
   `pathconf(_PC_CASE_SENSITIVE)` of the picture's folder, kept by folder (64 at most) for a minute: a disk that ignores case finds `IMG.XMP` asked for as `IMG.xmp` (the name on disk is still read back, as now), and one that doesn't say is taken to tell case apart, both spellings looked for.
   The looks for one picture go from 28 to 7 on a disk that ignores case (14 where it tells case apart), and from 4 to 2 for the XMP alone (a RAW's turn, saved edits, All Metadata).

4. **A caller that has the folder's listing passes the picture's sidecars from it**, and nothing is looked for on disk.
   The pane's pairing (`ListingSidecars.byName`, made once off the main thread as the folder is read) already holds each picture's sidecars as `[DirectoryEntry]`; the array is passed as it is (copy-on-write: no element is copied), and `XMPLookup` takes from it the ones it reads, by the same table, in the order the looks find them.
   `ContentPaneController.listedSidecars(of:)` gives it, or nil, and the lookup looks on disk as in 2–3, where the listing can't say:
   - search results (paired from what the search found, not the whole folder);
   - a picture not listed in the folder shown (Get Info on another item, a file just made that the listing hasn't caught up with);
   - a pairing not made for this listing (`ListingSidecars.none`, which a listing shown without one has): it gets a flag, `paired`, so "no sidecars" is told from "not worked out".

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
- A RawTherapee profile named after the picture without its extension (`IMG.pp3`, which RawTherapee doesn't write), a DxO file the same, or a Photos file named after the whole name (`IMG.HEIC.AAE`), is no longer read by the Viewer and the Info panel.
- **A sidecar hidden by its flag (`chflags hidden`, or Windows' hidden attribute on a FAT or exFAT disk) is not read by the Viewer and the Info panel while Hidden Files is off**, as it isn't listed: the Previews views' stars and folding already go by that listing. With Hidden Files on, it is.
- Nothing else: the Viewer, the Info panel and All Metadata show what they showed, found with no looks at all in a folder, and fewer looks in search results and on shares.

## Decisions made while the owner was away

- **"Drop cos and acr" is read as "no longer read"; they still fold.** Folding costs no look, and an `.acr` left behind by a move loses Lightroom's heavy edits from the RAW they belong to. Easy to change later: remove them from `SidecarIndex.extensions`.
- **A hidden sidecar goes by Hidden Files**, as the Previews views and folding already do, rather than adding a record of hidden sidecars skipped to every folder read. Easy to change later.
- **The case check is kept by folder for a minute**, not by disk: telling a folder's disk needs a look of its own (a `stat` or `statfs`, a round trip on a share), which is what this saves.
- **`on1` is looked for by both names**: ON1's naming isn't documented.

## Checked

(As it is done.)
