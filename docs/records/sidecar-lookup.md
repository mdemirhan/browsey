# A picture's sidecars from its folder's listing, and fewer looks for the rest

Built 2026-12-13, made while the owner was away; condensed on 2026-12-16. The full record is in git history at commit 38f234de, as `docs/records/sidecar-lookup.md`.

How the looks go today is in [behavior/views/sidecars-and-xmp.md](../behavior/views/sidecars-and-xmp.md).

## What the owner asked

After the outside reviews' C11 ([outside-reviews-2026-12-12.md](outside-reviews-2026-12-12.md)), `ListedSidecars` was built: a second copy of a folder's sidecar names, read once and trusted only on APFS and HFS+ for plain ASCII names, so a look for a picture's sidecars checked the folder once instead of up to 28 names.
**Measured on this Mac, a look at a name that isn't there takes about 2 µs (2.3 µs), so the 28 cost about 60 µs a picture where `ListedSidecars` worked**, and it did nothing on a share, where each look is a round trip and the cost is felt.
The 28: for `IMG.ARW`, 7 extensions (`xmp`, `pp3`, `aae`, `dop`, `on1`, `cos`, `acr`), by 2 names (`IMG.ARW.ext`, `IMG.ext`), in 2 spellings (`ext`, `EXT`).
The owner, having read that:

- "just drop cos and acr in that case. keep srt."
- "pass the listing in where the caller has one, remove listedsidecars, and shrink probes"
- the listing passed is the one that exists, no new copies.

## What was built

1. `cos` and `acr` are no longer read (`OtherSidecars`), so Info no longer says "edited in Capture One" or "Camera Raw" from such a file; an XMP's own `CreatorTool` still does.
2. Each sidecar is looked for under the name its app gives it: XMP, `pp3` and `on1` by both names; `dop` by the whole name (`IMG.ARW.dop`); `aae` by the name without its extension (`IMG.AAE`).
3. The capital spelling is looked for only on a disk that tells case apart (`pathconf(_PC_CASE_SENSITIVE)` of the folder, at each look).
   **The looks for one picture go from 28 to 8 on a disk that ignores case (16 where it tells case apart), and from 4 to 2 for its XMP alone.**
4. A caller that has the folder's listing passes the picture's sidecars from it, and nothing is looked for on disk: the pane's pairing (`ListingSidecars.byName`) is passed as it is (copy-on-write).
   `ContentPaneController.listedSidecars(of:)` gives it, or nil where the listing can't say: search results; a picture not of the folder shown; a pairing that doesn't stand for the looks (`ListingSidecars.answersLookups`: only on this Mac's own APFS and HFS+ disks, `XMPLookup.listingAnswers`); a name like `IMG.ARW.JPG`.
   Passed to the Viewer (`PictureLoader.load(…, sidecars:)`), the Info panel and All Metadata. Left to the looks: the thumbnails' turn, Convert Images, the Viewer in search results.
5. `ListedSidecars` and its tests are removed.

## Decided while the owner was away

- **"Drop cos and acr" is read as "no longer read"; they still fold** (`SidecarIndex.extensions`): folding costs no look, and an `.acr` left behind by a move loses Lightroom's edits from its RAW.
- **A folder whose read left out a sidecar hidden by its flag is looked in by name** (Astra's choice, taken), so the Viewer, Info, the filmstrip's turn and Convert Images agree. (Since [viewer-sidecar-changes.md](viewer-sidecar-changes.md) the read keeps such sidecars aside instead.)
- **The case check is asked at each look**, not once per disk as the owner first said: one call that reads no file, and nothing to go stale when another disk is mounted at the same place (Astra's 7).
- **`on1` and `pp3` are looked for by both names**: ON1's naming isn't documented, and the Previews views' facts read a `.pp3` paired by either.
- **The listing stands for the looks only on this Mac's own APFS and HFS+**: a share's listing can be stale (another Mac's write the watch didn't hear), and FAT and exFAT keep two spellings of an accent apart.
- **A mixed-case extension (`IMG.XmP`) is taken from the listing as the listing pairs it**, as folding and the Previews views take it.

## Left, older than the change

- A sidecar hidden by its flag written, changed or removed while its folder is shown reached Info but not the Viewer's stars, and the Previews views showed no stars from a hidden sidecar. Fixed since: [viewer-sidecar-changes.md](viewer-sidecar-changes.md).
- A sidecar changed while search results are shown reached Info but not the Viewer's stars. Fixed since, as above.
- Saved edits didn't check `photoshop:SidecarForExtension`: fixed after the change landed, at the owner's word.
- A folder read again under search results didn't tell the loader its pictures' sidecars changed. Covered since by the Viewer's check of a picture where no listing vouches.
- Two panes on one folder: the Viewer of the pane that hasn't read the folder again yet is asked anew with its listing of before; its own read follows at once (harmless).
- `scene.blend` beside `scene.blend.png` and `scene.blend.xmp`: the listing leaves the XMP unpaired, as folding has it (contrived).
