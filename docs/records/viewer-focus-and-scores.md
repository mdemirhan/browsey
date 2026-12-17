# The Viewer's focus point, scores and subjects

Built 2026-12-05; condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan is in git history at commit 38f234de, as `docs/plans/viewer-focus-and-scores.md`.
Built on the branch `claude/imageio-features-file-trail-bac47d` (2026-12-05).
Four tools for culling in the Viewer, each working on the pictures on screen and nothing else: the camera's **focus point** shown (A) and zoomed to (⇧A); **Scores** (Q): sharpness, faces with their eyes closed, each face's quality and the picture's; and the face key going to **the subject** where a picture has no face.
It followed [photo-culling.md](photo-culling.md), which built the face key and Focus Peaking.
How they work today is in [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md) ("Faces, focus and scores").

## Decided (the owner, 2026-12-05)

- **The Viewer only, and only the pictures on screen**: the one shown, up to eleven shown together, or Compare's two. Nothing is worked out for a picture not on screen: not the filmstrip's, not the folder's, not ahead of a step. "Spending several seconds is not acceptable, let alone minutes."
- **Nothing in the filmstrip**: no badge for closed eyes or blur, as that means scoring pictures not shown, background work the app doesn't do.
- **No scores in the folder views**: no badges, no Sort By Sharpness, no filter on scores. Those need every picture of a folder read whole.
- **Each costs something only while it is on.**
- **The keys**: A for Focus Point, ⇧A for Zoom to Focus Point, Q for Scores (P was left, next to Focus Peaking's ⌃P).
- **Each pane's**, kept with tab views and folder views, as the other picture tools are.
- **Several shown**: one line of scores at each place's foot, not Scores off as the histogram is, since comparing a burst is what the scores are for.
- **The bar at first**: Focus Point's button ticked; Scores' and Zoom to Focus Point's in Show in Toolbar, unticked.
- **"Sharp here"** (a number for the part zoomed to) is left out ("Leave it out"): Scores' sharpness is measured where the camera focused already, and a figure at the file's own pixels needs a scale of its own, as the Laplacian's variance falls as a picture is enlarged.

## What it costs (measured on an M4 Max, 2026-12-05)

Eleven real files of each kind, most with faces (up to ten in a picture).
"Today" is what the Viewer spent already to show them; "new" is everything Q adds: faces and their landmarks, each face's quality, the picture's aesthetics score, the subject (attention saliency) and sharpness.

| Files | One picture: today | One picture: new | Sharpness at the file's pixels | Eleven shown: today | Eleven shown: new, all at once |
|---|---|---|---|---|---|
| 12 MP JPEG | 64 ms | 23 ms | 14 ms | 210 ms | 100 ms |
| 24 MP JPEG | 48 ms | 29 ms | 18 ms | 219 ms | 127 ms |
| 50 MP JPEG | 102 ms | 20 ms | 37 ms | 422 ms | 121 ms |
| 12 MP RAW (D700 DNG) | 79 ms | 20 ms | 43 ms | 136 ms | 91 ms |
| 24 MP RAW (A9 ARW) | 164 ms | 26 ms | 53 ms | 158 ms | 86 ms |
| 50 MP RAW (A1 ARW) | 468 ms | 26 ms | 87 ms | 168 ms | 93 ms |

- The new work hardly depends on the file: it runs on the picture drawn.
- Each part: landmarks 9 to 15 ms, face quality 2 to 4, aesthetics about 6, saliency about 6, sharpness 8 to 20. CPU time was 13 to 25 ms of each picture's, the rest on the Neural Engine.
- The first use in a run loads the models: about 250 ms once, 185 ms of it saliency's.
- One face-quality request took 465 ms once, on a 24 MP JPEG with many faces, and 2 to 5 ms every other time.
- A base M1 or M2 will be slower, not measured.

## Where the focus point is (checked 2026-12-05)

ImageIO gives no focus point for any file here: no `SubjectArea`, no `SubjectLocation`, no maker dictionary for Sony, and no AF fields in its Canon and Nikon ones.
So the app reads the cameras' maker notes itself from the header's bytes (a few KB, no pixels):

- **Sony** (A1, A9, A7 III): `FocusLocation`, tag 0x2027, a point, not a box. Newer bodies' maker notes start with their IFD, older ones with "SONY DSC" and 12 bytes.
- **Canon** EOS (5D Mark IV): `AFInfo2`, tag 0x0026: every AF area's size and place and which were in focus.
- **iPhones**: EXIF's `SubjectArea`, through ImageIO.
- **Exports** from Lightroom, Capture One and Photos usually keep no maker note, so they have no focus point.
- The point is in the sensor's orientation, turned with the EXIF orientation, a sidecar's turn and R/⇧R.

## What changed while building

- **Closed eyes come from Core Image's face detector** (`CIDetectorEyeBlink`), matched to Vision's faces by place, not from the shape of Vision's eye outlines: on the owner's portraits a smile's squint measured as a closed eye, and small faces' outlines were noise. About 14 ms a picture.
- **Sharpness is measured across the eyes of the largest face**, not its whole box: smooth skin has few edges, sharp or not, and scored sharp portraits as soft.
- **Scores work on a copy 1536 pixels long** (a RAW's embedded JPEG, else the picture drawn made smaller, or decoded at that size where it is drawn smaller among several), so a picture scores about the same alone and among eleven. On the owner's photos: sharp shots 60 to 98, the same blurred by one pixel at that size 15 to 65, by two and a half under 16.
- **The face key and Q each run Vision for their faces**, on different copies at different times: a picture both walked and scored has its faces found twice, about 10 ms.
- **The Info over Picture line for the focus mode was left out**: each maker writes its AF modes differently.
- **Compare's scores are a panel on each half**, with "Sharper" on its title line.
- **The subjects say so in the status bar** ("Subject 1 of 2 · no faces"), not in a HUD.

## Not done

- **Nikon and Fuji show no focus point** ("Focus point not read for this camera"): the D800 and D810 record a numbered AF point (AFInfo2 0100), whose place needs a table of each body's points that couldn't be checked, and no Fuji original was at hand.
  Canon's CR3, Sony's and Canon's HEIF, and Canon's compacts (whose AF areas are said to count height the other way, unchecked) say the same.
- **Set aside**: badges in the filmstrip, scores in Preview Grid and Rows, Sort By Sharpness, a filter on scores (they need pictures not on screen scored); a setting for the sharpness bounds or the eyes' share (tuned once, as Focus Peaking's threshold was).
- Proposed with these and not asked for: Copy Subject, Live Photos folded, a map in the Info panel. Live Text was built later ([live-text.md](live-text.md)).
