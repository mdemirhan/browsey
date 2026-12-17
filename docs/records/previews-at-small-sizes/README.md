# Previews at small sizes, measured against Icons (2026-12-12)

Phase 4 of [the outside reviews](../outside-reviews-2026-12-12.md) asks whether Preview Grid and Preview Rows cost too much at their smallest sizes, and whether their smallest size should rise.
Codex timed a filter key's biggest block in Rows at 64 pt at 143–151 ms, against 84–96 ms in Icons at 32 pt.
This record holds the measurements made to decide it with the owner. Nothing is built or changed, and nothing is decided.

In short:
- At the same size, the preview views cost more than Icons, and the gap closes as the size grows. At 160 pt, Rows and Grid cost what Icons costs at 128.
- **Rows at 64 pt is the costly case.** A filter key keeps the main thread busy 123–141 ms, against 54–56 ms for Icons at 64 and 80–87 ms for Icons at 32. Its screen takes 1.2 s to fill with previews, against about 0.3 s for Icons at 32.
- Grid at 64 pt is close to Icons at 32 pt: 95–109 ms a key, against 80–87.
  It is about as late in scrolling (37% of frames, against 39–40%), but its screen takes three times as long to fill with previews.
- The time goes on the number of items on screen, not on one slow part.
  - Rows at 64 holds about 250 items on a maximized screen, Grid at 64 about 205, Icons at 32 about 185, Icons at 64 about 105.
  - Each item's view is made and configured, placed and its caption drawn. Filtering the list itself is 2–4% of the time.
- At 64 pt, the preview views' captions are cut to a few characters (`-ba…bats`, `🌈…viaje`), as their names have one line; Icons keeps two.
  The pictures of documents (pages of text) can't be read at that size.

## How it was measured

- **Tool:** `scripts/stalls.sh`, which now takes a view at a size (`rows@64`, `grid@128`, `icons@96`), in a maximized window.
  - Each number is the median of 3 runs.
  - Runs went one at a time behind the test lock, while other sessions on the Mac built, but none ran tests.
  - A Mac's numbers move 10–20% with its load: compare rows of one table, not with another day's.
- **Build:** the app optimized, with DEBUG defined, as the tool builds it (`build/timing-app`).
- **Machine:** a MacBook Pro 16-inch (Mac16,5) with a 120 Hz screen of 1728 × 1117 pt, on macOS 27.2.1.
  A maximized window there is the screen less the menu bar, so a screen-sized window wasn't measured apart from it. A larger external screen, which holds more items, wasn't measured.
- **Views and sizes:**
  - Icons at 32 (its smallest), 64 (its default), 96 and 128 pt;
  - Rows and Grid at 64 (their smallest), 96, 128 and 160 pt.
  - Their defaults are 160 in Grid and 192 in Rows; 192 wasn't measured.
- **Folders:**
  - `~/z-tmp/2500-files`: 2,468 items, 457 of them pictures, among documents, code, music and folders.
  - `~/z-tmp/1000-files`: 986 items, 189 of them pictures.
  - `~/z-tmp/pictures/2021-2025/2025`: 226 ARWs and 45 DNGs, with 270 XMP sidecars, and one folder.
    Sidecars were shown, the default, not folded.
- **What a run does:** it opens the folder's parent, then:
  - enters the folder;
  - scrolls 8,000 pt in 2 s;
  - flicks 20,000 pt in 0.5 s, down and back;
  - goes out and back in, then Back and Forward;
  - types `i`, `m`, `g` a key at a time, then erases them;
  - types `image` faster than the app draws, then clears the filter.
- **The columns:**
  - **entry: busy:** the main thread's blocks of 8 ms or more, summed, from the click into the folder until it settles. **entry: biggest:** the largest of those blocks.
  - **previews in:** when the view's previews stop coming in after the entry.
  - **scroll / flick: late %:** frames over 8.3 ms, one frame at 120 Hz. **flick: median:** the median frame of the flick.
  - **filter key: busy:** the blocks of one key, averaged over the six keys. **filter key: biggest:** the largest block of any of them.
  - **five keys: busy:** the blocks of `image` typed at once.
  - All are in ms but the percentages.

## The numbers

### 2500-files (2,468 items, 457 pictures)

| View | entry: busy | entry: biggest | previews in | scroll: late % | flick: median | flick: late % | filter key: busy | filter key: biggest | five keys: busy |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Icons 32 | 170 | 92 | 283 | 40 | 17.5 | 86 | 87 | 105 | 64 |
| Icons 64 | 131 | 68 | 478 | 8 | 11.4 | 88 | 56 | 76 | 60 |
| Rows 64 | 232 | 143 | 1239 | 48 | 35.6 | 80 | 141 | 164 | 84 |
| Grid 64 | 183 | 117 | 939 | 37 | 22.2 | 88 | 109 | 129 | 77 |
| Icons 96 | 118 | 45 | 295 | 3 | 6.9 | 19 | 46 | 49 | 58 |
| Rows 96 | 154 | 78 | 758 | 26 | 14.7 | 91 | 78 | 88 | 63 |
| Grid 96 | 130 | 72 | 766 | 11 | 11.8 | 90 | 66 | 87 | 66 |
| Icons 128 | 105 | 68 | 246 | 3 | 5.3 | 2 | 40 | 62 | 60 |
| Rows 128 | 122 | 98 | 642 | 7 | 8.9 | 58 | 54 | 78 | 71 |
| Grid 128 | 115 | 61 | 483 | 6 | 7.4 | 31 | 52 | 74 | 64 |
| Rows 160 | 105 | 82 | 486 | 1 | 6.5 | 8 | 45 | 59 | 66 |
| Grid 160 | 102 | 40 | 397 | 1 | 5.8 | 7 | 40 | 60 | 59 |

### 1000-files (986 items, 189 pictures)

| View | entry: busy | entry: biggest | previews in | scroll: late % | flick: median | flick: late % | filter key: busy | filter key: biggest | five keys: busy |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Icons 32 | 167 | 97 | 275 | 39 | 10.3 | 62 | 80 | 107 | 55 |
| Icons 64 | 135 | 69 | 461 | 8 | 9.5 | 69 | 54 | 74 | 50 |
| Rows 64 | 224 | 125 | 1183 | 48 | 5.2 | 33 | 123 | 157 | 67 |
| Grid 64 | 181 | 120 | 840 | 37 | 13 | 64 | 95 | 119 | 64 |
| Icons 96 | 127 | 50 | 332 | 3 | 7 | 20 | 45 | 50 | 49 |
| Rows 96 | 159 | 118 | 705 | 29 | 12.1 | 67 | 72 | 90 | 59 |
| Grid 96 | 133 | 73 | 670 | 13 | 10.4 | 72 | 61 | 80 | 57 |
| Icons 128 | 111 | 40 | 242 | 3 | 5.3 | 3 | 39 | 63 | 51 |
| Rows 128 | 120 | 52 | 606 | 4 | 8.9 | 64 | 54 | 73 | 57 |
| Grid 128 | 116 | 58 | 491 | 4 | 7.6 | 35 | 50 | 72 | 57 |
| Rows 160 | 106 | 70 | 478 | 0 | 6.4 | 12 | 44 | 64 | 54 |
| Grid 160 | 105 | 45 | 377 | 0 | 5.8 | 5 | 41 | 59 | 52 |

### 2025 (271 RAWs, 270 XMP sidecars)

| View | entry: busy | entry: biggest | previews in | scroll: late % | flick: median | flick: late % |
|---|---:|---:|---:|---:|---:|---:|
| Icons 32 | 148 | 85 | 278 | 38 | 4.2 | 0 |
| Icons 64 | 127 | 66 | 321 | 8 | 6 | 46 |
| Rows 64 | 223 | 134 | 374 | 46 | 4.7 | 0 |
| Grid 64 | 185 | 115 | 321 | 36 | 3.7 | 0 |
| Icons 96 | 115 | 50 | 280 | 3 | 5.9 | 0 |
| Rows 96 | 168 | 132 | 289 | 31 | 2.8 | 30 |
| Grid 96 | 136 | 74 | 242 | 27 | 2.7 | 46 |
| Icons 128 | 114 | 70 | 249 | 3 | 4.9 | 3 |
| Rows 128 | 137 | 108 | 1147 | 18 | 8.7 | 50 |
| Grid 128 | 126 | 60 | 194 | 12 | 7.5 | 35 |
| Rows 160 | 124 | 87 | 1149 | 6 | 7 | 14 |
| Grid 160 | 117 | 70 | 184 | 4 | 5.5 | 3 |

No name in this folder holds an `i`, so the filter keys empty the view there: they measure nothing of the views and are left out.
Its flicks reach the end of the folder within a few frames at the small sizes, which is why they show few late frames. The 1000-files folder's flick in Rows 64 does the same.

Every number of every case (`stalls.json`, and `stalls-2026-12-13.json` before it) is in git history at commit 38f234de.

## What the numbers say

- **A filter key, the case Codex measured.**
  - Rows at 64 is busy 123–141 ms a key, with blocks up to 157–164 ms.
  - Grid at 64 is busy 95–109 ms, Icons at 32 80–87 ms and Icons at 64 54–56 ms.
  - At 128 pt, Rows and Grid are 50–54 ms, against 39–40 ms for Icons at 128.
  - Five keys typed at once cost 49–84 ms in every view and size, as a key with another waiting behind it isn't drawn.
- **Scrolling.**
  - The share of late frames follows the items on screen.
  - At 64 pt it is 46–48% in Rows and 36–37% in Grid, against 8% in Icons at 64 and 38–40% in Icons at 32.
  - From 128 pt it is 1–18% in every view.
- **Flicks.** A flick of 20,000 pt in 0.5 s is late in most frames below 128 pt in every view, Icons at 64 included (69–88%).
- **Previews coming in.**
  - Rows at 64 takes 1.2 s to fill a screen in the mixed folders, Grid at 64 0.84–0.94 s, Icons at 64 0.46–0.48 s and Icons at 32 0.28 s.
  - Icons asks Quick Look for 16 previews at once, where the preview views make 4 at a time (`ThumbnailLoadQueue`), and the preview views have more items on a screen.
  - In the RAW folder every view fills its screen in under 0.4 s; Rows at 128 and 160 then goes on below it ("Seen on the way").
- **Entering a folder.**
  - Rows at 64 is busy 223–232 ms with a block of 125–143 ms, against 148–170 ms for Icons at 32.
  - At 160 pt, Rows and Grid are 102–124 ms, as Icons at 128 is.

## Where a filter key's time goes

The main thread was sampled at 1 ms while `i` was typed and erased 14 times, 0.7 s apart, in 2500-files ([profile-filter-keys.sh](profile-filter-keys.sh)).
Each part is a share of all the main thread's busy samples over the 18 s, so "rest" also holds what isn't a key:
- Core Animation's commit;
- the window's own layout pass;
- the previews fading in and coming in.

The busy time of a key is from the same run's stall log.

| View | a typed key | a Backspace | list (filter, order) | item views made, configured | of which preview lookups | of which item layout | collection layout | captions drawn | rest | automation's checks |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Rows 64 | 129 ms | 110 ms | 3% | 22% | 4% | 10% | 23% | 12% | 35% | 7% |
| Grid 64 | 93 ms | 75 ms | 2% | 18% | 2% | 7% | 20% | 17% | 39% | 5% |
| Icons 32 | 86 ms | 68 ms | 3% | 14% | 2% | 6% | 18% | 7% | 50% | 8% |
| Icons 64 | 65 ms | 45 ms | 3% | 12% | 1% | 7% | 11% | 6% | 60% | 8% |
| Rows 128 | 68 ms | 55 ms | 4% | 14% | 3% | 6% | 11% | 10% | 54% | 7% |

- **Items made and placed.**
  - In Rows at 64, making and configuring the items on screen and the collection's layout are 45% of the time, against 23% in Icons at 64.
  - Each item's own layout (`PreviewItem.layoutParts`) is 10%.
  - Looking up each item's preview in the cache is 1–4%.
- **Captions drawn** (`PreviewCaptionLabel.draw`) are 12% in Rows and 17% in Grid, against 6–7% in Icons.
  - Most of it is fitting a name to its room: `MarkedName.fitName`, then `ShortenedName.shortenSplit`, which asks Core Text where each character falls.
  - At 64 pt a name has the room of a few characters, so every caption is shortened.
- **The list itself** (filtering 2,468 names and ordering them) is 2–4%.
- **No one part stands out.** Making each item cheaper would bring Rows at 64 down a little.
  What sets it apart is that a screen holds about 2.4 times the items of Icons at 64, and each item has a picture and a caption to fit.
- **Automation's checks** (`AutomationRunner.settle`, which looks for the view settling) are the measurement's own cost, not the app's.

## Measured again, 2026-12-13

On main after the preview requests work ([preview-requests-and-shapes/](../preview-requests-and-shapes/)) and Phase 3,
the same way (`scripts/stalls.sh`, median of 3 runs, maximized window, optimized build with DEBUG), with the screen
locked (the owner away): the main thread's numbers stand, the frame numbers are of a display that was off.
The owner kept 64 pt as the preview views' smallest size (2026-12-13), so what is left is whether to make the redraw
at that size cheaper.

### 2500-files

| View | entry busy | entry biggest | previews in | scroll late % | flick median | key busy | key biggest | five keys | cleared |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Icons 32 | 163 | 93 | 280 | 23 | 16.3 | 79 | 87 | 75 | 102 |
| Icons 64 | 130 | 63 | 448 | 5 | 9.3 | 54 | 70 | 58 | 77 |
| Rows 64 | 190 | 131 | 1372 | 48 | 29.2 | 126 | 151 | 86 | 129 |
| Grid 64 | 177 | 117 | 916 | 37 | 19.6 | 102 | 129 | 85 | 106 |
| Rows 96 | 145 | 49 | 656 | 12 | 13 | 73 | 94 | 81 | 98 |
| Grid 96 | 124 | 69 | 748 | 9 | 10.7 | 63 | 86 | 70 | 82 |
| Rows 128 | 114 | 51 | 644 | 3 | 7.5 | 53 | 64 | 70 | 72 |
| Grid 128 | 112 | 54 | 476 | 3 | 6.3 | 52 | 63 | 67 | 72 |

### 1000-files

| View | entry busy | entry biggest | previews in | scroll late % | flick median | key busy | key biggest | five keys | cleared |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Icons 32 | 161 | 93 | 263 | 30 | 7.9 | 74 | 95 | 54 | 111 |
| Icons 64 | 129 | 66 | 405 | 6 | 7.8 | 53 | 77 | 49 | 84 |
| Rows 64 | 198 | 124 | 931 | 48 | 3 | 108 | 144 | 66 | 124 |
| Grid 64 | 176 | 116 | 819 | 37 | 14.8 | 87 | 112 | 58 | 105 |
| Rows 128 | 118 | 49 | 583 | 1 | 7.6 | 47 | 60 | 57 | 88 |
| Grid 128 | 117 | 59 | 513 | 1 | 6.3 | 51 | 63 | 56 | 82 |


Where a filter key's time goes, sampled as before ([profile-filter-keys.sh](profile-filter-keys.sh), 2500-files):

| View | a typed key | a Backspace | list | item views made, configured | of which preview lookups | of which item layout | collection layout | captions drawn | rest | automation's checks |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Rows 64 | 129 ms | 100 ms | 2% | 22% | 2% | 11% | 29% | 16% | 22% | 8% |
| Grid 64 | 99 ms | 76 ms | 2% | 20% | 3% | 8% | 26% | 15% | 28% | 9% |
| Icons 32 | 78 ms | 65 ms | 3% | 18% | 3% | 6% | 26% | 10% | 33% | 11% |
| Icons 64 | 61 ms | 45 ms | 4% | 16% | 2% | 7% | 18% | 9% | 39% | 13% |
| Rows 128 | 65 ms | 49 ms | 4% | 21% | 1% | 9% | 15% | 15% | 38% | 8% |

- **Since 2026-12-12**, Rows at 64 is a little cheaper a key (126 ms, was 141) and its previews still take longest to
  come in (1.4 s on 2500-files); Grid at 64 and Icons are as they were.
- **Collection layout** (the grid's reload but the items' own making) is now the largest part in Rows and Grid at 64.
  Most of it is AppKit's: `reloadData` takes every item off the screen and puts one back for each place in view,
  adding it as a subview and setting its frame (in Rows at 64, of 685 samples in the reload, about 220 add subviews and
  200 set frames, beside 295 making and configuring the items).
- **Captions** (`PictureLabel.updateLayer`, fitting each name to its room) are 15–16% of a key in Rows and Grid at
  every size, against 9–10% in Icons.
- **Rows at 96** already costs about what Icons at 32 does (73 ms a key, 12% late frames in scrolling).

## Captions and marked names, tried and mostly dropped, 2026-12-13

The owner chose to make the redraw at 64 pt cheaper rather than change the smallest sizes, starting with the captions:
"let's do 1 and 2." Three parts were built, reviewed and measured together:

1. A caption of the preview views kept its finished picture in `LabelPictures`, as the other views' names do, marked
   ones included.
2. A marked name's own measures (its line, width, and each place in it once asked for) were kept per name, font and
   color, a thousand at most, so a key didn't lay the whole name out again.
3. A marked name drawn whole (List, Compact List, captions) is drawn from the line it was shaped as, with Core Text,
   as the same name unmarked is, rather than handed to AppKit to lay out again.

Measured on a quiet Mac, before on `main` at 322de7ea and after with all three, `scripts/stalls.sh`, median of 3:

| View | a filter key | filter cleared | going back in | Forward | scroll, frames late |
|---|---:|---:|---:|---:|---:|
| Rows 64, 2500-files | 129 → 119 ms | 142 → 134 | 106 → 100 | 96 → 88 | 48% → 48% |
| Grid 64, 2500-files | 106 → 96 | 114 → 107 | 71 → 65 | 68 → 64 | 37% → 37% |
| Rows 128 | 50 → 46 | 75 → 70 | 29 → 31 | 34 → 30 | 4% → 3% |
| Grid 128 | 48 → 40 | 75 → 71 | 34 → 29 | 30 → 26 | 3% → 3% |
| Compact List | 111 → 104 | 109 → 111 | 79 → 77 | 64 → 69 | 19% → 19% |
| List | 61 → 61 | 82 → 85 | 49 → 48 | 47 → 48 | 5% → 5% |

A filter key typed and erased again and again ([profile-filter-keys.sh](profile-filter-keys.sh)), the best case for
(1), went from 137 to 102 ms in Rows 64 and from 115 to 87 in Grid 64. The profile puts about 6 ms of a new letter's
10 on (2) and about 3 on (3); (1) helps only a caption that comes back as it was (going back in, Forward, Backspace,
the filter cleared).

What they cost: (1) about 80 to 95 MB more for the app in 2500-files at Rows 64, kept after leaving the folder, as its
pictures filled the labels' share of memory (a 512th of the Mac's, 24 to 64 MB) that the preview views hardly used
before, the rest likely Core Animation's copies of the captions on screen; and every input a caption draws had to be
in its key, or a stale picture would show. (2) a second cache of a thousand lines at most (3 MB), with rules that fail
quietly if broken (spellings apart byte for byte, the color in the key, only a font and a color kept), and a second
way to lay a cut line out.

The owner kept (3) alone: "keep part 3 only, drop the rest". Its gain is a few milliseconds a key, too small for
`stalls.sh` to show; it costs no memory, and a marked name no longer moves as a filter marks it. In the List and the
Compact List every marked name sat half a point lower than unmarked, and in every view a name with a glyph taller than
the font (emoji, Thai, Devanagari, stacked accents) about a pixel lower; a descender lost the last row of pixels where
AppKit's clip crossed it. The marks' boxes are where they were.

## Seen on the way

- **Rows at 128 and 160 pt in the RAW folder has a second wave of previews.**
  - Its screen is full at about 240 ms. A second wave of previews then ends at about 1.15 s, in all 3 runs.
  - Grid at 128 has none (194 ms), and Rows at 96 has none (289 ms).
  - The screen doesn't move meanwhile: pictures taken at 180 ms, 500 ms and 2 s show the same layout. The wave is off screen, likely the work ahead below it, and isn't seen.
  - The RAWs' own pictures are large enough at every size (an A1 ARW gives 1024 px from its own JPEG in 13 ms), so it isn't a decode of the sensor's data.
  - Why only Rows from 128 pt is to be found if it matters.
- **Codex's figures hold.** Its biggest blocks, in a folder of 3,000 items, were 143–151 ms in Rows at 64 and 84–96 ms in Icons at 32; here they are 157–164 and 105–107 ms.
  Icons at 64, its default, is 74–76 ms.

## The smallest sizes elsewhere

- **Finder:** its Icon view goes from 16 to 512 px, by Apple Community answers; [Apple's guide](https://support.apple.com/guide/mac-help/mchldaafb302) gives no numbers.
- **Lightroom Classic** ([Library view options](https://helpx.adobe.com/lightroom-classic/help/setting-library-view-options.html)), **Capture One** ([Thumbnails](https://support.captureone.com/hc/en-us/articles/360002474238-Thumbnails)) and **Photo Mechanic** ([Contact Sheet preferences](https://docs.camerabits.com/support/solutions/articles/48001145135)): a slider each, and none documents its smallest size.

To be compared together in the apps, if it helps the decision.

## Pictures

Each view at each size measured, in 2500-files and in the RAW folder, was taken by the debug app into `build/phase4-pictures/` in this worktree, not committed: the RAW folder's pictures are the owner's own.

At 64 pt:
- Rows shows about 19 items a row on rows of about 72 pt. A picture keeps its shape, and its caption is written over it.
- Grid shows about 19 a row on rows of about 90 pt.
- Both cut a name to a few characters on one line.
- Icons at 32 shows about 16 a row with two-line names, and Icons at 64 about 12.

## To decide with the owner

The phase's own questions, with what the numbers add:
- **Should the preview views' smallest size rise to 96 or 128 pt?**
  - At 96, Rows and Grid cost about what Icons costs at 32: 61–78 ms a key against 80–87.
  - At 128, they are within 10–15 ms of Icons at 128.
  - Saved sizes below a new minimum would need a rule, such as being shown at the new minimum.
- **Or Rows alone?** Grid at 64 is near Icons at 32 in everything but its previews coming in, where Rows at 64 is the costliest everywhere.
- **Or keep 64 and make it cheaper?** The time is spread over making, placing and captioning many items, so no one change would bring Rows at 64 to Icons' level.
  Captions shortened once per name and size, rather than at each draw, are one part (12–17%).
- **What do the preview views give at 64 that Icons doesn't?** At that size their captions are a few characters and documents' pages can't be read.
  Pictures keep their shape in Rows and are larger than Icons at 32.
