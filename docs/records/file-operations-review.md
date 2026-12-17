# File operations review

Condensed on 2026-12-16. The full review, with each finding's scenario, probe and proposed fix, is in git history at commit 38f234de, as `docs/records/file-operations-review.md`.

**What was reviewed.**
Copy, cut and paste (move), duplicate, Replace, rename, batch rename, New Folder, Move to Trash, Delete Immediately, Empty Trash, the write journal and crash recovery; Undo and Redo were left out.
Four independent reviews drove the real engine with probe tests on real disk images: APFS, case-sensitive APFS, HFS+, exFAT, FAT32 and a read-only HFS+ (macOS 27, where exFAT and FAT32 are FSKit volumes).
Not covered: a real SMB or NFS share, iCloud placeholders, a disk ejected mid-copy, and Empty Trash run for real.

**What was fixed, each with tests.**
- H1: Delete Immediately no longer walks into a disk mounted inside the folder.
- H2: `._` companions picked beside their items no longer strip the items' attributes on a move.
- M1–M9: a Replace into a folder that allows adds but not removals, Move to Trash of precomposed names on FAT32, name length counted in UTF-16 units, the hidden temporary name on `._`-file disks, hidden copies left in a folder that refuses removals, a catastrophic regular expression in Rename, a read-only disk taken for one with no Trash, a disk gone while "delete for good?" is open, and a journal entry whose folder no longer exists.
- Since then, L4 (a tree whose paths pass 1,024 bytes), L5 (Stop inside one folder deleted for good), L10's second half (an entry this build can't read is kept), L16 (a batch rename's names checked) and L18 ("was deleted" said when the old item was) are fixed too.

**Checked and found right.** `renameExclusive` never replaces, on all five disk types (exFAT takes the lstat-then-rename fallback); no Replace path ends with neither item in place; a full disk leaves nothing partial; FAT32's 4 GB limit fails at once; a read-only disk refuses every write cleanly; links are copied, renamed and trashed as links; a folder can't go into itself; batch rename's swaps, chains and cycles are right everywhere.

**Open.** The low findings left (L1–L3, L6–L9, the rest of L10, L11–L15, L17) are in [state/known-issues.md](../state/known-issues.md) where people can see them, and in [state/tech-debt.md](../state/tech-debt.md) where they can't.
L1, L2 and L13 share a cause, the app's case fold against the disk's, which [plans/file-name-type.md](../plans/file-name-type.md) takes up.
