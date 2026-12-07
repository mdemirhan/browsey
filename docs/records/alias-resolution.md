# Where an alias leads: Browsey, the system and Finder (2026-12-07)

Reported by the owner as a bug: an alias of `~/Pictures` made in Finder and moved to `~/z-tmp`, where an unrelated folder `pictures` is, opened `~/Pictures` in Finder and `~/z-tmp/pictures` in Browsey.
A second alias of `~/Pictures`, made in Browsey and moved there the same way, opened `~/z-tmp/pictures` in both.

What was found: Browsey does what the system does, and so does Finder, except for an alias Finder itself opened and then moved while it was running.
Finder keeps that answer in its running process, nowhere on disk, and drops it when relaunched.
Nothing in the code was changed.

## How the system looks an alias up

An alias holds where its original is (its path, the file IDs on the way, its disk), and, when it was made beside the alias's own file, where the original is from the alias.
`URL(resolvingAliasFileAt:)`, which `Links.original` asks, looks at the place from the alias first: anything there with the original's name wins, even an unrelated item, and the name is matched without regard to case (`pictures` for `Pictures`).
Only when nothing is there does it go to where the original is.

`URL(resolvingBookmarkData:relativeTo: nil)` on the same alias's data skips the place from the alias and goes to the original.
`URL.resourceValues(forKeys: [.pathKey], fromBookmarkData:)` gives the original's path as the alias holds it, without looking anything up.

Both aliases of the report held `~/Pictures` as made.
The second one holds `~/z-tmp/pictures` now: Finder opened it, found the folder beside it, and wrote the alias again to lead there, as it does for an alias found another way than it holds.

## What Finder does

Asked through AppleScript (`original item of`), which gave what a double-click opened wherever both were tried, in scratch folders with a folder `A/Pics`, its alias, and an unrelated folder of the same name (`Pics` or `pics`) beside where the alias went:

| The alias | Finder | The system |
|---|---|---|
| Made by Finder, moved alone (`mv` or Finder's move), never opened before | The folder beside it | The same |
| Made by Browsey (`Links.writeAlias`), moved or copied alone | The folder beside it | The same |
| Copied with its original (`ditto`) | The copy beside it | The same |
| A byte-for-byte copy of the owner's alias, in `~/z-tmp`, under another name | `~/z-tmp/pictures` | The same |
| The owner's alias, through a hard link in another folder | The folder beside the link | The same |
| Made by Finder, opened in Finder, then moved by Finder | **`A/Pics`, the original** | The folder beside it |
| The same alias, after Finder is relaunched | The folder beside it (and the alias is written again to lead there) | The same |

So Finder's different answer for the owner's alias was its own memory of having opened it before it moved it.
Ruled out as where that memory is kept: the alias's bytes (the copy had them), its extended attributes (`cp` copies them), its inode (the hard link), and `.DS_Store` (the folder's has no record for the alias; the scratch one only its icon's place).
`killall Finder` settled it: before, Finder answered `A/Pics`; after, the folder beside the alias.

## What it means for Browsey

- Browsey reads an alias fresh each time, as the system does, so it can't match Finder's remembered answer, and nothing on disk would let it.
- The place from the alias is there for one case: an alias copied together with its original (a project folder holding both, copied to a backup) leads to the copy.
  Moved together, the original is found anyway; moved alone, the place from the alias can only find another item.
- If the owner wants the original whenever it is still there, `Links.original` would resolve the alias's data with `relativeTo: nil` first and use the system's lookup only when that finds nothing.
  The cost: an alias copied with its original leads to the original, not the copy.
  That changes the decision "An alias also holds where its original is from the alias" in [decisions/file-operations.md](../decisions/file-operations.md).
  Left for the owner to decide; not built.

## How it was looked into

A small Swift tool printed, for an alias, the system's lookup, the path the alias holds, and the lookup without the place from the alias:

```swift
import Foundation
for p in CommandLine.arguments.dropFirst() {
    let u = URL(fileURLWithPath: p)
    let r = try? URL(resolvingAliasFileAt: u, options: [.withoutUI, .withoutMounting])
    print(p, "->", r?.path ?? "nil")
    if let d = try? URL.bookmarkData(withContentsOf: u) {
        print("   holds:", URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: d)?.path ?? "nil")
        var stale = false
        let r2 = try? URL(resolvingBookmarkData: d, options: [.withoutUI, .withoutMounting],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        print("   without the place from the alias:", r2?.path ?? "nil")
    }
}
```

Finder was asked, and made its aliases, through AppleScript:

```bash
osascript -e 'tell application "Finder" to POSIX path of (original item of (POSIX file "/path/to/alias" as alias) as alias)'
osascript -e 'tell application "Finder" to make new alias file at (POSIX file "/dir" as alias) to (POSIX file "/dir/Pics" as alias) with properties {name:"fa"}'
osascript -e 'tell application "Finder" to move (POSIX file "/dir/fa" as alias) to (POSIX file "/other" as alias)'
```

Mind that asking Finder can change what is asked about: when Finder finds an alias's original somewhere other than the alias holds, it writes the alias again on the spot, through any hard link too.
Ask about a copy, or keep a copy of the alias to put its bytes back (`cat copy > alias` keeps its inode and its alias flag).

An alias's data starts with the time it was written (a little-endian double, seconds since 2001, at byte 0x28), which equals the alias file's creation time until something writes it again: that is how the second alias was seen to have been written again by Finder.
