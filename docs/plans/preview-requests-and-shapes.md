# Previews asked for once, and shapes kept, in the views that show previews (2026-12-12)

A design for review before anything is built. The owner chose what to do (A to E below); how each is built is open,
and the reviews are asked to challenge it.

## What the owner saw

In `~/zz-test-templates/2500-files` (2,467 items), in Preview Rows at 64 pt:

1. **Previews come slowly after a filter.** Typing `xlsx`, the spreadsheets' previews took seconds to come.
2. **A preview is drawn again after it shows.** Even once a spreadsheet's preview was in, the items were drawn once more.
3. **Movies are square, then their own shape.** Typing `i` and erasing it, `DSC09293.MP4` and `Ekran Kaydı 2026-08-21
   11.05.44.mov` showed square, then were drawn again 16:9.
4. **Filter, clear, filter again is inconsistent.** Each time all the items were drawn again, not the same way twice.

Icons at the same folder shows none of this. Typing a key alone doesn't feel slow.

## What a trace found

The app, optimized, from a cold start (no previews kept), logged every preview asked for, made and shown, every shape
learned and every layout pass, while it opened the folder, typed `xlsx`, cleared it with Backspace, and did both again.
The trace is not in the code; the patch that adds it is kept to measure the changes below.

- **The cache keeps its pictures.** After a clear, 185 of the 185 previews on screen were in memory. Nothing was made
  twice for lack of memory.
- **Previews of files the filter took out are made anyway.** Each key is a reload of the pane
  (`ItemGridPane.reload` → `collection.reloadData()`): `x` lists 321 items, `xl` 115, `xls` 51, `xlsx` 36. The items
  the next list doesn't need go to the collection's reuse pool still holding their requests, wanted now: a request is
  taken back only in `prepareForReuse`, which AppKit calls when an item is taken out of the pool again, not when it
  goes in. Of the 246 previews begun while `xlsx` was typed, 41 were spreadsheets; 121 were for files no longer listed,
  and were made, four at a time (`ThumbnailLoadQueue`), before or among the spreadsheets. The last spreadsheet came
  2.7 s after the keys.
- **Each key checks every preview on screen against its file again.** `ItemGridPane.readEntries` makes a new
  `listing` at every reload, and `ThumbnailStore.load` checks a kept preview against its file once per listing
  (`checkedFor`), in the same queue, wanted now: 130 checks while `xlsx` was typed, 521 after it was cleared. A check
  joined to a load of an earlier listing (`Waiter.recheck`) asks again for the newer listing when that load ends, even
  when that listing is gone too. `ItemGridPane.listing`'s own comment says it "stands for this reading of the folder".
- **Each answer shows the picture again.** A check that finds the file unchanged answers with the same picture, and
  `PreviewItem.showPicture` sets it, learns its shape and lays the item out again. The trace shows up to four shows of
  the same picture for one file within a few seconds.
- **Shapes learned from previews are forgotten by a filter.** Rows knows a shape from the file's header only for
  pictures and PDFs (`PreviewFacts.kind(ofExtension:)`); other files' shapes come from their previews
  (`PreviewsViewController.pictureShapeKnown`) into `learnedShapes`, which `takeEntries` keeps only for the entries
  listed now. After `i`, 8 of 127 learned shapes were kept; after the clear, the movies had none. A new layout then gives
  a movie a square (`PreviewPlaces.rowAspect`: a square where nothing is known).
- **A late shape wider than its place can't take its room.** The movie's preview, in memory, comes at once and says
  16:9. `PreviewPlaces.settleLate` changes a shown item's place in its row only when the shape is narrower (the items
  after it slide); wider, it keeps it as a late shape, drawn whole inside the square, until the next full layout. In the
  trace `4K test pattern.mp4` stayed in a 64 × 64 place after its 16:9 preview came.
- **Each shape learned is a layout pass of its own.** `pictureShapeKnown` calls `settleLate` per item, and
  `applySettleLate` runs an animated layout pass (`invalidateLayout`, `layoutSubtreeIfNeeded`) and redraws the item's
  look, even when the shape changes nothing (`settleLate` returns the item's own index then): 31 passes after one key,
  119 after a clear.
- **The cold entry** filled the screen's previews in 0.76 s (half) and 1.06 s (all) at 64 pt, by Quick Look four at a
  time. That is the queue chosen in [preview-loads-and-cache/](../records/preview-loads-and-cache/), not one of these
  faults, and stays as it is.

## The changes

### A. Requests taken back when an item stops being shown

**Design.** `ItemGridPane` implements `collectionView(_:didEndDisplaying:forRepresentedObjectAt:)`: an item that ends
being displayed, by a reload, a list change or a scroll, takes back its preview request and its icon wait at once, as
`prepareForReuse` does today (a new `ThumbnailItem` call, `stopWanting()`). Its `key` stays until it is reused, so
nothing else about it changes.

- **All three views that ask for previews:** Icons, Preview Grid and Preview Rows share `ItemGridPane` and the
  `ThumbnailItem` protocol. List and Compact List ask for none. The Viewer's filmstrip (`FilmstripView`) and its tiles
  (`SeveralTiles`) make their own requests: they are checked for the same fault and fixed the same way where they have
  it.
- **Reading ahead is unchanged.** The pages ahead and behind are the pane's own requests (`prefetchNextPages`,
  `IconViewController.aheadOfScreen`), asked again after every reload for the list shown now, behind every preview
  wanted now. What a request taken back had begun is finished and kept (`ThumbnailStore.handle`), so clearing the filter
  finds it.
- **To be settled:** whether AppKit calls `didEndDisplaying` for every item a `reloadData` drops, and for those
  `prepareContent(in:)` leaves out. A test decides it; if it doesn't, the pane takes back the requests of the items made
  before the reload that aren't among `collection.visibleItems()` after it.

**Tests.** A pane with a counting preview provider: narrowing a filter takes back every request of the items no longer
listed, and asks for none of them; widening it again asks only for what wasn't made; a scroll's items going off screen
take theirs back. In Icons and Previews.

### B. A filter, a sort or a grouping is not a new reading of the folder

**Design.** The pane takes its `listing` from its host, which renews it each time it takes a listing of the folder
(`ContentPaneController`, where `listed = newEntries`: a folder opened, read again, quietly or by Refresh), and never
for a filter, a sort, a grouping, a size or a view change. `ItemGridPane.readEntries` stops making one. A file changed
in a listing kept (an edit the listing doesn't show) is already checked again by `markChanged` / `filesChanged`.

- **The risk is the other way:** a reading of the folder that doesn't renew it leaves a changed file's preview as it
  was. Every place the controller takes a listing renews it; a test of each (opened, read again with a file changed,
  Refresh, Back, a tab coming back) checks that a changed file is asked for again.
- **`Waiter.recheck`** (a load of one listing answering a request of a later one) stays, as a reading of the folder can
  still come while a preview is made; with B it is met only then.

**Tests.** A filter typed and cleared asks for no check of a preview kept; a Refresh, a file changed and the folder read
again each do. The trace's counts before and after.

### C. Shapes learned from previews kept for the folder

**Design.**

1. `learnedShapes` is the folder's, not the list's: `takeEntries` keeps every shape learned while the pane shows the
   folder, whatever the filter. It is emptied when the pane shows another folder (`keepTheFolderLeft`'s check), and a
   file's goes when `filesChanged` names it (nil: all of them).
2. A preview already in memory gives its shape before the first layout: in `takeEntries`, a file with no shape known and
   no header to read takes it from `ThumbnailStore.loadedPicture(forPath:)` (a look that doesn't touch the store's
   order). Pictures and PDFs keep waiting for their headers as now: a header's shape stands over a preview's.

- **Cost:** a lookup per file that has neither facts nor a learned shape, at each filter key: up to 2,467 in this
  folder. To be measured with `scripts/stalls.sh` (filter key busy, before and after); if it shows, the lookup is made
  only for the kinds whose previews aren't square (movies), which is what the shapes are for.
- **Memory:** one `Double` for each file of the folder whose preview was shown, at most the folder's count.

**Tests.** In Rows: a movie shown, a filter that hides it, the filter cleared: its place has its shape in the first
layout, and no layout pass follows. A file changed loses the shape learned. Another folder starts with none.

### D. One layout pass for the shapes that come together, none for a shape that changes nothing

**Design.**

1. `PreviewPlaces.settleLate` returns an empty range when nothing changes (the shape is the one laid out, within 0.01);
   `applySettleLate` then does no pass and redraws nothing.
2. The shapes that come in one turn of the main loop are applied in one pass: `settleLate` gathers them and applies
   them once the loop turns, as it already does while a scroll goes on (`scheduleLateShapesFlush`).
3. `PreviewItem.showPicture` with the picture it already shows (the same file, the same image) changes nothing and
   lays nothing out: a check's answer that the file is unchanged.

**Tests.** Shapes that change nothing make no layout pass; ten that come together make one; the same picture shown again
doesn't lay the item out.

### E. A movie laid out 16:9 until its shape is known, and its shape kept on disk

The owner chose this over reading each movie's size from its file: a movie never seen may change shape once, the first
time, and never after.

**Design.**

1. **A movie with no shape known is laid out 16:9**, not square. It is a placeholder: `aspects` holds it, but a set of
   placeholders marks it, so `pictureShapeKnown` takes the preview's shape over it as it does over nothing. A movie is a
   file whose type conforms to `UTType.movie` (not `.audiovisualContent`, which takes in sound files, whose previews are
   square), found once for each extension, as `PreviewItem.isPictureOrMovie` does. A movie with no preview keeps its
   16:9 place, its icon in it. Documents keep their squares: their previews came square in the trace.
2. **A movie's shape learned from its preview is kept with the facts on disk** (`PreviewFactsDiskStore`), with the
   file's time and size, as a picture's is: in the `width` and `height` the folder's file already holds. Rows looks it
   up there for movies as it does for pictures (`PreviewFactsCache.known`), but a movie's file is never read: it is
   kept when its preview gives it, and only looked up. A movie changed (another time or size) is a miss, laid out 16:9
   again.
3. **No change of format.** The fields exist; `formatVersion` stays 4. A 3.x build that doesn't know movies' entries
   reads them as any file's facts, never looks a movie up, and writes them back as it read them, as the decisions ask
   ("A file written by a 3.x release is read by every later 3.x release", "The app's own files never lose what they
   hold").

**What moves, once.** The first time a movie is shown, its preview may give another shape than 16:9. Narrower (a phone
video), its place shrinks in its row and the items after it slide; no other row moves. Wider (a film at 2.39:1), it is
drawn whole inside its place and takes its room at the next layout (a filter, a resize, the folder read again). After
that its shape is known, in memory and on disk.

**Tests.** A movie never seen: laid out 16:9 and, at 16:9, never moved. A phone video: its row alone changes. Relaunched
(a new facts store on the same folder): laid out at its shape at once. A movie changed: 16:9 again until its preview. A
folder file written with movie shapes is read by the current reader and written back unchanged.

## Measured before and after

The traced run (cold, Rows at 64 pt, `xlsx` typed and cleared twice) is played before and after, its counts compared:
previews made for files no longer listed (121 → 0), checks of previews kept after a filter (130 and 521 → 0), layout
passes after a key and a clear (31 and 119 → about 1), the time from typing `xlsx` to its last preview (2.7 s), and
shapes changed after a layout among files whose preview was in memory (→ 0). `scripts/stalls.sh` at `rows@64`,
`grid@64` and `icons@32`, before and after, for the filter key's busy time (C's lookups) and scrolling.

## Questions for the reviews

- Is any of the five causes misread from the code?
- A: is `didEndDisplaying` reliable for items a `reloadData` drops, or should the pane take back the requests itself?
  Is there a request A would take back that is still wanted (an item off screen but kept by the collection)?
- B: is there a reading of the folder that wouldn't renew the listing, leaving a changed file's preview stale?
- C: does keeping shapes across filters break Rows' waiting for shapes (`startSettling`, `shownEnd`,
  `takesShapeInItsRow`, `freshKeys`)?
- D: does gathering late shapes into one pass delay a row that waits for them to show?
- E: is keeping a movie's shape in the picture facts' fields safe with every reader of the store, in this build and
  older 3.x builds? Is a placeholder shape in `aspects` safe where `aspects` is read as known?
- Is there a simpler design for any of them?
