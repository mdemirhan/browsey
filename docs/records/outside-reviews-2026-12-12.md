# Gemini and Codex reviews, checked against the code (2026-12-12)

Every claim in both reviews was checked against HEAD `7cd09d92` by reading the code only. Nothing was built or run.
Six read-only agents checked them, one area each, and the deciding lines were checked again by hand.
Levels follow [process/reviews.md](../process/reviews.md).

**Tags**

- **Sev**: how bad it is when it happens.
  - **Crit**: a crash, or a file lost for good.
  - **High**: someone else's data overwritten, or a privacy promise broken.
  - **Med**: the wrong item acted on but recoverable, a visible hang or jank, or a misleading result.
  - **Low**: minor speed, cosmetic, or a cost to the developers.
- **Rarity**: Common / Occasional / Rare / Contrived.
  Contrived means it needs a power cut at a given moment, a race measured in microseconds, or a hostile file.
- **Effort**: S is under half a day, M is 1–2 days, L is several days.
- **Risk**: how likely the fix is to break something else.

## Summary of agreement

- **There are no release blockers at the repository's own bar.**
  The RAW-decoder exposure (A1) was the one possible exception; it could not be reproduced ([raw-reads-at-once/README.md](raw-reads-at-once/README.md)).
- **Codex** found fewer issues but went deeper, and its central theme is right.
  The weak point is how the app decides that an item on disk is still the item the user meant (Save, Undo, Replace, thumbnails).
  But most of its identity races are real only on paper; see "Considered, not worth doing".
  - It over-rates its three "release blockers".
    The Undo case is recoverable.
    The permanent Replace race is dropped.
    The put-back save race is mostly caught by the file watcher.
  - Its strongest point is one it only touched on: ordinary Save never checks what is on disk at the moment it writes.
    On an SMB share, where the watcher doesn't see other machines' writes, that silently replaces a colleague's version.
  - Its recovery disk-mismatch finding (R4) is overstated.
    Every action it worries about is gated on a hidden name that ends in 8–12 random hex digits.
- **Gemini** covers far more ground, and most of its facts are correct.
  - Its severities are inflated: about a dozen "High" or "Critical" items are minor speed costs or recoverable.
  - About ten claims are wrong or already decided (see the last section).
  - It missed Codex's real data-safety finding (Save on a share).
  - Its best catches are:
    - RAW reads with no gate in Date Taken;
    - the encrypted-disk leak;
    - the package extracted as `App.app 2`;
    - links of any scheme opened from previews;
    - the filmstrip's two accent colors;
    - the menu bar rebuilt on every Viewer toggle (true, despite the tech-debt line, which is about menu enablement).
- **Neither review caught this:** `WriteServiceFileSystem.swift:214` falls back to flushing the parent folder on any failure to open the file, not only for links.
  A copied file that can't be read (mode 000) is then reported as flushed, and the original on the other disk is deleted.
  (A second, Undo's second look numbering a name taken mid-run without asking, is real but not worth doing: B5 below.)

## What was done (2026-12-12)

- **A1 closed** after an investigation (see [raw-reads-at-once/README.md](raw-reads-at-once/README.md)).
  Date Taken stays ungated. The Previews facts reader's one-RAW-at-a-time rule is removed: two readers take RAWs as any other file (the owner's yes, 2026-12-12).
- **Phase 0, A2 to A7, built** with tests, on the owner's go-ahead.
  The design was reviewed by Astra 6.3 (high) before it was built, and the build by Astra 6.3 (high) and Gemini 4 Neon (high).
  - **A2.**
    - The facts of a link, or of a picture whose sidecar is one, aren't kept on the facts store nor looked up there.
      This holds whether the folder's listing says it is a link or the read finds it one, for a file replaced by a link since.
    - Every facts request is built one way (`PreviewFactsReading.Wanted(_:key:sidecars:)`), the Rating filter's and Date Taken's included.
    - An unanswered "encrypted?" counts as yes on a disk of this Mac's (`MNT_LOCAL`) and no on a share.
  - **A3.**
    - Save compares the file's date with the viewer's just before the write, and refuses a version written since, which the conflict bar then shows.
    - A put-back goes only where `lstat` finds nothing.
    - A file that comes back keeps its date for the next Save.
    - A leave question answered Save after the file was written meanwhile, or came back, doesn't leave: the file stays with the bar.
  - **A4.**
    - The flush falls back to the folder only for a link or a socket, a socket confirmed by `lstat`.
    - A file that can't be opened is written out with its whole disk, the disk named by its folder: `sync_volume_np` refuses the file itself, as Gemini reproduced.
    - Any other failure keeps the original.
    - The journal uses `fsync` only where `F_FULLFSYNC` doesn't exist, and fails when neither works.
  - **A5.**
    - Permission and tag records keep the item's kind, and another kind is refused even with the same id.
    - A visit doesn't merge a replaced item into the record of the one that went.
    - Old histories decode and behave as before.
  - **A6.** A Preview link that isn't http, https or mailto asks first ("Open This Link in “App”?"), Cancel the default; one no app opens beeps.
  - **A7.** A single extracted package is numbered "Tool 2.app"; a dotted plain folder stays "My.Notes 2".
  - **Also fixed from the reviews.** An older read of a file, ending after a newer one's, no longer replaces it: the reader drops a read superseded within its list. This was a gap the second RAW reader widened.
- **Left from the reviews, each for the owner to reopen:**
  - **A linked sidecar's turn reaches the previews' cache** (Astra, implementation).
    Rare: it needs an XMP sidecar that is a link to an encrypted disk.
    The fix costs more than the problem: what is kept is one orientation value, and the fix runs through the thumbnail pipeline (`SidecarTurns`, `PicturePreviewRenderer`, `PreviewDiskCache`).
    Recommendation: leave, unless such sidecars turn up.
  - **A tag change's record takes the item's kind after the whole batch is written** (Astra, implementation).
    Older than the change (the id was taken the same way), and rare: it needs an item replaced by another kind during one tag write.
    Recommendation: leave; the fix changes `FinderTags`' result type.
  - **Link facts kept by earlier versions stay in the facts store** (Astra, design).
    They are no longer read or looked up, and go as the store trims.
    Recommendation: leave; a purge would make every folder's facts be read again once.

### Phase 1 (2026-12-12)

- **Built**, each with a test where one can be made:
  - **B3:** a moved item's only copy goes back to its old folder only while that folder is there; otherwise it gets a visible numbered name beside where it went, and the notice names it.
  - **B4:** the Trash wrapper keeps `ENOENT` (only where the look says the item is gone), `ENOTDIR` and `EROFS`, so an Undo drops such a step rather than retrying it, with the Trash's own sentence kept.
  - **B8:** the Viewer's RAW render turn lets the next rendering go beside one held past 20 s, three at most.
    A rendering held that long takes no room of the work at once, so other files' pictures aren't held back.
  - **B9:** Markdown pictures in iCloud only aren't read.
  - **B10:** the filmstrip's selection ring uses the Settings accent.
  - **B11:** a VoiceOver press on a path-bar segment is a plain one; the sidebar chevron doesn't turn under Reduce Motion.
  - **B12:**
    - the folder-size walk asks for each entry's own error, and leaves such an entry out as a read error;
    - the single-file size read takes only the attributes the disk gave, a missing one counting as nothing, as in the walk;
    - an archive name is budgeted by its written length;
    - a search from `/System` skips `/System/Volumes`;
    - a folder watch starts in the blocking-work lane, never if stopped before its turn, its stop attached on the worker.
  - **B13:** a PDF search stops when its view goes.
  - **B14:** the README's Undo line and privacy.md (Undo is kept only while Browsey runs; the previews' caches) are corrected.
- **Reviewed by Astra 6.3 (high) and Gemini 4 Neon (high)**; no blockers.
  Every finding of both was fixed, apart from those below.
- **Left:**
  - **A file the folder-size walk left out on a read error can be subtracted from a total that never held it, if it later becomes readable and is deleted** (Astra).
    Rare. Recommendation: leave; a remeasure puts it right, and invalidating every partial total would cost more.
  - **Each RAW render starts a timer task that sleeps 20 s and is not cancelled when the render ends** (Gemini).
    Harmless: it holds the loader weakly and does nothing for a turn already given back.
- **Couldn't be tested here:**
  - B9 (a file in iCloud only can't be made in a test);
  - the folder walk's per-entry error;
  - the watch start on a share that stopped answering.

### Phase 2 (2026-12-12)

- **Built**, each with its tests, measured before and after (CPU time of the thread, debug build unless said):

  | | Case | Before | After |
  |---|---|---|---|
  | C1 | 20 keys typed in a 2.2 MB minified line | 40.6 s | 2.8 s (2.7 s with no coloring at all) |
  | C1 | Return, and a `}` on the next line, by that line | 1.65 s each | 7 ms each |
  | C2 | 50,000 results sorted | 226 ms | 113 ms |
  | C2 | A poll's 500 merged into 50,000 | 6.9 ms (by walking) | 2.3 ms |
  | C2 | 50,000 merged into 50,000 | 27 ms (by walking) | 29 ms |
  | C6 | Rename's key when the Viewer opens or closes | 1.7 ms (menu bar built) | 0.009 ms |
  | C12 | Focus peaking of an 11-megapixel picture (optimized) | 26 ms, 56 MB besides | 21 ms, 8 KB besides |

  - **C1:** a line past 20,000 UTF-16 units (its CR uncounted) is shown without colors, the lexer's state going through it, as VS Code does; the edit's line breaks are found by the text's own search; the editing rules don't lex such a line either (Return keeps its indent, a closer after it is typed as is).
    *For the owner:* such a line looks plain now; that is the trade.
  - **C2:** results sorted by keys made once; a batch merged by doubling steps then halving, or by a walk when it is a quarter of the results or more, each the quicker on its side.
  - **C4:** a group header given the same inset lays nothing out. **C5:** the clipboard popover stops measuring at its widest.
  - **C6:** Rename's key is set in place.
  - **C7:** a rename's or New Folder with Selection's sidecar copies ask once a folder whether items can leave it (Duplicate's already did). The other half, no progress ticker for a file under 4 MB, was taken out again: a small copy on a slow share would show the file before it and bytes standing still, for some 20 µs a file saved.
  - **C8:** a watch batch hands on each name once, byte for byte (two encodings of an accent are two names), and a burst sets its settle timer once.
  - **C9:** a picture's file is opened once for its thumbnail and its decoding.
  - **C10:** a launch asks every restored window's waiting folders at once, each folder once, the looks in the blocking work's lane (so a share that stopped answering holds no more threads than other reads), those not begun when the half second is up never begun.
  - **C12:** the marks are made in the picture's own pixels as the filter passes down it, the same marks pixel for pixel; how they are shown is unchanged (a mask layer would have cut the kept marks to a quarter, but Core Animation's `render(in:)` draws no masks, which the automation's snapshots and the guide's pictures use).
- **C11 is taken out again.** Letting a folder's listing say that a picture has *no* sidecar is right only while that folder is watched and its listing current, and the reviews found that word outliving the watch in several ways: a stream that failed to start or died, a closed tab or split (kept alive by a read), a split opened from a cached listing (whose time is never compared), a tab back within the listing cache's three seconds. C11 lent that word to the Viewer's and Info's ratings and labels; a fix of each way in turn found the next. The question is now Phase 3's.
- **Reviewed by Astra 6.3 (high) and Gemini 4 Neon (high), three rounds**: round one found no blocker and seven should-fix (the accent twins in a watch batch, the CRLF limit, a background tab's listing, a picture named after another, one folder with two answers at launch, the large-batch merge, the editing rules' long lines), all fixed; round two found two blockers in those fixes (the Viewer and Convert Images disagreeing on a RAW's turn, Return over a large selection), which taking out C11 and measuring the caret's line ended.
  The third, of the whole phase: Gemini found nothing; Astra found a CR ending a last line counted by the editing rules and not the coloring, the small-copy ticker (taken out, above), and the launch's looks unbounded; all fixed, with the tests it asked for.
- **Found on the way, older than this phase** (left as they were; for the owner):
  - **The RAW turn trusts the listing the same way** (as it did before this phase), so the watch-lifecycle gaps above can leave a RAW's Icons picture unturned until its folder is read again. Rare; it is the same question as C11.
  - **The folder-change gate keeps changed paths as `Set<String>`**, so two encodings of an accent changed at once are one (`FolderChangeGate.swift`); against "paths are compared byte for byte". Recommendation: carry `DiskPath` through it.
  - **A picture named after a file that isn't a picture** (`scan.pdf.jpg` beside `scan.pdf.xmp`), and **one named after another picture** (`IMG.ARW.JPG` reading `IMG.ARW.xmp` on disk): the listing and the look on disk pair them differently, and a rewritten such sidecar may not refresh what the Viewer shows. Recommendation: settle which picture such a sidecar is for, once, and use it everywhere.
  - **Opening any text file in the Viewer logs "This NSLayoutConstraint is being configured with a constant that exceeds internal limits"** (main logs it too). Harmless so far; worth finding.
- **Full CI runs failed twice, neither on this phase's code:**
  - once on load: a test process was starved for 60 s while a debug app built beside it and another session's tests ran, and `HoldStepTests.cancelledItStops` waited its 60 s for two steps;
  - once on two races in tests, both fixed: the thumbnail tests' scripted provider noted a call before its waiter, so a release between the two was lost (`ThumbnailStoreTests`); and `DecodeGateTests` watched for one decode running within the 0.2 s before the gate rightly gave its place up, which a loaded Mac missed (it now counts the places).

### Phase 3 (2026-12-13)

The owner's answers (below, under Phase 3's questions) built, each with its tests:
- **C11, sidecars looked for by the folder's names** (`ListedSidecars`). Where a folder's times say every change
  (APFS and HFS+), its possible sidecars' names are read whole once and kept while its disk, file, modified and changed
  times are as they were; a look for a picture's sidecars looks on disk only for the names the folder has: one look at
  the folder in place of up to 28. Not where a folder changed less than 2 s before, can't be read to its end or changes
  while read; names compared only where plain (printable ASCII, no `#`); FAT, exFAT and shares looked in name by name
  as before. It replaces the RAW turn's word from the folder's watch, which could outlive the watch.
  Checked by hand: the Viewer showed a picture's stars from its sidecar, and a sidecar added while the folder was open.
  Replaced the same day, at the owner's word, by the folder's listing passed to the looks that have it and fewer looks
  for the rest (`docs/records/sidecar-lookup.md`): `ListedSidecars` saved about 60 µs a picture on this Mac's own disks,
  where looks are cheap, and nothing on a share, where they cost.
- **The app's state files written out to their drive before their rename** (`F_FULLFSYNC`, `fsync` where a disk has
  none), the write service's flush policy shared (`FlushCalls`).
- **Preview facts told apart byte by byte**, in memory and on disk (format 5).
- **F of [preview-requests-and-shapes/](preview-requests-and-shapes/): each cache's folder named with its format**
  (`Previews-2`, `PreviewFacts-5`), the older ones removed 20 s after launch once no build wrote them for a day; the
  facts get a limit of 100 MB of disk.
- **Clear Cached Previews** in Settings → Previews, with what the caches take. Checked by hand, light and dark.

Reviewed by Gemini 4 Neon (high) and GPT 6.3 Astra (high) in twelve rounds. Round one turned C11 into the design above
(a pane's listing could lack names; SMB keeps listings; a sync tool sets a folder's time back) and made Clear safe
(only each cache's own entries, by their exact names and folders, never through a link; every removal tried; failures
said; waited for at quit after a running operation is told to stop). The later rounds found narrower races in those
fixes, each answered: a write held by a share no longer holds a clear (generations), trims and sizes go by the same
inventory as Clear, case and accent spellings a disk takes for one, links in place of folders or entries, a folder
changed during a walk walked again, and Settings' size and "being kept" state.

**Clear Cached Previews taken out again, 2026-12-13.** The owner: the previews kept after a disk is ejected are no
concern of theirs, and the button was the most complex and riskiest code of Phase 3. Its row in Settings, the caches'
clear, their size, the generations and "being kept" state it needed, the walks' second looks, case spellings and
completeness went with it, and quit no longer waits for a clear. Kept: the formats' folders and the removal of the
older ones (by each cache's own entries, never through a link), the facts' 100 MB limit, and both trims taking only
their own entries. The "left" items below about a clear no longer apply.

**Left, for the owner:**
- **A folder of entries swapped for a link between a walk's checks and its removals** could have matching files
  removed through the link. Closing it means walking and removing through open folder descriptors (`openat`,
  `unlinkat`): complex work for a case that needs someone swapping folders in the app's own Caches at that moment.
- **Shares look for a RAW's sidecars name by name**, as before the watch-based shortcut: four looks a RAW (once a
  request now, not two or three times). Trusting a share's listing would save them, at the risk of a stale SMB listing
  hiding a sidecar.
- **A size can count one entry twice** where HFS+ renames a write over an entry within the second a walk passes it.
- **A Quick Look fallback picture of a RAW isn't turned** though its version carries the sidecar's turn (older).

### Phase 5 (2026-12-13)

Built, each reviewed by Gemini 4 Neon (high) and GPT 6.3 Astra (high) in two rounds, with no blocker left:
- **Regression tests** for Phase 1's fixes: the undo fuzz changes tags and permissions too, and checks that items no
  operation was about keep their path and metadata, and that a tag or permission change changes only its items; a Save
  refused for a file written between its check and its write; a move whose copy can't be opened written out with its
  whole disk before the original goes, and the original kept where that fails.
- **Fixed sleeps** counted again by a stated rule (157, from 119; the old count, by the same rule, was 116), two in
  `PictureLoaderTests` turned into waits on the loader's work.
- **`MetricsTests`** checks what the design's lengths keep to (orders, limits, fits) in place of typing them again.
- **`accent.json`** holds only what its test reads, all 622 cases kept (32,349 lines to 18,664), and the test fails on a
  key it doesn't read.
- **`affected-tests.sh`** counts the types a source file extends, each part of a dotted name, under the quarter rule.
- **A release keeps a record of the tests it ran** (`build/logs/release-X.Y.Z-tests.txt`): each bundle's run and
  skipped, the real windows', a test skipped only where no run ran it, a missing results file named, the gates it ran
  with. `releases.md` says to read it.

Found on the way and fixed: `rawsAreReadByTwoReaders` took one reader's start for granted, and failed on a busy Mac
(docs/process/debugging.md). Controller decomposition stays opportunistic, as the phase said.

## Findings that stand, by phase

### Phase 0: do first (all small; crash, privacy and other people's data) — done, see above

| # | Finding (source) | Verdict | Sev | Rarity | Effort | Risk | Breaks decisions.md |
|---|---|---|---|---|---|---|---|
| A1 | RAW metadata read 4-wide in `DatesTaken.swift:158,190`, with no RAW gate. `OwnXMPReads.swift:10` records a crash with three such reads at once. (G) | **Investigated; don't gate.** The crash is a rare race inside Apple's RawCamera, not reproduced in about 1.4 million reads, 600 cold launches or 43 runs of the build that crashed, and the Previews thumbnails already enter the same RawCamera step four at a time. See [raw-reads-at-once/README.md](raw-reads-at-once/README.md). | Crit | Rare, unreproduced | — | — | — |
| A2 | Encrypted disk: (1) preview facts follow a symlink but check only the link's folder's volume (`PreviewFactsDiskStore.swift:300`); (2) an unknown encryption answer is taken as unencrypted (`PreviewDiskCache.swift:569`, `?? false`). (G) | Agree | High | Rare | S | Low | "Nothing read from an encrypted disk is kept on another disk" |
| A3 | Text Save: (1) put-back calls `replaceItemAt` on whatever is now at the path (`ViewerFile.swift:186`); (2) ordinary Save carries no expected version, so on shares another machine's version is replaced unseen. (C, widened) | Agree | High | Occasional on shares, rare locally | S | Low: one `stat` before the write | — (an unknown version, not unsaved edits) |
| A4 | Cross-disk move flush: `open` failing for any reason flushes the parent instead (`WriteServiceFileSystem.swift:214`), and the original is then deleted. Separately, the journal falls back to `fsync` after any `F_FULLFSYNC` failure (`FileWriteJournal.swift:261`). (C, widened) | Agree | Crit | Contrived (power cut) | S | Low | "A move to another disk deletes the original only once the copy is written out" |
| A5 | Permission and tag Undo compare the current kind with itself (`UndoPlan.swift:601,635`), and the records keep no kind (`UndoLog.swift:105,153`). A folder that replaced a file can get the file's mode, e.g. 0644. (G + C) | Agree. Not a race but a slip: the check does nothing. The harm is small and can be undone, so fix it in passing. | Low–Med | Rare | S | Low: `itemKind` is optional, so old histories still decode | — |
| A6 | Markdown opens any URL scheme on one click (`MarkdownLink.swift:25`); HTML blocks only four schemes (`ViewerWebPreview.swift:315`). (G) | Agree | Med (security) | Rare | S | Low | — |
| A7 | A single package extracted beside a same-named one becomes `App.app 2`, which is a plain folder (`CreateFolderOperation.swift:75`). (G) | Agree | Med | Occasional | S | Low | — |

### Phase 1: cheap correctness and hardening (a few days, a day of it tests) — done, see above

| # | Finding (source) | Verdict | Sev | Rarity | Effort | Risk |
|---|---|---|---|---|---|---|
| B3 | Recovery: if the source folder is gone, the staged only copy stays hidden. The user is told, but it isn't moved to a visible sibling (`CopyPasteRecovery.swift:395`). (G) | Partly | Med | Rare | S | Low |
| B4 | The Trash wrapper drops errno (EROFS, ENOENT, EACCES), so an Undo on a read-only disk stays on top of the stack (`TrashItem.swift`, `UndoExecution.swift:362`). (G) | Agree, minor | Low | Rare | S | Low–Med: error wording |
| B8 | A RAW render turn has no stall timeout, so one dead share stops sharp RAWs in every window (`PictureLoader.swift`). (G) | Agree. The turn is for memory (about 1 GB a render), so letting the next one go past a stuck one risks memory, not the crash. | Med | Rare | S–M | Low–Med |
| B9 | Markdown pictures in iCloud only are downloaded (`MarkdownImages.swift:61`), unlike HTML. (G) | Agree | Low | Occasional | S | Low |
| B10 | The filmstrip ring uses the system accent and the pill uses the Settings accent (`FilmstripView.swift:819` vs `:1005`). (G) | Agree | Low | Common with a custom accent | S | Low |
| B11 | Path-bar press through VoiceOver needs `NSApp.currentEvent` (`PathBarView.swift:98`), and a stale ⌘ can open a tab. The sidebar chevron ignores Reduce Motion. (G) | Agree; cheap under the VoiceOver decision | Low | Rare | S | Low |
| B12 | Native and archive hardening: `foldersize.c` buffer not zeroed and no `RETURNED_ATTRS`; no `ATTR_CMN_ERROR` in bulk reads; archive path budget ×3 for every byte; search of `/System` walks the Data volume; watch start `realpath` outside `BlockingWork`. (G) | Agree, minor | Low | Rare | S each | Low (`ATTR_CMN_ERROR` byte layout: Low–Med) |
| B13 | PDF find observers are not removed when the viewer goes mid-search, so the search runs on (`ViewerPDFView.swift`). (G) | Agree | Low | Occasional | S | Low |
| B14 | README "Anything you do, ⌘Z takes back" (`README.md:31`) and privacy.md (Undo is not in the journal; the preview and facts caches stay after eject) need correcting. (C) | Agree. "Universal search" is not in the README. | Low | Common | S | Low |

### Phase 2: speed (measure with `scripts/stalls.sh` and `scripts/frame-times.sh` before and after) — done but C11, see above

| # | Finding (source) | Verdict | Sev | Rarity | Effort | Risk |
|---|---|---|---|---|---|---|
| C1 | Minified single-line files are lexed and colored whole on the main thread, at open and on every key (`SyntaxColoring.swift:387`). (G) | Agree, the worst of the syntax-coloring items | Med (near-hang) | Occasional | M | Med |
| C2 | Search sort uses ICU compare and category in every comparison, on main, at each 0.12 s poll (`SearchResults.swift:166`). (G) | Agree | Med | Occasional | M | Low–Med: `search-sort.json` must still match |
| C4 | Grouped grid headers are laid out and redrawn on every scroll tick: `leadingInset` has no equality guard (`GroupHeaderView.swift:21`, `ItemGridPane.swift:171`). (G) | Agree | Low | Common | S | Low |
| C5 | Clipboard popover measures every item, with no early exit at 420 pt (`ClipboardMenuView.swift:134`). (G) | Agree | Low–Med | Rare (thousands copied) | S | Low |
| C6 | Whole menu bar rebuilt on every Viewer toggle, just for Rename's key (`MainMenu.swift:184`). (G) | Agree | Low | Common | S | Low |
| C7 | Per-file copy ticker: queue, timer and sync barrier, about 5–20 µs each. Plus per-root `assertItemsCanLeave`, not cached. (G, C's 1,000-file numbers) | Agree; Gemini over-rates it | Low | Common | S | Low |
| C8 | Watcher bursts: a string decoded and the timer reset per event; dedupe and deliver once per batch (`FSEventsFolderWatcher.swift:226`, `FolderWatches.swift:316`). (G) | Partly | Low | Occasional | S | Low |
| C9 | Previews cold path: two image sources per picture, two thumbnail-size redraws, no pre-probed path. (G) | Partly; the redraws are thumbnail-size, not full | Low | Common | M | Low |
| C10 | Waiting tabs wait 0.5 s on main per window when a share has stopped answering (`ExplorerWindows.swift:52`). (C) | Agree | Med | Rare | M | Med: tab order and the "folders gone" notice |
| C11 | Third-party sidecar probes: 24–28 `lstat` calls per picture shown (`XMPLookup.swift:44`); use `SidecarIndex`. (G) | Agree | Low (visible on shares) | Occasional | S–M | Low |
| C12 | Focus Peaking: about 100 MB transient memory and a scalar Sobel filter; vImage would fix it. (G) | Agree | Low | Occasional | S–M | Low |

### Phase 3: questions for the owner (each with my recommendation) — answered and built, see above

- **May a folder's listing say that a picture has no sidecar (C11, and the RAW turn today)?** It saves 4 looks a picture for XMP and 24 for other apps' sidecars, each a trip on a share, but is right only while the folder is watched and its listing current. Two ways: (a) the watch tells exactly when a pane's listing is current (stream confirmed live and its time compared, or the folder read since), withdrawing it on every stop, pause, failure and close: precise, but a state machine across `FolderWatches`, the panes and the listing cache; (b) each answer checks the folder's modified time against the listing's, one `stat` a picture instead of 28: simple and robust whatever the watch does, but a disk whose times are whole seconds (HFS+, FAT, some shares) can miss a sidecar made in the same second as the listing was read. Recommendation: (b), with the listing's time read before its entries, and a listing whose folder changed within two seconds of being read never trusted.

- **A "Clear cached previews" control.** It is a new setting, so it is the app's. Recommendation: yes, and say in privacy.md that previews stay after eject.
- **Flush the app state before renaming it into place.** Contrived, but it costs next to nothing. Recommendation: do it.
- **Preview facts keyed by `String` rather than `DiskPath` (Codex I4).** This also changes the cache's on-disk format, which the 3.x read rule applies to. Recommendation: do it with the next facts format change.
- **External-disk Trash watching from the disk's root (G).** Recommendation: leave until measured, as not pausing is deliberate.
- **Keep the folder view warm across Viewer trips (G).** Recommendation: leave; M effort, medium risk.
- **Compact path bar give-way order and the Compare header (C).** Cosmetic; the order was chosen on 2026-11-30.

The owner's answers, 2026-12-13:
- **C11, a listing saying a picture has no sidecar:** (b), the folder's modified time against the listing's, one look
  in place of up to 28, a listing whose folder changed within two seconds of being read never trusted.
- **A Clear Cached Previews control:** yes, in Settings, with a line in privacy.md that previews of a disk that isn't
  encrypted stay after it is ejected.
- **The app state flushed before it is renamed into place:** yes.
- **Preview facts keyed by `DiskPath`:** yes, now: caches are not held to the 3.x read rule (`docs/decisions.md`,
  "Caches are not held to the two decisions above", 2026-12-12), so the cache is rebuilt once.
- **External-disk Trash watching from the root, the folder view kept warm across Viewer trips, the compact path bar's
  order and the Compare header:** left as they are.
- **F of [preview-requests-and-shapes/](preview-requests-and-shapes/), a cache's older formats removed:** unblocked by
  the same entry.

### Phase 4: Previews at small sizes (C3), investigated before anything is built

Taken out of Phase 2 on 2026-12-12, as what Codex measured isn't what is felt.
- **What was measured:** Codex timed a filter key typed alone in Preview Rows at 64 pt, a maximized window, 3,000 items.
  The worst main-thread block for such a key was 143–151 ms, against 66–69 ms in List and 84–96 ms in Icons at 32 pt.
  That time is the redraw of every item on screen for the new list.
- **Why it isn't felt:**
  - Typed quickly, keys don't wait for it: from 500 items, a key with another waiting behind it isn't drawn (`ContentPaneController.coalescedFilterMinimum`).
  - Codex's folder held 235 empty JPEGs and 248 empty PDFs, which take the slower fallback path.
  - The previews coming in after the list is drawn is the pipeline working as meant, not this cost.

The phase does three things, in order:

1. **Measure and understand.**
   - Time a single filter key, and a burst, in Preview Grid and Rows at 64, 96, 128 and 160 pt.
   - Compare with Icons at the same sizes, in a screen-sized and a maximized window.
   - Use real pictures (the kitchen-sink folders of 1,000, 2,500 and 5,000) alongside a mixed folder.
   - Split the block into its parts (the list, layout, item views entered and reused, captions, badges, picture lookups), by `scripts/stalls.sh` and `scripts/frame-times.sh`, on demand.
2. **Question the smallest preview sizes.**
   Icons go from 32 to 128 pt and the preview views from 64 to 512 pt, so the two overlap from 64 to 128.
   - What do the preview views give at 64–128 pt that Icons doesn't?
     - Rows lays pictures out by their shape;
     - Grid draws each whole in a square;
     - captions are chosen, with a background;
     - sidecars are folded;
     - the facts (date taken, rating) are read for the layout and the filters.
   - Which of those still tells at those sizes?
   - What do Finder's Gallery, Photos and Lightroom offer as their smallest?
   - Should the preview views' smallest size rise (to 96 or 128), and should Icons stay the view for small pictures?
     A size change is the owner's to decide, and saved sizes below a new minimum need a rule.
3. **Decide with the numbers.**
   - If the smallest sizes change, measure again at the new smallest: the cost scales with the items on screen, so it may no longer show.
   - If it still shows, then fix the redraw.
     Codex suggested reusing matched indices and row keys, and moving the match onto a snapshot with a generation check.

Steps 1 and 2 were measured on 2026-12-12: [previews-at-small-sizes/](previews-at-small-sizes/).
- Rows at 64 pt costs about 1.5 times Icons at 32 pt a filter key, with Grid at 64 between them.
- At 128 pt both are within 15 ms of Icons.
- The time is spread over the items on screen; the list itself is 2–4% of it.

Step 3: the owner decided on 2026-12-13 that the smallest sizes of Preview Grid and Rows stay as they are (64 pt).
The redraw at those sizes was measured again on what was built since, and the captions' part of it tried (below). What
is left is the grid putting every item back at each key (about 30% of a key, and making and setting up the items about
20% more), which only updating the grid in place would cut; the owner set it aside on 2026-12-13 ("Let's skip 1").

Asked for by the owner on 2026-12-12, apart from the decision on sizes:
- **The preview views' captions fitted once per name and size, not at each draw.**
  - A filter key spends 12–17% of its time fitting captions in Rows and Grid, against 6–7% in Icons.
  - The Icons view keeps the names it has fitted (`IconLabelText`). A preview view's caption fits its name again each time it draws (`MarkedName.fitName`, from the caption's `draw`).
  - It helps at every size, not only the smallest. Measured before and after with `profile-filter-keys.sh` and `scripts/stalls.sh`.
  - Built and measured on 2026-12-13 as three parts, kept pictures of captions, kept measures of marked names, and
    marked names drawn as unmarked ones: together about 8–9% off a new letter in Rows and Grid at 64 pt, for 80 to
    95 MB more memory and a second cache. The owner kept the third alone ("keep part 3 only, drop the rest"), which
    stops a name moving as a filter marks it: [previews-at-small-sizes/](previews-at-small-sizes/).

Built apart from the decision on sizes, 2026-12-13, after the owner tried Rows at 64 pt and found previews slow after a
filter and movies changing shape: [preview-requests-and-shapes/](preview-requests-and-shapes/). Previews of the items a
filter took out are no longer made, a filter checks no preview kept again, shapes learned from previews are kept for the
reading of the folder, and a movie is laid out 16:9 until its shape is known.

### Phase 5: tests and tooling — done, see above

- **A regression test with each fix above**:
  - Undo fuzz with tag and permission actions, and the invariant "unrelated ids keep their path and metadata";
  - Save with a delayed write into the gap (the seam in `ViewerSaveWindowTests`);
  - the A4 flush on an unreadable file;
- **The fixed-sleep count is now about 147** against the 119 in tech-debt. Update the count. Convert `PictureLoaderTests.swift:711,723` to the existing `workCount` and `drainMainQueue` pattern.
- **`accent.json`** (32,349 lines; Electron metadata; asserts 9–10 of 41 keys): strip the keys never read. Cutting cases needs the owner's yes.
- **`MetricsTests`** mirrors the constants by reflection: replace it with invariants.
- **`affected-tests.sh`**: count extended types in source files too, still under the 25% rule.
- **A release record of which gated suites ran** (GUI, FAT/exFAT/HFS images, large files). (C)
- **Controller decomposition**: opportunistic only, as Codex says, not a project of its own.

## A1 investigated: do RAW reads at once crash?

No: see [raw-reads-at-once/README.md](raw-reads-at-once/README.md). The crash was a rare race inside Apple's RawCamera, not reproduced in about 1.4 million reads, 600 cold launches or 43 runs of the build that crashed. Date Taken is left ungated, and the Previews facts reader reads RAWs with two readers since.

## Considered, not worth doing

The test: does a change that really happens lose something Undo or the Trash can't bring back?
These findings are real in the code but pass only on paper.

An item does change identity while looking the same, constantly, but nearly always it is still the same thing to the user:
- apps save by writing a new file and renaming it over the old (TextEdit, Xcode, VS Code, Photoshop, every document app);
- `git checkout` deletes and recreates files under the same names;
- sync clients (iCloud, Dropbox, Drive) replace files on download;
- builds recreate their folders (`rm -rf build && make`).

A strict file-id check turns these into refusals far more often than it catches a real swap.
File ids also aren't guaranteed to stay the same on SMB shares or FAT-formatted disks across a remount, which is where most of these races would need to happen.
The one identity case kept is A3: another Mac editing the same file on a share, which the watcher can't see.

| # | Finding (source) | What has to line up | What is lost if it does |
|---|---|---|---|
| B1 | Permanent Replace checks a count and the folder's identity, not a list of every item (`ReplacedItem.swift:93`). (C, G) | A folder Replace on a disk with no Trash (in practice a share); the delete-for-good question open; something writing inside that exact folder in those seconds; and the change one-in, one-out, since an item added or removed is caught by the count. | A file inside a folder the user chose to replace, most likely a newer save of a file being replaced anyway. Finder does no check at all here. |
| B2 | Replace: a name taken after the old item was trashed goes back to the question instead of a visible numbered name (`StagedPlacement.swift:225`). (G) | Another program creating the same name in the moment between the Trash and the place. | Nothing: the user is asked again. |
| B5 | Undo numbers a name taken mid-run without asking (`WriteCoordinatorUndo.swift:181`, `UndoExecution.swift:595`). (G, widened) | A name taken during a long Undo. | Nothing: the item comes back under a numbered name. |
| B6 | A failed journal quarantine rename is ignored (`FileWriteJournal.swift:179`). (C) | A journal the app can't read, and then a rename in its own folder failing. | The unreadable copy may be written over by the next write, but the app couldn't read anything from it anyway. |
| B7 | The thumbnail version is `mtime:size` with no inode (`FileThumbnailService.swift:302`). (C) | A different picture arriving under the same name with its date kept (`rsync -a`, `cp -p`, unzip) and the same size to the byte. | A stale thumbnail until the file changes again. |
| U2 | Undo's relaxed identity for plain folders. (C) Codex reproduced a folder that replaced the original being moved. | Something replacing the moved folder at its new place before ⌘Z. | Nothing: the wrong folder is moved, and that move can be undone. An exact id would refuse Undo on shares and FAT disks whose ids change across a remount. |
| U5 | Deep folder stamps for Undo. (G) | A change deep inside a folder between the action and ⌘Z. | Nothing: the Trash brings the folder back; a deep walk would be slow on shares. |
| R4 | Recovery with a known disk mismatch. (C) | A leftover on another disk whose hidden name ends in the same 8–12 random hex digits. | Practically impossible: those names gate every action. |

## Claims I disagree with, and why

| Claim | Why not |
|---|---|
| G: Viewer discards Vision results each step | Faces are kept per file and handed between slots (`PictureSlot.swift:1311`), and scoring is capped app-wide. |
| G: Convert Images pins 300–500 MB of outputs | Bounded to 4 waiting outputs, 2 for AVIF (`ConvertImagesOperation.swift:104`). |
| G: folder sizes wake every window at 50 Hz | The drain runs on main every 20 ms, but windows are told at most every 0.5 s (`WindowFolderSizes.swift:44`). Low. |
| G: hard links double-counted | Already documented (`behavior/file-operations.md:133`), under "Folder sizes are best effort". |
| G: 128 KB ZIP buffer per file; ICU collators leaked; folder-size join parks a thread | Trivial, or not true: the only collator is a `static let`, and the join blocks nothing. |
| G: List reload to the end on insert | `reloadData(forRowIndexes:)` touches only the rows AppKit holds. |
| G: wide CSV measures every column | Measures the 4 longest of 200 sampled fields per column. |
| G: Finder ZIP `__MACOSX` gives a false "left out" | Probably not: libarchive's Mac extensions fold those entries into their items first. Settle it with one `#expect(note == false)`. |
| G: goldens over the 10-random-case cap | None found over 10. |
| G: 40 filesystem test doubles | About 31 conformances, mostly small probes. The six full in-memory file systems are in tech-debt. |
| G: iCloud download through alias resolution | Reads only the small alias file. |
| G: path bar 250 ms, private view-class matching, Increase Contrast, `ResponseCache` coalescing, Trash watches not pausing | Already weighed and left (tech-debt, battery.md). |
| G: "Critical" and "High" labels on U1, U2, R2, R3, R6, the quit trim | Recoverable, contrived or minor (see the tables). |
| C: three release blockers | None meets the reviews.md bar. A3 is kept at its real level; the permanent Replace race (B1) is dropped. |
| C: recovery mismatch (R4); journal state stale after a failed folder flush | The random hex names gate R4. A superset in the journal is harmless. |
| C: VoiceOver audit "before broad distribution" | decisions.md: VoiceOver is not a target, and cheap fixes are taken. So B11 only. |
