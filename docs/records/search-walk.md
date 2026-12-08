# The search walk

How a search reads the disk, in what order it asks an item's conditions and what each costs, and the time limits of a regular expression in a search and in batch rename.

> This file records how a search walks the disk and why; it binds nothing. The owner's decisions are only in [docs/decisions.md](../decisions.md).

What the person meets is in [behavior/names-and-search.md](../behavior/names-and-search.md).

## The walk

- A search runs in the app on 4 threads (`Sources/CBrowsey/search.c`, `WalkSearchRuntime`): each lists its folder with `readdir`, which reads the folder's own entries and not the items, and hands each name to the search's matcher (`SearchNameMatch`).
- `readdir` and not `getattrlistbulk`: `getattrlistbulk` reads each item's attributes, which a search needs of none but those it finds, and made the walk 10–25% slower, and slower still on more threads.
  The hidden flag is read only of an item that matched and of a folder when it is opened.
- 4 threads, as the folder-size walk: 8 gained nothing overall and were slower on `/Applications` and `/usr`.
- Regex is `NSRegularExpression`, one for each thread (one shared made them wait on each other), as the highlight and batch rename use it: its syntax is ICU's.
  Rust's regex engine was weighed and left out: it would take a tenth off Regex searches of `/System/Library` at the cost of a Rust library to build or check in.

## The order the walk asks the conditions in

The walk checks the conditions in the order of what each costs, the cheapest first, so that what costs most is asked of the fewest items and the search as a whole costs least:

1. a folder left out by its name, before anything else is asked of it;
2. the name, matched from the bytes its folder lists;
3. a category, an extension and whether it is a link, a file or a folder, from the same entry;
4. the kind the system calls it, asked once for each extension (a file without one each time), as the Kind column asks it;
5. the one `fstatat` the walk makes of an item it keeps, which gives size, permissions, owner, locked, only in the cloud and the dates modified and created;
6. Finder's flags, which say whether it is an alias, and for nearly every item whether it is broken (a link is followed and an alias resolved only for one);
7. Date Added;
8. one list of the item's attribute names, which says whether it has the marks of a download (`is:downloaded`, `from:`), tags (`tag:`, `color:`, `is:tagged`) or a date last opened at all, what it tells alone first and then the reads of the tags, the date last opened and where from, each only of an item that has it;
9. `access` to run and then to write, and last an empty folder, opened.

Each is asked only for a search that has it.
A choice's attributes (`is:link,alias`) are asked in the same order, stopping at the first an item has, so `is:link,alias` asks no alias of a link.
The order was set by measuring each, warm, on an M-series Mac: the alias check, once through its URL at 7 µs, is one call of about 2, and the date added at about 3 µs costs less than the list at 3.5 and the reads it leads to.

## What the cloud, download, owner and broken conditions cost

Each was measured first, warm, on an M-series Mac, against the walk's own cost of about 3 to 5 µs an item (its listing and its `fstatat`).

- `is:cloud` (`SF_DATALESS`) and `owner:` are free, from the walk's `fstatat`.
- `ext:none` is told from the name.
- `is:downloaded` and `from:` come from the list of attribute names the tags already read (about 3.5 µs, shared), and `from:` reads the addresses only of an item that has them.
  Telling `is:downloaded` from the list costs about a third of asking for the quarantine mark itself (12 to 13 µs), even for an item that has none.
- `color:` is the same read as the tags.
- `is:broken` follows a link once and resolves an alias without mounting anything, about 90 µs, only for an alias.

## A pattern too slow for a search

A regular expression that takes more than 50 ms of its thread on one name ends the search (`SearchNameMatch.timePerName`).
Its time is read only once a match has reported its progress 256 times, as reading the clock costs as much as matching a name.

## Narrowing results as typed

Text that only narrows the results on screen narrows them once the keyboard has been still for 0.15 s (`SearchTiming.refineDelay`).
The folders of the results, which only `skip:` offers, are tallied only for it.
Measured in the debug build with 50,000 results: a key took 67 to 228 ms while the results were narrowed at every key, their folders tallied twice at every key and the results drawn again at each key of a condition's word;
with the delay and the tally only for `skip:`, a key is under 1 ms, and the narrowing itself, once, costs what it did.

## Batch rename's time limits

A pattern gets 50 ms a name, and for all the names together a quarter of a second plus 10 µs for each character of them (`RenamePattern.timeForAllNames`, `timePerCharacter`), in CPU time;
past either the sheet says the pattern takes too long and renames nothing.
The sheet matches every name again at each change, so 200 names at 36 ms each would hold it 7 s at every key;
ordinary patterns measured at most 1.8 µs a character over 50,000 names.
