# Previews asked for once, and shapes kept, in the views that show previews (2026-12-12)

A design for review before anything is built. The owner chose what to do (A to F below); how each is built is open.
This is its third version: the first two were reviewed by Gemini 4 Neon High and GPT 6.3 Astra High, and "After the
first reviews" and "After the second reviews" say what changed.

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

- **The cache keeps its pictures.** After a clear, 185 of the 185 previews on screen were in memory.
- **Previews of files the filter took out are made anyway.** Each key is a reload of the pane
  (`ItemGridPane.reload` → `collection.reloadData()`): `x` lists 321 items, `xl` 115, `xls` 51, `xlsx` 36. The items
  the next list doesn't need go to the collection's reuse pool still holding their requests, wanted now: a request is
  taken back in `prepareForReuse`, which runs when an item is taken out of the pool again, not when it goes in. Of the
  246 previews begun while `xlsx` was typed, 41 were spreadsheets; 121 were for files no longer listed, made four at a
  time (`ThumbnailLoadQueue`) before or among the spreadsheets. The last spreadsheet came 2.7 s after the keys.
- **Each key checks every preview on screen against its file again.** `ItemGridPane.readEntries` makes a new
  `listing` at every reload, and `ThumbnailStore.load` checks a kept preview against its file once per listing
  (`checkedFor`), in the same queue, wanted now: 130 checks while `xlsx` was typed, 521 after it was cleared.
- **Each answer shows the picture again.** A check that finds the file unchanged answers with the same picture, and
  `PreviewItem.showPicture` sets it, learns its shape and lays the item out again.
- **Shapes learned from previews are forgotten by a filter.** Rows knows a shape from the file's header only for
  pictures and PDFs; other files' shapes come from their previews (`pictureShapeKnown`) into `learnedShapes`, which
  `takeEntries` keeps only for the entries listed now. A new layout gives a movie with none a square
  (`PreviewPlaces.rowAspect`).
- **A late shape wider than its place can't take its room.** The movie's preview, in memory, comes at once and says
  16:9. `PreviewPlaces.settleLate` changes a shown item's place in its row only when the shape is narrower; wider, it
  is drawn whole inside its square until the next full layout.
- **Each shape learned is a layout pass of its own.** `pictureShapeKnown` calls `settleLate` per item, and
  `applySettleLate` runs an animated layout pass and redraws the item, even when the shape changes nothing: 31 passes
  after one key, 119 after a clear. A preview given from memory as an item is made runs it inside `prepareContent`.
- **The cold entry** filled the screen's previews in 0.76 s (half) and 1.06 s (all) at 64 pt, by Quick Look four at a
  time: the queue chosen in [preview-loads-and-cache/](../records/preview-loads-and-cache/), which stays.
- **Documents came square.** The previews of spreadsheets, Word documents and text files in the trace were all
  256 × 256 at this size, so documents keep the square Rows gives them.

## After the first reviews

Both reviews found the causes read right, and the designs wrong in places. What changed:

- **A** no longer relies on AppKit to say which items a reload dropped: the pane takes their requests back itself, at
  every reload, a size change's included, and items take theirs back as they go. A request taken back stops a preview
  being made (`ThumbnailStore.takeBack` stops a started job once the main loop turns); the first version said it was
  finished and kept, which was wrong. The Viewer's filmstrip and tiles have faults of the same kind, fixed with A.
- **B** is narrowed to the filter alone. The first version renewed the listing wherever the controller takes a
  listing, which would have checked too much (quiet reads, sorting and grouping, search results every 0.12 s) and
  still missed readings (search results, a tab coming back). Everything but a filter stays as it is.
- **C** clears a shape learned wherever the file may have changed, takes no shape from a preview marked changed, and
  looks in memory only for movies, in Rows.
- **D** compares what is drawn, not only the shape, and keeps a repeated picture updating how it fills its place.
- **E** is the simpler one the owner chose: a 16:9 place for a movie with no shape known, in Rows' layout only, and
  nothing kept on disk. The disk part of the first version (waiting for a look-up on disk, links, aliases, iCloud,
  encrypted disks, sidecars' stamps) is dropped; it can be added later on top of this one.
- **F** is new: the caches' old formats are removed, once the owner's clarification of `docs/decisions.md` is in.

## After the second reviews

Both found B answered, and the others right in direction with details wrong, on which they agreed:

- **A:** the sweep after a size change runs once the view has scrolled back to its place. An item stopped as it left
  the screen and shown again without being configured asks again (`previewWanted(now: true)` restarts a request taken
  back). The filmstrip is told when a change is only a filter, as the grid is (B's `keepsListing`), rather than
  guessing from the items' kinds, which would have lost the check of a file deleted and made again under its name;
  the strip and the Viewer's opening share one listing; a hidden strip takes its requests back.
- **B:** a tab coming back after its folder went unwatched makes a new listing even when the folder read finds it
  unchanged, as a file may have come down from iCloud, or a link's original changed, with its time and size the same.
- **C:** a shape is learned only from a picture checked against the file for this listing: the store's answer says
  whether the picture is checked or only shown meanwhile (`ThumbnailStore.load`'s completion), and one shown
  meanwhile teaches nothing; its check, once done, teaches the shape without drawing again. `pictureShapeKnown` lets
  a preview's shape replace any shape but a header's (today it needs a learned shape to replace one). The reload the
  controller makes when an edited file moves in the order (`ContentPaneController.show`, `reloadPane`) and a search
  run again clear the shapes of the files it names, or all of them when it names none.
- **D:** `settleLate` keeps `aspects` as the shape the place was laid out by; a wider late shape stays in `lateShapes`
  only, as now. It compares both to say what changed.
- **E:** `widePlaces` is the list's movies, set by `takeEntries` and moved by `apply`, never cleared: Rows lays a movie
  out by its known shape, else 16:9, so a movie that loses its shape (edited) is 16:9 again with nothing else to do.
  The sampled layouts of the size steps (`rowsSize`, `laidOutPerRow`) take it too.
- **F:** nothing is removed but the cache's own older formats: under its own folder in `~/Library/Caches/` only (never
  with `BROWSEY_PREVIEWS_CACHE` or in tests), only `Previews` and `Previews-<n>` with `n` below the build's (and the
  same for `PreviewFacts`), never a newer one, and none written in the last day, which an older build may be using.
  The facts' size counts the blocks the files take, and a trim also runs after 20 MB of facts written.
- **Cost:** a shape that changes nothing writes nothing (no copy of the layout's arrays), and the store's lookup for
  movies stops at once while the store keeps nothing.

The sections below are written as before; where they differ from this list, this list holds.

## The changes

### A. Requests taken back when an item stops being shown

**Design.**

1. **A `stopWanting()` on `ThumbnailItem`** takes back the item's preview request, its icon request
   (`iconRequest`, `FileIconStore`) and its icon wait, and leaves its `key` and picture until it is reused, so nothing
   else about it changes.
2. **At every reload the pane takes the requests of the items it no longer shows back itself.** `ItemGridPane` counts
   its reloads; an item records the count it was configured at. One place wraps `collection.reloadData()`, used by
   `reload(scrollToTop:)` and `columnsChanged()`: after it and `placeItems()`, every item the pane has made (a weak
   table of them, at most the collection's pool) that wasn't configured at this count is told `stopWanting()`. Items
   AppKit keeps prepared off screen were configured at this count, and keep their requests, ahead of need
   (`placePreviewsInLine`).
3. **`collectionView(_:didEndDisplaying:forRepresentedObjectAt:)`** tells an item `stopWanting()` as a scroll or a
   batch delete takes it away. An item that comes back is configured again, which asks again.
4. **An item's `isolated deinit`** takes back its requests (`LoadHandle` is a struct, so nothing else does), for a pane
   closed or a view switched.

- **The three views that ask for previews,** Icons, Preview Grid and Preview Rows, share `ItemGridPane` and
  `ThumbnailItem`. List and Compact List ask for none.
- **Reading ahead is unchanged.** The pages ahead and behind are the pane's own requests (`prefetchNextPages`,
  `IconViewController.aheadOfScreen`), asked again after every reload for the list shown now, behind every preview
  wanted now.
- **The Viewer**, the same kind of fault in its own code:
  - the filmstrip (`FilmstripStrip`) takes back its requests in a `deinit`, and asks for none while it is hidden;
  - `FilmstripStrip.show(_:sameFolder:)` marks changed (`markChanged`) only the items that came under a name listed
    before as another kind, not every item a cleared filter brings back;
  - `prefetchStrip` keeps its handles, to take them back when the Viewer's opening is overtaken, and passes the
    pane's `listing`;
  - a tile of several pictures (`ItemTileView`) passes a listing object of its own, not itself: the store keeps the
    listing (`Cached.checkedFor`, `PendingLoad.listing`), so a tile taken off the screen stays alive while the store
    keeps its entry, and its `deinit`, which takes its request back, doesn't run.

**Tests.** With a counting preview provider: narrowing a filter takes back every request of the items no longer listed
and starts none of them; widening it asks only for what wasn't made; a size change, a view switched and a pane closed
take back the items' requests; a scroll's items going off screen take theirs back and ask again coming back; an empty
result. In Icons and Previews. The filmstrip hidden asks for nothing; a tile removed is freed.

### B. A filter change is not a new reading of the folder

**Design.** `ContentPaneController.filterChanged` and `applyPendingFilter` reload the pane keeping its `listing`
(a `reload(scrollToTop:keepsListing:)`, false everywhere else). Every other reload makes a new one, as today, so sorts,
groupings, quiet reads, Refresh, search results and a tab coming back behave as now. The typed name, its mode and the
bar's filters (tags, kind, date, rating, extension) all go through `filterChanged`.

- A folder read again while a filter is on reloads through the controller's own paths, not `filterChanged`, and so
  makes a new listing.
- `Waiter.recheck` stays, for a reading of the folder that comes while a preview is being made.

**Tests.** A filter typed, changed and cleared checks no preview kept against its file again; a bar filter the same; a
file changed while a filter is on is checked again, filtered or not; the existing tests of quiet reads keeping the
listing (`ListingRefreshAndLookupTests`) pass unchanged.

### C. Shapes learned from previews kept for the list's source

**Design.**

1. **`learnedShapes` is kept for the folder or the search shown, not the list.** `takeEntries` keeps every shape
   learned while the pane shows it, whatever the filter. It is emptied when the pane shows another folder or another
   search (checked before, and apart from, `keepTheFolderLeft`'s `foldersKept` guard), so it holds at most the
   shapes of the files of what is shown.
2. **It loses a file's shape wherever the file may have changed:** `filesChanged` (nil: all), `reloadSameOrderRows`
   (an edit in place, which `filesChanged` doesn't name), and `apply`'s removed and inserted files (one deleted and
   made again under its name). A changed file whose shape came from its preview goes into `freshKeys`, laid out with
   the rows after it, as a changed picture is.
3. **A movie's preview already in memory gives its shape before the first layout,** in Rows only: in `takeEntries`, a
   movie with no shape known takes it from the store by its key (a new `ThumbnailStore.shownShape(of: DiskPath)`, no
   path made, no order touched), only from a picture checked against the file (`checkedFor` not nil): one marked
   changed gives none. Only movies, as the other files' previews came square.
4. **A header's shape stands over a preview's**, as now (`factsRead` drops the learned one).

- **Cost:** one dictionary lookup per file at each filter key for the shapes kept (as now), and one store lookup per
  movie with no shape known. To be measured with `scripts/stalls.sh` at 2,500 and at 100,000 items.

**Tests.** In Rows: a movie shown, hidden by a filter, the filter cleared: its first layout has its shape and no pass
follows. A movie edited in place, deleted and made again, or marked changed loses its shape. Another folder or a search
starts with none. Grid ↔ Rows while shapes are kept.

### D. One layout pass for the shapes that come together, none for what changes nothing

**Design.**

1. **`PreviewPlaces.settleLate` says what changed:** places moved (a narrower shape), only how a picture is drawn in
   its place (a late shape set or cleared), or nothing. It sets `aspects[index]` in every case, and "nothing" only
   when the late shape is as it was too.
2. **`applySettleLate`** lays out only when places moved, redraws the items whose picture changed, and does nothing
   for nothing.
3. **The shapes that come in one turn of the main loop are applied in one pass,** as a scroll already gathers them
   (`scheduleLateShapesFlush`). Rows waiting to show are not delayed: an item a row waits for never takes the late path
   (`takesShapeInItsRow` is false for it), so `shapesKnown`, `placeShapes` and `shapesSettled` are as they are.
4. **`PreviewItem.showPicture` with the picture it shows already** (the same file, the same image, outside
   configuring) cancels its icon wait and sets how the picture fills its place (`setFills`), and does nothing more:
   no new image, no shape learned, no layout. Configuring, it does all of it, as a Grid → Rows switch needs.

**Tests.** A shape equal to its place: no pass. A late wide shape set, then cleared by a square one: the item is
redrawn. Ten shapes in one turn: one pass. The same picture answered again: no layout; Grid → Rows with an item reused
for the same file: the picture fills its place.

### E. A movie laid out 16:9 until its preview gives its shape

**Design.** In Rows, a movie with no shape known is laid out 16:9 instead of square.

1. **A movie is what the rest of the app calls one:** `FileCategory.of(fileExtension:isFolder:) == .movies`, found
   once for each extension in `takeEntries`'s table (not `UTType.movie`, under which `.ts` sources would be movies).
2. **The 16:9 is not a shape known.** `aspects` stays nil for the movie; `PreviewPlaces` is given the indices of the
   movies with none (`widePlaces`), used only by Rows' `rowAspect` and `meanRowsAspect`. Grid is untouched, a
   Grid ↔ Rows switch needs nothing, and `pictureShapeKnown` takes the preview's shape as it does for any file with
   none, clearing the index.
3. **A preview at 16:9** (within 0.01) changes nothing on screen: the shape is learned and kept (C), with no pass (D).
4. **Movies put in or changed in an open folder** get the same: `apply` gives an inserted movie with no shape a 16:9
   place, and `reloadSameOrderRows` gives a changed one its 16:9 place again, its learned shape gone (C.2).
5. **A movie with no preview** keeps its 16:9 place, its icon in it.

**What moves, once a launch.** The first time a movie is shown in a launch, its preview may give another shape.
Narrower (a phone video), its place shrinks in its row and the items after it slide; no other row moves. Wider (a film
at 2.39:1), it is drawn whole inside its place and takes its room at the next layout. Then its shape is kept for the
rest of the launch (C), across filters and back into the folder.

**Tests.** A movie never seen: 16:9, and at 16:9 never moved. A phone video: its row alone changes. Grid: movies in
squares, a movie with no preview's icon at the size of every other. A `.ts` source file: square. A movie inserted into
an open folder: 16:9; one edited: 16:9 again until its preview.

### F. A cache's older formats removed

Waits for the owner's yes to an entry of `docs/decisions.md` saying caches are not held to the decisions on the app's
own files (proposed: "Caches are not held to the two decisions above (2026-12-12). Those cover what the person set or
made: settings, tabs, folder and pane views, templates. A cache, such as the previews and facts kept in
`~/Library/Caches`, is the app's own working copy. A build that can't use a cache's entries, from another format or
another build, removes them and makes them again.").

Today an entry of another format is a miss, replaced when its file is asked for again; one never asked for again stays
until a trim, which runs only past the limit (pictures: 1 GB at Standard, 2 GB with More; facts: 20,000 folders) and
takes the least recently used first, whatever their format. On the owner's Mac, 379 of 8,135 pictures (5%) are of
format 1, and 24 of 32 facts files of format 3.

**Design.** Each cache's folder is named with its format: `Previews-2`, `PreviewFacts-4` (the format numbers each
already has: `PreviewDiskCache.format`, `PreviewFactsDiskStore.formatVersion`). A format change makes a new folder. The
walk that runs in the background after launch (`walkSoon`) removes the cache's folders of any other name, the
unnumbered ones of today included. The entries of today's formats are made again once, at the first launch of the
build that does this. The facts store also gets a limit in bytes (100 MB) beside its count, trimmed in the same walk.

**Tests.** A folder of another format is removed by the walk and the current one kept; a format change starts an empty
folder; the facts trim by bytes.

## Measured before and after

The traced run (cold, Rows at 64 pt, `xlsx` typed and cleared twice) is played before and after, its counts compared:
previews begun for files no longer listed after the keys (121 made), checks of previews kept after a filter (130 and
521), layout passes after a key and a clear (31 and 119), the time from typing `xlsx` to its last preview (2.7 s), and
shapes changed after a layout among files whose preview was in memory. `scripts/stalls.sh` at `rows@64`, `grid@64` and
`icons@32` on the 2,500- and 1,000-file folders and a folder of 100,000, before and after, for a filter key's busy time
and scrolling, and a folder of movies of mixed shapes by hand.

## Questions for the second review

- Do the changes answer the first review's findings? Is any answered wrongly?
- A: is the reload count and weak table of items sound, including items AppKit keeps prepared, reused items configured
  at the same count, `performBatchUpdates` and `reloadItems`? Is anything taken back that is still wanted?
- B: is there a filter change that doesn't go through `filterChanged` or `applyPendingFilter`, or a reading of the
  folder that does?
- C: is every place a file may change covered? Is `checkedFor != nil` the right test for a picture to take a shape from?
- D: is the three-way answer of `settleLate` complete?
- E: is `widePlaces` safe everywhere `PreviewPlaces` is made, reshaped or read (`reshape`, `settleLate`, insertions,
  groups, `meanRowsAspect`, Grid)?
- F: is removing the cache's other folders safe with two builds running at once, or with an older build that doesn't
  know the numbered folders?
- Is any of it simpler than it could be, or more complex than it needs to be?
