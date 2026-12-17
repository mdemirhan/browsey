# tools/capture

What the debug app's `--automation` mode (`Sources/BrowseyAppKit/Automation/`) needs:

- `elements.json`: logical element names mapped to accessibility identifiers (`swift`), and whether an element's text is its
  accessibility label (`labelled`). Tests read them too.
- `readme/`: the scenes behind the README's screenshots, taken by `scripts/readme-screenshots.sh`.
- `help/`: the scenes behind the pictures of the guide on the web, taken by `scripts/readme-screenshots.sh --guide` into
  `build/help-shots` ([site/README.md](../../site/README.md)).

A scenario is a JSON file with `name`, `root` and `steps`.
`Sources/BrowseyAppKit/Automation/Scenario.swift` lists every step and says what each does; read it before writing one.
Timing the app with scenarios is in [measuring.md](measuring.md).

## Checking a change by hand

A change that needs trying in the app (how it behaves, looks or feels) is tried by whoever made it, in a debug build driven
by a scratch scenario.
The owner checks by hand only when asked.

- `scripts/build-app.sh debug --out build/check-app` (a release build takes over a minute and is for `scripts/release.sh`
  and `scripts/ci.sh --full`). Quit a running copy first.
- Write a throwaway scenario on a scratch folder (a few thousand items at most, in the session's scratch folder, deleted
  when the check ends: [docs/process/changes.md](../../docs/process/changes.md), "Checking").
- Run the app's binary itself, which runs the scene and quits:
  `CFFIXED_USER_HOME=<scratch home> build/check-app/Browsey.app/Contents/MacOS/Browsey --automation <scenario> --out
  <folder> --elements tools/capture/elements.json --user-data-dir <folder>`.
  `report.json` in the out folder says how each step went; a step that fails ends the scene, and the report lists the
  steps up to it.
  The app's path flags (`--user-data-dir`, `--automation`, `--out`, `--elements`, `--snapshot`) take a relative path from
  the folder the app was started in.
- An agent never `open`s the app: `open` brings it forward as it starts, so keys typed in that moment go to it, and it can
  hand the scene to an installed Browsey or to a copy Launch Services still counts as running, so nothing runs.
- **A scenario runs in the background**: the app never takes the front, so the keyboard stays with the app in use, and is
  kept from App Nap ([measuring.md](measuring.md)). Its clicks, keys, typing and menu steps are made inside the app and
  work there, and its snapshots draw the window in the inactive look (grey window buttons), which the report says of
  each. `"front": true` at the top of the scenario takes the front, as a person's window has it, for what needs it: a
  picture from the screen (`windowShot`, `marqueeShot`, a menu's shot, which a scenario without it refuses before it
  runs), the active look, or what the app does as it becomes or stops being the active app. The README's and the
  guide's scenes all have it. [docs/process/changes.md](../../docs/process/changes.md) ("Checking") says when one is
  run without asking.
- What the steps' own comments don't say:
  - `selectWindow` with `index` counts the explorer windows in the order AppKit lists them, which isn't promised to be
    the order they opened in: tell which one a picture shows by something only it has (a new window's Back is dimmed).
  - `menu` steps fail when a title is missing or dimmed, so they check titles; `choose` fails on a dimmed pop-up; `key`
    steps with modifiers go through the menu bar's keys.
  - `clickTreeRow`'s paths (`"Library@beforeMore"`, `"@afterMore"`, `"@random:<n>"`) are explained in
    `AutomationRunner+Steps.swift`.
  - A `picture` click that opens a Live Text menu (on a date, an address, a number or a link) lists it and closes it at
    once, as its tracking loop would hold the run.
  - The run has a system's clipboard of its own, emptied as it starts, so a scene that copies leaves this Mac's alone.
  - System Events has no accessibility permission here: don't ask for it.
- No before and after pictures for the owner, and no waiting for a look to be approved: look, say in the report what was
  checked and anything that seems off, and commit.
- While trying, build and run; the full `scripts/ci.sh` is for once the behavior is right, before committing.

## Pictures: `snapshot` or `windowShot`

Two steps give a picture, and they answer different questions.

- `snapshot` has the app draw its own window into the picture. It needs no permission, and the window may be covered
  or behind others, so the Mac stays usable while a scene runs. It leaves out the shadow and corners, menus, sheets and
  other windows (a popover is drawn beside it), may leave a movie frame or a translucent material blank or flat, and
  takes about 200 ms. It draws everything afresh, so a view that failed to redraw on screen looks right in it.
  It's the one for what the app is doing: what is selected, which file the Viewer shows, what the bars say, the layout.
- `windowShot` takes the window from the screen with `screencapture`, shadow included, as people see it. It needs
  Screen Recording for Browsey and the window in front and uncovered (it waits two minutes for whatever is over it).
  It's the one for how the app looks (the README's and the guide's pictures) and for anything that draws wrong on
  screen: a stale view, a flash, a picture left behind.
- Neither records motion. `viewerOpening` notes what the Viewer showed at every frame and `scroll` times each frame,
  both in the report, which says more than a video would. A video needs Screen Recording and a capture from outside,
  such as `screencapture -v`.

## Privacy & Security for every build

macOS keeps one entry for `app.browsey.mac` in each list of Privacy & Security (Screen Recording, Full Disk Access, the
protected folders), tied to the signing requirement of the copy it was given to. Signed with a Developer ID, that
requirement is the app's id, a Developer ID certificate and the team, nothing of the build itself. `scripts/build-app.sh`
signs debug and release apps with the keychain's Developer ID Application identity (`scripts/lib/sign-app.sh`;
`MACOS_SIGN_IDENTITY` names another), as the published app is signed, so they all match one entry: what the owner
allows one holds for the others and for the next build. It says "signed with Developer ID" when it did; "ad hoc" when
the keychain has no identity or can't be used now (locked, over SSH), and then every build is asked again.

The entry doesn't match a copy signed ad hoc (one built before this, or on another Mac). When "Browsey.app" is switched
on and still macOS refuses (`windowShot` says "could not create image from window") and asks again, the entry is that
other copy's. Adding the app with + doesn't help, as it is the same entry. What does: the owner removes the entry with
−, the app asks again (for Screen Recording, a `windowShot`), and in that question Open System Settings and the new
entry switched on. Only the owner can answer these questions, and an agent can't see them: ask the owner what one says
before saying what to answer. An agent never runs `tccutil`, which resets every copy of the app on the Mac
([docs/process/debugging.md](../../docs/process/debugging.md)).
