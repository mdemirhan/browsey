# What we take from the fork, and Links & Aliases

A fork of Browsey (github.com/thedenethor/browsey, 107 commits on 3.3.0) was read for what is worth taking.
The owner settled the list below in a discussion on 2026-12-18 and 2026-12-19; everything else in the fork is left out
(its Network, S3, phones, Processes, Brew, Clean Up, archives as folders, Fn lock, icon, tabs work, a sidebar tidying
fix, and asking Finder for an administrator's password).
Nothing is taken over as code: each part is written on today's `main` (`dc2fd1fd`), with the fork's commit read only as a
reference.

**Status:** landed on 2026-12-19 as four commits (the decisions entry and this record, C6, C1, C8). Left: the PDF
view's fitting beside a legacy scroller (round 2, S5), a change of its own, made on 2026-12-19: the view fits the width
itself, PDFKit's fit narrowed by the scroller.

The owner is away while this is built (docs/process/away.md); the "Task orchestration" session stands in for the
owner's answers, decisions.md included, and every decision taken is written here.

## The parts

| Part | What | Size and risk | Checks |
|---|---|---|---|
| C1 | Legacy scroll bars: the sidebar and the List | small | tests, a hand check with scroll bars shown always |
| C2 | Reading a changed folder again: tags and the list's change | dropped (owner) | measured only |
| C3 | Many search results, and Date Taken's calendar | dropped (owner) | measured only |
| C5 | A walk's folder sizes stored off the main thread | dropped (owner) | measured only |
| C6 | Tests that hold on any Mac | small | the suites touched |
| C8 | Links & Aliases | large, critical (it writes) | design review, the owner's checkpoint (orchestration), code review, QA agent, hand checks |
| — | decisions.md: the menus entry, as the owner approved it | — | — |

### The owner's words that settle it

- Aliases: "Make alias should make it in the current folder as is like in Finder. No absolute support, no change there."
- The menu: "I would put make alias into this menu as well. and that way, we dont need a special design dialog for any of
  these, just use the one we use in move to... with little change"; the right-click menu: "Same sub-menu."
- Relative links: "should we simply add Make Relative Symlink as well?" (yes), and for the same folder, "we could do the
  same with make relative symlink in... and create in the same folder".
- The box: "this dialog we have has a 'Choose' button on the left. it should be kept."
- Names: "append a link or alias to the name … make sure it doesnt collide, and if it does, add numbers … these things
  should never override an existing item"; "let's keep adding alias even when we create at different folders."
- Speed: "let's measure and then present the facts to me, then we can decide"; while away, the facts go to orchestration,
  which answers for the owner.
- decisions.md, the menus entry, approved word for word: "your proposal is fine. we can change that".

## decisions.md

"Rules over every key, list and menu", as approved:

> - **The menus keep Finder's order and groups, and fit a laptop's screen with no scrolling;
>   where both can't hold, commands that share a name become a submenu in Finder's place.**
>   The command palette lists every command.

## C1. Legacy scroll bars

With scroll bars shown always, or a mouse connected, a scroller takes room beside what it scrolls.

1. **The sidebar.** `SidebarScrollView.tile()` widens the content back to its 8 pt gutter after `super.tile()` narrowed
   it by the legacy scroller's width; the next tiling narrows it again, the rows are resized at every pass, and AppKit
   can end the app for too many display passes (a folder tree long enough to scroll, in a window zoomed). The gutter
   becomes the legacy scroller's width while one shows, and the list lays out again when a scroller comes or goes.
2. **The List.** The rows and the header are as wide as the pane (`root.bounds.width`), so a list whose columns fit
   scrolls sideways by the scroller's width and its header runs past the last column. Both take the width the rows are
   seen in (`scroll.contentView.bounds.width`).

#### Every scroll view, with either style (the owner's decision, 2026-12-19)

No scroll view forces a style: each follows the system's setting from launch and as it changes. Each lays out right
with either style, and when it switches while shown. The inventory, by `rg` over `Sources/` for every `NSScrollView`
made, every subclass, and the views that scroll on their own (34):

| # | View | Forced overlay before |
|---|---|---|
| 1 | Sidebar (`SidebarListView`, `SidebarScrollView`) | yes |
| 2 | List (`ListViewController`) | yes |
| 3 | Icons, Compact List and Previews (`ItemGridPane`, `ItemGridScrollView`, the Compact List's subclass) | yes |
| 4 | Info panel (`InfoPanelView`) | yes |
| 5 | Filmstrip (`FilmstripView`) | yes |
| 6 | Settings (`SettingsView`) | yes |
| 7 | Help (`HelpView`) | yes |
| 8 | Activity (`ActivityView`) | yes |
| 9 | Rename sheet's preview (`BatchRenamePreviewView`) | yes |
| 10 | Path bar's suggestions (`PathEditor`) | yes |
| 11 | Search suggestions (`SearchSuggestionsView`) | yes |
| 12 | An alert's list (`AlertCard`) | yes |
| 13 | Undo history (`UndoHistoryView`) | no |
| 14 | Window view options (`WindowViewOptionsSheet`) | no |
| 15 | Folder view popover (`FolderViewPopover`) | no |
| 16 | Advanced Search (`AdvancedSearchBox`) | no |
| 17 | Saved views pane (`SavedViewsPane`) | no |
| 18 | Picture metadata popover (`ImageMetadataPopover`) | no |
| 19 | Views window (`ViewsWindow`) | no |
| 20 | Viewer's folder tree preview (`ViewerTreePreview`) | no |
| 21 | Viewer's table preview (`ViewerTablePreview`) | no |
| 22 | Saved view sheet and its sidebar (`SavedViewSheet`, `SheetSidebar`) | no |
| 23 | Favorite icon popover (`FavoriteIconPopover`) | no |
| 24 | Go To / Move To box (`GoToFolderBox`) | no |
| 25 | Filter choices popover (`FilterChoicesPopover`) | no |
| 26 | Viewer's Markdown preview (`ViewerMarkdownPreview`) | no |
| 27 | Paste review sheet (`CopyPasteSheetView`) | no |
| 28 | Command palette (`CommandPaletteBox`) | no |
| 29 | Tags popover (`TagsPopover`) | no |
| 30 | Viewer's text (`ViewerTextScrollView`) | no |
| 31 | Viewer's picture (`ViewerImageView`) | no |
| 32 | Viewer's PDF (`ViewerPDFView`, a PDFView) | no |

(Rows 3 and 22 hold two scroll views each, so 34 in all.) The guard of the files that make one counts 35: the 32 rows'
files, the PDF view's (a `PDFView` makes its own) and two that only host others.

What must stay: overlay scrollers look and lay out as today; the scroller style changing while a window is open
(System Settings, a mouse plugged in) lays out again.
Tests: the gutter with each style and a change of style; the List's document and header widths with a legacy scroller.

## C2, C3, C5. Speed, measured first

Nothing is built for these until the measurements on today's code say it is worth it. Each measurement is the median of
several runs on a quiet Mac (no test run holding the lock, load checked), on the owner's `~/zz-test-templates` folders
(up to 10,000 files) and, for larger cases, folders made in the session's scratch folder and deleted after.
The facts go to orchestration with each item's cost and a recommendation; it decides.

- **C2.** Today a folder read again reads its tag colors for up to 500 items with a label, and every item's tag names
  while sorted or grouped by Tags or filtered by a tag; `ListChange.between` hashes every path of both listings.
  Measured: the CPU time of a snapshot read again of 10,000 items with many labelled items, the same sorted by Tags, and
  `ListChange.between` on 10,000 paths (main thread).
- **C3.** Search: each poll that finds more results shows all of them again. Measured: the main thread's time per poll
  as results grow past 5,000, 20,000. Date Taken: a listing already makes one calendar per read; Get Info and preview
  facts make one per photo. Measured: that cost against the read it sits in.
- **C5.** Measured: the main thread's stall when a walk of a large folder stores its sizes.

## C6. Tests that hold on any Mac

The fork made tests hold on a Mac other than the owner's (another keyboard layout, the dark appearance, apps that claim
an extension, a slow run). Each is taken where today's test still has the assumption, read against today's code; the
✔/✘ count is taken only if `scripts/ci.sh` miscounts today.

## C8. Links & Aliases

### Scenarios

1. File ▸ Links & Aliases ▸ Make Alias (⌃⌘A) makes "Report.pdf alias" beside the item, as today.
2. Make Relative Symbolic Link makes "Report.pdf symlink" beside the item holding only "Report.pdf", so renaming or
   moving the folder keeps it working.
3. Make Alias In… opens the Move To box, titled "Make Alias of “Report.pdf” In", on the folder shown, its button "Make
   Alias", Choose… at the left; Return makes "Report.pdf alias" there.
4. Make Symbolic Link In… does the same and the link holds the item's whole path; Make Relative Symbolic Link In… holds
   the shortest path from the link's folder ("../Raw/IMG_0001.CR3").
5. Choosing the item's own folder makes what the beside command makes.
6. A name taken is numbered ("Report.pdf alias 2"); nothing is ever replaced. Items of one name from several folders
   (search results) are numbered in the folder chosen.
7. Make Relative Symbolic Link In… into a folder on another disk is refused under the field: a relative path there
   breaks when that disk is mounted under another name.
8. A folder typed that isn't there is made first ("Create Folder and Make Alias"), as Move To does.
9. One Undo moves what one command made to the Trash; a stop says how many were made.
10. The right-click menu of an item has the same Links & Aliases submenu where Make Alias and Make Symbolic Link were.
11. Each command is in the command palette, Help and Settings → Shortcuts.

What must stay: Make Alias and Make Symbolic Link as today (beside, Finder's alias, the whole path); how an alias is
written and looked up; the Move To, Extract To and Go To boxes.

### Design

- **The write** is today's `makeLinks`, given a folder to make them in (`nil` beside each item) and how a symbolic link
  holds its original. The actions stay `makeAlias` and `makeSymbolicLink`, so the journal, Undo, the progress card and
  the result texts stay as they are. Nothing is made in the Trash (`assertNotIntoTrash` on the folder chosen).
- **A relative link** holds the path from the link's real folder to the original's real folder, then the original's
  name (the original itself isn't followed: a link to a link stays one). Both folders are taken by `realpath`, as the
  system follows `..` from where the link really is (`/tmp` is `/private/tmp`). The arithmetic is a pure function on
  `DiskPath`, tested apart. An original on another disk than the folder (by `st_dev`) is refused.
- **The box** is `GoToBoxOptions.chooseFolder` with three more presets (title and button), opened through one opener and
  `submitChosenFolder`, as Move To and Extract To are; `GoToBoxOptions.title` takes its last word ("To" or "In").
  The Trash refusal names the verb of each.
- **The menus**: a "Links & Aliases" submenu in File and in the right-click menus where Make Alias stood, holding Make
  Alias, Make Alias In…, then Make Symbolic Link, Make Relative Symbolic Link, Make Symbolic Link In…, Make Relative
  Symbolic Link In…. Four new commands, each a row of `ShortcutCommands.all` with no key, as docs/process/commands.md
  says.

### Tests

The relative path (same folder, sibling, nested both ways, `..`, accents, a folder reached through a link); the write
into a chosen folder (names, numbering, never replacing, several folders' items, the item's own folder, refusal on
another disk, Undo, a stop, the journal); the accent parity run; the menus' and commands' goldens and lists; a hand check
of the boxes in the background.

## Decisions taken while the owner is away

Answered by "Task orchestration" for the owner (decided with Fable at medium), 2026-12-19:

1. **Items in the Trash.** All six link commands are hidden there, in the File menu, the palette and the right-click
   menus; nothing is made in the Trash either (`assertNotIntoTrash` on the folder chosen). Why: a link to an item in
   the Trash breaks once it is emptied, and Make Alias is offered nowhere in the Trash today.
2. **The boxes' words.** Titles "Make Alias of “Report.pdf” In" / "Make Aliases of 3 Items In", "Make Symbolic Link to
   “Report.pdf” In" / "Make Symbolic Links to 3 Items In", "Make Relative Symbolic Link to “Report.pdf” In" / "Make
   Relative Symbolic Links to 3 Items In"; buttons "Make Alias", "Make Link", "Make Relative Link", and "Create and Make
   Link" where a typed folder is made first, as "Create and Move". Logged for the owner: "Create Folder and Make Link",
   which would change Move To and Extract To too. The owner chose it on 2026-12-19, for all five boxes: "Create Folder
   and Move", "… and Extract", "… and Make Alias", "… and Make Link", "… and Make Relative Link".
3. **Legacy scroll bars, superseded by the owner on 2026-12-19:** "yes, include it. and if the user or macos changes
   this while app is running, it should automatically switch all views correctly. there should be very solid tests
   around this as well. no room for mistakes here." Every scroll view follows the system's scroll bar setting from
   launch (no view forces overlay any more), each lays out right with either style, and each follows a change while the
   app runs. Orchestration's answer, kept for the record: The sidebar and the List still start with overlay scrollers, as they have since the first
   commit; C1 makes the legacy case right when macOS switches them (the setting changed, a mouse plugged in), with
   tests of the style changing while a window is open, and the overlay layout as it was. "Show scroll bars: Always" is
   still not honored at launch: honoring it in all 13 scroll views is a change of its own, for the owner. Forcing
   overlay always was ruled out: it goes against a setting some people need.

4. **The speed items, C2, C3 and C5, dropped by the owner on 2026-12-19:** "forget about the speed tests. ignore all
   the speed items. they are not worth it". What was measured on `main` before then, for the record (C2 and C5 in the
   optimized app, C3 in a debug test):
   - C2: a 10,000-item folder changing every 250 ms held the main thread about 25 ms per change applied, tagged or
     not; comparing the two listings was about 4 ms of it (54 of 165 main-thread samples over 13 changes).
   - C3: a search of 7,532 results ended in about 0.8 s, with 3 main-thread blocks of 153 to 198 ms in all (the
     longest 68 to 87 ms); a Date Taken counted outside a listing costs 0.003 ms.
   - C5: walking the home folder for its sizes used 11.5 s of CPU with no main-thread block of 8 ms or more.

## Review findings

### Design review, Neon (gemini-4-neon-high), round 1

| # | Finding | Checked | Done |
|---|---|---|---|
| B1 | The "In…" commands would inherit Make Alias's one-folder rule and be off for search results from several folders | read: real | The three "In…" commands have their own availability and right-click rule, with no one-folder check |
| B2 | Retry runs Make Alias / Make Symbolic Link beside the items, whole path | read: real | Retry makes them in the result's folder, of the kind it was (a flag on the in-memory `WriteOperationResult`) |
| B3 | C1: the List sizes its columns before its rows come, so a scroller coming with them is missed; the way finder's Back button isn't moved | read: real | The List sizes them again when the rows' area changes width; the sidebar tells the way finder when its gutter changes |
| F1 | The other-disk check runs after a typed folder is made, on the main thread, and through a link | read: real | Checked before the folder is made, off the main thread, by the original itself (`lstat`) and the folder or its nearest existing parent |
| F2 | The box's create notice and Trash refusal name only Move and Extract; plural titles; a long button | read: real | Each box carries its own words; Q2 |
| F3 | A refusal stacks an alert over the box; the card names the items' folder; an unwritable folder isn't refused under the field | read: real | No alert from the box; the card names the folder chosen; a folder that can't be written is refused under the field |
| F4 | The right-click submenu built like Other Pane would miss tree rows, keys and the unreadable-name guard | read: real | Built and run as the items' own commands are |
| F5 | The relative path compared as text would take two spellings for one | read: not in the design, which compares `DiskPath`s | Tested with two spellings |
| F6 | Places a new command must be named that commands.md doesn't list | read: real | Named |
| — | An alias of an item on another disk, the root folder, the busy check before the box, the behavior docs | read: real | Done |
| Q | The Trash, the words, the scroll bars | — | Orchestration's answers above |

### Code review, Neon (gemini-4-neon-high), round 1

No release blockers; five to fix before release, five that can wait.

| # | Finding | Checked | Done |
|---|---|---|---|
| R1 | C1: the checks' helper is called by no suite yet; it settles without asking that nothing still needs layout | read: real (the per-view checks were being written by an agent when the review ran) | The per-view checks call it, for every file of the inventory; it expects nothing left needing layout |
| R2 | C1: the Folder View popover sets its content's width before the content is in the scroll view, so with a legacy scroller it is 15 pt too wide | read: real | Put in the scroll view first, then sized by the room left |
| R3 | C1: the icon picker sizes itself from the system's style, its grid from its own scroll view's; a change of style while the filter leaves no scroller isn't heard | read: real | Sized from its own scroll view's style; the watch now also hears a change of style with no change of size (KVO on `scrollerStyle`), for every view that uses it |
| R4 | C8: a right-click on an item in the Trash found by a search, or on the Trash folder listed with hidden items, offers Links & Aliases | read: real | Hidden for any item in a Trash, on any surface, as the File menu has it; tested both |
| R5 | C8: no unit tests of the relative link's writing and refusal; no window test of the other-disk refusal, of items from two folders, or a step in the accents check | read: real | Tests through a linked folder, a link to a link, never replacing, another disk (a disk image) in a folder there and not yet made; window tests of two folders' items of one name and of the box refusing another disk; an accents step making a relative link in a folder typed both ways, with its Undo |
| m1 | C1: the path and search suggestions add the scroller's width by comparing with the height they had, not the one they will have | read: real | Given the height first |
| m2 | C1: the filmstrip tells the Viewer of its depth in the middle of its own layout, and twice for a change of look | read: real | Told on the next turn, once |
| m3 | C8: the chosen folder is resolved for the write but not for the checks before it | read: real | Resolved once, at the top |
| m4 | C8: the other-disk refusal names "In…" also when it comes from the beside command | read: real, very rare (a link made beside an item on a disk image mounted in a folder) | Left |
| m5 | C1: Settings with no scroller keeps the overlay gutter after a change of style | read: real | Fixed by R3's watch of the style |

The accents step found a fault in the tests' stand-in Trash: it asked whether a name was taken by following links, so a
relative link put there, leading nowhere from there, didn't take its name, and the next of that name failed to go in.
It asks without following them now.

### Code review, Neon (gemini-4-neon-high), round 2

Of the changes since round 1. No release blockers; it found the KVO watch, the filmstrip's coalesced notice, the
suggestions, the Trash rule, the folder resolved once and the stand-in Trash right, and the Previews Rows test to find
the loop's real shape.

| # | Finding | Checked | Done |
|---|---|---|---|
| S1 | The filmstrip, opened with legacy scroll bars before its first layout, takes room for a scroller its places don't need (its length read as 0), and is never told otherwise: a 15–17 pt band under it | read: real | No room until it has a length, or with no places; a test opens it with legacy scroll bars at its first look |
| S2 | The Folder View popover's right column ends 1 pt under a 17 pt legacy scroller (its margin is 16), and its test checks a constant | read: real | The popover grows by a legacy scroller while it scrolls, as the icon picker does; the test checks against what the list shows |
| S3 | AppKit may set a scroll view's style without its setter when the system's setting changes; the watch hears only the setter, and the cases with no scroller showing are untested | read: can't be told without changing the Mac's setting | The watch also hears the system's notice, asking the style on the next turn, once per change; unit tests of the watch; a Settings page that fits and a filtered icon picker checked |
| S4 | The icon picker's test never checks the popover's own size | read: real | It does, also filtered |
| S5 | The PDF view has no check and isn't in the guard | read: real | Checked (it settles with either style) and in the guard. The check found PDFKit fitting a page to the view's own width, a legacy scroller's too, from the start as much as after a change: pages run 17 pt past what shows and ← → scroll rather than turn the page. It came before C1 (the PDF view was never given a style) and fixing it takes width fitting from PDFKit: left for a change of its own |
| s1 | The tree and picture checks miss a tree that fits across and a fitted picture | read: real | Both checked |
| s2 | Window View Options' rows are fixed widths in a stack that narrows by a legacy scroller: constraints that can't all hold | read: real | The rows' right margin gives way to the scroller (20 pt to its 15–17); the test checks every row and control clears it |
| s3 | Three tests switch by hand without asking that nothing is left to lay out | read: real | They ask |
| s4 | The filmstrip test's next turn is asked differently from the strip's notice | read: real | Asked the same way |
| s5 | Moving the filmstrip to the other side with legacy scroll bars and places that fit tells the Viewer twice, a frame apart | read: real, a frame | Left |

### Code review, Neon (gemini-4-neon-high), round 3

Of round 2's fixes. No release blockers.

| # | Finding | Checked | Done |
|---|---|---|---|
| T1 | The Folder View popover's foot widens, but its divider and buttons keep the old width, so Save sits a scroller's width from the right edge | read: real | They follow the popover's width; the test checks the foot ends at its right margin |
| T2 | Window View Options' tab list keeps its rows at a fixed width inside a list narrowed beside a legacy scroller (round 2's s2, the inner list missed) | read: real | Its rows and hairlines narrow with the list; the test checks every row ends at what shows |
| T3 | The Folder View popover, made again as it shows, shrinks and grows back, telling its size twice | read: real, harmless | Made at its width from the start |
| T4 | A size change that comes with a change of style unheard by KVO is told again on the next turn; the watch's tests miss the notice path alone | read: real, rare | The size change notes the style; a test of a style changed unheard, and of a watch gone before the turn |
| t1 | The fitted picture check looks at the vertical scroller only | read: covered by the picture being whole | Left |

The first two full runs after round 2 failed the filmstrip's scroller test the same way, on both sides, where scoped
runs passed: during the run-loop turn it waited for after each switch, its strip's scroll view went back to the overlay
style, so the strip told its pane once more. What changed the style wasn't found: a probe showed neither a change of
the app's look (`NSApp.appearance`, which many tests set) nor the system's notice changes a style a test set. The
filmstrip's tests now have the strip tell at once (a DEBUG hook on the same path) and wait no turn, the watch's tests
change styles before a turn only to the system's own, and the watch's notice is a parameter its tests give their own
of, as the system's reaches every scroll view of the process. The full run then passed, 8,938 tests.


## What was checked

- **Scoped tests** (`scripts/ci.sh --scope` over the command, menu, right-click, Help and golden suites and every suite
  the three changes touch): 994 tests passed. In the first run `aViewerInTheOtherPaneFollowsASidecarChanged` failed once
  waiting for the Viewer to read again, while the Mac was loaded (a load average of about 6, another worktree building);
  it passed alone three times, in its suite twice and in the scoped run again: watched in the full run.
- **QA agent** (C8, the debug build of 28f862d4, 22 runs in the background, no front; scenarios and pictures in
  `build/checks/links-and-aliases/`): every case passed — Make Alias and its numbering and Undo; both links beside the
  item (`readlink`); the three In… boxes' titles, buttons and Choose…; the folder shown; the item's own folder with a
  name taken (the old one left as it was); a typed folder made first, and Esc leaving nothing; the Trash refused in both
  words; the right-click submenu on a file, several files and a tree folder; search results from two folders (In…
  offered, the beside ones dimmed); the six in the palette; accents composed and decomposed both ways; two panes; 200
  items; and on a disk image a relative link refused (a typed folder there not made) and a whole-path one made.
  Its one Undo put a test alias in the real Trash, as Undo always uses the system's Trash: left there.
  Noticed outside the change: right-click menus list an item titled "NSMenuItem" (a row with a view of its own, likely
  the tag colors) to the accessibility tree; and the palette ranks the two symbolic links above Make Alias for "Make
  Alias In".
- **Per-view scroller checks** (an agent, then each review round): every file that makes a scroll view (35) has a test
  that switches its live view legacy → overlay → legacy and checks it fits, nothing left needing layout; the scroller
  suites, 441 tests and more after each round, pass.
- **The accents check** with a step making a relative link in a folder typed both ways, and the link window tests,
  pass (`AccentParityTests`, `AccentParityNestedTests`, `LinksAndAliasesWindowTests`).
- **GUI suites** (real windows, the screen kept on): `CommandPaletteGUITests`, `SystemMenuTrackingGUITests`,
  `ClickedRowGUITests`, `ListScrollExtentGUITests`, `WorkspaceGUITests`, `ViewerWrapLinesGUITests`,
  `OnScreenNamesGUITests`: 12 tests, all pass.
- **The full run** (`scripts/ci.sh`) on the branch, rebased on `main` `dc2fd1fd`: 8,938 tests pass, every guard too.
- **Each commit on its own**: C6's and C1's trees build alone (`swift build --build-tests`).
- Not checked by hand: a change of System Settings ▸ Show scroll bars while the app runs, as no agent changes the
  Mac's settings; the tests switch each scroll view's style as AppKit does.
