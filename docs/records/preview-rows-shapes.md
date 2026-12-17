# Preview Rows: the shapes it was rough with

Built 2026-12-13; condensed on 2026-12-16. The full record is in git history at commit 38f234de, as `docs/records/preview-rows-shapes.md`.

> **Not a decision.** This file records how the change was designed; it binds nothing. The owner's decisions are only in [docs/decisions.md](../decisions.md).

Three changes to how the Previews views lay out and draw pictures whose shape or size Rows handled badly: panoramas and strips past the shapes it lays out, pictures far smaller than their place, and movies whose shape came after their row was shown.
How they work today is in [behavior/views/previews.md](../behavior/views/previews.md).

## What the owner settled (2026-12-13)

- **Panoramas and strips**: "pictures past the shape limits fill their place cropped (tall limit 1:3, wide 8:1)".
- **Small pictures**: first never shown larger than a point per pixel, then, after the design reviews: "i am not against enlarging tiny images to fill a minimum sized icon".
- **Where the two meet** (both reviews found they contradicted each other): "crop to fill when that enlarges at most 2×, otherwise drawn whole and at least icon-sized".
- **Movies**: "movie shapes read from their headers with AVFoundation as pictures' are, waited for and cached on disk, and a late narrower shape drawn inside its place rather than sliding the row".
- At the checkpoint, "all 5 as you recommended": an `.ico` or `.icns` is sized by its first image, as reading every image's size would need a new format of the facts kept on disk (every folder read again once after the update); Grid takes the same rule; a picture drawn whole may be enlarged up to 2× (`PreviewPlaces.enlargesAtMost`), so the rule is continuous; cropped pictures ask for previews of at most 2048 pixels, the disk cache's largest; no GUI suite, as none drives the Previews view.
- Thin pictures take a click on themselves thickened to a third of the row's height, never under 32 points ("why not make at least a height of x if it is a panoramic one"; "Yes, 32 floor"), in place of an icon's square or a band.
- A row whose every picture is drawn smaller than its place comes down to its tallest picture, never under half the size ("make them shorter, but there should be a min height limit, agree?").

## The rule for a picture's size

A bitmap is drawn at most twice its pixels, in points, or at an icon's size where that is larger (two thirds of the row's height in Rows).
Within that, in Rows it fills its place, cropped to its middle, where its shape is past the place's; where filling would take it past the limit, it is drawn whole on the place's foot.
Examples at Rows' size 192: the Dolomiten panorama, 12000×400, fills an 8:1 place 1536×192 (0.48×); a 468×60 banner is drawn whole, 936×120 (filling would be 3.2×); a 16×16 favicon is drawn 128×128, as an icon.

## What was built

- **One geometry in `PreviewPlaces`**: the picture's room, the picture, the caption and the click area, which `PreviewItem`, the drag's box and the rename field use, rather than each working them out again.
- **A shape is the aspect and an optional pixel size** (`PreviewPlaces.Shape`, 8 bytes more an item), set and compared together everywhere the controller sets an aspect.
- **A cropped picture asks for a preview large enough for its crop**, at most 2048 pixels: the Dolomiten at 192 about 3× soft instead of 15×.
- **Movies are a kind with facts** (`PreviewFacts.Kind.movie`): the first video track's upright size, read with references forbidden, so a reference movie makes no network connection; a read given up after 10 s is unanswered, never kept on disk. A late shape is drawn inside its place; rows no longer slide.

## Measurements still relied on

- **What a cropped picture's larger preview costs** (as the app makes one, ImageIO's thumbnail, median of 7, disk cache warm): the Dolomiten panorama 4.6 ms at 768 and 9.4 ms at 2048; a 20000×2000 JPEG 13.6 and 14.9 ms; a 30000×1500 JPEG 14.8 and 15.5 ms; the same as HEIC 58 to 123 ms at either size, the decode of the whole picture being the time.
  In memory 0.5 to 1.6 MB at 2048, **about an ordinary photo's preview** at 768 (768×512, 1.5 MB).
- A movie's header read: median 0.5 to 0.7 ms (p90 1.7 ms), against 18 ms for the Quick Look preview its shape came from, which also waited behind the pictures' previews; 202 movies of `10000-files` in 151 ms, so both views read them ahead.
- `scripts/stalls.sh` in Rows at 192 and Grid at 160, `10000-files` and `2500-files`, median of 3: no step worse by more than noise.

## Left

- An `.ico` or `.icns` is sized by its first image (the owner's choice above).
- A pane jumped past the rows waiting (deep into a folder never seen) still moves them as their shapes come, as before the change.
