# tools/capture

What the debug app's `--automation` mode (`Sources/BrowseyAppKit/Automation/`) needs:

- `elements.json`: logical element names mapped to accessibility identifiers (`swift`), and whether an element's text is its
  accessibility label (`labelled`). Tests read them too.
- `readme/`: the scenes behind the README's screenshots, taken by `scripts/readme-screenshots.sh`.
- `help/`: the scenes behind the pictures of the guide on the web, taken by `scripts/readme-screenshots.sh --guide` into
  `build/help-shots` (`site/README.md`). A scene there may take several pictures, and its `setup` list asks for what the
  project needs beyond the fixture, as the script's header says.

A scenario is a JSON file with `name`, `root` and `steps`; `Sources/BrowseyAppKit/Automation/Scenario.swift` lists every step.
The script freezes the clock with `BROWSEY_NOW`.

## Checking a change by hand

A change that needs trying in the app (how it behaves, looks or feels) is tried by whoever made it, in a debug build driven
by a scratch scenario:

- `scripts/build-app.sh debug --out build/check-app` (a release build takes over a minute and is for `scripts/release.sh`
  and `scripts/ci.sh --full`). Quit a running copy first.
- Write a throwaway scenario on a scratch folder (a few thousand items at most, in the session's scratch folder, deleted
  when the check ends: `docs/process/changes.md`, "Checking") and run the app's binary with `--automation <scenario> --out <folder>
  --elements tools/capture/elements.json --user-data-dir <folder>`, with `CFFIXED_USER_HOME` set to a scratch home, as
  `scripts/readme-screenshots.sh` does. `report.json` in the out folder says how each step went.
- A scenario runs in the background: the app never takes the front, so the keyboard stays with the app in use, and is
  kept from App Nap (below). Its clicks, keys, typing and menu steps are made inside the app and work there, and its
  snapshots draw the window in the inactive look (grey window buttons), which the report says of each. `"front": true`
  at the top of the scenario takes the front, as a person's window has it, for what needs it: a picture from the
  screen (`windowShot`, `marqueeShot`, a menu's shot, which a scenario without it refuses before it runs), the active
  look, or what the app does as it becomes or stops being the active app. The README's and the guide's scenes all have
  it. `docs/process/changes.md` ("Checking") says when one is run without asking.
- The app's path flags (`--user-data-dir`, `--automation`, `--out`, `--elements`, `--snapshot`) take a relative path from
  the folder the app was started in. `open` starts it in `/`, so given through `open` (`open "build/check-app/Browsey.app"
  --args …`) each path is a full one, such as `--user-data-dir "$PWD/build/try-data"`: a relative one stops the app at
  launch, saying which.
- Launch it as `scripts/readme-screenshots.sh` does: `open -W -n --env CFFIXED_USER_HOME=… --stdout … --stderr …`, after
  waiting for no copy of that app to run, again until the out folder has `report.json`. A scenario without `"front":
  true` is launched with `-g` as well (or as the binary itself, below): `open` without it brings the app forward as it
  starts, and the run gives the front back only after that, so keys typed in that moment go to it. The first launch after a
  rebuild can hand the scene to a copy Launch Services still counts as running: `open` says the app "was already
  running", the `--env` and output flags don't apply, and the scene never runs.
- With an installed Browsey running (`/Applications`), `open -n` can hand the scene to it, as it shares the debug build's
  id: nothing runs, the out folder stays empty and `open -W` waits for that copy to quit. Run the debug build's binary
  itself instead (`CFFIXED_USER_HOME=… build/check-app/Browsey.app/Contents/MacOS/Browsey --automation …`), which runs
  the scene and quits (2026-12-08).
- A step that fails ends the scene: `report.json` lists the steps up to it.
- `selectWindow` with `index` counts the explorer windows in the order AppKit lists them, which isn't promised to be the
  order they opened in: tell which one a picture shows by something only it has (a new window's Back is dimmed).
- `menu` steps fail when a title is missing or dimmed, so they check titles; `choose` picks a pop-up button's item by its
  title (`{"step": "choose", "element": "tab view view", "item": "Viewer"}`), as its menu would, and fails on a
  dimmed pop-up; `key` steps with modifiers go through the menu
  bar's keys; `snapshot` and `windowShot` give pictures to look at. System Events has no accessibility permission here:
  don't ask for it.
- The folder tree has steps of its own. `treeState` lists its rows as drawn, with a line saying whether it waits to
  tidy, where it is scrolled and where the selected row is; `clickTreeRow` clicks a row (`"path"` from Home, or
  `"Library@beforeMore"`/`"@afterMore"` for the row by a long folder's "N more", or `"@random:<n>"` for a row in view
  picked by `n`) and says how far the row clicked, or for a "N more" the row above it, and the rows above moved as
  drawn, watched every frame, and the rows gone; `wheelTree` (`{"step": "wheelTree", "by": 40}`) turns the wheel over
  it and says how far the rows moved; `pointerOffTree` takes the pointer off it and says how far the selected row
  moved as the tree tidied, at worst and frame by frame as drawn.
- The run has a system's clipboard of its own, emptied as it starts, so a scene that copies leaves this Mac's alone.
  `{"step": "systemClipboard", "action": "files", "paths": ["/…/a.txt"]}` copies files on it as Finder would, `"text"`
  with `"text"` copies text, `"clear"` empties it, `"look"` has Browsey look at it as it does on becoming the active app,
  and `"read"` changes nothing; each says in its message what the system's clipboard holds and what Browsey's does
  ("system: a.txt · Browsey: 1 to copy (a.txt) · only here · put back 2").
- Pictures, and Screen Recording for them: below.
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
requirement is the app's id, a Developer ID certificate and the team, nothing of the build itself (not the hardened
runtime, the entitlements, the timestamp or notarization). `scripts/build-app.sh` signs debug and release apps with the
keychain's Developer ID Application identity (`scripts/lib/sign-app.sh`; `MACOS_SIGN_IDENTITY` names another), as
`scripts/make-release-app.sh` signs the published app, so they all match one entry: what the owner allows one holds for
the others and for the next build. It says "signed with Developer ID" when it did; "ad hoc" when the keychain has no
identity or can't be used now (locked, over SSH), and then every build is asked again.

The entry doesn't match a copy signed ad hoc (one built before this, or on another Mac). When "Browsey.app" is switched
on and still macOS refuses (`windowShot` says "could not create image from window") and asks again, the entry is that
other copy's. Adding the app with + doesn't help, as it is the same entry. What does: the owner removes the entry with
−, the app asks again (for Screen Recording, a `windowShot`), and in that question Open System Settings and the new
entry switched on. Only the owner can answer these questions, and an
agent can't see them: ask the owner what one says before saying what to answer, and leave `tccutil` alone (it resets
every copy of the app on the Mac).

## Timing the main thread

`scripts/stalls.sh` launches into large folders, goes in, back in, Back, Forward and filters them, and lists the main
thread's blocks against a run made before (its header says how). Its runs set `BROWSEY_STALLS_LOG`, which makes the
app write each block of 8 ms or more and a few moments (a step begun, a list drawn whole, the previews all in) to that
file, and leave the front to whatever app has it. Two steps are for it: `{"step": "maximize"}` zooms the window as the
green button does, and `{"step": "type", "text": "image", "queued": true}` puts the keys at the end of the app's queue at
once, as keys typed faster than the app draws wait there.

## How the Viewer view comes up

The `viewerOpening` step (`{"step": "viewerOpening", "name": "jpeg-first", "ms": 2000}`) opens the selection in the
Viewer view as Space does, notes at every frame the display draws what the pane holds (the view before, or the viewer's
body, backgrounds, picture and where it is drawn, bar, status bar and filmstrip), then leaves it. `<name>.txt` in the
out folder lists the looks one after another, frames in a row that held the same being one look, and when each came;
its first lines say how long the press took, when the first frame after it came and the longest gap between frames. A
one-shot opening is the view before, then one look. Nothing runs it by default; run it in an optimized build, as below,
with the Mac quiet.

## The picture in the Viewer

The `picture` step acts on the picture the active pane's Viewer shows alone, at shares of it as drawn from its top left
(`"at": [0.2, 0.1]`): `{"step": "picture", "action": "click", "at": [x, y], "count": 2}` clicks there,
`"action": "drag"` with `"to": [x, y]` drags, and `"action": "menu"` finds the menu a right-click there would show,
without showing it. Its message says what the press hit, Live Text's text selected after it and where the keyboard is;
for a menu, each item with its action, and what was taken out of it as reaching the network (`PictureTextMenu`). A
click that opens a Live Text menu (on a date, an address, a number or a link) lists it and closes it at once, as its
tracking loop would hold the run. The events are made in the app, so VisionKit sees them where the pointer isn't.

## Timing a scroll, once

The `scroll` step (`{"step": "scroll", "distance": 4000, "ms": 1500}`) moves the folder's view a step each frame at
120 Hz and reports, in `report.json`, how long the main thread took per frame, stopping at the end of the folder. A
frame has about 8.3 ms. With `"view": "filmstrip"` it scrolls the Viewer's filmstrip sideways instead, timed the same way.
It moves the clip view itself, so it times the main thread's part even where a trackpad would
scroll on AppKit's own thread. Nothing runs it by default: it's for checking a change by hand. `scripts/frame-times.sh`
measures with the same code, in `FrameTimeGUITests`, in the debug build the tests run in. Automation is in debug builds only, so for numbers close to a
release build, build optimized with `DEBUG` defined, into a folder of its own:

```bash
swift build -c release -Xswiftc -DDEBUG --scratch-path build/timing --product Browsey
```

Then put that binary in a debug app (`scripts/build-app.sh debug --out build/timing-app`, copy
`build/timing/release/Browsey` over `Contents/MacOS/Browsey`, and sign it again as `scripts/stalls.sh` does with
`scripts/lib/sign-app.sh`, so it keeps what Privacy & Security allows Browsey)
and run a scenario that opens a large folder, waits for its previews and scrolls:

```bash
"build/timing-app/Browsey.app/Contents/MacOS/Browsey" --automation scroll.json --out build/timing-out --user-data-dir build/timing-data
```

The `hold` step (`{"step": "hold", "command": "nextViewerFile", "count": 60, "everyMs": 33}`) runs a command as a key
held down repeats it, one every `everyMs` (33 ms at first, a fast key repeat; 1 to 1000) and at most one a frame, `count`
times (60 at first; 1 to 1000), timing every frame meanwhile and the gaps between frames, which show the main thread
held outside them, going on an interval past the last step so its work is timed too. Its steps must fit in 20 s
(`count` × `everyMs`); it stops with what it timed after 20 s, inside a step's 30 with the 5 the runner then waits for
the window, or once the command no longer applies, and says how many steps ran. It is timed as the scroll is, in the
same builds.

macOS naps an app in the background whose windows are covered, 30 s after it starts (App Nap): its threads then run at
the lowest priority on the efficiency cores, and the main thread's work takes about five times as long. A run that
leaves the front to whoever is at the Mac (a scenario without `"front": true`, or `BROWSEY_STALLS_LOG` set) keeps the
app from being napped (`AutomationFocus.stayBehind`, `StallLog.start`); one with `"front": true` has the front, where it
is never napped.
`log stream --predicate 'process == "runningboardd"'` says when an app is napped (`Set AppNap state: … active:Y`).
