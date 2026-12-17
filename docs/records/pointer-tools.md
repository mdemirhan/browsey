# Pointer tools in the Viewer: Zoom, Select Area and Live Text, with a double-click to zoom

Built 2026-12-06 (planned the same day with the owner); condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan, with its command tables, steps and every review round, is in git history at commit 38f234de, as `docs/plans/pointer-tools.md`.

A double-click on a picture zooms it, in place of a single click, so a click that misses its mark changes nothing.
A single press belongs to the **pointer tool** that is on: none, **Zoom**, **Select Area** or **Live Text**, one at a time (`PointerTool`).
Select Area draws a rectangle on the picture, copied with ⌘C at the picture's own pixels; Zoom makes a single click zoom, for whoever wants it; Live Text moved from the picture tools to the pointer tools.
How it all works today is in [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md) ("The pointer tools").

## Why

- **A single click zoomed by accident.** A click to give the picture the keyboard, to pick the lead among several, or one that missed the text in Live Text zoomed the picture.
- **A rectangle to copy needs the press.** A drag already moves a zoomed picture, a press held zooms while held, and a press on text selects it; a rectangle can only be drawn by a press that means nothing else, which is a tool.
- **The copy is at the file's pixels.** macOS's screenshot copies what is on screen; the Viewer can copy a 3,000 × 2,000 part of a 45 MP picture shown fitted at 15%, which no screenshot can.

## Decided (the owner, 2026-12-06)

- **A double-click zooms, in every tool**, as Z does, at the point double-clicked; over a word with Live Text on it selects the word.
  This replaced "Z and a click zoom to the zoom last chosen in the pane" (the owner, 2026-12-04) for the click; Z is unchanged.
- **A ⇧-double-click goes to 100% or fit**, as ⌃Z does.
  ⌥ was proposed first, but it already means "the other way for Sync Pictures" for a click, a drag, a scroll, a pinch and a hold on a picture, and would have taken that from the double-click in Compare and over several; ⇧ means nothing on a picture.
- **One tool at a time**: turning one on turns the others off; turning the one that is on off leaves none.
  No key or item for "no tool".
- **Select Area's size in pixels shows beside the rectangle**, at the corner being dragged, not in the bottom bar, where it would be missed.
- **Pictures only**, for now.
- **The pointer tool is kept per pane**, as the picture tools are, and the app's when chosen.
- **A Pointer Tool line of its own in Folder View Options and Tab View Options**, under Picture Tools; the owner chose the line, one line taller for every view, over sharing Picture Tools' line.
- **Zoom to Area** (the owner, after trying it): a double-click inside the area, or Z with an area drawn, makes the area fill the pane; again, the picture fits.
  It is a zoom chosen by hand, as ⌘+ and a pinch are.
- **The open hand over a picture whenever no tool claims it** (the owner, after trying it), fitted or zoomed, as Capture One shows it; the magnifier stays the Zoom tool's.
  Over the picture's own bounds only, and none with Live Text on, whose I-beam VisionKit sets itself and a hand under it contended with.

## Decided while planning and building

- **A click and a double-click add up, so nothing waits**: the first click does what a click does, the second zooms; no click is held back to see whether a second comes.
- **Among several and in Compare, a click picks the lead without zooming.**
- **Zoom applies wherever pictures show; Select Area and Live Text to one picture shown alone and still**: with several, in Compare or over an animation they are dimmed and their keys beep, as an area of one frame of an animation means little.
- **Select Area's key is M**, the marquee's key in most picture editors; the Zoom tool has no key at first, being chosen once and left, as the Navigator has none.
- **No Copy Area command of its own**: ⌘C (Edit ▸ Copy) copies the area, as it copies Live Text's selection; Copy Selected Area and Zoom to Area lead the right-click menu inside the area, rather than a menu of one item, as the text's own items lead the menu over text.
- **The pointer tool is kept inside the picture tools' record** (`PictureToolsShown`), which every place that keeps the picture tools already carries, and the Pointer Tool line is one of the Viewer's lines under the one Viewer checkbox in Tab View Options: a checkbox of its own would have been the only one of its kind.
  Settings saved with `liveText` on read back as Pointer Tool: Live Text, so no one's Viewer changed.
- **The copy is the file's own pixels, whichever version shows.** A picture ImageIO reads is decoded as stored, cut there (`PictureAreaGeometry.storedRect`, checked for all eight orientations) and turned upright; a RAW is rendered from its data, as the Viewer renders it.
  The plan had the embedded JPEG's pixels where J shows it: that is the camera's preview, often smaller than the sensor, so the size beside the area would have had to be read from the JPEG first, and the copy wouldn't have been the picture's own pixels.
- **PNG only, not PNG and TIFF.** Every app that pastes a picture reads PNG; a TIFF of a whole 50 MP area is about 200 MB more on the clipboard for nothing.
- **Copies are made one at a time and never replace a newer one**: the same area asked again while it is made is that copy; something copied meanwhile is let go.
- **Overlay scroll bars are left to the area**: they report full opacity while faded, so excluding them kept a strip along two edges of every zoomed picture from drawing an area.
- **No work in the background**: nothing is read until ⌘C, so no line in [state/battery.md](../state/battery.md).

## Measured (debug build, Apple M4 Max, 2026-12-06)

| File | Area | Made | PNG | Size |
|---|---|---|---|---|
| 50 MP Sony ARW | 576 × 864 | 0.14 s | 0.01 s | under 1 MB |
| 50 MP Sony ARW | 2,880 × 4,320 | 0.16 s | 0.33 s | 16 MB |
| 50 MP Sony ARW | whole, 5,760 × 8,640 | 0.51 s | 1.36 s | 65 MB |
| 50 MP JPEG | 576 × 864 | 0.04 s | 0.01 s | under 1 MB |
| 50 MP JPEG | 2,880 × 4,320 | 0.09 s | 0.24 s | 11 MB |
| 50 MP JPEG | whole | 0.33 s | 1.02 s | 48 MB |

All of it off the main thread.
A drag changes the paths of four shape layers and the label's frame, and the bars hear only of an area coming or going.

ImageIO's PNG has one setting, its row filter, and no compression level.
On a whole 50 MP picture (median of three, debug build) its default took 1.38 s and 65 MB for the RAW, 1.01 s and 48 MB for the JPEG; no filter was slower and larger (1.58 s, 89 MB; 1.16 s, 65 MB); Sub and Up were within 0.1 s either way.
The memory the PNG adds is about its own size, beside the picture decoded (about 200 MB at 50 MP).
The default stays.

## Weighed and left

- **A limit on what counts as a zoom chosen**: a tiny area's 1600% becomes the zoom Z goes to until another is chosen; the bar shows the zoom, and any zoom chosen after replaces it.
- **Zooming to an area as it is drawn**, as a setting: it would take the overview away just as the area is checked.
- **The menu title changing while an area is drawn** ("Zoom to Fit or Last Zoom" stays): a title changing with the area would give one command two names across the menus, the palette and Settings.
- **The PNG's encoding settings**: measured above, nothing worth taking.
- **A saved Live Text pointer tool shows as None in the pop-up on a Mac whose VisionKit reads no text**: it can't run there, and the value is kept unless the pop-up is changed.
- **"Copying…" goes and comes back between two copies one after the other**: looks only.

## Not done

- **PDFs**: an area of a page copied as PDF (still vector) and as a PNG at about 300 dpi; the PDF view's own selection would have to give way to the tool.
- **A movie's frame**: Copy Frame at the movie's own size, and an area of a paused frame.
  These two are in [state/known-issues.md](../state/known-issues.md) ("The Viewer").
- **Not planned**: presentations, Word, Excel, Keynote and Pages, whose pictures are Quick Look's at a fixed size (an area would be a screenshot under another name), and text, which has no size of its own and selects as text.
- **More for an area, none asked for**: Save Area as…, Crop to Area, ⇧ to keep a square, the arrow keys to nudge it, a ratio.
- **VoiceOver for the area**: the tool and ⌘C are reachable; the area itself is not adjustable without a pointer.
