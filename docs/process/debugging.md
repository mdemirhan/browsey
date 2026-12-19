# Debugging notes

What was learned finding two kinds of trouble, kept so it isn't found out again.
The stories behind each cause are in [records/test-failures.md](../records/test-failures.md).

## A test run that stalls, slows or fails now and then

Don't run it again to see whether it passes.
Look once and find the cause:

- The logs of a failed run are kept in `build/logs/failed-*`, with how long each test took.
  Many unrelated tests that took the same time waited on one shared thing, not on themselves.
- First make sure the failed run tested the code that passes now: the lines its issues name (`AlertTests.swift:458`) are checked against the file, and the branch's reflog (`git reflog --date=iso`) says what it stood on at the run's time.
  A branch rebased after its run fails on code `main` had already fixed, and passes alone afterwards for that reason, not for being alone.
- `scripts/ci.sh` samples a test process whose log stops for 10 s into `build/logs/bundles/<bundle>.stall-N.txt`: where every thread waits.
  By hand, `sample` the `swiftpm-testing-helper`.
- A windowless test whose `waitUntil` gives up samples its process's threads into `bundles/wait-<file>-<line>-<pid>.txt` (`BROWSEY_WAIT_SAMPLES`, which `scripts/ci.sh` sets), and the run's result names the file: what the work it waited for was doing then.
- A test process that ends with no "Test run with" summary fails the run, and `scripts/ci.sh` names it: if it exited, the calls that ended it are in `bundles/<bundle>.exit.txt` (written as it exits by `tools/silent-alerts`, which every test process loads; `BROWSEY_EXIT_LOG=<file>` by hand).
- A wait in a full run that gives up with the work it waited for done but for its last step on the main actor is the main actor kept busy, not the work.
  A time limit that only stops a hang (`.timeLimit`) is three minutes for a test that waits on the app bundle's main actor, which a full run keeps busy;
  tests that don't wait on it keep one or two minutes.
  A wait on the main actor (`waitUntil`, `pollUntil`, 30 s by default) only stops a hang, and doesn't check speed;
  a test waits through one of them, not by a clock of its own.
- A full run much longer than [code.md](code.md) gives for one ("Testing"), with nothing else running, means something is wrong.
- Every process of a failed run stalled at the same moment points first at a run of something else beside it ([code.md](code.md), "Testing").
  A build beside a run counts too, though it takes no lock: the system log (`log show --predicate 'processID == <pid>'`) shows WebKit's process launches slowed by it.
  `scripts/ci.sh`'s build gives way to another run's tests, so a run that fails with a build of another checkout beside it is looked at with that in mind.

## Watching the lock

A run that holds the lock stuck keeps every other session's tests waiting, and the session that started it often doesn't see it, waiting on that same run.

- A session that runs other sessions or agents side by side keeps `scripts/test-lock-watch.sh` going while they work: under its Monitor tool, re-armed each time it exits, or in the background, run again each time it ends.
  When it reports a run stalled or held too long, it samples the run's test process into `build/logs/lock-watch/`; its usage gives the times and flags.
- Whoever runs the watch tells the session the run is its, with the sample, and stops the run 2 minutes later if it still holds the lock (`scripts/test-lock-watch.sh --stop <pid>`); the session then finds the cause, as above, before running again.
- A run meant to be long or quiet says so as it takes the lock, so it isn't stopped: `scripts/with-test-lock.sh --expect <minutes> --why <text>`, or `--may-idle <why>` for one that waits with no CPU on purpose.

## Causes found so far, worth a look first

Each has its story in [records/test-failures.md](../records/test-failures.md) ("The causes").

- **The keys or the mouse button of whoever is at the Mac.**
  A failure that comes only while someone uses the Mac points here: code that reads the live input state without its seam, an event a test made without a source of its own, the pointer resting over a test's window, or the system's menu taking input (`aTrackedMenuTakesNewRowsAndClosesFromTheApp` failing in a release while the Mac is in use is this).
- **Swift's shared threads held by work that blocks**: a whole bundle stalled for a minute; work that can block goes through `BlockingWork.run`.
- **A fresh disk image macOS wouldn't attach** ("no mountable file systems"): the cause wasn't found, so if it comes back, keep `hdiutil`'s whole output and the image (its `hdiutil imageinfo`) before anything else.
- **Swift Testing's SF Symbols glyphs in place of ✔ and ✘**, on a Mac that has SF Symbols: `scripts/ci.sh` counted no tests and missed a failure. Every test process behind the lock prints the plain ones (`SWT_SF_SYMBOLS_ENABLED=0` in `scripts/lib/test-lock.sh`).
- **`hdiutil info` leaving out an image that is attached**, now and then on a busy Mac, with the listings before and after it holding it: tests find an image's disks in the I/O Registry instead, where each has the image's `image-path` above it (`VolumeEjectorTests`).
- **A CPU-time check run on an efficiency core**, where the same work counts two to three times the CPU time: `CPUTime.measureThread` runs its work at the highest quality of service.
- **The main actor of the app bundle's tests kept busy** by guards that run seconds of CPU there: sample the bundle's main thread and add up the samples by test.
- **A resource fork written through `file/..namedfork/rsrc`**, which reaches the file only at its last close: tests write it with `setxattr`.
- **A test that takes one reader's start for granted**: on a busy Mac the readers start in any order, so a test holds what it needs and waits for each to begin.
- **A macOS update that changes when AppKit tells the app something.**
  Two unrelated tests failing every time from one day to the next, with nothing changed in their code, points at the system: `softwareupdate --history` says when it changed.
  With the screen locked, the drag tests, the Live Text test that scrolls over the text found, and a Settings window opened from Help fail or stall: `ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked` says whether it is locked, and such a run is run again once it isn't.
  `scripts/keep-screen-on.sh --while <pid>` keeps the display on and the screen unlocked while a process runs, as an agent working while the owner is away does ([away.md](away.md)).
- **A system daemon that quits between two requests of one job, and launchd's throttle on starting it again**, as quicklookd did under a Word document's page: the unified log (`/usr/bin/log show --start … --end … --predicate 'processID == <pid>'`, and launchd's lines with `--predicate 'process == "launchd"'`) shows the exit and the throttle.
- **A late notice from a framework, taken for the one awaited**: run the test alone many times with every core kept busy (`yes`), on the change and on a checkout without it, to tell older from new, and print each notice as it comes.
- **A file the viewer shows, renamed while it lost what it knows the file by**: the unified log of the test process says what was asked of the file's bookmark.

## A Desktop, Documents or Downloads permission question

A debug build signed with the Developer ID (as `scripts/build-app.sh` signs one where the keychain has it) has Browsey's own permissions: macOS takes it for the same app.
So a question that was answered once doesn't come again until the answers are reset.

- An agent never runs `tccutil`: it resets every copy of the app on the Mac, the installed one too.
  It tells the owner what the question is waiting for, and the owner answers it or resets the answers (`tccutil reset SystemPolicyDesktopFolder app.browsey.mac`, and `SystemPolicyDocumentsFolder`, `SystemPolicyDownloadsFolder`).
- The owner starts the app with `open -n`, so that macOS takes Browsey for the one asking, not the shell.
- While the question waits, `sample <pid>`: the thread waiting in the kernel is the read that asked.
- The question's words can't be read without screen recording;
  ask the owner what it says.

What it was, the one time: reading the Finder tags (`getxattr`) of `~/Desktop` to show the home folder.
Reading a protected folder's own extended attributes counts as going into it, not only reading what is in it.
