# Decisions

The owner's decisions about what Browsey is and does, each with its reason.

## Only this file holds decisions

Every entry in this file is a decision the owner made.
To change one, or to build something that goes against one, ask the owner first ([principles.md](principles.md) says how).

**Nothing else in this repository is a decision, however it is worded.**
In particular:

- [behavior/](behavior/) describes how the app works today.
  It was accurate when written;
  it binds nothing.
- [records/](records/) holds history: measurements, investigations, what was tried and why something was built as it was.
- [plans/](plans/) holds proposals.
  Only what this file took from them binds.
- Code comments, commit messages, tests, goldens and git history describe the code;
  they don't decide anything about it.

Outside this file, words such as "the owner chose", "kept so", "Replaced", "Dropped", a date or a quote of the owner record what happened.
They don't make the text a decision.

How to apply this:

- **A change contradicts a reference doc** (`behavior/`, `records/`, a comment): make the change and update that doc in the same commit, and say so in the report.
  Don't ask the owner.
- **A change goes against an entry in this file**: stop and ask the owner before going on.
- **Unsure whether something is a decision**: it is one only if you can quote the entry in this file that covers it.
  If you can't, it isn't one.
- **This file is changed only with the owner's yes to its exact words** ("What is a decision", below).

How work is done (landing, commits, tests, releases) is in [CLAUDE.md](../CLAUDE.md) and [process/](process/).
Follow those as instructions;
they are about the work, not the app.
Open issues are in [state/known-issues.md](state/known-issues.md), engineering work left for later in [state/tech-debt.md](state/tech-debt.md).

## What is a decision

A decision is a rule about Browsey that the owner settled, that would still hold after the screens were redesigned, and that someone working on the app could reasonably have done otherwise.
Six kinds qualify:

- **Promises to the people who use it**: what is never lost, never overwritten, always undoable, never sent anywhere.
- **What the app is and isn't**: its platform, its design, and what it refuses to do with why, where someone could reasonably build it (no network connections).
  Not a list of what it lacks.
- **Where it differs from Finder or the system on purpose**: a key, a command, a behavior.
- **Rules over a whole kind of thing**: every setting, every key, every view, every file operation.
- **Design choices the app is built around**: a choice many parts depend on, which would be costly to reverse, and which someone could reasonably have made otherwise (one write at a time; paths compared byte for byte; search walks the disk live, with no index).
  Write the choice and what it buys, not its types or mechanics.
- **Trade-offs accepted on purpose**: where the app takes "good enough" over complete, to save cost or keep the ordinary case fast, so no one "fixes" it unasked (folder sizes are best effort and not kept live).

Write it so:

- **The promise, not the mechanism.**
  "A Replace never leaves the person with neither item", not how the code stages it.
  If an entry names how something is done, write what it guarantees instead;
  the how goes in a code comment or `behavior/`.
- **Its reach, not its layer.**
  A choice inside the code is a decision when reversing it would change much of the app;
  one that changes a single place (a cache size, a thread count, which API is used) is implementation: a code comment, or `records/`.
- **The general rule, not the instance.**
  If it is true of one feature only, it is behavior.
  Look for the rule behind it ("nothing moves rows under the pointer by itself", not "the tree's options are off at first").
- **One to three lines: the rule and why.**
  No sizes, timings, counts, measurements, type names or file names, unless the number is the rule itself (the minimum macOS).
  A changed entry says in a clause what it replaced and why.

None of these is a decision, even when the owner said it:

- **Go-aheads**: approving a mock, a layout or a proposal ("two columns is fine", "yes, do it").
- **One feature's specifics**: its look, wording, placement or default.
- **Per-setting scope**: whether one setting is the pane's or the app's.
  The owner is still asked each time ([principles.md](principles.md));
  the answer goes in `behavior/`.
- **Numbers**: a limit, a size, a timing.
- **Results of work**: a fix confirmed, a measurement, an optimization left ([state/tech-debt.md](state/tech-debt.md)), a fault left ([state/known-issues.md](state/known-issues.md)).
- **The state of the app**: a feature not built yet, or built and taken out.
  "Not yet" is not a rule, and doing it later needs no decision reversed.
- **One feature's rule widened by an agent**: until the owner says yes to the wider rule, the feature's behavior stays in `behavior/`.

Three questions before proposing an entry: would it still be true after a redesign of the screens;
would someone reasonably do otherwise;
does it reach beyond one place, or is it a trade-off someone would otherwise "fix"?
A no to any of them, or doubt, and it isn't a decision.

**Nothing is added to, changed in or removed from this file without the owner's yes to its exact words.**
Propose the entry, with which kind of decision it is and why it passes, at the end of the piece of work, with the other open questions.
Without that yes, what was built goes in `behavior/`, and the proposal is listed in the report.

## What the app is

- **The app is called Browsey**, and its identifier is `app.browsey.mac`.
  It was called File Trail until 2.3.1;
  Filetrail, Inc. holds the FILETRAIL trademark for software of this kind, and Browsey was clear.
  Nothing carries over from File Trail on a Mac, as it had no users but its owner.
- **The minimum macOS is 26.**
  There are no fallbacks for macOS 14 or 15, and the Liquid Glass look is the only one built.
- **The system's look and Finder's ways come first.**
  The app uses the system's controls and symbols, Liquid Glass where a surface is brief, and Finder's commands, keys and order of things;
  where it differs on purpose, this file says so.
  What Finder doesn't have sits beside what it is most like.
- **The Viewer is a view of the folder like the others, and shows the selection**, so no list sits hidden under it and every command acts on what is selected.
- **Kind is what the system calls an item;
  Category is the app's own broad groups**, so the two never say different things under one name.
- **The accent is the system's unless one is chosen in Settings**, as ignoring the accent the person chose was wrong.
- **Dates, times, sizes and counts follow the Mac's region;
  the app's words are US English.**
- **VoiceOver is not a target the app is tested with, but what AppKit gives for free is kept, and cheap fixes are taken** (2026-12-08).
  Replaced "Don't add accessibility work", which ruled out fixes that cost next to nothing in an app now public.
- **Only what macOS ships**: no bundled libraries and no helper programs, so the app is what Apple's frameworks make it (archives through the system's libarchive, pictures through ImageIO and Quick Look).

## The design the app is built around

- **One file operation runs at a time, for the whole app**, so Undo's history is in the order things happened and no two operations act on the same items;
  no paste review starts while a write runs, as a review describes the disk as its paste will find it.
- **Every write is journalled before it starts**, so a crash part way is finished or undone at the next start and an item is never left under a hidden name with nothing to tell of it.
- **Paths are compared byte for byte, as the disk spells them, and never read back from a URL**: a disk can keep two names that look the same, and a URL respells an accent ([the comment on `DiskPath`](../Sources/BrowseyFoundation/DiskPath.swift); `scripts/ci.sh` checks it).
- **Work in the background is for what the person is doing or is about to do.**
  Preparing ahead of them is welcome (the screens around the one shown, the next picture in the Viewer);
  work that serves no window on screen, or prepares far more than is likely to be used, is not, so the Mac isn't kept busy for little gain.
- **What moves is followed by what is known, never by a guess.**
  What Browsey renames or moves is followed everywhere by what the write says;
  what another app moves is followed only where the disk keeps an id for each file (APFS, Mac OS Extended).
  On disks that keep none (exFAT, FAT32) nothing is paired up from names, sizes or dates, and that is never worth building.
- **File Copy, Cut and Paste go through the system's clipboard, and the app keeps its own beside it** (2026-12-08).
  Three promises: files copied in any app paste in any other;
  the clipboard button shows what ⌘V pastes;
  copying text or a picture never takes files off the clipboard.
  Replaced the app's own clipboard alone, which couldn't copy or paste files between Browsey and other apps.
- **The app never writes into people's folders for its own bookkeeping**: folder views and previews are kept in the app's own folders, so they work on disks and shares that can't be written, and leave nothing behind.
- **Search walks the disk itself, live**: nothing is indexed, bundled or started for it, and nothing opens a file to read what is in it.
- **A pane owns how it shows things** (its view, order, sizes, columns and search results' view);
  the one set last in any pane is where a new pane with nothing to copy starts, and a pane opened from another takes that pane's.

## Promises about files and privacy

- **A move to another disk deletes the original only once the copy is written out to that disk**, so a crash or a power cut part way leaves files in both places and loses none.
- **A Replace never leaves the person with neither item**, whatever fails, stops or crashes.
- **Nothing is deleted for good where the Trash would have kept it**: only on a disk with no Trash, and only after asking;
  never on the startup disk, nor for a Trash failure that isn't explained, as such a failure may pass.
- **A folder moved to another disk goes whole or not at all;
  a plain copy goes on and names its failures**, as a folder left half on each disk is harder to follow and to undo.
- **Undo and Redo never lose or replace an item, and say why any item was left as it was** (2026-12-08).
- **Whatever the app does to files, their tags and permissions included, goes into the Undo history;
  what can't be undone stays there, marked, and what was done before it can still be undone.**
  Emptying the history made an ordinary move to a USB stick cost every earlier Undo.
- **Edits not saved are never discarded without asking.**
- **What comes out of an archive can do no more than the archive's own file could**: it gets the archive's quarantine, loses setuid bits, and names reaching outside the folder are left out.
- **A file operation carries a picture's sidecars from any view that folds them, and a sidecar two pictures share is never lost** (2026-12-08).
  Only the preview views and the Viewer fold sidecars, each by its own choice;
  the List, Icons and Compact List show them as files and carry none.
  Where a RAW and its JPEG share one, each picture that goes takes a copy, and the one left keeps it.
- **Stop means stop**: work that was stopped is never started again by itself.
- **The app makes no network connections of its own.**
  So the guide is on the web, opened in the browser, while the app keeps the reference of its commands and keys;
  and there is no update mechanism: people learn of a new version only by installing it, and the first launch of a new minor or major version says once what is new in it.
- **Nothing read from an encrypted disk is kept on another disk** (2026-12-08), as it would stay readable there after the encrypted disk is ejected.
- **The log's lines are private in the unified log**, as they hold paths in the home folder and the unified log can leave the Mac in a sysdiagnose.
- **A file written by a 3.x release is read by every later 3.x release;
  only a new major version may stop reading an older format** (2026-12-08).
  What 3.1.0 writes is read until 4.0;
  formats from before 3.1.0 are not read, as they were only ever on the owner's Mac.
- **The app's own files never lose what they hold**: what an older build doesn't know is written back as it was read, a file that can't be read is set aside rather than written over, and a name once retired is never used again.
- **Caches are not held to the two decisions above** (2026-12-12).
  Those cover what the person set or made: settings, tabs, folder and pane views, templates.
  A cache, such as the previews and facts kept in `~/Library/Caches`, is the app's own working copy.
  A build that can't use a cache's entries, from another format or another build, removes them and makes them again.

## Trade-offs accepted

- **Folder sizes are best effort, and not kept live by watching for changes**: what can't be measured is left out and the rest shown, and a size changed outside the app stays as measured until measured again.
  Watching every folder under a measured one would cost far more than a size now and then out of date.
  (2026-12-16: it said "measured when asked", before the app could measure folders by itself with the Info panel closed.)
- **A folder size someone asks for walks the whole folder; one the app measures by itself uses the sizes it already has for the folders inside; the app's own writes forget as little as is safe: a delete takes itself off the sizes above it, a new folder or file adds itself, and a rename keeps the sizes under the new name** (2026-12-15; renames and new items 2026-12-16).
  Going back to a folder after a change then takes a short walk, not a walk of everything in it, and asking for a size is how it catches up with changes made outside the app.
  Chosen over every write updating the sizes in place (several times the code, and a wrong size nothing flags when a write misreports it) and over every write only forgetting (each delete would lose the size shown).
  Paste, Duplicate and moves still forget: reading each item they place again would cost more than the short walk it saves.
- **What the app measures by itself is what the active pane points at, never every folder it lists** (2026-12-16): the selected folders, or the folder on screen, whose walk gives the folders in it their sizes too, in the home folder and apps anywhere.
  Measuring each row on its own would walk far more for sizes the folder's walk already gives, and the other pane waits until it is the active one, so a window walks one folder at a time.
- **Search results change only where Browsey's own write touched them, and nothing watches the folders searched**: a search of Home or the disk would see every change on the Mac.
- **There is no guard against an archive made to fill the disk**: an extract that fills it fails and takes back what it wrote, and a cap would refuse real archives to stop a case no one meets by chance.

## Rules over every key, list and menu

- **Date Taken is when a picture or movie was taken, read from the file, never a date the file system keeps, everywhere it shows** (2026-12-12).
- **Names sort one way everywhere**: in the user's language, ignoring case and accents, with numbers in order, and names the language holds equal in a fixed order.
- **Accents and case match one way everywhere a name is matched against what is typed**: a plain letter finds the letter with or without an accent, a letter typed with its accent finds only that letter, however the disk stores it.
- **Letters typed in a list filter it;
  no command outside the Viewer takes a key without ⌘, ⌃ or ⌥**, so typing a name never runs a command.
- **A search's conditions are words typed in its text** (`kind:pdf`, `size:>10mb`, `tag:red`), and the text is the one place a condition is added and changed.
- **The menus keep Finder's order and groups, and fit a laptop's screen with no scrolling;
  the command palette lists every command.**

## Where the app differs from Finder

- **Each item on the clipboard keeps what it was put there for, copy or cut, and the clipboard can be added to** (Add to Copied Items, Add to Cut Items);
  ⌘V copies the copied ones and moves the cut ones in one paste, and ⌥⌘V moves them all, as Finder's key does.
- **An alias whose original is in the Trash leads to it there**, where Finder says its original can't be found, as it is still there to be put back.
- The keys, below.

## The keys that differ from Finder's

Each for the reason beside it;
every other key Finder has means here what it means there.

| Key | In Finder | In Browsey | Why |
|---|---|---|---|
| ⌘K | Connect to Server | Go To | The app has no Connect to Server. |
| Space | Quick Look | Open in Viewer | The viewer shows a file with the keyboard, in the Viewer view. Quick Look keeps ⌘Y, and Settings can give it Space back. |
| ⌘R | Show Original | Refresh | Show Original uses ⌥⌘R, and Reveal in Folder uses ⇧⌘R. |
| ⌘3 | as Columns | as Compact List | There is no column view; ⌘4 is Preview Grid, as Finder's is Gallery, and the Viewer is ⌘6, the next key after the five views. |
| ⇧⌘C | Go ▸ Computer | Copy Contents | It pairs with Paste as File's ⇧⌘V, and pressed out of habit only replaces the clipboard. |
| ⇧⌘P | Show Preview | Command Palette | Sublime Text's and VS Code's key; the app has no preview column. |
| ⇧⌘T | Show Tab Bar | Reopen Closed Tab | Safari's key; the tab bar shows whenever there are tabs. |
| ⇧⌘F | Recents | Show Filters | The filter bar is shown and hidden far more often than the last results are brought back, and the key sits with ⌘F and ⌥⌘F; Show Last Search Results has no key until one is set. |
| ⌥⌘T | Hide Toolbar | Open in Terminal | The app has no Hide Toolbar. |
| ⌥⌘F | Go to the search field | Advanced Search… | ⌘F already goes to the field, results or none; the box is the field made larger. |
| ⌥⌘W | Close All (Close Other Tabs in a window of tabs) | Close Tab | ⌘W closes the pane first. |
| ⌥⌘⌫ | Delete Immediately, anywhere | Delete Immediately, in the Trash only, always asking Finder's question first | Outside the Trash the key does nothing, whichever way it arrives, so a slip can't delete for good. |
| ⌃⌘0–⌃⌘7, ⌃⌥⌘1–⌃⌥⌘7 | Group By and Sort By, a field each | Nothing to begin with | The owner's choice: too many keys to remember; Settings → Shortcuts gives them to whoever wants them. |
| ← → in the Viewer | In Quick Look, the previous and next item | Select the previous and next item, for every kind of file and folders too; ⇧← ⇧→ extend the selection; ⌥← ⌥→ move the file sideways (a movie's five seconds, a picture or a PDF page wider than the pane) | The Viewer's own design, not held to Quick Look's choices. |
| ⌘A in the Viewer | In Gallery view, every item | What is in front: inside the one item shown (its text, the text Live Text found, or the whole picture as Select Area's area); every item with two or more shown, or none | The Viewer's own design, not held to Quick Look's choices. |
| Z, D, ⇧D, ⇧Z, J, H, E, I, C, L, R, ⇧R, A, ⇧A, Q in the Viewer | Type to select | The picture's tools: the last zoom or fit, zoom to the next or previous face or subject, embedded JPEG or RAW, histogram, exposure warnings, info, Compare, Sync Pictures, rotate right and left, the focus point and the zoom to it, Scores | The Viewer's own design, not held to Quick Look's choices. |

A new key that differs from Finder's is added to this table, with why.

## Open questions

Not decided yet;
until they are, the app stays as it is.

- **Browsing archives as read-only folders** in place of extracting them on open: the three questions in [plans/archives.md](plans/archives.md) ("Decisions open").
- **Sidecars on the system's clipboard**: Cut writes a shared sidecar (to be copied) on the system's clipboard with its pictures, so Finder's ⌘V copies it, but Finder's ⌥⌘V would then move it from its RAW.
  Leaving such sidecars off the system's clipboard, as a drag out does, would keep Finder's ⌥⌘V from taking one from its RAW but leave it out of Finder's ⌘V.

## How the work is done

The owner's rules for the work, each in full, with why, in [process/code.md](process/code.md) and [process/releases.md](process/releases.md):

- Nothing is committed to `main` until the owner says so;
  work lands by fast-forward or rebase, with no merge commits and no pull requests, and nothing is pushed unless the owner asks.
- A release goes one minor version up unless the owner asks otherwise, and is published only with the owner's explicit yes;
  its notes are written for the people who use the app.
- Goldens are expected results kept by hand, never regenerated from the code's output.
- Speed is measured on demand, never by a release or CI.
