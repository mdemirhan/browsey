# Live Text in the Viewer: select and copy the text in a picture

Built 2026-12-06 (decided 2026-12-05); condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan, with its command tables, steps and the spike's notes in full, is in git history at commit 38f234de, as `docs/plans/live-text.md`.

Live Text finds the text in the picture the Viewer shows, on the Mac itself, so it can be selected and copied, and makes its dates, addresses, phone numbers and links something to click.
It is VisionKit's own overlay (`ImageAnalyzer`, `ImageAnalysisOverlayView`), the one Preview and Photos use.
The mock it was decided from is [Live Text Viewer Mock](https://claude.ai/artifact/18Wcd319cKQXbtXJqDR4gc); its corner buttons, Look Up and Copy Subject were dropped.
How it works today is in [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md) ("Live Text").

Since: Live Text became one of the pointer tools on 2026-12-06 ([pointer-tools.md](pointer-tools.md)), so a click off the text no longer zooms;
Copy Text in Picture was removed later (⌘A then ⌘C copies every line), and a banner of Browsey's own now says it is on and what it found.

## Decided (the owner, 2026-12-05)

- **What it does**: text selected by a drag and copied; every line found outlined while it is on; dates, addresses, phone numbers and links underlined, a click giving the system's actions for each.
- **No network, so no Look Up.** Browsey makes no network connections ("No network connections" in [privacy.md](../privacy.md)), and that promise isn't broken for this.
  Visual Look Up's results come from Apple's servers, so it is never asked for: the analysis is `.text` only.
  Copy Subject goes with it, as it needs the same analysis.
  The overlay's menus lose Look Up and Translate, since both may ask Apple's servers.
- **No floating controls over the picture.** Nothing else in Browsey floats over a picture as a bar of buttons, so the overlay's corner buttons aren't shown; Live Text is a button on the Viewer's bar and an item in its Picture menu.
- **One picture shown alone, in the Viewer view only**: never over several, in Compare, Preview Grid or Rows, the Info panel's picture, the Navigator or Quick Look.
- **It does work only while it is on**: nothing is analyzed while it is off; on, only the picture shown, nothing ahead of it, cancelled when the file is left.
- **It replaced a decision**: "copying an image or its text" had been among what the preview views left out ([behavior/views/previews.md](../behavior/views/previews.md), "Not built in the preview views", which lists it no longer); Live Text brought copying a picture's text back, in the Viewer.

## Decided while planning and building

- **Kept per pane, off at first**, so a Mac that never turns it on never analyzes a picture.
- **Its key is T**, a viewer key as H and E are: the Viewer's only while it has the keyboard. ⌘T (New Tab) is untouched.
- **No Copy item for the selected text alone** (the owner, 2026-12-05): ⌘C and the right-click menu over the selection copy it, Edit ▸ Copy acting on what is selected, its title still Copy.
- **No new items in the app's menu bar**: the Viewer keeps what it does in its own bar and menus.
- **Esc clears a selection first**; it doesn't turn Live Text off, as it doesn't turn off the Histogram.
- **Show Address is kept** (left for the owner to confirm): it shows macOS's own map card, a system service's, in a popover; no connection was seen from the app's process while it showed, though the card's map comes from Apple's servers through that service.
  It can't be told from Add To Contacts but by its English title, so taking it out would hold in English only.
- **Quick Look Link is taken out** with Look Up and Translate, as it loads the page in the app; all three are found by their actions, so in any language (`PictureTextMenu`).
- **A force click or a three-finger tap over the text (Look Up) is kept from the overlay** at the window (`PictureTextView.takesLookUp`); not tried without a Force Touch trackpad.
- **No Live Text for an animation**: its text would be its first frame's over every frame.
- **The command palette gives it no symbol**: no Viewer tool has one there.

## What the spike found, still relied on (2026-12-06, macOS 26.2)

- **Placing the overlay**: over the image view, its contents rect the picture's place as drawn (`PictureTextView.contentsRect`), told again at every zoom, move and layout.
  VisionKit can't turn its overlay, so the picture is analyzed with the orientation it shows at, and **a turn analyzes again** (about 0.2 s), each turn's kept while the picture stays drawn.
- **The overlay is kept about the picture's middle** (`PictureTextView.overlayFrame`): VisionKit draws a selection as though the picture were in the middle of its overlay, whatever its contents rect says, so with the picture zoomed off-centre a selection was drawn off the text.
  At 1600% in a corner of a 5167 × 6000 picture the overlay was 78,658 pt wide, with no layer given a backing store but VisionKit's small icons and the app's memory unchanged (552.4 MB before, 552.8 MB after); a move costs about 0.1 ms more.
- **Presses**: the overlay takes every press over it, so the view around it lets through only those over text or a detected item.
  VisionKit's `hasText(at:)` takes a point measured from the overlay's top left, as UIKit measures, though the overlay runs up from its foot.
- **Timings** (Apple M4 Max, a 6000 × 4000 JPEG of text): about 200 ms at 2,048, 3,456 (the screen), 4,096 pixels and full size alike, the same small print read at each: VisionKit makes the picture smaller itself.
  A 50 MP RAW's own pixels (8,640) are refused ("Max supported dimension is 8192").
  So the picture drawn, at the screen's size, is what is analyzed, and nothing is decoded for it.
- **No network**: `lsof -i` and `nettop` on the app showed no connection while analyzing, selecting, copying, and using the menus and clicks over a date, an address, a link and a number.
- **The floating controls**: `setSupplementaryInterfaceHidden(true)` before the overlay has made its bar of quick actions is lost; hidden as the overlay says its button became visible (its delegate call), the bar never draws.
- **The overlay is made the first time text shows**, so panels whose picture never shows any hold none of VisionKit's views.
- **Text found is kept while the picture stays drawn**: a read again of the same file (its sidecar changed) keeps it, its selection too, as faces and scores are kept (`takeBackFindings`); a picture drawn anew is analyzed anew.

## Not done

- **QR codes and barcodes**: VisionKit on macOS returns none, with `.machineReadableCode` alone or with `.text`, for a QR code that Vision's `VNDetectBarcodesRequest` reads.
  Building them from Vision's barcode reader would be a second overlay of Browsey's own, with its own clicks and menus: left for the owner to decide.
  It is in [state/known-issues.md](../state/known-issues.md) ("The Viewer").
