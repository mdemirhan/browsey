# Paths

How code that touches a path holds it, so that two names a disk keeps apart are never taken for one.
The rule is the comment on `DiskPath` (`Sources/BrowseyFoundation/DiskPath.swift`);
this page says how to follow it.

## Why

An accent can be spelled two ways: composed (NFC, "é" as one scalar) and decomposed (NFD, "e" with the accent after it).
Swift's `String` takes the two as equal (`==`, `hasPrefix`, a `Set`, a dictionary's keys), and a disk can keep both as two items.
Foundation respells: a file URL made from text, and FileManager's calls that make an item by its path, decompose an accent whatever the disk stores.
Either way the app acts on the wrong item, or finds no row for the one it has.

## What type to use

- **A whole path is a `DiskPath`**: a stored property, a parameter, a return, a key (`DiskPath?`, `[DiskPath]`, `Set<DiskPath>`, `[DiskPath: X]`).
  No folder on screen and no tree top are `nil`, not an empty path.
- **A name is a `String`**, and a `NameKeys.Exact` where names are keys or compared.
- **A path below a folder is a `String`** (`relativeParentPath`), as it is no path on disk until it is joined to the folder.
- **Path arithmetic is on the type**: `name`, `parent`, `appending(_:)`, `ext`, `isAbsolute`, `isRoot`, `resolved`, `hasDotSegments`, `isInside(_:)`, `isAtOrInside(_:)`.
  `NodePath` is the text arithmetic behind them, for names and relative paths;
  code with a `DiskPath` calls its members.
  None of them cuts by `Character`, which glues a combining mark at the start of a name to the slash before it.
- **A `DiskPath` is made where a path is born**: a listing, `realpath`, `nameOnDisk`, the search walk, the mount table, the decoding of saved state and of the journal, another `DiskPath`, a literal for a place the system names ("/", "/Volumes").
- **It gives up its `string` only at a leaf**: a C or POSIX call, text shown or logged, a hand-written encoder.

## I have X, I need Y

| I have | I need | Use |
|---|---|---|
| typed text (Go To, the path bar, Move To, Extract To) | a place to go to | `DiskPath(text).asOnDisk()` |
| a URL from a panel, a drop or a pasteboard | a `DiskPath` | `DiskPath(urlSpelling: url)`, then `asOnDisk()` for a place or `itemAsOnDisk()` for an item |
| a path given at launch or by another app | a `DiskPath` | `asOnDisk()` for a place, `itemAsOnDisk()` for an item, once, where it enters |
| the items of a folder whose path the disk gave | each item as the disk names it | `namedAsOnDisk()` |
| a `DiskPath` | a URL for the system | `url(isDirectory:)`, or `fileURL()` to ask the disk whether it is a folder |
| a `DiskPath` | a name to show | `.name` |
| a `DiskPath` | a C or POSIX call, text shown or logged | `.string` |
| two `DiskPath`s | whether they are one item | `==` |
| two `DiskPath`s | whether one is in the other | `isInside(_:)`, `isAtOrInside(_:)` |
| the home folder | its path | `DiskPath.home` |

`asOnDisk()` follows a link at the end, which is right for a place;
`itemAsOnDisk()` doesn't, which is right for an item.
Both ask the disk: on the main actor they go through `BlockingWork`, and where a listing is about to be read anyway, its paths are the disk's already.
A path saved by an earlier version is taken over to the listing's spelling when its folder is listed (`SavedSpellings`).

## Don't

- **`URL(fileURLWithPath:)` or `URL(filePath:)`**: they decompose an accent whatever the disk stores.
- **A path read from a URL (`url.path`)**: the one place is `DiskPath(urlSpelling:)`.
- **FileManager's `createDirectory(atPath:)`, `createFile(atPath:)` or `write(toFile:)` for a person's item**: they make a composed name decomposed.
  A person's item is made through the write engine or a POSIX call;
  those calls are for the app's own files.
- **A `String` property, parameter or return for a path**, or a `Set<String>` or `[String: X]` of paths: they take two spellings as one.
- **`.string.hasPrefix(…)`, `.string ==` or `.string !=` between two paths**: compare the `DiskPath`s.
- **A loose match where a path is looked up**, to find one spelled otherwise: respell it where it enters.
  A comparison loose on purpose (how a disk folds case, the mount a path is on) goes through a named helper that says why;
  the comment on `DiskPath` lists them.
- **Sorting paths with `<` for what a person sees**: `DiskPath`'s `<` is byte order, not the order names are shown in.

## How to test

- **A feature that touches a path adds its step to the accent parity run** (`AccentParityScenario.swift`, run by `AccentParityTests`): the same steps in a folder stored composed, one stored decomposed and a plain one must come out the same.
- **Make an accented folder or file with `mkdir(2)` and `open(2)`**, never FileManager, which respells.
- **Two spellings of a name in one folder need a stand-in listing**, as a Mac's own disk can't hold both: the `TwoSpellings…` and `…AccentTwins…` suites show how.
- **HFS+, FAT32 and exFAT are on disk images** (`DiskImage` in `Tests/BrowseyTestSupport`);
  the neighbouring suites show which run only in a release.
- **A test that compares with `asOnDisk()` takes the folder's real path first** (`FolderIdentity.realPath`): a temporary folder is under `/var`, whose real path is `/private/var`.
- **Put a `DiskPath`'s `debugDescription` in a test's message**: it spells each scalar beyond ASCII, so two spellings print apart, where its `description` is its plain text.

## Facts about `URL` and Foundation

Measured on macOS 27.

- `URL(fileURLWithPath:)`, `URL(filePath:)`, `.standardizedFileURL` and `.resolvingSymlinksInPath()` decompose an accent.
- A URL made from a file-system representation (`url(isDirectory:)`), a FileManager listing's URL, a file-reference URL and the Trash's resulting URL keep the bytes.
- A URL made from text (`URL(string:)`, one read from a pasteboard, a panel's answer) keeps the text's spelling in its `path`, and decomposes its file-system representation.
  So `DiskPath(urlSpelling:)` reads `path`.
- `NSWorkspace.didUnmountNotification`'s URL is decomposed in both.
- `appendingPathComponent` and `deletingLastPathComponent` on a URL that kept the bytes leave its `path` as it was, and decompose its representation: build the path first, then the URL.
- `resolvingSymlinksInPath()` takes `/private` off `/private/var`, `/private/tmp` and `/private/etc`;
  `realpath` doesn't.
- `URL(fileURLWithPath:)` doesn't count a link to a folder as a folder;
  `fileURL()` follows that (`lstat`).
- `createDirectory(atPath:)`, `createFile(atPath:)` and `String.write(toFile:)` make a composed name decomposed.
- `FileManager.contentsOfDirectory` hides `._name` files on FAT and exFAT: a test there lists with `readdir`.
- On FAT32 the Trash refuses a decomposed URL for a name stored composed.
  The other calls tried there take one (`Data(contentsOf:)`, resource values, tags, `CGImageSource`, thumbnails).
- On FAT32 and exFAT a listing gives every name decomposed, while each item is held by the spelling it was made or first looked up by, the only one `rename` (FAT32) and `unlink` (exFAT) accept.
  So whatever reads a folder there asks the disk for each accented name (`browsey_held_name` in C, `namedAsOnDisk()` in Swift).

## The guards

`scripts/ci.sh` runs these over `Sources/` in every run, from `scripts/lib/path-conventions.sh`.
Each fails naming the file and line, says the rule, and points here.

| Step | Fails on | Allowed lines |
|---|---|---|
| `url-paths` | a path read back from a file URL | `scripts/lib/url-path-readbacks.txt` |
| `url-constructors` | `URL(fileURLWithPath:)`, `URL(filePath:)` and their kin, and a URL respelled by `.standardizedFileURL` or `.resolvingSymlinksInPath()` | none |
| `path-strings` | a property, parameter or return whose name holds `path` or `Path`, typed `String`, `String?` or `[String]` | `scripts/lib/path-strings-allowed.txt` |
| `path-keys` | a `Set<String>` or `[String: …]` on a declaration named as paths | `scripts/lib/path-string-keys-allowed.txt` |
| `path-creators` | `createDirectory(atPath:)`, `createFile(atPath:)`, `write(toFile:)` | `scripts/lib/path-creators-allowed.txt` |
| `path-compares` | `.string.hasPrefix(`, `.string ==` or `.string !=` between two paths | `scripts/lib/path-string-compares-allowed.txt` |

They read text, not types: the code of each line, not a comment or what a string literal holds, and each says at its top in the script what it can't see.
They are a net under the compiler, which is the real guard once a path is typed `DiskPath`.
An allowed line is `path/to/File.swift: the line`, under a `#` comment that gives its group's reason.
A line is known by its file and its text, so it may move;
a line the list holds and the sources no longer have fails the check too, as does one not in that form.
A line is added only with its reason: a relative path, text that isn't a path on disk, a leaf, one of the app's own files.

By hand, for example: `bash -c 'source scripts/lib/path-conventions.sh; path_strings Sources scripts/lib/path-strings-allowed.txt'`.
