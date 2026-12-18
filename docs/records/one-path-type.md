# Plan: every path is a `DiskPath`

**Status:** done (2026-12-18).
Every whole path the app stores, passes, keys by or compares is a `DiskPath`, and the bridges are gone: steps 1 to 7 below, each with what was done.
The conventions are persisted (step 8): the comment on `DiskPath` is the rule, [paths.md](../process/paths.md) the how-to, and `scripts/ci.sh` guards it (`scripts/lib/path-conventions.sh`, its allow-lists with no line left to convert).
Left: the test kits that still cut paths as text ([tech-debt.md](../state/tech-debt.md), "A few test kits still cut paths as text"), and the comparisons loose on purpose, each with its comment ("Deliberately loose comparisons").
Checked: the full `scripts/ci.sh`, the release's disk-image suites, the suites of real windows and the fuzz tests at the ends of steps 6 and 7.
The frame times were not taken again: the end-of-6.F speed check was run instead (opening and search faster, the rest the same).
The large-file tests, the hand check and the saved-state check are the owner's.
The counts, borders and "remains" below are as they were when each step was planned.
Written on 2026-11-21 for whoever carries it out, person or agent.
It builds on the work described under "What is already in place";
read that part against the code before starting, since the code is what is true.

**In one sentence:** make `DiskPath` the type of every path the app stores, passes or compares, so that comparing two paths the forgiving way no longer compiles, and delete the bridges that stand in for that today.

## Why

Browsey's rule is that a path is its exact bytes: the composed and decomposed spellings of an accent (NFC, NFD) are two names, because a disk can keep both (the comment on `DiskPath` in `Sources/BrowseyFoundation/DiskPath.swift`).
Two things work against the rule.

1. **Swift's `String` takes the two spellings as equal.**
   `==`, `hasPrefix`, `Set<String>` and `[String: X]` merge two names a disk keeps apart.
   Faults this caused: the Rename sheet pulled a name's accent twin into a batch;
   selecting one of two such rows could act on the other file;
   one folder was answered with the other's listing, size or icon.
2. **Foundation respells paths.**
   `URL(fileURLWithPath:)`, `URL(filePath:)`, `.standardizedFileURL` and `.resolvingSymlinksInPath()` give an accent decomposed whatever the disk stores, and `FileManager`'s path-taking calls that create things do the same.
   A path read back from such a URL no longer matches a listing's rows byte for byte.
   Faults this caused: New Folder with Selection was unavailable in a folder stored with a composed accent;
   Extract opened a second tab there;
   the tree selected no row;
   Move to Trash failed on FAT32 for composed names.

The first part of the work (in place) removed the second cause and fixed the places where the first one bit.
What it left is that the rule is still a convention wherever a path is a `String`: a new line such as `entry.path == other` compiles and compares the forgiving way.
This plan closes that.

## What is already in place

Check each against the code;
names may have moved.

- **The type.**
  `Sources/BrowseyFoundation/DiskPath.swift`: `DiskPath`, a struct over a `String` held as contiguous UTF-8.
  `==`, `hash(into:)` and `<` are by bytes (`ExactBytes`, in the same file).
  `Codable` as a single-value string, so JSON is the bare string.
  `ExpressibleByStringLiteral` and interpolation (the literal initialiser is `@_disfavoredOverload` so `paths.map(DiskPath.init)` means `init(_:)`).
  `.string`, `.name`, `.parent`, `.appending(_:)`, `.ext`, `.isRoot`, `.isInside(_:)`, `.isAtOrInside(_:)`, the parts by `NodePath`'s rules (`name`, `parent` and `appending` found by bytes for a listing's paths).
  `debugDescription` gives the scalars beyond ASCII, so two spellings print apart.
- **The sibling for text that is not a whole path.**
  `NameKeys.Exact` (`Sources/BrowseyFoundation/Names/NameKeys.swift`): names, and the normalised keys `exactDestinationKey` builds.
  It shares `ExactBytes` with `DiskPath` and converts to neither.
- **The boundary with `URL`.**
  `Sources/BrowseyFoundation/DiskPath+URL.swift`: `url(isDirectory:)` (built from the file-system representation, so the bytes are kept), `init?(urlSpelling:)` (reads the URL's `path`; nil for a URL that isn't a file's; the one place a URL's path is read), `asAURLSpells()` (the spelling an earlier version would have saved).
- **The boundary with the disk.**
  `Sources/BrowseyFileSystem/System/DiskPath+Disk.swift`: `asOnDisk()` (`realpath`; follows a link at the end; for a place to go to), `itemAsOnDisk()` (the folder as on disk, then the item's own name as the folder holds it; a link not followed), `namedAsOnDisk()` (the last step alone), `fileURL()` (`url(isDirectory:)` with the disk asked by `lstat`), `nameOnDisk(_:)`, `DiskPath.home` (the home folder's real path, read once).
- **Paths that enter the app are respelled once, where they enter:** typed in Go To, the path bar, Move To and Extract To;
  picked in a panel;
  dropped from another app;
  given at launch or by another app;
  an unmounted disk's folder;
  where a link or an alias leads.
  Navigation takes a path, and a pane keeps its folder as `BrowserPane.folderPath` with no `URL` of it.
- **Keys and comparisons by bytes** in the listing caches, folder sizes, icons and thumbnails, watches, the tree, the clipboard, drag and drop, the Rename sheet, Undo's "changed since" set, Move To's checks, the file list's rows and selection, and saved state.
- **Saved state from earlier versions is taken over** to the listing's spelling when its folder is listed (`Sources/BrowseyFoundation/Preferences/SavedSpellings.swift`, `Sources/BrowseyAppKit/Windows/BrowserPane+SavedSpellings.swift`): folder views, favorites, workspaces, visits, remembered destinations.
  The disk confirms it is the same folder;
  nothing is matched loosely at lookup.
- **The lint guards.**
  `scripts/lib/path-conventions.sh` (then `path-readbacks.sh`), run by `scripts/ci.sh` as the `url-paths` and `url-constructors` steps, fails on a new path read back from a file URL (today's few are in `scripts/lib/url-path-readbacks.txt`, each with its reason) and on any direct `URL(fileURLWithPath:)`, `URL(filePath:)`, or `NSURL(fileURLWithPath:)` call in `Sources/`.
  Its own tests are `Tests/BrowseyFoundationTests/Release/PathReadbackCheckTests.swift`.
- **Tests that guard all this.**
  `DiskPathTests`, `DiskPathURLTests`, `DiskPathOnDiskTests`;
  `ComposedAccentFolderTests`, `ComposedAccentEnteringTests`, `SavedSpellingsInWindowTests`;
  the `TwoSpellings…` and `…AccentTwins…` suites (two spellings of a name in one folder, through stand-in listings);
  `AccentParityTests` (the same behaviours in folders stored composed, stored decomposed and plain must come out the same).
  Run them first and keep them green throughout.

### The bridges this plan deletes

- **Type aliases for the old wrappers:** `ExactKey` (`BrowseyFoundation/Formatting/JSString.swift`), `PathKey` (`BrowseyFileSystem/FolderSize/FolderSizeTypes.swift`), `PathBox` (`BrowseyAppKit/DragDrop/ListDrops.swift`), `SidebarModel.ExactKeyBox`, `ExactPath` (`BrowseyAppKit/Search/SearchAfterWrite.swift`).
- **Property wrappers on saved fields:** `SavedPath`, `NullEncodedPath`, `SavedPathIfAny` (`BrowseyFoundation/Preferences/SavedPath.swift`), and `PreferenceField.ofPath` (gone, step 5).
- **Byte-compare helper functions used on paths:** `samePath` (`BrowseyAppKit/DragDrop/ContentPaneDrops.swift`), `sameText` and `startsWith` (`BrowseyOperations/Identity/CopyPasteFingerprint.swift`), `TreePaths.same`, `FolderSizeAdjust`'s private `same`, `JSString.equals`/`.hasPrefix` where their arguments are paths, raw `.utf8.elementsEqual` / `.utf16.elementsEqual` / `.unicodeScalars.elementsEqual` / `.utf8.starts(with:)` between paths, and `WriteEffects.Bytes` with the raw `Set<[UInt8]>` / `[[UInt8]: X]` keys.
- **`DiskPath(x)` / `NameKeys.Exact(path)` conversions at sets, dictionaries and comparisons**, which exist only because the fields are `String`.
- **`NameKeys.pathsMatchIgnoringEncoding`**, once nothing needs it (see "Deliberately loose comparisons").

## The target

1. **Every stored path is a `DiskPath`** (or `DiskPath?`, `[DiskPath]`): model fields, cached values, parameters, return values, keys.
2. **A name is a `String`.**
   A single name (what `basename` returns, what a person types in a rename) is not a path.
   Where names are keys or are compared exactly, they are `NameKeys.Exact`.
   Do not introduce a type for names in this work ([file-name-type.md](../plans/file-name-type.md) asks whether one is worth having);
   note in the report where one would have helped or got in the way, as that plan's investigation will want it.
3. **A relative path is not a `DiskPath`.**
   `relativeParentPath` and their kin stay `String`, with a comment saying so.
4. **A `String` becomes a `DiskPath` only where a path is born:** a listing (the C listing's bytes), `realpath`, `nameOnDisk`, the search walk's paths, the mount table, the decoding of saved state and of the journal, the boundary files, a path built from another `DiskPath` (`appending`, `parent`), a literal for a place the system names (`"/"`, `"/Volumes"`, `"/Applications"`), and tests.
   Everything else that makes one (typed text, a panel's answer, a drop, a launch argument, a URL) goes through the boundary first (`asOnDisk()`, `itemAsOnDisk()`, `init?(urlSpelling:)`).
5. **A `DiskPath` gives up its `String` only at a leaf:** a C or POSIX call, text shown to a person, a log line, the hand-written encoders, and `NodePath`'s own functions.
6. **Path arithmetic is on the type.**
   `NodePath` stays as the `String` implementation behind `DiskPath`'s members and for names and relative paths;
   callers with a `DiskPath` call its members, not `NodePath.x(path.string)`.
7. **File-system protocols take and return `DiskPath`** for paths (`WriteServiceFileSystem`, `ExplorerFileSystem`, `AnalysisFileSystem`, `IdentityFileSystem`, `StateFileSystem`, `BatchRenameFileSystem`, `LocalWriteFileSystem` and the rest: about 46 methods), names staying `String`.
8. **Nothing compares two paths except with `==` on `DiskPath`**, or one of the deliberately loose comparisons listed below, each of which says in a comment why it is loose.

## What remains to convert

Counts were taken again at commit c7356b8e (2026-12-17) over `Sources/`, and have grown since the first count (at cd15ef9f: about 2,000 declarations in 292 of 536 files, 647 lines naming `DiskPath`, 356 `NodePath.` calls);
take them again before each step.
After the write engine (Phase 6.E of maintainability.md, 2026-12-17): 1,807 declarations (360 stored fields) in 296 files (BrowseyFoundation 500 in 78, BrowseyFileSystem 505 in 75, BrowseyOperations 59 in 15, BrowseyAppKit 743 in 128), 2,219 lines naming `DiskPath` in 252 files, 242 `NodePath.` calls.
After listing and search (step 3, 2026-12-18): 1,661 declarations (340 stored fields) in 289 files (BrowseyFoundation 492 in 75, BrowseyFileSystem 406 in 71, BrowseyOperations 59 in 15, BrowseyAppKit 704 in 128), 2,310 lines naming `DiskPath` in 262 files, 217 `NodePath.` calls, 328 lines marked `// path-border` (FileSystem 14, Operations 47, AppKit 267).
After Foundation's models and saved state (steps 4 and 5, 2026-12-18): 1,293 declarations (246 stored fields) in 252 files (BrowseyFoundation 257 in 51, BrowseyFileSystem 401 in 71, BrowseyOperations 56 in 14, BrowseyAppKit 579 in 116), 2,863 lines naming `DiskPath` in 293 files, 200 `NodePath.` calls, 726 lines marked `// path-border` (Foundation 17, FileSystem 17, Operations 40, AppKit 652).
After BrowseyAppKit's remainder (step 6, 2026-12-18): 546 declarations (62 stored fields) in 133 files (BrowseyFoundation 79 in 28, BrowseyFileSystem 365 in 68, BrowseyOperations 51 in 12, BrowseyAppKit 51 in 25), 3,516 lines naming `DiskPath` in 349 files, 109 `NodePath.` calls, 212 lines marked `// path-border` (Foundation 1, FileSystem 19, Operations 27, AppKit 165).
After the cleanup (step 7, 2026-12-18): 110 declarations (18 stored fields) in 50 files (BrowseyFoundation 40 in 16, BrowseyFileSystem 25 in 13, BrowseyOperations 14 in 4, BrowseyAppKit 31 in 17), 4,052 lines naming `DiskPath` in 378 files, 50 `NodePath.` calls, no line marked `// path-border`.
AppKit's 51 are dictionaries keyed by `DiskPath` with text values (which the measure counts), typed text (the path editor, the Go To box's literal, launch arguments, Automation's scenarios), shown text (a settings row's path) and the text a FileSystem call takes or gives (Eject's plan, the preview facts' reader, the thumbnail store, the templates watch); its 165 marks are nearly all where it calls BrowseyFileSystem, which step 7 converts.
Operations' 59 are the native calls' leaves, the journal's own file, and what it hands Foundation and AppKit as text (the caches' callbacks, `WriteEffects`' items, a review's sample paths, the history's text).
The measures:
`grep -rnE '\b[a-zA-Z]*[pP]ath[s]?: \[?String' Sources --include='*.swift' | wc -l` for the declarations, the same with `\b(var|let) ` before the name for the stored fields, `grep -rn DiskPath Sources --include='*.swift' | wc -l` for the lines naming `DiskPath` (1,461 in 196 files), and `grep -ro 'NodePath\.' Sources --include='*.swift' | wc -l` for `NodePath`'s calls.

- **About 440 stored fields with path-like names and 2,229 `String`-typed path declarations including parameters**, in 333 of 770 source files (BrowseyFoundation 78, BrowseyFileSystem 75, BrowseyOperations 54, BrowseyAppKit 126).
- **The models** (each family converts together, with its consumers):

| Family | Types | Where | Mind |
|---|---|---|---|
| Listing | `DirectoryEntry`, `TreeChild`, `DirectorySnapshot`, `EntryMetadata`, `ItemProperties`, `FolderChange`, `ListingKey`, `TreeKey` | `BrowseyFileSystem/Listing/ListingTypes.swift`, `ResponseCache.swift` | synthesized `Equatable`/`Hashable` become byte-exact; `DirectoryListingDiff` compares them; done (step 3) |
| Search | `SearchRequest`, `SearchResultItem` | `BrowseyFileSystem/Search/SearchTypes.swift` | `relativeParentPath` stays `String`; done (step 3) |
| Engine | `CopyPasteAnalysisRequest`/`Node`/`Report`, `…RuntimeConflict`, `…ItemResult`, `…OperationResult`, `…ProgressEvent`, `WriteOperationItem`/`Result`/`Event` | `BrowseyOperations/WriteService/WriteServiceTypes.swift`, `Coordinator/WriteOperationEvent.swift` | `Codable` pinned by the `exec-*` and `analysis-*` goldens |
| Undo | `UndoStep`, `BatchRenamedItem`, `UndoUnit`, `UndoLog` | `BrowseyOperations/Identity/UndoLog.swift` | hand-written `Codable` stays hand-written |
| Journal | `ReplaceJournalEntry`, `PartialFileJournalEntry`, `BatchRenameJournalEntry` | `BrowseyOperations/Journal/WriteJournal.swift`, `FileWriteJournal.swift` | hand-written text; read with `JSONSerialization` |
| Clipboard | `ClipboardPick`, `CopyPasteClipboard`, `ClipboardSourceEntry` maps | `BrowseyFoundation/Clipboard/` | done (step 4), with `WriteEffects`' items |
| Selection | `ContentSelection` (`paths`, `anchorPath`, `leadPath`), `InlineRenameState` | `BrowseyFoundation/Selection/` | `content-selection.json`; done (step 4), with `DragSelection` and `CommandAvailability`'s entries |
| Tree | `TreeItemID` (payloads), `TreeNodeState`, `SidebarLocation`, `SidebarVolume` | `BrowseyFoundation/Sidebar/TreeItems.swift` | the raw text form `fs:<path>` is saved in tabs; done (step 4), with `TreePaths`, `TreeTidy`, `Favorites`, `SidebarKeyboard` and `TreeFilter` |
| Saved state | `FavoritePreference`, `OpenTabPreference`, `OpenPanePreference`, `ApplicationSelection`, `OpenWithApplication`, `Workspace`, `VisitedFolder`, `Place`, `FolderView`, `AppPreferences`' three paths | `BrowseyFoundation/Preferences/`, `Workspaces/`, `Ranking/` | JSON byte-identical; key order; done (step 5), with tab views; there is no `Workspace` now |
| Navigation | `NavigationHistory`, `TabSnapshot`, `PaneSnapshot`, `BrowserPane.folderPath`, `shownFolderPath` | `BrowseyFoundation/Navigation/`, `BrowseyAppKit/Windows/` | `NavigationHistory` and `FolderViewMemory` done (step 4); the rest is step 6's |
| Batch rename | `BatchRenameItem`, `BatchRenameTarget`, `BatchRenameRequest.Item`, `BatchRenameInspection` | `BrowseyFoundation/BatchRename/`, `BrowseyOperations/BatchRename/` | `batch-rename-*.json`, `exec-batch-rename.json`; `BatchRenameItem` done (step 4); `BatchRenameTarget` (AppKit) is step 6's |

- **The helpers** (about 820 qualified call sites): `NodePath` (540: `basename` 247, `dirname` 147, `join` 66, `resolve` 44, `extname` 36), `Paths` (`isInsideTrash` 44 and four more), `TreePaths` (12 functions), `VolumePaths`, `WriteEffects` (8), `NameKeys`' functions, and three copies of `parentDirectoryPath` (`CommandAvailability.swift`, `InternalDragAndDrop.swift`, `ExplorerTabs.swift`; the last splits by `Character`, unlike its twins: keep one, by bytes).
  `ExplorerTabs.volumeRootPath` repeats `VolumePaths`.
- **The engine's own byte-exact code** (BrowseyOperations: 57 `sameText`, 14 `startsWith`, 191 `NameKeys.Exact`): correct today, by convention.
  It converts first, step by step (see "Order of work").

## Order of work

The models cross module boundaries, so a module cannot be converted alone and stay green.
The write engine (BrowseyOperations) goes first, in steps of its own, then the other families.
It is where two spellings taken as one could lose a file, its code is in the core modules rather than the window controllers that [maintainability.md](../plans/maintainability.md) splits at the same time, and what it hands out reaches AppKit at a few borders (results and events).
Each step ends with the build clean, the scoped suites green and a commit;
the full check runs at the end of each step.
Where a converted family meets one not yet converted, bridge with `.string` / `DiskPath(_:)` at that border only, mark the line with a `// path-border` comment, and remove it in the step that converts the other side.
The last step greps for the marker and finds none.

**Step 0.
Baseline.**
Run `scripts/ci.sh` (everything), the release-only tests (`BROWSEY_RELEASE_TESTS=1 scripts/ci.sh`), the tests that drive real windows (`BROWSEY_GUI_TESTS=1 scripts/with-test-lock.sh swift test --no-parallel --filter GUITests`, never a bare `swift test`) and note the frame times `FrameTimeGUITests` prints, for the comparison at the end.
Record the counts above.
Read the comment on `DiskPath` (`Sources/BrowseyFoundation/DiskPath.swift`), `docs/process/code.md`, `docs/principles.md`, `CLAUDE.md`.

**Step 1.
The type's own surface.**
Give `DiskPath` what callers will need so they never reach for `NodePath` with `.string`: `ext` (as `NodePath.extname`), `resolving(_:)` if `NodePath.resolve` is used on whole paths, `isRoot`, `isEmpty` only if a real use needs it, `components` only if a real use needs it, and `Paths`/`TreePaths`/`VolumePaths`/`WriteEffects` functions taking and returning `DiskPath` (overloads first; the `String` ones go in the cleanup).
Decide `debugDescription`: two spellings print alike today, which makes a failed test unreadable;
print the string and, when it holds a non-ASCII byte, its scalars.
The helpers that split a path by `Character` (`ProgressCardText.leafName`, `InfoPanelModel.parentPath`, `DiskImageNames.lastComponent`, `ApplicationPaths.basename`/`dirname`, `ExplorerTabs.parentDirectoryPath`) move onto the type, each keeping its own answer for "/".
Commits of their own, tests in `DiskPathTests` and the helpers' suites.

**Step 2.
The engine**, in four steps, each landed before the next (maintainability.md, 6.B to 6.E):
the journal's entries;
the Undo log and plan;
Operations' file-system protocols;
the rest of Operations (requests, results, events, the coordinator, batch rename's engine).
`sameText`/`startsWith`/`NameKeys.Exact(path)` become `==` and the type.
Riskiest: the hand-written `Codable` of `UndoLog` and the journal's text.
Tests: `FileWriteJournalTests` round trip including a decomposed name, and a journal written by an earlier build read back;
the eight `exec-*` and three `analysis-*` goldens byte for byte;
the Undo and batch-rename fuzz tests at a fixed seed before and after (`UNDO_FUZZ_SEED`, `BATCH_RENAME_FUZZ_SEED`);
the disk-image suites.

**Step 3.
Listing and search** (BrowseyFileSystem's models and `ExplorerFileSystem`; BrowseyAppKit's rows, which already key by `DiskPath` and now stop converting).
The largest consumer set: every `entry.path`.
Riskiest: per-row cost and the 60-odd `entry.path ==` sites in BrowseyAppKit.
Tests: the listing, search and content suites;
the `TwoSpellings…` suites;
the listing and search goldens byte for byte.

**Step 4.
Foundation's models** (clipboard, selection, tree, navigation history, batch rename's plan types, places and ranking).
`ContentSelection`'s public fields become `[DiskPath]`/`DiskPath?`;
`selectedPaths` follows.
`TreeItemID`'s payloads become `DiskPath` with the raw text form unchanged.

**Step 5.
Saved state.**
The three property wrappers go: fields become `DiskPath` / `@NullEncoded DiskPath?` / `DiskPath?`.
Keep every file byte-identical when nothing is respelled (there is a test: keep it), keep `folder-views.json`'s order rule (text order first, bytes only to break a tie), keep `PreferenceField`'s change detection working (it compares with `==`: that is now by bytes, which is the point).

**Step 6.
BrowseyAppKit's remainder** (panes, windows, dialogs, menus, context menus, toolbar, Info panel, Quick Look, Share, settings pages).
`BrowserPane.folderPath` and `shownFolderPath` become `DiskPath`;
an empty path for "no folder" becomes `nil`, not `DiskPath("")`.

**Step 7.
Cleanup.**
Delete the aliases, the helper functions, the `String` overloads of step 1, two of the three `parentDirectoryPath`, every `// path-border` line, and `pathsMatchIgnoringEncoding` if unused.
`NameKeys.Exact` is left for names only: check each remaining use is a name or a normalised key.

As done (2026-12-18):

- Converted, FileSystem and Operations first, then their AppKit sides: folder sizes (`PathKey` and `FolderSizeAdjust.same` gone, `FolderSizeNative`'s text requirement gone), `Links`, `FinderTags`, `FileTimes`, `SystemPackages`, `DatesTaken`, the XMP lookups, `InfoDetailsReader`, `ImageConverter`, the disk image reader and opener, `TrashFolders`, the native write calls (`NativeFS`, `NativeError`, `TrashItem`, the journal's disk ids), `CopyPasteNames`' path helpers and `WriteEffects`' sets;
  the icon and thumbnail subsystem, saved state's file system (`StateFileSystem`, `AppStateStore`), system actions and Open With, pickers, drag and permissions, disks (`Volume`, `VolumeListing`, Eject's planning, outcome, ejector and coordinator), `FolderIdentity`, the folder watcher's entry, the templates watch, Convert Images' destination, the path bar's suggestions and its editor's home, Settings' folder pop-up, the tab views' folder chooser, `LaunchContext`'s home.
- The sidebar's "no folder" and the tree's top are nil, not an empty path (`SidebarModel`, the tab's tree top, `TreeTidy`'s folder on screen).
  One change can be seen: with no folder on screen, a tree rooted at "/" with more than 9 folders and no kept run now stays short ("N more") instead of showing whole, as `TreeTidy`'s rule has it.
  `Paths.parentDirectoryPath("/a//b")` gives "/a/" where the copies it replaced gave "/a"; no caller passes such a path.
- Gone: every `// path-border` line, the text forms FileSystem and Operations kept for AppKit, the `String` forms of `Paths`, `TreePaths`, `VolumePaths`, `WriteEffects` and `TabText`, the aliases `ExactKey`, `PathBox` and `SidebarModel.ExactKeyBox`, `samePath` (a test kit's helper now), `TreePaths.same`, `JSString` on paths but typed text, and two of the three `parentDirectoryPath` (`Paths.parentDirectoryPath` is the one, by bytes).
- Cut by bytes, each with a test of a name that starts with a combining mark: a link's disk (`Links`), an app's path (`ApplicationPaths`), a failed volume's name and the "fs:"/"location:" ids (`EjectPlanning`), a /Volumes name (`VolumeListing`), the path bar's segments and home's Trash (`PathBarModel`, with a test of home's two spellings).
- Made exact, decided by where each side is born: Eject's set, the ejector's mount check and the outcome's "already gone" (both the mount table's spelling: `planEject` answers with the volume's own path), an icon's cache key (as `FileIconStore` keys it), Open With's types seen, Copy Contents' second look, the copy-paste review's "from" folders, the tests' stand-in disks (below).
- Left loose, each with its comment: see "Deliberately loose comparisons"; `Volume.isMounted(at:)` is Eject's one.
- `NameKeys.Exact` is left for names, the normalised keys (`exactDestinationKey`) and the icon cache's keys; node and override ids are opaque text and keep it as they are.
- Stays text, each kept by part 8's guards with its reason: typed text (the Go To box and its completions, the path editor's typed path and `PathText2.expandHome`, launch arguments, the search field, Automation's scenarios), shown text (the copy-paste review's and result's sentences, Undo's history rows, Settings' rows, the views window's short path, a place's shown path), relative paths (`relativeParentPath`, `TreePaths.relativePath`), leaves at a system call (`stat`, `lstat`, `realpath`, `readlink`'s target, the pasteboard's strings, `ApplicationPaths.normalize`), names and keys (`NameKeys`' keys, `NodePath` itself), and the app's own files (the journal's text, the logs, the preview cache's entries and formats).
- The operations tests' stand-ins (`TestLocalFileSystem`, `UndoTestFileSystem`, `MockWriteServiceFileSystem`, `NativePaste`'s `TestFileSystem`, `MockAnalysisFileSystem`, `WriteServicePasteTests`' `PathSetWriteFileSystem`) give their hooks `DiskPath`, and their recorders that held a path by text to look it up (the Trash test's ids, the locked names' flags, Convert Images' names taken) key by `DiskPath`;
  `MockIdentityFileSystem` keys by folded text on purpose, as it is a disk that takes two spellings for one name.
- Counts (the measures above): 546 declarations (62 stored fields) in 133 files before, 110 (18 stored fields) in 50 after (BrowseyFoundation 40 in 16, BrowseyFileSystem 25 in 13, BrowseyOperations 14 in 4, BrowseyAppKit 31 in 17);
  212 lines marked `// path-border` before, none after.
  Part 8's guards over `Sources/`: `path-strings` 111, `path-keys` 0, `path-compares` 4 (two are a text field against its own text, one a thumbnail's version, one `folder-views.json`'s order rule), `url-paths` 8, `path-creators` 7, each kept with its reason.

**Step 8.
The conventions, persisted** (see "Conventions to persist").
Last, so the guards describe the finished state.

As done (2026-12-18): items 1 to 7 of "Conventions to persist".
The six guards are `url-paths`, `url-constructors`, `path-strings`, `path-keys`, `path-creators` and `path-compares`, each with its tests in `Tests/BrowseyFoundationTests/Release/` (`PathReadbackCheckTests`, `PathConventionCheckTests`).
Their allow-lists hold only lines kept with a reason: `path-strings` 112, `path-keys` 0, `path-creators` 8, `path-compares` 4, `url-paths` 8.
The comment heads `AccentParityTests` and the 14 `TwoSpellings…` and `…AccentTwins…` suites.

Steps 3 to 6 may be reordered if a different order needs fewer borders;
say why in the report.
Do not start a step in parallel with another: they meet in the same files.

**The plan from here (the owner's, 2026-12-17)**: everything is converted, as the steps above say, in fewer parts:

- Steps 4 and 5, Foundation's models and saved state, are done as one part.
- Step 6 converts the whole of BrowseyAppKit's remainder.
  The bridges an earlier step left there are temporary: each goes as its other side converts, and one whose text ends in a comparison, a lookup key or something saved is converted with a test that holds both spellings.
- Step 7 is the full cleanup: every `// path-border` line goes.
- Step 8 writes the guards.

## Things to be aware of

### The reverse hazard

A comparison that was forgiving becomes strict.
Before, a path spelled otherwise than the disk (from saved state, typed text, a URL) still matched;
now it misses, and what a miss costs varies: a re-read is harmless, a selection not made or a favorite not recognised is a regression.
The rule is: **respell once where the path enters, never match loosely at lookup.**
For every comparison a step makes strict, ask where each side was born.
If one side can be spelled otherwise, fix the entry point, and add a test with a folder stored composed, one stored decomposed, and the other spelling asked for.

Known entry points still to check or fix when their family converts:

- A **write's result** names what it made as it was asked, not as the disk stores it.
  HFS+ stores an accent decomposed whatever was asked, so on such a disk the made item's path differs from its row's.
  The write-end selection respells its misses (`namedAsOnDisk()`);
  when the engine's results become `DiskPath`, decide whether the engine should name what it made as the disk has it (`ExecutionPaths.pathAsOnDisk` does this for Undo records only).
  It costs one `getattrlist` per made item: do not add it to a paste of 150,000 files without measuring.
- **Background tabs not yet shown** keep their saved spelling until their folder is listed;
  `StartupTabs` compares them with the launch folder.
  A saved tab whose path is spelled otherwise than its folder, searched before its first listing, doesn't bring the cached search back from the field (`SearchSession.cachedSearchComesBackFromField`): part 5 tests it.
- **A favorite's row** in the sidebar before its folder was ever listed;
  `BrowserPane.openKeepingFavoriteRow`;
  `MainWindowController`'s `selectedTreeItemID == "favorite:…"`;
  Settings' favorites pages (`$0.path == path`).
- **`Place`** (remembered destinations) and its `==`.
- **`ExplorerTabs.followMovedItems`**, `StartupTabs.persistedRoot`.
- **`FolderChangeGate.Pending.changedPaths`** (`Set<String>`) and its `pending.path == path`;
  `ExplorerWindows.folderChanged`.
- **`InfoIconView`** compares `request.cacheKey` as text;
  `IconRequest`'s synthesized `Equatable`.
- **FSEvents** paths against the watched root: on APFS, HFS+, FAT32 and exFAT they come as `realpath` spells them (measured: `AccentSpellingSourcesTests`);
  not tried on network shares.
  A miss there means changes are only seen on window focus.
- **Anything that reads a folder on FAT or exFAT.**
  See "A disk whose listing and lookup disagree" below: a new reader of a folder (a walk, a tool's output) must name what it read as the disk stores it.
- **The mount table and `/Volumes`**: macOS mounts a disk labelled with a composed accent at a decomposed folder name;
  the composed case arises only for a disk mounted at a folder of the user's own.

### Deliberately loose comparisons (keep them; each needs its comment)

- `NameKeys.placeKey`, `looseKey`, `nameKey`, `destinationPathKey`, `namesMatchIgnoringCase`: they model how a disk folds case and accents when it decides whether a name is taken.
  They are not identity.
- The Volumes folder check `Volume.isMounted(at:)`, which Eject's planning asks: a miss would lose Eject.
  `EjectOutcome` and `VolumeEjector` compare by bytes since step 7: both sides are the mount table's spelling.
- `FolderWatches.noteChange`: a changed name against the watched folder's own name;
  a match only reads again.
- `OpenWithCatalog.appKey` and `OpenWithMenu`: an app's key meets only other keys.
- `makeDiskHasTrash`: lowercased on purpose.
- A favorite's disk for Eject (`ContextMenuCoordinator`, its name and whether it ejects): matched to the mount table's text as Eject's own planning matches it, or a favorite spelled otherwise would lose Eject; /Volumes can't hold two spellings of one folder.
- `ExplorerWindows.mountedSpelling`: a disk's unmount notice spells its /Volumes folder as a `URL` does, and is matched to the mount table's spelling by the same rule, so the disk is let go by the spelling its items had.
- `CopyContentsAction`'s `target != path`, by bytes since step 6 (both are the disk's answers): a miss costs one more look at a name.
- `NameKeys.pathsMatchIgnoringEncoding`, now in 3 places: `SidebarModel` confirms the disk's own answer for the tree's kept root with it, never to match two nodes, `mountedSpelling` and `Volume.isMounted(at:)` above.
  The 8 others (New Folder with Selection's folder, the write-end selection ×2, the panes that show where a file was pasted, New Folder's name field, the sidecars' panes, the drag's sidecars ×2) were made exact in step 6: both sides are the listing's spelling, and the folder on screen takes the listing's spelling when it is read.

Made exact in step 6, each where its sides were found to come from one place, or by respelling at entry:
favorites (and tab views, visits, Move To's folders) saved under another spelling are taken over as their folder is listed, now also from a composed spelling of a folder listed decomposed (`SavedSpellings.earlier`), and saved tabs come back with an earlier spelling of home respelled (`SavedSpellings.respellingHome`).
With them the tree's Open replacing the folder on screen, `SidebarModel.openKeepingRow`, Paste as File's folder on screen, Open in Other Pane and a snapshot's favorite compare by bytes;
so do a rename refused after its folder was left, Rename of a row not listed, the Size column's folder in a menu, the tab-view sheet's folder, Settings' default app, Automation's "N more", the path bar's result and its folder menu, the clipboard's reveal, and the panes' own history step and favorite row.
New Folder's tree selection takes the one item it made, not a match of its name;
the selection's last fallbacks by text (Reveal in Folder of a result, items another app opened) are gone.

When a step meets a loose comparison, it stays loose by an explicit call on `.string`, never by leaving a field `String`.

### Facts about `URL` and Foundation (measured on macOS 27)

- `URL(fileURLWithPath:)`, `URL(filePath:)`, `.standardizedFileURL`, `.resolvingSymlinksInPath()`: decompose.
- A URL made from a file-system representation (`DiskPath.url(isDirectory:)`), a `FileManager` listing URL, a file-reference URL, the Trash's resulting URL: keep the bytes.
- A URL made from text (`URL(string:)`, one read from a pasteboard, a panel's answer): its `path` keeps the text's spelling, its file-system representation is decomposed.
  So `init?(urlSpelling:)` reads `path`.
- `NSWorkspace.didUnmountNotification`'s URL is decomposed in both forms.
- `appendingPathComponent` / `deletingLastPathComponent` on a bytes-kept URL leave `path` as it was but decompose the representation: build the path first, then the URL.
- `resolvingSymlinksInPath()` strips `/private` from `/private/var|tmp|etc`;
  `realpath` does not.
- Swift's `URL(fileURLWithPath:)` does not count a link to a folder as a folder;
  `fileURL()` follows that (`lstat`).
- `FileManager.createDirectory(atPath:)`, `createFile(atPath:)` and `String.write(toFile:)` create a composed name decomposed.
  Today they are used only for the app's own files (`StateIO`, `AppLogger`, `LogRotation`, `IconSamples`, two in `MainWindowController+Writes.swift`): leave those, and never use them for a person's item;
  use the engine or POSIX calls.
- `FileManager.contentsOfDirectory` hides `._name` files on FAT and exFAT: tests there list with `readdir`.
- On FAT32 the Trash refuses a decomposed URL for a name stored composed.
  Other system calls given a decomposed URL worked there (`Data(contentsOf:)`, resource values, tags, `CGImageSource`, thumbnails);
  `NSWorkspace.open` and reveal were not tried.

### A disk whose listing and lookup disagree (FAT32 and exFAT, measured on macOS 27)

"As the disk spells it" assumes the disk has one spelling for an item.
APFS does (the stored bytes, from every call) and so does HFS+ (decomposed, from every call).
FAT32 and exFAT do not:

| Source | Says |
|---|---|
| `readdir`, `getattrlistbulk` (so a raw listing, a walk, a search) | always decomposed |
| `getattrlist` for the one item, `realpath`, FSEvents | the spelling the item was **made or first looked up by since the disk was mounted**, whichever spelling asks later |
| `lstat`, `open` by either spelling | found |
| `rename` on FAT32, `unlink` on exFAT, by the other spelling than the one held | `ENOENT` |
| an item nothing has looked up yet, by either spelling | found, and held by that spelling from then on |

So the disk does not tell what it stores.
It holds each item by one spelling for as long as it knows the item, and that is the only spelling every call accepts.
A name typed on a Mac (New Folder, a rename, a paste) is held composed for the rest of the mount;
a stick written elsewhere and plugged in is held by whatever asks first, which is the app's own reading of the folder, so decomposed.
`AccentSpellingSourcesTests` asserts the table for names made in the mount and `HeldNamesTests` for a disk mounted again, so a change in a later macOS is noticed.

The app's one spelling there is **the one the disk holds**.
So the rule has a second half: **whatever reads a folder on such a disk asks the disk for each name.**
`browsey_listing_respells_names(fd)` says whether the disk is one of these (by its `statfs` type: `msdos`, `exfat`), and `browsey_held_name(fd, name, …)` asks (one `getattrlistat` per name with a non-ASCII byte; a name without one is never asked).
Four readers do this today:

- `browsey_read_directory` (`Sources/CBrowsey/listing.c`): every listing's rows and the tree's children.
- `PosixFileSystem.names(in:)` (`Sources/BrowseyOperations/Identity/WriteServiceStats.swift`): every folder the write engine reads or walks, so what it then renames or unlinks is found.
- `process_dir` (`Sources/CBrowsey/foldersize.c`): a sub-folder's path in the folder-size walk, so its size is kept under the path its row has.
- `search_list` (`Sources/CBrowsey/search.c`): every search result's name and every folder a search walks into (`browsey_held_name_on`, as the folder-size walk does).

Not respelled, on purpose: the archive walks (`archive.c`, `fts`; they only open what they read, which either spelling finds, and a member's name inside the archive is then the decomposed one), `TrashState` and `NewFileTemplates` (they compare a name with nothing from elsewhere).

What it costs (disk images, this Mac): nothing on any other disk and nothing for plain names.
On FAT32 the first asking of a folder's names is 100 to 260 µs a name and grows with the folder (10,000 names: about 2 s);
on exFAT 40 to 60 µs (10,000 names: about half a second).
Asked again while the disk still knows the items, 1 to 2 µs a name.
Every name with a non-ASCII byte is asked, also one that has only one spelling (most CJK);
telling those apart needs a table of what can be composed, which was not hand-rolled.

Known limits:

- The disk can forget an item (it lets go of what it has not used for long) and then hold it by the next spelling that asks.
  A path the app kept from before may then differ from a fresh listing's until the folder is read again;
  on FAT32 a rename by the kept path fails only if another app asked by the other spelling in between.
- A name longer than 1,023 bytes decomposed is left as listed.
- Unmeasured, and to be measured before anyone relies on them: network shares (SMB, NFS, WebDAV), NTFS, and FAT/exFAT on a macOS older than 27.
  A disk of a kind not in the list is taken at its listing's word, as before.

The disk suites `AccentParityHFSTests`, `AccentParityFAT32Tests` and `AccentParityExFATTests` run the whole parity scenario on images and hold an accented folder against a plain one on the same disk.
Any step that adds a reader of a folder, or a comparison of a listed path with one from elsewhere, must leave them with no difference.

### The boundary's own edges

- `asOnDisk()` follows a link at the end: right for a place, wrong for an item (use `itemAsOnDisk()`).
- Only one missing last part is handled: `/real/new1/new2` comes back unchanged.
- They block on the disk.
  On the main actor, go through `BlockingWork`;
  where a listing is about to be read anyway, let the listing's path do the respelling.
- `nameOnDisk` answers with the disk's name for a mount point: take it only when it is another spelling of the same name (as `namedAsOnDisk()` does).
- `DiskPath.home` is the real path.
  `NSHomeDirectory()` differs when home is reached through a link;
  `TrashFolders` keeps `homeAsSpelled` beside it on purpose.
  Both follow `CFFIXED_USER_HOME`.
- `url(isDirectory:)` of `""` or a relative path resolves against the working directory;
  a trailing slash is dropped on the way back.

### "Is inside" has several rules

`DiskPath.isInside` follows `Tests/Golden/paths-nested.json`: `/a/b` is inside `/a`, every other absolute path is inside `/`, nothing is inside itself or `""`, `/a/b` is not inside `/a/`.
These local rules differ;
check each before replacing it, and keep it (by bytes) where the difference is used:

- `SearchResultsAfterWrite.isAtOrInside`, `FolderSizeAdjust.isInside`, `WriteEffects.isSameOrInside`, `FolderSizeCache`'s `parentOf`/`forEachHolder`: accept a folder spelled with a trailing slash, and `/a//b` as inside `/a`.
- `TreePaths.isWithinRoot` / `isWithinTreeRoot`: include equality, put relative paths inside `/`, and have the other-disk rule.
- `ClipboardRules.deepestHolder` / `parentPrefix`, `DragRules.isInsideAny`: walk up by code units with their own answers for relative and empty paths.
- `WindowFolderSizes.askAgainInside`, `FdSearchRuntime.HiddenFilter`: a byte prefix of folder plus `/`.
- Move To's `insideItself`: the folder starts with `item + "/"`, by bytes.

### Slicing by `Character`

A combining mark right after a slash glues to it as one `Character`, so `hasPrefix`, `dropFirst(n)`, `split(separator: "/")` and `lastIndex(of: "/")` on a `String` path are wrong for a name that starts with a combining mark.
Known sites: `TreePaths.hasHiddenSegment` and `childPath`, `AppWriteOperations`' parsing of `fs:`, `SearchResults.relative` (done in step 3), `ExplorerListing.suggestionQuery`, `TrashFolders.isTrashesOfDisk`, `isOnOtherDisk` and `holds` (`split(separator: "/")` and `hasPrefix("/")`).
The six name helpers that split by `Character` (`ProgressCardText.leafName`, `InfoPanelModel.parentPath`, `DiskImageNames.lastComponent`, `ApplicationPaths.basename`/`dirname`, `ExplorerTabs.parentDirectoryPath`) are on `DiskPath`, each with such a test.
Path arithmetic on `DiskPath` must work on bytes or scalars, never `Character`s;
add one test with a name beginning `\u{301}`.

### Encoding and saved formats

- No saved file's format changes and no golden's expected output changes.
  `git diff --stat Tests/Golden` must be empty at every commit. 33 of the 48 goldens hold paths.
- The Undo types and the journal keep their hand-written `Codable` (a comment in the code says why);
  they only swap `String` for `.string` and `DiskPath(_:)`.
- Strings from `JSONSerialization` are bridged;
  `DiskPath.init` makes them contiguous once.
  Do not build a `DiskPath` twice for one lookup on a hot path.
- `TreeItemID`'s raw forms (`fs:<path>`, `favorite:<path>`, `location:<path>`, `favorites-root`, `locations-root`) are saved in tabs: unchanged, read and written by bytes.
- `DiskPath`'s `<` is byte order.
  It is not the order names are shown in (that is the collator's), and it is not `String`'s `<` for non-ASCII text.
  Wherever a `sort` on paths decides a saved file's order or what a person sees, keep what it does today.

### Equality that comes for free, and what it changes

When a model's path field becomes a `DiskPath`, its synthesized `Equatable` and `Hashable` become byte-exact without a line changing.
Find each model's `==` users before converting it: change detection in the preference store (`keys(differingFrom:)`), `DirectoryListingDiff`, diffable updates of the list and grid, `didSet` guards that skip work when a value is "unchanged".
A model that two spellings used to make "equal" will now differ;
that is right, but a `didSet` that then fires for a respelling may do visible work once.

### Performance

- Rows are looked up per cell and the selection per row while scrolling.
  Build a row's `DiskPath` once where the rows are built;
  never in a draw path.
  `==` is a `memcmp` and cheaper than `String`'s;
  making a `DiskPath` from a native Swift string copies nothing, from a bridged one copies once.
- `name`, `parent` and `appending` are found by bytes for a listing's paths, faster than `NodePath`'s scalar arrays and than the engine's own `dirnameOf`/`basenameOf`, which now call them;
  `DiskPathTests.findsThePartsOfManyPathsQuickly` bounds their CPU time.
  `ext` still goes through `NodePath`: if it lands in per-row code, measure it.
- No benchmarks are added (`docs/process/code.md`, "Speed").
  The gate is the release's frame times: run `FrameTimeGUITests` at the end and compare with step 0.
  Where a speed fix needs a guard, use a CPU-time test (`CPUTime.measureThread`).
- `CommandAvailabilityTests.buildsTheMenuStateForABigFolderWithEverythingSelectedWithoutAFreeze` sits at about two thirds of its one-second bound in a debug build and has crossed it once in a parallel run;
  if it fails, measure it alone before blaming a change.

### Tests and their kits

- Test literals compile unchanged (`ExpressibleByStringLiteral`);
  a test that passes a `String` variable needs `DiskPath(_:)`.
  Change tests mechanically and say how many.
- About 15 stand-in disks implement Operations' file-system protocols (`IdentityFileSystem` and the protocols built on it, and `BatchRenameFileSystem`), 14 implement `ExplorerFileSystem` and 4 `StateFileSystem`;
  `rg -n ': .*(IdentityFileSystem|AnalysisFileSystem|WriteServiceFileSystem|UndoFileSystem|BatchRenameFileSystem|ExplorerFileSystem|StateFileSystem)' Tests` lists them.
  A stand-in that keys by `String` cannot hold two spellings: give it `DiskPath` keys when its protocol converts.
- `TemporaryDirectory.path` (`Tests/BrowseyTestSupport`) is `/var/folders/…`, not the real path, though its comment says otherwise.
  Tests comparing with `asOnDisk()` take `FolderIdentity.realPath` first.
  Fixing the helper is welcome, as its own commit.
- Make accented folders in tests with `mkdir(2)` and `open(2)`, never `FileManager`, which respells.
- A real APFS folder cannot hold both spellings of a name: such tests use a stand-in listing.
  Disk-image tests (`DiskImage` in `Tests/BrowseyTestSupport`) cover HFS+, FAT32, exFAT;
  follow the neighbours on which are release-only.
- Two menu tests fail only when all BrowseyAppKit suites share one process (`docs/state/known-issues.md`): do not run `--scope 'BrowseyAppKitTests'`.
- Out of scope, noted: a name that is not valid UTF-8 is repaired to U+FFFD on listing and cannot be addressed afterwards.
  `DiskPath` cannot hold it either.
  Leave it;
  add a line to `docs/state/known-issues.md` if it is not there.

## Tests to be done

For every step:

1. The step's own new tests fail before the change and pass after (say so in the commit body or the report).
2. `scripts/ci.sh --scope '<the families touched>'` while working;
   `scripts/ci.sh` (everything) at the end of the step: build with zero warnings, all tests, the `url-paths` guard, the format lint.
3. `git diff --stat Tests/Golden` is empty.
4. `AccentParityTests`, the `TwoSpellings…`/`…AccentTwins…` suites, `ComposedAccent…` and `SavedSpellings…` suites green.

At the end, once:

5. `BROWSEY_RELEASE_TESTS=1 scripts/ci.sh` (the 150,000-file paste, the disk-image suites that are release-only, the guards' own tests) and `BROWSEY_LARGE_FILE_TESTS=1` for the large-file suites.
6. The fuzz tests at the day's seed and at the seed used in step 0.
7. `BROWSEY_GUI_TESTS=1 scripts/with-test-lock.sh swift test --no-parallel --filter GUITests`, and the frame times against step 0: no clear slowdown of a median or of the share of late frames.
8. `scripts/ci.sh --full`.
9. A hand check in the built app (`tools/capture/README.md`): in a folder stored composed and one stored decomposed, open, rename with an accent, New Folder with Selection, Extract, Move To typed in the other spelling, add and recognise a favorite, quit and reopen.
   Say what `report.json` and the pictures show.
10. A saved-state check: copy a real user-data folder from before this work (or write one as an earlier version would, with `DiskPath.asAURLSpells()`), launch on it, and confirm tabs, favorites, folder views and workspaces come back and each file is rewritten at most once.

New tests this plan adds, beyond each step's own: a stand-in disk holding two spellings run through the whole write path (paste, rename, Trash, Undo) once the engine's protocols take `DiskPath`;
a name beginning with a combining mark through path arithmetic;
the guards' own tests.

## How to work in this repository

- Read `CLAUDE.md` and `docs/principles.md` first.
  Work in a worktree of its own (`.claude/worktrees/<name>`, branch `claude/<name>`), never in the main checkout;
  commit there;
  nothing goes to `main` until the owner says, and nothing is pushed.
- One commit per change that can stand alone, the subject at most about 72 characters saying what is now true, a blank line, then plain sentences.
  No `Co-Authored-By` trailer.
  A step of this plan is several commits;
  a step's bookkeeping in this file goes into the commit that did the work.
- One `scripts/ci.sh` or `swift test` at a time on the Mac;
  `scripts/ci.sh` waits for any other run itself, and a `swift test` of your own goes through `scripts/with-test-lock.sh` (`CLAUDE.md`).
  A run that stalls or fails now and then is looked into (`docs/process/debugging.md`), not run again.
- Goldens are expected results kept by hand;
  none should need a change here.
  If one seems to, stop and ask.
- Comments describe the app on its own terms: no "previously", no step numbers, no record ids.
- Do what the step says.
  What else is found goes into the report, not into the change.
- Where a choice is the owner's (a behaviour that changes for a person, a format, a rule in `docs/decisions.md`), stop and ask with a recommendation.
- If agents are used for parts of a step, each gets its own worktree, is told the commit to start from (an agent's worktree starts at an older commit), and its commits are cherry-picked and reviewed.

## Conventions to persist

So that a later change cannot quietly undo this.
Step 8 writes them;
nothing here is optional.

1. **The comment on `DiskPath`**: rewrite it as the rule the type now holds: a path is a `DiskPath`;
   a name is a `String` or a `NameKeys.Exact`;
   where a `DiskPath` is born and where it gives up its string;
   the boundary files;
   "respell once where a path enters, never match loosely at lookup";
   the list of deliberately loose comparisons.
   Date it and say what it replaces.
2. **`docs/process/paths.md`** (new, listed in `docs/README.md` and under "Read first" in `CLAUDE.md`): a short how-to for anyone writing code that touches a path.
   What type to use;
   a table "I have X, I need Y" (typed text → `asOnDisk()`; a panel's or a drop's URL → `init?(urlSpelling:)` then `asOnDisk()`/`itemAsOnDisk()`; a `DiskPath` for a system call → `url(isDirectory:)` or `fileURL()`; a name to show → `.name`; a C call → `.string`);
   the don'ts (`URL(fileURLWithPath:)`, `url.path`, `FileManager` path-taking creators for a person's item, `hasPrefix` on a path's string, a `String` field for a path, `Set<String>` of paths, sorting paths with `<` for display);
   how to test (the three folder kinds; `mkdir(2)`; a stand-in listing for twins);
   the facts about `URL` from this plan.
3. **`CLAUDE.md`**: three lines under a "Paths" heading pointing to the two documents above and naming the guards.
4. **Lint guards in `scripts/ci.sh`** (`scripts/lib/path-conventions.sh`, which took in the readback check, each check with an allow-list file keyed by file and line text, as the existing one is, and with its own tests in `Tests/BrowseyFoundationTests/Release/`).
   Each fails naming file and line, says the rule in one sentence and points to `docs/process/paths.md`:
   - a path read back from a URL (exists);
   - `URL(fileURLWithPath:` or `URL(filePath:` outside the boundary files;
   - a stored property, parameter or return named `path`, `…Path` or `…Paths` typed `String`, `String?` or `[String]` in `Sources/` (the allow-list holds relative paths and the leaves, each with its reason);
   - `Set<String>` or `[String:` on a line whose declaration is named as paths;
   - `FileManager`'s `createDirectory(atPath:`, `createFile(atPath:`, and `write(toFile:` outside an allow-list of the app's own files;
   - `.string.hasPrefix(`, `.string ==`, `.string !=` between two paths (a loose comparison is written through a named helper that says why).
   These read text, not types: say in each what it cannot see.
   They are a net under the compiler, which is the real guard once the fields are typed.
5. **Tests that stay**: `AccentParityTests` and the twin suites are the behavioural guard;
   a comment at the top of each says what it protects and that a new feature touching paths adds its step there.
6. **`docs/process/reviews.md`**: one line under what a reviewer looks at: a change that touches a path is checked against `docs/process/paths.md`.
7. **This plan** moves to `docs/records/` when done, with its status line saying what was done and what was left.

## When it is complete

All of these hold, and the report says how each was checked:

- No stored property, parameter or return value that holds a whole path is a `String` in `Sources/`, except the allow-listed leaves and relative paths, each with its reason.
- The aliases, the three property wrappers, the helper functions named above and every `// path-border` line are gone;
  `NameKeys.Exact` is used for names and normalised keys only.
- No comparison of two paths other than `==` on `DiskPath` or a listed loose comparison with its comment.
- `scripts/ci.sh --full` passes: zero warnings, every test, every guard, the format lint.
  The release-only, large-file and GUI tests pass.
  Frame times show no clear slowdown against step 0.
- `git diff --stat <start>..HEAD -- Tests/Golden` is empty, and saved files round-trip byte for byte when nothing is respelled.
- `AccentParityTests` covers composed, decomposed and plain folders with no known-issue left open, or each one left is listed with why.
- The conventions above are written, the guards are in `scripts/ci.sh` with their tests, and the guards fail on a scratch line of each kind (shown in the report, then removed).
- The hand check and the saved-state check were done and are described.
- A report in the form of `docs/process/reviews.md`: what was done, what was checked and how, what was not, what was found and left with a recommendation for each.
  The owner decides on landing.

It is not complete if any step was landed with a failing or skipped test, if a golden changed, or if a comparison was loosened to make a test pass.

## Risks, and backing out

- **The size.**
  Most files change.
  Keep steps small enough to read;
  a step whose diff cannot be reviewed is split.
- **A strict comparison that should have been respelled first.**
  The parity suite and the twin suites are the net;
  when one fails, fix the entry point.
- **Speed in the list.**
  Measured at the end;
  if it slows, the fix is in where the keys are built, not in going back to `String`.
- **Each step is its own commits**, so a step can be taken back alone as long as the steps after it have not started.
  After the cleanup step, backing out means reverting from the end.

## The owner's answers (2026-12-17)

1. **Names stay `String`.** The investigation in [file-name-type.md](../plans/file-name-type.md) found 15 raw comparisons of names, one wrong; the faults were in how names fold, which a type wouldn't fix. Its findings were fixed directly (a rename decides "the item itself" by the file ids, inline rename compares by bytes, one byte key for names drawn).
2. **The engine names what it made as the disk holds it** ([decisions.md](../decisions.md)): nothing to ask on APFS, decomposed on Mac OS Extended, and the disk asked on exFAT and FAT32, only for a name with a character beyond ASCII. The callers' own respelling of their misses goes once it does.
3. **"No folder on screen" is `DiskPath?`**, nil, not an empty path: what builds a path inside the folder, or compares two folders, then says what it does without one.
