# Gemini and Codex reviews, checked against the code (2026-12-12)

Condensed on 2026-12-16 to the findings not taken and why. The full record, with what was built in each phase, is in git history at commit 38f234de, as `docs/records/outside-reviews-2026-12-12.md`.

Every claim in both reviews was checked against HEAD `7cd09d92` by reading the code. Levels follow [process/reviews.md](../process/reviews.md).
Neither review found a release blocker at the repository's own bar. The one possible exception, RAW reads at once (A1), could not be reproduced and was left ungated ([raw-reads-at-once/README.md](raw-reads-at-once/README.md)).

## What was built

- **Phase 0 (A2–A7):** the encrypted-disk rule for preview facts, Save refusing a version written since, the cross-disk move's flush, Undo's kind check for permissions and tags, a link of another scheme asked about, an extracted package numbered "Tool 2.app".
- **Phase 1 (B3–B14):** recovery's numbered name, the Trash wrapper's errors, the RAW render turn's 20 s stall limit, small hardening of the native and archive code, the README and privacy.md corrected.
- **Phase 2 (C1–C12 but C11):** long minified lines shown without colors, the search sort, grouped headers, the clipboard popover, Rename's key, the watcher's bursts, the previews' cold path, the launch's waiting tabs, Focus Peaking.
- **Phase 3:** the owner's answers. Sidecars looked for by the folder's names, later replaced by the listing passed to the looks ([sidecar-lookup.md](sidecar-lookup.md)); the app's state written out before its rename; preview facts told apart byte by byte; each cache's folder named with its format ([preview-requests-and-shapes/](preview-requests-and-shapes/README.md), F). Clear Cached Previews was built, then taken out the same day: the owner had no concern with previews kept after an eject, and it was the riskiest code of the phase.
- **Phase 4:** whether Preview Grid and Preview Rows cost too much at their smallest sizes ([previews-at-small-sizes/](previews-at-small-sizes/README.md)). Codex's 143–151 ms filter key in Rows at 64 pt isn't felt: typed quickly, a key with another waiting behind it isn't drawn from 500 items (`ContentPaneController.coalescedFilterMinimum`), and its folder held empty JPEGs and PDFs. The owner kept the smallest sizes at 64 pt (2026-12-13) and set aside updating the grid in place.
- **Phase 5:** regression tests for the fixes, the fixed sleeps counted by a stated rule, `MetricsTests` as invariants, `accent.json` cut to what its test reads, `affected-tests.sh` counting extended types, a release's record of the tests it ran.

## Considered, not worth doing

The test: does a change that really happens lose something Undo or the Trash can't bring back?
These findings are real in the code but pass only on paper.

An item changes identity while looking the same constantly, and nearly always it is still the same thing to the user: apps save by writing a new file and renaming it over the old, `git checkout` deletes and recreates files, sync clients replace files on download, builds recreate their folders.
A strict file-id check turns these into refusals far more often than it catches a real swap.
File ids also aren't guaranteed to stay the same on SMB shares or FAT disks across a remount, which is where most of these races would need to happen.
The one identity case kept is A3: another Mac editing the same file on a share, which the watcher can't see.

| # | Finding (source) | What has to line up | What is lost if it does |
|---|---|---|---|
| B1 | Permanent Replace checks a count and the folder's identity, not a list of every item (`ReplacedItem.swift`). (C, G) | A folder Replace on a disk with no Trash; something writing inside that folder in those seconds, one in and one out. | A file inside a folder the user chose to replace. Finder does no check at all here. |
| B2 | Replace: a name taken after the old item was trashed goes back to the question (`StagedPlacement.swift`). (G) | Another program making the same name between the Trash and the place. | Nothing: the user is asked again. |
| B5 | Undo numbers a name taken mid-run without asking (`WriteCoordinatorUndo.swift`, `UndoExecution.swift`). (G) | A name taken during a long Undo. | Nothing: the item comes back under a numbered name. |
| B6 | A failed journal quarantine rename is ignored (`FileWriteJournal.swift`). (C) | A journal the app can't read, then a rename in its own folder failing. | The unreadable copy may be written over; the app couldn't read it anyway. |
| B7 | The thumbnail version is `mtime:size` with no inode (`FileThumbnailService.swift`). (C) | A different picture under the same name with its date kept and the same size to the byte. | A stale thumbnail until the file changes again. |
| U2 | Undo's relaxed identity for plain folders. (C) | Something replacing the moved folder at its new place before ⌘Z. | Nothing: the wrong folder is moved, and that can be undone. An exact id would refuse Undo on shares and FAT disks. |
| U5 | Deep folder stamps for Undo. (G) | A change deep inside a folder between the action and ⌘Z. | Nothing: the Trash brings the folder back; a deep walk would be slow on shares. |
| R4 | Recovery with a known disk mismatch. (C) | A leftover on another disk whose hidden name ends in the same 8–12 random hex digits. | Practically impossible: those names gate every action. |

Left after the phases were built, each weighed and set aside:

- **A linked sidecar's turn reaches the previews' cache.** It needs an XMP sidecar that is a link to an encrypted disk; what is kept is one orientation value, and the fix runs through the thumbnail pipeline.
- **A tag change's record takes the item's kind after the whole batch is written.** It needs an item replaced by another kind during one tag write; the fix changes `FinderTags`' result type.
- **Link facts kept by earlier versions stay in the facts store.** They are no longer read and go as the store trims; a purge would read every folder's facts again once.
- **A file a folder-size walk left out on a read error can be subtracted from a total that never held it**, if it later becomes readable and is deleted. A remeasure puts it right.
- **Each RAW render starts a 20 s timer task that isn't cancelled when the render ends.** It holds the loader weakly and does nothing for a turn already given back.
- **A cache folder swapped for a link between a trim's checks and its removals** could have matching files removed through the link. Closing it means `openat` and `unlinkat` throughout, for someone swapping folders in the app's own Caches at that moment.
- **Shares look for a RAW's sidecars name by name.** Trusting a share's listing would save the looks, at the risk of a stale SMB listing hiding a sidecar.
- **A size can count one entry twice** where HFS+ renames a write over an entry within the second a walk passes it.
- **Asked of the owner and left (2026-12-13):** watching an external disk's Trash from its root, the folder view kept warm across Viewer trips, the compact path bar's order and the Compare header.

## Claims I disagree with, and why

| Claim | Why not |
|---|---|
| G: Viewer discards Vision results each step | Faces are kept per file and handed between slots (`PictureSlot.swift`), and scoring is capped app-wide. |
| G: Convert Images pins 300–500 MB of outputs | Bounded to 4 waiting outputs, 2 for AVIF (`ConvertImagesOperation.swift`). |
| G: folder sizes wake every window at 50 Hz | The drain runs on main every 20 ms, but windows are told at most every 0.5 s (`WindowFolderSizes.swift`). |
| G: hard links double-counted | Already said in behavior/file-operations.md, under "Folder sizes are best effort". |
| G: 128 KB ZIP buffer per file; ICU collators leaked; folder-size join parks a thread | Trivial, or not true: the only collator is a `static let`, and the join blocks nothing. |
| G: List reload to the end on insert | `reloadData(forRowIndexes:)` touches only the rows AppKit holds. |
| G: wide CSV measures every column | It measures the 4 longest of 200 sampled fields per column. |
| G: Finder ZIP `__MACOSX` gives a false "left out" | Probably not: libarchive's Mac extensions fold those entries into their items first. |
| G: goldens over the 10-random-case cap | None found over 10. |
| G: 40 filesystem test doubles | About 31 conformances, mostly small probes. The six full in-memory file systems are in tech-debt. |
| G: iCloud download through alias resolution | It reads only the small alias file. |
| G: path bar 250 ms, private view-class matching, Increase Contrast, `ResponseCache` coalescing, Trash watches not pausing | Already weighed and left (tech-debt, battery.md). |
| G: "Critical" and "High" labels on U1, U2, R2, R3, R6, the quit trim | Recoverable, contrived or minor. |
| C: three release blockers | None meets the reviews.md bar. A3 is kept at its real level; the permanent Replace race (B1) is dropped. |
| C: recovery mismatch (R4); journal state stale after a failed folder flush | The random hex names gate R4. A superset in the journal is harmless. |
| C: VoiceOver audit "before broad distribution" | decisions.md: VoiceOver is not a target, and cheap fixes are taken. So B11 only. |
