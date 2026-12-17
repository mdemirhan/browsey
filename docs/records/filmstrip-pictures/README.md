# The filmstrip's pictures: Quick Look against the Previews view's pipeline (2026-12-08)

Measured on an M4 Max (16 cores, 128 GB, macOS 27.2.1, the internal SSD, its Retina XDR screen in Display P3). The strip
has drawn the Icons view's Quick Look previews since it was 64 points a place; since 2026-12-07 it is 48 to 160. The
owner approved measuring the Previews view's ImageIO pipeline and disk cache for it on 2026-12-08, to switch if the
numbers showed a gain, and then, away, left the rule the decision was made on: switch only on a clear gain in the
strip's fill time on RAWs at 160 points, first visit and return, with no frame regression. What was decided, on their
behalf, is at the end.

Here: [measure-test.diff](measure-test.diff), the test that took the fill times (not in the suite; its `qlscreen`
source was added for "Past 128 points").
The rest is in git history at commit 38f234de (`git show 38f234de:docs/records/filmstrip-pictures/<file>`):
`previews-pipeline.diff`, the change built and tested for the other way (not applied; its comments name the owner as
deciding, which is to be rewritten if it ever is); `scripts/`, what ran the measurements (`measure2.sh`,
`qlnextday.sh`, `measure-screen.sh`, `clone.sh`, `frames.sh` with its scenarios and the two shorter runs of ←,
`quiet.sh` and `lib.sh` for the quiet waits and the test lock); `fill-times.jsonl`, `quick-look-next-day.jsonl` and
`screen-pixels.jsonl`, every run kept; `frames/`, each frame run's report and the app's log of its main thread's blocks.
The numbers below are what they hold.

## What was measured, and how

- **Files**: 2,000 clones (`cp -c`, each its own inode, so neither Quick Look nor the file cache takes one for another)
  of a Sony A1 RAW (`ARW`, 50 MP, 59 MB, a 1616 × 1080 JPEG of its own), and 2,000 of four 24 MP JPEGs (6000 × 4000,
  3.9 to 4.6 MB). Fresh clones for every first visit, so nothing was in the file cache.
- **The two pipelines as the app has them**: Quick Look through the Icons view's store (`IconThumbnails.store`: 16 at
  once, at `ThumbnailStore.pixelSize(forIconSize:)`, 128 pixels up to 64 points and 256 above); the Previews view's
  ImageIO pipeline through a store as `PreviewThumbnails.store` is made (four at once, its disk cache, made in Display
  P3), at the Previews view's steps (256 pixels up to 128 points on a Retina screen, 512 above).
- **As the strip asks**: the test took a 1,280-point strip's screen as 1,260 points over a place and its gap, rounded
  up, 18 places at 64 points (8 at 160), and its range, the screen and a screen either side, as three times that (54, or
  24), asked for at once; the app asks a few more in the middle of a folder (57, or 25). The test asked for the range and noted when each picture came
  ("screen" the places on screen, "range" all of them), then for the next places up to 200 at once ("next", what
  stepping through a shoot brings in), then for the rest of the folder 400 at a time.
- **First visit**: Quick Look's cache emptied (`qlmanage -r cache`), the disk cache empty. **Return**: the range and the
  next places again in the same process, the store's memory let go. **Relaunch**: the same in a new process, after the
  first visit had seen all 2,000 (the worst case for a cache that holds only so many). **Quick Look the next day**: its
  thumbnail agent and image extension stopped before the relaunch (launchd starts them again when asked), so it had only
  its disk cache, as once its memory has let go; this stands in for a later day, as no hours were waited. These runs
  were made with the test of the first series (below), whose relaunch asked for 200 at once, under the sweep's 500: they
  give the time for all 200, range and next together, the range's own time being taken among them, and their first
  visits, of that series's method, aren't used.
- **Frames**: the app built optimized with DEBUG for its scenarios, once as on `main` (Quick Look) and once with the
  strip on the Previews pipeline, on a fresh folder of 2,000 RAWs each run, a window 1,280 × 800 points: the strip
  scrolled 3,000 points over 1.5 s away from the file shown, back, and away again (`scroll` with `"view": "filmstrip"`,
  each frame timed), then 2 s later → held for 60 steps at 33 ms and 3 s after that ← for 60 (`hold`, every frame
  timed); two runs of each build at 64 and 160 points (`scripts/strip-64.json`, `strip-160.json`; each run's report and
  the app's log of its main thread's blocks in `frames/`).
- **A quiet Mac**: each run waited until, for 15 s, the other processes took under a core on average and never three,
  with no build, test or app of another session running; it ran behind the test lock, its others' CPU sampled every
  second, and was run again where another build or test showed up meanwhile (other processes averaged 0.1 to 0.8 of a
  core in the runs kept).
- Medians of three runs for RAWs (their spread was within a few percent), of two for Quick Look the next day, one run for
  JPEGs, as a check; the frames give the range over two runs.
- **A first series was thrown away**: it asked for all 2,000 pictures at once, and past 500 files with loads under way
  `ThumbnailStore` sweeps its list of them at every ask, on the main thread (`started`), which held every picture's
  arrival up by about 450 ms with either pipeline and hid the difference within the range (found by the review). The
  strip never asks for more than its range; the series above asked at most 400 at once. The sweep has since been made
  to come once in as many asks as it goes through (the Icons view at 32 pt and the Previews view at 64 pt have loads of
  800 to 1,000 files under way at once in a maximized window: its time on the main thread over `scripts/stalls.sh`'s
  scenario went from 100 to 150 ms down to 2 ms).

## Fill times, 2,000 RAWs

| | First visit: screen / range / next / rest | Return: range / next | Relaunch: range / next |
|---|---|---|---|
| 160 pt, Quick Look (256 px) | 0.14 / 0.21 / 1.37 / 14.1 s | 16 / 82 ms | 56 / 81 ms; the next day 57 ms, all 200 130 ms |
| 160 pt, ImageIO and disk cache (512 px) | 0.16 / 0.20 / 0.50 / 5.1 s | 9 / 54 ms | 51 / 54 ms |
| 64 pt, Quick Look (128 px) | 0.19 / 0.44 / 1.13 / 13.8 s | 21 / 47 ms | 60 / 47 ms; the next day 62 ms, all 200 106 ms |
| 64 pt, ImageIO and disk cache (256 px) | 0.19 / 0.29 / 0.42 / 5.1 s | 8 / 18 ms | 50 / 19 ms |

"Next" is the 176 places after the range at 160 points, 146 at 64; "rest" the other 1,800 of the folder. Quick Look the
next day gave all 200 as soon as on the relaunch (130 ms against 56 + 81, 106 against 60 + 47).

On a first visit the places on screen come in as soon either way (0.14 against 0.16 s at 160 points, 0.19 at 64), and
so does the range at 160 points, 24 places (0.21 against 0.20 s); at 64 points ImageIO has the range of 54 a third
sooner (0.29 against 0.44 s). Past the range ImageIO makes the pictures 2.7 times as fast, which is what holding →
through a new shoot asks for. A return and a relaunch are answered at once either way, the range within 15 ms of each other and the next places
within 30:
**Quick Look's cache held a whole shoot of 2,000 RAWs at the strip's sizes**, the next day too (unlike the Previews
view's 640 pixels, of which it held none of 2,000; `previews-quick-look-and-imageio.md`).

## Fill times, 2,000 JPEGs (one run, 160 pt)

| | First visit: screen / range / next / rest | Return: range / next | Relaunch: range / next |
|---|---|---|---|
| Quick Look | 0.23 / 0.35 / 2.52 / 25.3 s | 305 ms / 2.10 s | 59 ms / 1.45 s |
| ImageIO | 0.14 / 0.38 / 2.54 / 25.6 s | 10 / 61 ms | 51 / 58 ms |

The JPEGs are decoded either way, so a first visit costs the same. Quick Look's agent had let them go by the return,
and its cache held only some after a relaunch; one run, not run again, as the rule was about RAWs.

## Frames

| | Strip scrolled: median frame, frames over 8.3 ms of 180, slowest | Holding → (the first `hold`) | Holding ← after → (the same) |
|---|---|---|---|
| 64 pt, Quick Look | 0.5–1.4 ms, 0–1, 4–10 ms | 60 of 238 over 8.3 ms (each step's own frame), slowest 47–48 ms | past the step's 30 s |
| 64 pt, ImageIO | 0.5–1.4 ms, 0–1, 6–13 ms | the same, 46 ms | past the step's 30 s |
| 160 pt, Quick Look | 0.4–1.2 ms, 0, 4–8 ms | the same, 39–47 ms | past the step's 30 s |
| 160 pt, ImageIO | 0.5–1.2 ms, 1 each scroll, 12–21 ms | the same, 46–47 ms | past the step's 30 s |

At 160 points one frame of each scroll of the strip came late with the Previews pipeline, 12 to 21 ms, in all six
scrolls of the series, where Quick Look's had none; in a further run sampled each 1 ms through three scrolls, 14 to 23 ms
in each of three with the Previews pipeline, and 10 and 11 ms in two of three with Quick Look. Sampled, the main thread
did no more of the strip's work with the Previews pipeline than with Quick Look (its drawing and asking 7 against 11
samples), the late frames' time going to Core Animation waiting for a backing store's texture (33 against 43 samples):
not traced to the pipeline's own work. Drawing a 512-pixel picture into a 320-pixel place costs 0.46 ms the first time
(0.17 ms a 256-pixel one).
The holds were timed with the first `hold`, which ran a fixed number of frames (238 for 60 steps at 33 ms) and so ran
past the step's 30 s once the main thread was held, its numbers lost; it was fixed after the review (every step run,
at most one a frame, stopped inside the step's time with what it timed), and the holds weren't run again, as they were
the same in both builds. The app's own log of the main thread's blocks, apart from the step, holds what holding ← 3 s
after the strip's scrolls and 60 steps of → did: blocks of 0.1 to 0.7 s, in both builds. Two shorter runs had none of
them: ← held for 20 steps right after 60 of → with no scrolls (`scripts/after-forward-160.json`), and for 30 right
after the scrolls with no → (`after-scrolls-160.json`). Older than this change and the same with either pipeline, so not
the pipeline's.

Found later the same day: neither the viewer's nor the strip's, but macOS's App Nap. A measured run never takes the
front, and its window was covered: 30 s after the app started macOS napped it (`runningboardd`: `Set AppNap state: …
active:Y … priority:Y cpu:Y`), and its main thread went from priority 46 on the performance cores to 4 on the efficiency
cores. Each step of ← then did the same work as before (the same pictures drawn, the strip gliding as far) in 20 ms of
the main thread's CPU against 3.5 ms. The scenario's two snapshots, each waiting 2 s for a front a measured run isn't
given, brought its ← past the 30 s; neither shorter run's got there, and the scenario without its snapshots had no
blocks. The holds of the table ran past it too. A measured run now keeps the app from being napped (`StallLog.start`):
on fresh clones, ← held 30 s in took 2.1 s for its 60 steps, as → does, with frames of 8.4 to 9.0 ms at the median and
none of the main thread's blocks over 54 ms, in three runs; the app as on `main` took 4.1 to 5.8 s, frames of 42 to
68 ms, and 7 to 18 blocks of 0.1 s or more, the longest 0.2 to 0.56 s, in two quiet runs.

## Memory and disk

- A picture in memory: 44 KB at 64 points from Quick Look against 176 KB from ImageIO, 176 KB against 688 KB at 160; the
  strip's range (54 places at 64, 24 at 160) about 2.4 against 9.5 MB and 4.2 against 16.5 MB, in the Previews view's
  budget (128 MB to 1 GB).
- The disk cache: 12 KB a picture at 256 pixels (24 MB for 2,000), 36 KB at 512 (72 MB), against nothing of the app's own
  (Quick Look's cache is its own).

## What was decided (on the owner's behalf, 2026-12-08)

**The strip keeps Quick Look.** What the rule asks about is the same either way: on RAWs at 160 points the strip's
range comes in as soon on a first visit (0.21 against 0.20 s), and a return and a relaunch are answered at once either
way, Quick Look's own cache holding a shoot of 2,000 RAWs at these sizes. The Previews pipeline's gains are elsewhere:
the pictures past the range 2.7 times as fast, the range at 64 points a third sooner, a picture past 128 points made for
the screen's pixels where Quick Look's 256 are drawn larger, the Previews view's own picture with no stand-in replaced,
and JPEGs answered at once on a return. It came with a late frame in each scroll of the strip at 160 points, not traced
to it, and four times the memory a picture and a disk cache of its own. If stepping through new shoots is the case to
win, or the picture at the larger sizes, the question comes back, starting from `previews-pipeline.diff`.

## Past 128 points: Quick Look at the screen's pixels (2026-12-08, later)

Kept on Quick Look, the strip's pictures past 128 points were still the Icons view's 256 pixels, drawn larger than they
were made. Asked whether Quick Look could simply be asked for the screen's pixels: 2× the place on a Retina screen,
in steps of 64 (320 for 129 to 160 points), against 256, at 160 points. The same Mac, method, quiet waits and test
lock as above; `scripts/measure-screen.sh` (2,000 RAWs: three first visits with a return and a relaunch, two with
Quick Look the next day; `STRIP_COUNTS="500 1000"`: two of each with a relaunch, one the next day at 500), with
`clone.sh` given a count; every run kept in `screen-pixels.jsonl`.

| 2,000 RAWs, 160 pt | First visit: screen / range / next / rest | Return: range / next | Relaunch: range / next | The next day: range / next |
|---|---|---|---|---|
| Quick Look, 256 px | 0.14 / 0.21 / 1.38 / 14.2 s | 17 / 87 ms | 49–202 / 81–1,352 ms | 50–53 / 84–85 ms |
| Quick Look, 320 px | 0.14 / 0.19 / 1.27 / 12.9 s | 183 ms / 1.24 s | 55–93 / 677–1,034 ms | 184–380 ms / 1.23–1.24 s |

Medians of five first visits and returns (the first two returns at 256 took 57–74 / 317–503 ms, the others 15–17 /
80–87); the relaunches and next days are the range of three and two runs.

| 160 pt | 500 RAWs: return / relaunch, range / next | 1,000 RAWs: return / relaunch, range / next |
|---|---|---|
| Quick Look, 256 px | 11–96 / 63–140 ms; 94–212 / 167–1,400 ms | 11 / 63–64 ms; 48–200 / 64–1,329 ms |
| Quick Look, 320 px | 11–14 / 60–72 ms; 52–184 / 79–1,221 ms | 13–35 / 77–95 ms; 49–55 / 84–223 ms |

The next day at 500: 48 / 59 ms at 256, 49 / 71 ms at 320. A relaunch in four, at either size, came as slowly as a
first visit, the cache's own doing.

- **A first visit** costs no more at 320 (the range 0.19 against 0.21 s, the folder 12.9 against 14.2 s).
- **Quick Look's cache holds 1,000 RAWs at 320 but not 2,000**, where it holds 2,000 at 256: a return to a shoot of
  2,000 seen whole, once the app's memory has let it go, fills as a first visit does (the range in 183 ms against 17,
  the next places in 1.2 s against 87 ms), the next day too.
- **Memory**: 270 KB a picture against 176 KB (the strip's range of 25 at 160 points, 6.6 against 4.3 MB).
- **By hand**, in a debug build at 128, 144 and 160 points in light and dark, the 320-pixel pictures were sharp and
  drawn as before.

**Decided (the owner, 2026-12-08)**: neither. The strip stops at 128 points, where the Icons view's 256 pixels are
already the screen's, and its pictures stay as they are ([views/viewer.md](../../behavior/views/viewer.md#up-to-128-points-for-now), "Up to 128 points, for
now"). A larger strip is to be looked into and measured with care first; this record is where to start: Quick Look at
the screen's pixels costs a large shoot's returns, and the Previews pipeline (above) its late frame, its memory a
picture at its own steps (512 pixels for a 320-pixel place) and a step of the strip's size it doesn't have.
