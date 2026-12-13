# Preview Rows: the shapes it was rough with

> **Not a decision.** This file records how the change was designed, reviewed and checked; it binds nothing. The owner's decisions are only in [docs/decisions.md](../decisions.md).

Three changes to how the Previews views lay out and draw pictures whose shape or size Rows handled badly: panoramas and strips past the shapes it lays out, pictures far smaller than their place, and movies whose shape came after their row was shown.
Normal photos are laid out and drawn as before.

## What the owner settled

From the conversation that started this change (2026-12-13), after screenshots of 10000-files and 2500-files in Preview Rows:

- #1, panoramas and strips: "pictures past the shape limits fill their place cropped (tall limit 1:3, wide 8:1)".
- #2, small pictures: first "small bitmap pictures never shown larger than one point per pixel, laid out icon-wide at least, drawn on the foot, clicks over at least the icon's square (only for pictures not enlarged), caption below even with captions on top", the ring on the picture as drawn; then, after the design reviews: "i am not against enlarging tiny images to fill a minimum sized icon".
- Where #1 and #2 meet (both reviews found they contradicted each other): "Yes, that rule", to "crop to fill when that enlarges at most 2×, otherwise drawn whole and at least icon-sized".
- #3, movies: "settled on #3": "movie shapes read from their headers with AVFoundation as pictures' are, waited for and cached on disk, and a late narrower shape drawn inside its place rather than sliding the row".
  Measured before it was settled: a movie's header read takes a median 0.5 to 0.7 ms (p90 1.7 ms) on this Mac, against 18 ms for the Quick Look preview its shape comes from today, which also waits its turn behind the pictures' previews.

## The rule for a picture's size

A picture whose pixel size is known (a bitmap: its header read) is drawn **at most twice its pixels, in points, or at the size of an icon if that is larger**: the icon's size is a square of two thirds of the row's height in Rows (128 points at 192), two thirds of the square's side in Grid, no wider than the place.
Within that limit, in Rows it **fills its place, cropped to its middle** where its shape is past the place's (as every picture of a usual shape fills its own); where filling would take it past the limit, it is **drawn whole** inside the place, as large as the limit lets it, **standing on the place's foot**, in the middle across.
In Grid a picture is drawn whole inside its square, as now, within the same limit.
A picture drawn so, smaller than its place would draw it (a "limited" picture), takes a click over the icon's square on the place's foot as well as on itself, and keeps its caption below it, inside its place, with captions On Top too, as an icon or a document's page does.
A picture with no pixel size (an SVG, a PDF, a movie, one not read yet) is drawn as now.

The rule is continuous: a picture a pixel smaller than the limit allows is drawn a pixel's worth smaller, not at another size.

Examples at Rows' default size, 192, on a pane wide enough:

| Picture | Drawn | Why |
|---|---|---|
| Dolomiten 12000×400 (30:1) | fills an 8:1 place 1536×192, its middle | filling enlarges it 0.48× |
| the same at size 512 | fills its 4096×512 place | 1.28× |
| 3700×100 (37:1) | fills its 1536×192 place | 1.92× |
| the same at size 512 | whole, 4096×111 (1.1×), on the foot of a place as wide | filling would be 5.1× |
| 468×60 banner | whole, 936×120 (2×), on the foot of a place 936 wide | filling its 7.8:1 place would be 3.2× |
| 88×31 button | whole, 176×62 (2×), on the foot of a place 176 wide | 6.2× to fill |
| 16×16 favicon | 128×128, as an icon | the icon's size is more than 2× |
| 1×500 strip | whole, 2×192 points, in a place 128 wide (the icon's) | 64× to fill a 1:3 place |
| 600×400 photo | fills its place, as now | 0.48× |

## Scenarios

1. The Dolomiten panorama (12000×400) in Preview Rows fills a place 8 times as wide as high, showing its middle, sharper than its preview today (`Previews' pixels` below); no thin strip, no empty band above it. A click anywhere on the place selects it, and the ring is on the place's edge. At every size the slider allows.
2. A 1×500 strip in Rows is drawn whole, 2 points wide, on the foot of a place as wide as an icon, its name below; a click on the icon's square selects it.
3. In Preview Grid a panorama is still drawn whole in its square, standing on its foot; it takes clicks on a band at the square's foot as tall as an 8:1 picture (as since e05ae40e, its range kept at 1:5 to 8:1), and the room above that band stays empty space.
4. An 88×31 GIF in Rows is drawn 176 by 62 points, on the foot of its place, in the middle across; a click on the icon's square (128 by 128 on the place's foot, above the caption) or on the picture selects it, and nothing else in the place does; the ring is on the picture; the name is below it, with captions On Top too.
5. A 468×60 banner in Rows is drawn 936 by 120, beside other pictures in its row, rather than enlarged across a row of its own.
6. A 16×16 favicon is drawn 128 by 128, as the document icon beside it, and as easy to click.
7. A 600×400 photo in Rows at size 192 is drawn as before, filling its place.
8. In Grid, a 64×64 PNG is drawn 128 by 128 (2×) on its 160 square's foot; a 2000×1500 photo is drawn as before.
9. An SVG or a PDF, which scales, is drawn as before at any size; so is a movie.
10. A selected, tagged favicon or button shows the ring around the picture and the tag dots on it, neither covering the picture where it is too small to hold them.
11. A folder of phone videos opened in Rows for the first time shows its rows with each movie at its own shape (portrait clips upright and narrow) once their headers are read; no row moves afterwards. Opened again, after a relaunch too, they are laid out at once from the facts kept on disk.
12. A movie whose header can't be read (MKV, WebM, AVI, a damaged file) is laid out 16:9 and learns its shape from its preview, as every movie did before.
13. In rows already shown, a picture or movie whose shape comes late is drawn whole inside its place, narrower or wider; the row keeps its edge at the pane's right and nothing slides. The next layout of the pane (another width, size, order, or the folder read again) gives it its own shape. A pane gone past the rows waiting (a jump deep into a folder never seen) still moves them as their shapes come, as now and as `views.md` says.
14. A movie in iCloud only isn't read (nothing downloaded), as a picture in iCloud only isn't; nor is a movie that is a folder or a pipe.
15. A movie on a share that stops answering is given up after 10 seconds, its row shows without its shape, and it is read again by the next reading of the folder: never kept as having none.
16. A reference movie (a `.mov` pointing at other files or at the web) is read without following its references: the app makes no network connection for it.
17. Make Bigger and Make Smaller in a folder of small pictures step by the places they now have.

What stays as it is: the rows of ordinary photos; a row shown never moves (but for 13's jump); Grid's square places and the empty space above a wide picture there; the click areas of pictures of usual size; the facts kept on disk (no new format: an `.ico` or `.icns` is sized by its first image, as now, and drawn at least icon-sized).

## Design

### One geometry, in `PreviewPlaces`

Both reviews found the item working the caption and the icon out again from what the places gave it, which hid small pictures under their captions and gave a smaller click square than promised. So `PreviewPlaces` gives, for each item, what is drawn where, and `PreviewItem`, the drag's box and the rename field use it:

- **The picture's room**: the place but for the caption under it; for a limited picture with captions On Top, the place but for the caption below inside it (its height and the gap), as the item does today for a document's page.
- **The picture**: as the rule above says, in that room; `fills` when it fills the room (in Rows).
- **The icon's square**, for a limited picture: side `min(roomWidth, rowHeight × 2/3, roomHeight)`, on the room's foot, in the middle across.
- **The caption**: under the room (captions Below), over the picture's foot (On Top, a picture that fills or isn't limited), or below inside the place (On Top, a limited picture).
- `reach(ofItem:)` gives the picture and, for a limited one, the icon's square, as two rectangles, never their bounding box (Gemini: a banner's empty wings would take clicks); Grid's band past its range as now (its own `gridReach` range, 1:5 to 8:1, so the tall limit's move doesn't widen Grid's clicks).
- `hits(box:)` takes an item where the box meets the picture, the square, or the caption below (Below, or below inside), each apart.
- The item keeps what only it knows: whether a picture is opaque (the caption On Top goes below inside for one that isn't, as now), the caption's text bounds, and the click slack of 4 points.

### #1: crop past the limits

- `aspectRange` becomes `1/3 ... 8`; Grid's reach band keeps `0.2 ... 8`.
- In Rows a picture past the range fills its clamped place within the limit (`resizeAspectFill`, its middle), or is drawn whole as the rule says; one with no pixel size fills.
- **Previews' pixels**: Rows asks every preview at one square size, twice the row's height (768 pixels at 192 on a Retina screen), which a picture up to 2:1 fills. A picture filling a place of another shape (cropped) asks for its own: enough for its crop to cover the place's height (or width), at most the screen's longer side in pixels. The Dolomiten panorama at 192 asks for 3,456 pixels on a 16-inch MacBook Pro instead of 768: its crop about 3× soft instead of 15×. Only cropped pictures ask so. (ChatGPT's 10, Gemini's 4.)

### #2: small pictures

- **Their pixel size**: `PreviewFacts.width`/`height`, pixels upright already, taken for pictures (`kind == .picture`) read as raster by ImageIO; not for PDFs, movies or vector pictures (Gemini's 7).
- **Kept with the shape**: the places take each item's shape and pixel size together (`PreviewPlaces.Shape`, the aspect and an optional pixel size), in one array as the aspects are now (ChatGPT's 4 and 5): every picture's, so the limit holds at every row height, a grown row's too (8 bytes an item).
  Everywhere the controller sets, clears, shifts or compares an aspect (`takeEntries`, `factsRead`, `pictureShapeKnown`, `apply(_ change:)`, `reloadSameOrderRows`, `reshape`, `settleLate`), it does so with the shape: a pixel size that comes with the same aspect is a change.
- **Laid out**: a picture that, at the size chosen, would be limited is laid out at the shape of its limited picture's width, or the icon's, whichever is wider, over the size chosen (`max(drawnWidth, size × 2/3) / size`), held to the range. Its place is about as wide as what is drawn; the row fills the pane with the others as now, and the drawing goes by the final room.
- **Make Bigger and Make Smaller** (`rowsSizes`, `rowsSize`) lay out by the same shapes at each size they try (ChatGPT's 11).
- **The ring** on what is drawn; for a picture under 24 points on a side, around it (outside the picture, inside its place) rather than over it; **tags, badges and stars** on what is drawn, or on the icon's square where what is drawn is under 24 points on a side (ChatGPT's 13, Gemini's 9).

### #3: movies

- **`PreviewFacts.Kind.movie`** for the movies' category (`FileCategory.movies`). `PreviewFacts.find` reads, for a regular file only (Gemini's 5), its first video track's `naturalSize` and `preferredTransform` with AVFoundation, upright, as `abs` of the size turned and only where finite and above 0; with `AVURLAssetReferenceRestrictionsKey: forbidAll`, so a reference movie follows no reference (Gemini's 5, against "no network connections of its own" in `decisions.md`).
- **The bridge**: `MovieDates`' way of awaiting AVFoundation on a reader's thread, made one helper both use: the task on a dispatch queue at the reader's priority (not always user-initiated, ChatGPT's 9, Gemini's 5), a patience of 10 seconds, and a cancel that the reading's list being replaced trips (`queue.generation`), which cancels the asset's loading.
- **Unanswered**: a read given up or cancelled is `Found.unanswered`: no shape for now, its row no longer waits, read again by the next reading of the folder, and never kept on disk, as a file in iCloud only (ChatGPT's 8, Gemini's 5). A movie with no video track, or one AVFoundation can't open, is `.none`, kept, as a picture that can't be read.
- **No sidecars for movies**: a movie's stamp and what is read of it have no sidecars (`factsStamp`, `factsWanted`), so a `.srt` beside it neither has it read again nor, as a link, keeps its facts off the disk (Gemini's 7). `isMovie` and `movieExtensions` go: a movie is `kind == .movie`.
- **Waited for and kept**: being a kind with facts, a movie joins the files read ahead in both views (the reads are 0.5 ms; Grid switching to Rows then has them), its row waits for it, late after half a second as a picture, and its facts are kept in memory and on disk with the pictures'. Its shape is a header's, so its preview's doesn't replace it (`headerShaped`). No new format: movies were never kept in format 5.
- **A late shape, narrower or wider, is drawn whole inside its place**: `settleLate` keeps it in `lateShapes` in both cases, with its pixel size apart from the laid-out one; `LateShape.moved`, `lateMoveDuration` and `lateLayouts` go.

### Docs

`docs/behavior/views.md` (Rows' shapes, the size rule, late pictures, captions, clicks, the movies' shapes read ahead), `docs/records/previews-pipeline.md` (movies' reads, the preview sizes asked for), `docs/features.md` and the guide's Previews page where they say how panoramas, small pictures or movies are laid out.

## Speed and memory

- Reads: one header read per movie, new, in both views; nothing more for pictures. Measured: reads of 10000-files' movies.
- The main thread: `scripts/stalls.sh` opening, scrolling, flicking and filtering 10000-files and 2500-files in Rows at 192 and Grid at 160, before (done, `stalls-before.json`) and after.
- Memory: a pixel size per item, 8 bytes; cropped pictures' larger previews (the Dolomiten's about 1.5 MB at 3,456×115 against 80 KB), few in a folder.
- `scripts/frame-times.sh` doesn't scroll the Previews view; `stalls.sh`'s scroll and flick are its measure here.

## The owner's to say (the checkpoint)

Answered 2026-12-13: "all 5 as you recommended" (the four below, and the size cropped pictures ask for, at most 2048 pixels, the disk cache's largest). Asked what 2048 costs, measured as the app makes a preview (ImageIO's thumbnail from the image, median of 7, disk cache warm): the Dolomiten panorama 4.6 ms at 768 and 9.4 ms at 2048; a 20000×2000 JPEG 13.6 and 14.9 ms; a 30000×1500 JPEG 14.8 and 15.5 ms; the same as HEIC 58 to 123 ms at either size, the decode of the whole picture being the time. In memory 0.5 to 1.6 MB at 2048, about an ordinary photo's preview at 768 (768×512, 1.5 MB).

1. **A picture whose size is known only as its first image** (an `.ico` or `.icns` with 16, 32 and 256 pixel images, some of them first): sized by that first image, so drawn at least icon-sized; reading every image's size would need a new format of the facts kept on disk, which reads every folder's facts again once after the update (about 3 seconds of background reading for 10,000 photos, more for RAWs or a share). Recommended: leave it, as the icon size makes them look right.
2. **GUI suites**: no `*GUITests` suite drives the Previews view; none to run. Recommended: none.
3. **In Grid the same rule** (at most 2× or an icon's size): the owner's rule was stated for Rows. Recommended: Grid too, as its pictures came out as blown up.
4. **A picture drawn whole may be enlarged up to 2× too**, not only to the icon's size: the owner's words were "otherwise drawn whole and at least icon-sized". With 2×, the rule is continuous: an 80×80 picture in a 160 square is drawn 160 and a 79×79 one 158, where without it the 79×79 one would drop to the icon's 107; the 88×31 button is drawn 176×62 rather than 128×45, the banner 936×120 rather than 468×60. Recommended: up to 2×, one constant (`PreviewPlaces.enlargesAtMost`) if the owner wants 1×.

## Tests

- `PreviewGridTests`: the rule's table above at 64, 192 and 512, a grown and a shrunk row, a narrow pane, the range's edges; one geometry (picture, square, caption) with captions Below, On Top and off; `reach` as two rectangles, `hits` on each and not on a banner's wings; a late narrower and a late small picture drawn inside with the row's other places unmoved; `reshape` with a pixel size changing at the same aspect, against a new layout; the steps with small pictures.
- `PreviewFacts`: a movie's upright shape (portrait, rotated 90/180/270), an MKV's `.none`, a movie that is a folder, an unanswered read, a reference movie not followed.
- `PreviewsPicturesTests`/`PreviewsSettledRowsTests`/`PreviewRequestsTests`: a panorama filling its place with its middle shown (a picture with a distinct middle), a small GIF's caption below with captions On Top, a click and a drag's box on its square and not on its place's empty corners, the rename field on its caption; a movie's row laid out by its header shape, kept on disk and taken at once from it after a relaunch of the store, with no move; a timed-out movie read again; files put in above a small picture; the tests that expected the row to slide (`lateLayouts`, the movies' learned shapes) changed to what is now so.

## Reviews

### Design, by gpt-6.3-astra at high effort and gemini-4-neon-high (2026-12-13)

Both found the same three blockers, all fixed in this design:
- A limited picture hidden under its caption, as the item took the caption from the picture's own room: one geometry, in `PreviewPlaces`, the caption taken from the place first.
- The icon's square two thirds of the place's narrower side (85 points), not of the row's height (128): its side is now `min(roomWidth, rowHeight × 2/3, roomHeight)`, one rule for the item and the places.
- #1 and #2 contradicting each other for small panoramas and strips: settled by the owner's rule above.

Should-fix findings, each taken in the design above where it is named: pixel sizes for every picture, as part of the shape (ChatGPT 4, 5; Gemini 6, 8); clicks and drag boxes from one geometry, two rectangles, Grid's band kept (ChatGPT 6; Gemini 3); unanswered reads not kept (ChatGPT 8; Gemini 5); cancel, priority, regular files, references, upright sizes (ChatGPT 9; Gemini 5); larger previews for cropped pictures (ChatGPT 10; Gemini 4); the steps (ChatGPT 11); no sidecars for movies and no pixel sizes for movies or PDFs (Gemini 7); the ring and marks on tiny pictures (ChatGPT 13; Gemini 9); tests (ChatGPT's table; Gemini 11).

Left, with why:
- ChatGPT 7, a jump past the rows waiting still moves them: older than this change and as `views.md` says; scenario 13 says so.
- ChatGPT 9, read movies in Rows only: both views read them, as the reads are 0.5 ms each (202 movies of 10000-files in 151 ms) and Grid switching to Rows then has them; measured after.
- ChatGPT 12, Gemini 10, a new format of the facts on disk: not needed now (the checkpoint's question 1).

### Code, first round, by gpt-6.3-astra at high effort and gemini-4-neon-high (2026-12-13)

Blockers, both fixed:
- Grid's click band for a thin panorama worked out inside the drawn sliver (both). Replaced, with the owner's answers, by one rule: a thin picture takes a click on itself thickened to a third of its row's height or square's side, never under 32 points ("an icons square looks weird if it is a rectange. why not make at least a height of x if it is a panoramic one, and if it is a vertical one a width of at least x?"; "Yes, 32 floor"), worked out by `PreviewPlaces.thickened` for the places and the item alike, within the whole room. The band and the icon's square as click areas go.
- Make Bigger stopping early in an ordered folder or one of small buttons (ChatGPT; Gemini as should-fix): with pixel sizes, the steps count the pictures a full row holds at every size, laid out from runs of neighbouring files (`sizedRowsSize`, `sampled`).
- A picture near half the row's height cropped with its caption below (Gemini): drawn whole once its caption is below it.

Should fix, all fixed: stale pixel sizes after a file changed (both); the crop setting and the preview's size kept as a pane resizes or Grid switches to Rows (ChatGPT 4, Gemini 8); no room for a picture under its caption in the narrowest pane (ChatGPT 5: no caption then); a limited banner cropped by a shrunk row (ChatGPT 6: a picture fills only a place of its own shape); a movie on a share whose lookup fails read again, and no link check for what isn't kept (ChatGPT 7); the preview size worked out before it is held to 2048, so no overflow (ChatGPT 8); extensions looked up once a pane, layout's lookups only where needed (both); the ring outside a tiny picture kept inside its room (both); docs (ChatGPT 11); a read given no patience not begun (Gemini 9); dates taken follow no reference movie either (Gemini 10, older than the change, one line). Tests added for the drawing, the click areas, the steps and an unanswered movie; the reference restriction, the stale pixel sizes, the ring and the crop asked for again on a resize were checked by reading (ChatGPT's second round said so, where this line first claimed tests for all).

### Code, second round, of the fixes (`43d0135f`), by gpt-6.3-astra at high effort

Five blockers, each from a fix of the first round, all fixed (there is no third round; checked by the tests named):
- Make Bigger going to a size that holds the same pictures a row: a step now goes to another count (test from 192, both ways); Make Smaller ends at the smallest size, as the slider does.
- A caption that the low-room rule takes away or brings back left as it was on a resize: the item sets it again with its look (read).
- A drag's box missing a small picture shown as its icon (its preview failed): an item on screen is touched where it takes a click as drawn now, slack included, as clicks are; the places decide only for items off screen (the drag test's box now ends beyond the slack).
- The ring over a 2-point strip, moved onto it by keeping it inside the room: it is just outside the picture again, reaching at most 5 points into the 6-point gap around the place (read).
- A row shown moving as a provisional pixel size is lost: through the same settled-row decision as a size that comes (read).
Should fix, fixed: a movie whose lookup fails for any reason, a missing one too, is unanswered (test). Can wait, done: the picture check reuses the extensions looked up once.

### Code, second round, by gemini-4-neon-high (2026-12-13)

Two blockers, from first-round fixes, both fixed:
- The steps at the top of each count's sizes, so a last row, which keeps the size, came out taller than the rows above it, and a step from a size in the middle of a count's sizes could hold the same count (the latter fixed already from ChatGPT's round): each count's step is now the size at which its full rows come out nearest the size itself, where the pictures fill the pane at about that height, as the steps for ordinary shapes are (test from 64, counting each step).
- A request size kept on an item reused or no longer asking, which could start a preview no one wants: cleared on reuse, on stopping and at each request, and no request again from an item that stopped asking (read).

### After the before and after pictures (2026-12-13)

The owner, on the empty room above a row of small pictures only: "make them shorter, but there should be a min height limit, agree?", agreed at half the size chosen. A row whose every picture is drawn smaller than its place comes down to its tallest picture, never under half the size (`shortened`, `leastRowShare`), keeping room for captions below them where captions are over the pictures; the icon's size and the click area's thickness go by the size chosen. Then: "once done, do you reviews, tests, hand checks and land in main".

### Code, the last two changes, by gpt-6.3-astra at high effort (2026-12-13)

Two blockers, both captions lost where 3.2.1 showed them, fixed with tests: a shortened row too low for its caption below (it is never under twice the caption's room now); and in Grid at 64 with details, an ordinary 16:10 photo whose caption the thin rule sent below where there was no room (a caption goes below only where it fits there, and over a picture as tall as the caption and its inset under it). Fixed too: a picture in a shortened row enlarged less than in the row of the size chosen (the enlargement goes by the room's width, the fitting by its height; test); a thin panorama's stars on it (above it and its ring); the rename field left where a late thin shape's caption was. The owner's choice it named, a banner cropped once captions came on in a shortened row, taken as it recommended: a shortened row's pictures are drawn whole, never filling (test).

### Code, the last two changes, by gemini-4-neon-high (2026-12-13)

No blockers. Three of its four should-fix findings were fixed already from the review above (the icon's allowance bounded by a shorter row's height, captions dropped in low shortened rows, a shortened row cropping a panorama). The fourth fixed: the steps measured a shortened row at its shorter height, so they went to the bottom of each count's sizes; a row keeps the height it was laid out at (`laidHeight`), which the steps measure (read; the steps' tests pass).

### QA agent (general-purpose, Claude Opus 5.5), on the build before the review fixes (2026-12-13)

Stopped at the owner's word after half an hour. Fixed: a thin picture drawn whole in Grid (the Dolomiten panorama 160 by 5, a 2-point strip) had its ring over it or none, its tag dots over its caption, and with captions On Top no name; it is now taken as one drawn smaller than its place (`leastMarkedSide`), its ring around it, its marks on the icon's square and its caption below it (test). Already fixed by the reviews' rounds: the steps in folders of small pictures. Shown to the owner in the before and after pictures: the empty room above a row of small pictures only, which follows from drawing them whole on the row's foot. Not reproduced on retry, put down to the runs: a selection that collapsed once after a caption change. Inconclusive by its own account: clicks around the 88x31 button, covered by the tests. Right by its runs: panoramas filling at every size, the strip, the button, the banner, favicons, photos, Grid's small pictures, unreadable movies at 16:9, portrait and rotated movies at their shapes after a relaunch, 200 movies with no shown row moving, folders named like movies, a folder changed while shown, dark mode.

## Checked before landing (2026-12-13)

- Full `scripts/ci.sh` on the branch rebased on `main` (cd9d609b): the app and tests built with no warnings, 8,321 tests passed and none failed, the lints passed.
- The main thread, `scripts/stalls.sh` in Rows at 192 and Grid at 160 on 10000-files and 2500-files, median of 3, against the run before the change: no step worse by more than noise (opening, scrolling, flicking, Back, Forward, filtering within a few milliseconds either way; the first entry's biggest block down by up to half).
- Hand checks in the built app, and 29 before and after pictures of photo, mixed and large folders at several sizes and scroll positions, sidecars folded, shown to the owner.
