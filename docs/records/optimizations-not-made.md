# Optimizations weighed and not made

Each was measured or weighed, and left as it is for the reason beside it.
Looked at again only when the reason stops holding.
Moved here from [state/tech-debt.md](../state/tech-debt.md), which keeps a pointer.

- **The owner of a search (`owner:`) is asked on the main thread as the search is read.**
  Asked in the background, a name not answered yet would have to be taken as a user, and Return would search for it instead of saying it can't be read;
  only a Mac joined to a company's directory waits for it, once a name.
- **The state store's write lock.**
  `AppStateStore` separates its outer `writeLock` (disk writes) from its inner `lock` (in-memory state), so reads never wait on disk writes; `FileWriteJournal` still holds its lock across `writeFile`.
  Looked at again only if `scripts/stalls.sh` shows the main thread waiting on it.
- **A click on a folded row's trail in the folder tree looks once on the disk, as it is pressed**, for the folder it opens, and for its parent when that folder is gone.
  The selection lands with the click, and the folder opened next is read on the same disk at once anyway, so a disk that doesn't answer holds the window there whatever this look does.
- **A paste looks at the destination for every item, inside a folder that has no conflict too.**
  Skipping the look inside a folder copied whole, where nothing can be in the way, was measured at 50 to 60 ms saved for 100,000 files on APFS, against a change to the code that decides what conflicts.
  Looked at again only if a measurement on an SMB share shows a real slowdown.
- **Undo looks for what it must ask twice, as it starts and again just before it acts.**
  The second look is what refuses to number a name taken in between;
  skipping it when the first found nothing would turn an Undo refused whole into one done in part, for a speed not measured.
- **Convert Images converts four pictures at once (two for AVIF).**
  Eight at once, measured on an idle Mac with eight 45 MP photos, took half the time of four for JPEG (0.48 s against 0.95 s, about the same memory) and gained nothing for HEIC (0.77 s against 0.70 s, 260 MB more).
- **A shared sidecar's intent on the clipboard is settled from the pane that shows its folder.**
  Keeping each sidecar's pictures on the clipboard would settle it there too, at the cost of a field on every item kept and saved.
- **A picture in the previews' disk cache waits its turn among those made four at once, as one made anew does.**
  A lane of their own would show the kept half of a folder part kept in about 20 ms rather than 0.05 to 1 s (measured on 24 MP JPEGs, HEICs and PNGs), but the screen would be whole no sooner, and the lane would have to keep everything the queue does (stopping, reading ahead, aliases, a file changed since).
- **The Viewer's first Space isn't made ahead.**
  Making it ahead was tried and taken out: less machinery for the first Space's 130 ms.
- **The Viewer makes only the file shown whole, not the next one ahead.**
  Making the next whole too (the two next from 32 GB) rendered each RAW again as it became the next (0.2 to 0.65 s, 1 to 3.4 GB at its peak, holding the one turn RAWs are rendered in), for a step zoomed in that lands sharp rather than sharp about 0.3 s later.
- **Markdown's Source or Preview is kept by the pane only**, not by a folder's view or a tab view: the pane already remembers it, and the options sheets would grow for a case that may not come up (a code folder opening HTML and JSON as source while a notes folder opens Markdown as its Preview).
- **A spreadsheet's sheet isn't loaded again as it opens**, which made every spreadsheet load twice, and ⌘C over a spreadsheet with nothing selected copies the file rather than nothing.
- **The filmstrip's pictures are Quick Look's at every size**: ImageIO, measured on 2,000 RAWs of 50 MP at 160 points, was no clear gain in the strip's fill time, with a late frame in each scroll and four times the memory a picture.
  A strip larger than 128 points is to be measured with care first.
  Both are in [records/filmstrip-pictures/README.md](filmstrip-pictures/README.md).
