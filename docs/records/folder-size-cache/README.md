# Folder sizes kept: a tree of names against a dictionary of paths (2026-12-12)

`FolderSizeCache` keeps every folder size measured while the app runs, with no cap: about 176,000 for a home folder, a million or more for a large disk.
Until `6eb747fa` (2026-12-12) it kept them in a dictionary from each path to its size, with a set of the paths directly inside each folder to walk down from it.
`6eb747fa` keeps them as a tree of folder names in a few large blocks of memory (an arena), at the cost of about 600 more lines of code.
It was measured the same day against the dictionary it replaced, to know whether its code was worth it, and the owner kept it for what it saves.
In short: a sixth of the memory, storing 3.3 times as fast, one lookup about a quarter to a third slower, and the lookups the views make about a fifth faster.

What each part of the arena is for is in the comment at the head of `Sources/BrowseyFileSystem/FolderSize/FolderSizeCache.swift`.

## How it was measured

- Both caches were copied into a throwaway Swift package:
  the one before (`git show 6eb747fa^:Sources/BrowseyFileSystem/FolderSize/FolderSizeCache.swift`, its class renamed `OldFolderSizeCache`) and the one after, unchanged.
  `Types.swift` has trimmed copies of `FolderSizeStats`, `FolderSizePartial` and `DiskPath`, the only types they use.
- Release build (`swift build -c release`), each cache and size in a process of its own, three runs each, the two caches taking turns.
  The numbers below are the medians of the three.
- The folders are a made-up tree shaped like a home folder, the same for every run (`buildTree`, a fixed seed), under `/Users/alex`.
  Names are 5 to 40 bytes, mostly short (16.8 bytes on average), with about 2% longer, up to 255;
  a quarter are names a home folder has (`Library`, `node_modules`, `com.apple.Safari`…), some are words with spaces, a few are UUIDs;
  4% have an accented letter (composed or decomposed, about half each) or two Chinese characters.
  A folder with folders inside has a few of them, up to 40, or, for 7%, 20 to 400, as caches and `node_modules` have;
  how many folders lie under each is split unevenly between them.
  At 1,000,000 folders the paths are 163 bytes on average (695 at most) and 10 folders deep (14 at most, 90% between 4 and 12), and two thirds of the folders hold none.
- The folders are stored in the order the walker hands them over, each after the folders inside it, each path made as a new string from the tree's bytes and dropped after it is stored, as the walker's are.
  So whatever a cache keeps of a path is its own.
- Memory:
  - **in use**: what `malloc_zone_statistics` says is allocated, after storing every folder less before;
  - **footprint**: the process's `phys_footprint` (`task_info`, `TASK_VM_INFO`), after storing every folder less before, each read after `malloc_zone_pressure_relief`, so what is free and can be given back isn't counted.
  `footprint` and `heap` on a run paused after storing a million (`Bench old 1000000 30`) agreed: 906 MB and 428 MB of footprint, against 336 MB with nothing stored (`Bench none`), so 570 MB and 92 MB for the caches.
  MB here are 1,048,576 bytes.
- Time, after the memory was read:
  - **storing**: every folder, once;
  - **get**: every folder once, in the order they were stored, with the strings made before the clock starts;
  - **listing probe**: every folder once, the folders of each folder one after another, as a listing asks.
    The arena answers with `forEachPresent`, as `FolderSizeJobs.probeMany` does;
    the dictionary with a `get` for each, as `probeMany` did before.

## Results

| Folders | Cache | In use | Footprint | A folder (in use) | Storing | get | Listing probe |
|---|---|---|---|---|---|---|---|
| 100,000 | dictionary | 50.6 MB | 70.8 MB | 530 bytes | 169 ms | 23.2 ms | 21.0 ms |
| 100,000 | arena | 8.0 MB | 10.0 MB | 84 bytes | 45 ms | 30.2 ms | 16.0 ms |
| 176,000 | dictionary | 73.3 MB | 89.9 MB | 436 bytes | 278 ms | 48.6 ms | 41.2 ms |
| 176,000 | arena | 13.0 MB | 15.8 MB | 77 bytes | 86 ms | 60.0 ms | 32.2 ms |
| 1,000,000 | dictionary | 506.9 MB | 571.8 MB | 531 bytes | 1,979 ms | 316.6 ms | 288.5 ms |
| 1,000,000 | arena | 85.0 MB | 92.6 MB | 89 bytes | 605 ms | 429.3 ms | 240.0 ms |

- Memory: 5.6 to 6.3 times less in use, 5.7 to 7.1 times less footprint.
- Storing: 3.8, 3.2 and 3.3 times as fast.
- One `get`: 30%, 23% and 36% slower, 0.43 µs against 0.32 µs at a million.
  The arena hashes a path one name at a time and follows a node for each, where the dictionary hashes the whole path once.
- The listing probe: 24%, 22% and 17% faster, 0.24 µs a folder against 0.29 µs at a million.
  `forEachPresent` keeps the folder it last found, so each folder of a listing is found by hashing its own name only.
- The runs differed little: the memory in use not at all, the footprint by 2.5 MB at most, the times by up to 18% between the fastest and the slowest of three, which the medians smooth.

## Where the memory went

From `heap` on the paused runs of a million (the tree's own arrays, the same in both, left out).

The dictionary, 507 MB:

| What | Objects | MB | Each |
|---|---|---|---|
| Path strings | 1,323,805 | 278 | 220 bytes |
| The dictionary of sizes | 1 | 160 | 2^21 buckets of 80 bytes |
| The sets of children | 323,809 | 48 | 157 bytes |
| The dictionary of the sets | 1 | 20 | |

- Of the strings, 1,000,000 are the paths stored, each a string of its own (163 bytes on average, 220 with the string's header and malloc's rounding up).
  The other 323,805 were made by `link`, which makes the path of the folder holding each one as the key of that folder's set of children: one for each folder that holds another.
- A bucket of the dictionary of sizes holds the key, a string of 16 bytes, and a `FolderSizeStats` of 64.
  The dictionary doubles when three quarters full, so a million sizes are in 2,097,152 buckets, under half of them used.

The arena, 87 MB (85 MB of them counted in use, as the first block of nodes and of names are allocated when the cache is made, before the measurement starts):

| What | Blocks | MB |
|---|---|---|
| Nodes, 64 bytes each | 62 | 62 |
| Names | 17 | 17 |
| Hash buckets, 4 bytes each | 1 | 8 |

- 1,000,003 nodes: the million folders, `/Users` above them, and the two roots, one for paths that begin with `/` and one for those that don't.
- 16 MB of names, in 17 blocks of 1 MiB, as a name is never split between two blocks.
- 2,097,152 buckets, as the table also doubles when three quarters full.

## What could skew it

- **Path length.**
  The dictionary's cost grows with the length of the paths, which it keeps whole, twice for a folder holding another;
  the arena keeps each name once.
  At 176,000 folders, with paths of 125 bytes on average, the dictionary took 436 bytes a folder, against 531 at a million with 163;
  the arena 77 and 89.
  A disk with shorter paths saves less, one with longer ones more.
- **Fragmentation.**
  The footprint is more than what is in use, by 13% for the dictionary at a million and 9% for the arena, from what malloc keeps around what it hands out.
  A long session that stores and forgets may leave more of it than one run that only stores.
- **Doubling.**
  Both hash tables double when three quarters full, so the cost a folder moves in steps:
  just past 786,432 folders the dictionary of sizes goes from 84 MB to 168 MB at once, and the arena's buckets from 4 MB to 8 MB.
  The sizes compared fall at different points of those steps.
- **The machine was busy.**
  The runs were made on the owner's Mac (macOS 27.2.1, Apple silicon) with a load average of about 20 from other work.
  The memory doesn't depend on it;
  the times are rough, and only their ratios are worth reading.
- **Only storing and looking up were measured.**
  Deleting, forgetting what is inside a folder, the arena's compaction of its names and `removeAll` were not.
  The arena's tests guard that deletions in a wide folder stay linear and that compaction gives memory back.
- **A made-up tree.**
  Its shape was chosen to look like a home folder's, not read from one.

## Running it again

- Make a Swift package with an executable target `Bench` (`swift-tools-version:5.9`, macOS 13) whose sources are:
  - `main.swift` and `Types.swift` from this folder;
  - `OldFolderSizeCache.swift`: `git show 6eb747fa^:Sources/BrowseyFileSystem/FolderSize/FolderSizeCache.swift`, with `public final class FolderSizeCache` renamed `public final class OldFolderSizeCache`;
  - `NewFolderSizeCache.swift`: `Sources/BrowseyFileSystem/FolderSize/FolderSizeCache.swift` as it is.
- Build with `swift build -c release`.
- Usage: `Bench <old|new|none> <folders> [pause seconds]`.
  It prints one line of JSON: the memory, the times, and the tree's shape.
  `none` makes the paths and stores nothing, for the baseline.
- With a pause it stops after storing, before the lookups, so `heap <pid>` and `footprint <pid>` can be run on it.
- The environment variables `MAXD`, `SIGMA`, `CONT` and `WIDE` change the tree's depth, how unevenly folders are split, how many each holds, and how many are wide.
- The runs here were three of each of `old` and `new`, taking turns, at 100,000, 176,000 and 1,000,000 folders.
