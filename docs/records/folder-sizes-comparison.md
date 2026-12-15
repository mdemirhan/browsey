# Folder sizes after the app's writes: three designs compared

The three designs, each complete after four rounds of review by Gemini Neon and ChatGPT Astra:

1. [Reuse](folder-sizes-reused.md): an automatic measurement takes the sizes still stored instead of walking them; a write forgets less; deletes keep adjusting in place.
2. [Update in place](folder-sizes-updated.md): every write updates the stored sizes item by item, forgetting only what it can't describe; measurements walk fully, as today.
3. [Forget only](folder-sizes-forget-only.md): every write only forgets, deletes included; the delete arithmetic goes; automatic measurements reuse as in design 1.

The owner chose design 1, Reuse (2026-12-15). Before it is built, the restamp pass is timed on a full home folder and at 500,000 stored sizes, and a large flat folder is measured beside the home folder.

## Size

| | Lines added | Lines removed | Tests |
|---|---|---|---|
| 1 Reuse | 350–500 | — | 450–600 |
| 2 Update in place | 1,050–1,500 | — | 1,200–1,500 |
| 3 Forget only | 320–450 | about 450 | 350–450 new; 600–700 removed or rewritten |

## Scores

Agreed criteria and scale in the round 5 brief: complexity (what exists once built), practicality (confidence in building it as designed), what most people experience (default setup with the Info panel closed, counting most; Info panel open), robustness (what a fault leaves: a size measured again, or a wrong one stored silently), maintainability (what the next person adding a write must get right). 5 excellent, 3 a real trade-off, 1 a serious disadvantage; ties allowed; no totals.

Final scores after the exchange round (Claude / Gemini / Astra):

| Criterion | 1 Reuse | 2 Update in place | 3 Forget only |
|---|---|---|---|
| Complexity | 3 / 3 / 3 | 1 / 1 / 2 | 4 / 4 / 4 |
| Practicality | 4 / 4 / 4 | 2 / 2 / 2 | 4 / 4 / 4 |
| Default setup (Info panel closed) | 3 / 3 / 3 | 4 / 4 / 4 | 2 / 2 / 2 |
| Info panel open | 5 / 5 / 4 | 3 / 3 / 4 | 4 / 4 / 3 |
| Overall experience | 3 / 3 / 3 | 4 / 4 / 4 | 2 / 2 / 2 |
| Robustness | 4 / 4 / 4 | 2 / 2 / 3 | 5 / 5 / 5 |
| Maintainability | 3 / 3 / 3 | 2 / 2 / 2 | 4 / 4 / 4 |

All three reviewers rank 1, 3, 2 and recommend design 1.

## What each design does to the common writes

With the folder above measured and the write finished normally:

| Write | 1 Reuse | 2 Update in place | 3 Forget only |
|---|---|---|---|
| Delete, move to Trash | adjusted at once | adjusted at once | forgotten |
| Paste or Duplicate a file | forgotten | updated at once | forgotten |
| Paste or Duplicate a folder | forgotten | old size with the ring, then updated | forgotten |
| Rename | folders above kept | kept, sizes moved | forgotten |
| Move within a disk | forgotten | updated, sizes moved | forgotten |
| New Folder, New File | forgotten | updated at once | forgotten |
| Tags, Locked, Hidden | kept | kept | kept |
| Refresh a folder inside | folders above adjusted | adjusted | folders above forgotten |
| Merge, a write failed or stopped | forgotten | forgotten | forgotten |

"Forgotten" means: with the Info panel closed, Calculate size, and a full walk when clicked; with it open (home folder and bundles), a short reusing walk in designs 1 and 3, a full walk in design 2.

## Where the reviewers still differ

- Astra scores design 2's complexity 2 and robustness 3 (a coherent effects model, bounded pending state, credible fallbacks); Claude and Gemini 1 and 2 (five interlocking mechanisms; a misreported effect is a silent wrong total).
- With the Info panel open, Astra scores design 1 a 4 until the restamp pass is measured on a full home folder, design 2 a 4 for instant large renames and moves, design 3 a 3 for the walk after every delete; Claude and Gemini 5, 3, 4.

## What the scores don't show

- **A large flat folder** (Astra): deleting one photo from a folder of 100,000 files and few folders. Reuse skips folders, not files, so design 3 lists all 100,000 again; designs 1 and 2 adjust at once. Measure such a folder beside the home folder.
- **`~/Library` drifting through a long session** (Gemini): today a write under `~` happens to walk all of it, catching caches, Mail and Xcode changing. In designs 1 and 3, `~/Library`'s stored size is reused until someone asks for `~`'s size. Within the best-effort trade-off, but a change from today.
- **The restamp on the main thread** (both): `FolderSizeJobs` runs on the main thread, so design 1's restamp pass does too; measure it at 176,000 folders and at 500,000 before building it inline.
- **Variants**: design 1 with its optional in-place additions for New Folder and plain new files (70–140 lines) keeps more sizes with the Info panel closed (its default-setup score toward 4) with none of design 2's machinery; design 3 with the store moving renamed and trashed folders (100–170 lines) avoids walking a large trashed or renamed folder again (Info panel open toward 5), but still forgets after every delete.

## What would change the recommendation

- **Design 3 first**: the smallest, most robust folder-size code valued above the size staying shown after a delete with the Info panel closed; or the restamp pass turning out too slow to run inline.
- **Design 2 first**: sizes staying shown in the status bar through every common write, for people who measure large working folders and keep the Info panel closed, valued above three times the code, coupling to every write, and walks no one asked for.
