# The Previews view and the viewer for pictures

Built 2026-11-29 and 2026-11-30; condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan is in git history at commit 38f234de, as `docs/plans/previews-and-viewer.md`.
The Previews view became a browser that scrolls like any other view, and the viewer got what judging a picture needs: RAWs shown at once from their embedded preview and then rendered, zoom, a histogram, exposure warnings, info over the picture and Compare; the Info panel shows a picture's EXIF after its dates.
It went with [quick-filters.md](quick-filters.md): culling is tag keys and the filter bar; [photo-culling.md](photo-culling.md) took up what it left (Survey, XMP sidecars).
How it all works today is in [behavior/views/previews.md](../behavior/views/previews.md) and [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md).

## Decided (the owner, 2026-11-29)

- **One at a time and 9, 4, 2 at a time go**, with View ▸ Show Previews' items and the scroll that settled on a whole row: the viewer is now where one picture is looked at, so the view scrolls, selects and keeps its place as the others do.
- **Any size from 64 to 512 pt**, in steps of 8; the old count was read once as a size (9 as 160, 4 as 256, 2 and 1 as 512).
- **Two layouts, Grid and Rows**, Rows at first: Rows lay every picture at the row's height and its own shape, as Photos and Lightroom do, so upright and wide pictures waste no room.
- **Captions**: None, Name or Details, under the picture or over its foot; Name under at first.
- **The layout, captions and size are the pane's**, kept with its tab, tab views, folder views and at quit ("persist them like any other view options").
- **Groups are off until chosen**, as in every view; Date Taken became a group by day, a sort and a List column, in every view.
- **Background Behind Pictures: Window, Neutral Grey, Black**, one setting for the Previews views and the viewer; the grey is 18% in light and dark alike, so a picture is judged against the same grey.
- **Plain letters are the viewer's tools while it has the keyboard**, as it never filters, except in Edit and the find bar; each is a row of the shortcut table, so Settings → Shortcuts changes it. R and ⇧R rotate for viewing, as ⌘R is Refresh and Preview's keys can't be used.
- **The bar shows the tools' symbols only while a picture shows**; text, PDFs and documents keep a quiet bar.
- **A RAW shows its embedded JPEG at once, then the RAW rendered in place**, with a setting for Embedded, then RAW (the default), Embedded only or RAW only; the files on either side are made ahead; zoom renders the RAW at 100% for the part shown.
- **The item's own section in Info (Image, Movie, Sound, Document…) comes after Dates**, for every kind; All Metadata… lists every field ImageIO reads.

## Speed

The plan's question before the pictures changed hands:

- **Quick Look keeps what it has made on disk; ImageIO doesn't** (the owner, 2026-11-29).
  So the likely split was Quick Look for previews, where its cache pays on every return, and ImageIO for full views (the viewer, Compare, zoom), where a picture is needed at the display's size or larger and a RAW's embedded JPEG and its rendering need ImageIO and Core Image.
- **Measured before anything changes**, cold and warm: the first visit with nothing cached, a return in the same run, and a return after a quit and relaunch, when only Quick Look's disk cache can answer; on 2,000 CR3s on the startup disk and on a card, and on 2,000 JPEGs and HEICs.
- **What the numbers decide**: if ImageIO wins the first visit and Quick Look the return, both could serve previews. A disk cache of the app's own for ImageIO's thumbnails was the last resort, as it is a store to size, clean and keep in step with the files. Quick Look stays for every kind that isn't a picture.
- **Each place shows the picture's average color at once**, kept beside the preview (three bytes), the picture fading in over it, so a scroll shows color, never empty places.

What was measured and what was built (ImageIO for every picture it reads, with a disk cache of the app's own) is in [previews-quick-look-and-imageio.md](previews-quick-look-and-imageio.md).

## Not done

- **LibRaw**: a camera macOS doesn't know shows its embedded JPEG, read from the file's own structure, and the badge says the RAW is unsupported; no RAW decoder of the app's own was added.
- **A customizable viewer bar** gave way to Show in Toolbar ([behavior/views/viewer.md](../behavior/views/viewer.md)).
- **Video** stayed out of the picture tools.
