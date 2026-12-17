# Culling photos: tags, XMP read and shown, Survey and the viewer's tools

Built 2026-12-03 to 2026-12-05; condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan is in git history at commit 38f234de, as `docs/plans/photo-culling.md`.
It followed [previews-and-viewer.md](previews-and-viewer.md), which built the viewer's tools, Compare and the Previews views, and took up what that plan left (Survey, XMP sidecars).
How each part works today is in [behavior/views/sidecars-and-xmp.md](../behavior/views/sidecars-and-xmp.md), [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md) and [behavior/file-operations.md](../behavior/file-operations.md); what reading XMP costs is in [photo-culling-speed.md](photo-culling-speed.md).

## How culling works here

A file browser has most of what culling needs: a mark (Finder tags and their keys), a way to narrow (the filter bar), a way to step (the Viewer) and a way to throw away (⌘⌫, which goes on to the next picture).
Lightroom has Pick and Reject flags because its catalog doesn't delete as it goes; the Mac's Trash holds what is thrown away, with Undo and Put Back.
So the plan added **no culling mode, no flags, no folders of picks or rejects, and nothing written into a picture or a sidecar**.

A shoot is culled so: the filter bar on Tags ▸ No Tags, so the count is what is left; ⌥1 keeps a picture and ⌘⌫ throws it away, both going on with "Show Next File After a Tag Key"; then Tags ▸ Red for the next pass; then Select All and copy the keepers.
What it leaves out, said in Help: on a network share ⌘⌫ deletes, as a share has no Trash; "seen, and neither kept nor thrown away" isn't a state; tags stay on the Mac, as Lightroom, Capture One and Bridge don't read them and FAT, exFAT and cloud services may lose them.

## Decided (the owner, 2026-12-03)

- **Finder tags are the mark, and the tag keys start with keys**: ⌥1 to ⌥5 on Finder's Red, Orange, Yellow, Green and Blue, ⌥0 for Remove All Tags. A slot or key someone set keeps what they set. This replaced "Every tag key is empty at first" ([quick-filters.md](quick-filters.md)).
- **Ratings and labels are read and shown, never written** ("we should only read and show them for now").
  The stars show on the pictures in Preview Grid and Rows and in the Viewer and Compare; the stars and the label in the Info panel; the label nowhere else ("Info panel only").
  The filter bar's Rating menu narrows by rating; nothing sorts, groups or searches by rating, and nothing at all by label. No List column, no keys, no menus.
- **The stars sit at the picture's bottom left in the format's dark box, "★4" where it is narrow** (look A of the ratings mock).
- **Keywords, title, caption and the rest are in the Info panel only.**
- **A sidecar's turn (`tiff:Orientation`) is applied** wherever the picture is drawn. Nothing turns a picture on disk, so Save Rotation was dropped.
- **Labels are apart from Finder tags**: a Red label is not the Red tag and is never drawn on a picture. Names map to colors by the app's own list (Lightroom's and Bridge's names, in Lightroom's languages), with no setting.
- **A rejection another app wrote** (`xmp:Rating` −1) is read and shown as Rejected.
- **Search results in Preview Grid and Rows show ratings and fold sidecars when their own choice says so.** This replaced "Search results show sidecars as files" ("revert that decision and fold them if the feature is enabled").
- **Lightroom Classic's `.acr` is a sidecar**, so Lightroom 15's file of heavy edits folds into its picture and travels with it.
- **Convert Images can save to another folder** (a Location choice, beside the originals each time the sheet opens, the folder remembered). This replaced "A choice of where the files go was turned down for now". Presets stay out.
- Keys: Swap ⇧S; Zoom to Next Face ⇧Z (D since, ⇧Z its alternate); Focus Peaking ⌃P, as P is left for a Pick.
- **Dropped**: Undo and Redo showing again the file a Viewer key changed (the owner, after it was built: "it has too many edge conditions … not restore the viewer at all"; Undo stays the files' history alone); Copy and Move to Other Pane from the Viewer, going on; Convert Images' presets; Save Rotation; labels edited; sorting, grouping and searching by rating, and anything by label.

## What was learned before planning

### Which apps read and write what (checked 2026-12-03)

| App | JPEG, TIFF, PNG, HEIC | DNG | Proprietary RAW |
|---|---|---|---|
| Lightroom Classic 15 | Writes into the file; **ignores a sidecar** | Writes into the file; **reads a sidecar of the same name when it is newer than the DNG** | `.xmp` sidecar, and since 15.0 an `.acr` beside it for masks and AI edits |
| Bridge, Camera Raw | As Lightroom | As Lightroom | `.xmp` sidecar |
| Capture One | **Sidecar only**; reads embedded XMP and sidecars for every format | Sidecar | Sidecar |
| darktable | Sidecar for every file, named `IMG.jpg.xmp` | `IMG.dng.xmp` | `IMG.ARW.xmp` |
| Photo Mechanic | Into the file by default | Unclear | Sidecar |
| digiKam | Configurable | Configurable | Configurable |
| Apple Photos | Reads embedded titles, keywords, location; **has no ratings** (only Favorites); reading sidecars on import is unreliable | | |

- Adobe ignores a sidecar for a file of another extension when the sidecar names its own: `photoshop:SidecarForExtension="ARW"`.
- Lightroom's Pick and Reject flags and its virtual copies live in its catalog only and never reach an XMP.
- So a rating, a label or a turn can be in a sidecar or inside the picture, and both are read.

### What ImageIO does (measured on this Mac, 2026-12-03)

- A sidecar is read with `CGImageMetadataCreateFromXMPData`, a picture's own XMP with its header (`CGImageSourceCopyMetadataAtIndex`): no library needed.
- For when writing comes back: `CGImageMetadataCreateXMPData` wrote back a sidecar of Lightroom's develop settings, hierarchical keywords, a title, darktable's labels and history and a namespace ImageIO doesn't know with all 20 fields after a change of its rating; only the indentation and the order of the namespaces differed.

## What was built

All thirteen items of the plan's ranked list were built: Compare's Make Select and Swap; the tag keys' defaults; a filter in All Metadata…; the Viewer's bars dark over grey and black; the mouse held to zoom; Convert Images' folder; XMP read; Survey; zoom to faces; sidecars folded in search results; Focus Peaking; what the other sidecars say (`.pp3`'s rank and label, Edited for `.aae`, `.dop`, `.on1`, `.cos`, `.acr`, a movie's place from `.srt`); and Compare's ⌥-drag of one picture.

### XMP read

The plan's reading of XMP, which [photo-culling-speed.md](photo-culling-speed.md) measured:

- From sidecars (`IMG.xmp`, `IMG.ARW.xmp`) and from a JPEG's, TIFF's, PNG's, HEIC's, DNG's or PSD's own XMP, read with its header off the main thread, as Date Taken is.
- `photoshop:SidecarForExtension` ties a sidecar to the picture of that extension alone.
- Which wins, field by field: of a sidecar and the picture's own, the newer `xmp:MetadataDate`; with no dates, the sidecar for a RAW and the picture's own for any other. Of two sidecars, the one naming the picture, then the newer.
- The fields: `xmp:Rating` 0–5 and −1 (digiKam's `PickLabel` 1 too), `MicrosoftPhoto:Rating` 1/25/50/75/99 where there is no `xmp:Rating`; the label (`xmp:Label`, darktable's `colorlabels`, digiKam's `ColorLabel`); the turn; for the Info panel only, keywords, title, caption, creator, copyright and Edited.
- Never a file or sidecar kept only in iCloud, which reading would download.
- Only the rating and the turn are read for a folder, kept with the other facts on disk; the rest is read for the one file the Info panel shows.
- The turn is part of the shape, read before a row is laid out, so nothing is drawn on its side and then turned. The previews kept on disk are keyed by the turn, not the sidecar's date, as Lightroom rewrites a sidecar every few seconds while a picture is edited.
- The stars are a layer of their own, so a rating that comes never touches the picture, its row or its caption.

Built 2026-12-04 with these differences: the filter bar never applies to search results, so Rating narrows folders only; Info's Dimensions stay as the file stores them, the turn a row of Rating & Keywords; Help has a section "Culling" in the Photos topic; where a picture is too small for every badge, the stars stay and the format's and sidecars' badges give way.

### Changed or removed since

- **Survey** (⇧⌘Y, 2 to 6 pictures side by side) was built on 2026-12-04 and removed when the Viewer came to show the whole selection, with Sync Pictures in place of its linked zoom ([viewer-shows-the-selection.md](viewer-shows-the-selection.md)). The same change removed Compare's ⌥-drag of one picture.
- **Z held** to zoom was dropped: a Z pressed a little long would spring back where it was meant to stay ("Z has no hold" in [viewer-pictures.md](../behavior/views/viewer-pictures.md)). The mouse held still springs back.
- **`.thm` and `.lrv`** are folded but not used as a movie's preview: Quick Look was measured fast for movies.

## Not done

- **Ratings written to sidecars** (set aside 2026-12-03, when reading alone was chosen).
  The design, if it comes back: keys 0–5 in the Viewer, a Rating menu and stars in the right-click menu; written only to sidecars, never a picture: into the sidecar the rating came from, else a new `IMG.xmp` naming its picture's extension in `photoshop:SidecarForExtension` (`IMG.JPG.xmp` for a JPEG beside a RAW of its name); written whole through ImageIO, which keeps every other field (measured above); Undo putting back the rating alone, a sidecar Browsey made going to the Trash.
  What it would reach: every app for a RAW; Lightroom and Bridge for a DNG while the sidecar is newer; for a JPEG, TIFF, PNG or HEIC, Capture One and darktable only.
- **A RAW and its JPEG as one item** in the Previews views (set aside).
- **Group by burst**, pictures 2 seconds or less apart (set aside).
- **Movies a frame at a time** with , and . while paused, the mute and volume kept (set aside).
- **Lightroom's crop and other develop settings** are not applied to a picture's preview: it shows as the camera made it, turned. (Use Saved Edits in the Viewer came later: [plans/raw-thumbnails-with-edits.md](../plans/raw-thumbnails-with-edits.md) is about the previews.)
- **Not measured**: a folder on a network share, and a sidecar rewritten every 2 seconds while its folder shows ([photo-culling-speed.md](photo-culling-speed.md), "Not measured").
