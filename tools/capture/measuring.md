# Measuring with scenarios

How to time the app with `--automation` scenarios: the main thread's stalls, how the Viewer view comes up, a scroll and a held key.
Read it for speed work only; [README.md](README.md) says how to run a scenario, and [docs/process/code.md](../../docs/process/code.md) ("Speed") when speed is measured.

## Timing the main thread

`scripts/stalls.sh` launches into large folders, goes in, back in, Back, Forward and filters them, and lists the main
thread's blocks against a run made before (its header says how). Its runs set `BROWSEY_STALLS_LOG`, which makes the
app write each block of 8 ms or more and a few moments (a step begun, a list drawn whole, a change of the folder applied, the previews all in) to that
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

## App Nap

macOS naps an app in the background whose windows are covered, 30 s after it starts (App Nap): its threads then run at
the lowest priority on the efficiency cores, and the main thread's work takes about five times as long. A run that
leaves the front to whoever is at the Mac (a scenario without `"front": true`, or `BROWSEY_STALLS_LOG` set) keeps the
app from being napped (`AutomationFocus.stayBehind`, `StallLog.start`); one with `"front": true` has the front, where it
is never napped.
`log stream --predicate 'process == "runningboardd"'` says when an app is napped (`Set AppNap state: … active:Y`).
