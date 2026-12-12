# RAW reads at once: do they crash macOS's RAW decoder? (2026-12-12)

Browsey crashed once inside macOS's RAW decoder (RawCamera) with three RAW reads at once, on 2026-12-05.
From that one crash came the rules that read RAWs one at a time: a RAW's own XMP (`OwnXMPReads`), the Previews view's facts, Convert Images.
An outside review then asked for the same gate on Date Taken.
This record is the investigation of whether reads at once really crash, which calls are exposed, and what gating would cost.
In short: the crash is a real race inside Apple's code, but reads at once don't set it off, and it never came back.

Investigated on macOS 27.2.1 (26B131) and RawCamera 9.51.0, the same versions as the crash, with the owner's RAWs in `~/z-tmp/pictures`:
- 952 Sony A1 ARWs and 16 Sony A9 ARWs;
- 2 Nikon D810 NEFs;
- 47 iPhone 16 Pro Max DNGs.

## The crash

`FileTrail-2026-12-05-230550.ips`, from a build of 2.3.1 made three minutes before. It crashed 28 s after launch.

- `EXC_BAD_ACCESS` at address 0x2 inside RawCamera, just after RawCamera released an entry of its own cache (`libcache` `cache_release_value`).
- Three threads were in `CGImageSourceCopyMetadataAtIndex` on RAWs: two inside RawCamera, one in ImageIO's metadata conversion.
- They came from the Icons view's thumbnail version check. It looked up a RAW's turn three times for each picture and opened the RAW for its own XMP each time (`efda3a97`, 2026-12-04).
- Each read made its own `CGImageSource`; nothing was shared between threads.
- The fault is a use-after-free inside Apple's code. No other crash on this Mac has a RawCamera frame.
- The session that added the gate couldn't reproduce it either: about 40,000 reads, including with a simulated memory-pressure notice.
  The gate went in as a precaution (`164f91b4`, 2026-12-05), with the cache that reads a RAW's own XMP once while the file is unchanged.

## Which calls go through the step that crashed

For a RAW, these three all go through `IIOImageSource::makeImagePlus` → `IIOReader_RawCamera::initImageAtOffset`, the frame under the crash:
- `CGImageSourceCopyMetadataAtIndex`;
- `CGImageSourceCopyPropertiesAtIndex`;
- `CGImageSourceCreateThumbnailAtIndex`, even when it only takes the embedded preview.

This was confirmed by sampling. A metadata read is no lighter than a thumbnail for RawCamera, as every RAW read sets the decoder up. Only `CGImageSourceGetCount` doesn't.

## What the app did when this was investigated

These paths entered RawCamera at once every day, with no gate:
- the Previews view's thumbnails, four at a time (`ThumbnailLoadQueue.maxConcurrentLoads`, `PicturePreviewRenderer.embedded`);
- Date Taken, four at a time;
- the Viewer's headers and work ahead, and Info's details.

These were gated:
- a RAW's own XMP, one per disk (`OwnXMPReads`);
- the Previews facts, one RAW at a time;
- Convert Images, one RAW at a time, also for memory;
- the Viewer's RAW renders, one at a time, for memory rather than the crash.

## Attempts to reproduce

None crashed.

| Test | Calls or runs | Crashes |
|---|---|---|
| Metadata, properties and embedded thumbnails on 968 ARWs, at 3, 8 and 16 threads, 20 s each. Threads were on one file, in pairs on one file, or on different files. | about 1.1 million calls (image count alone another 15 million) | 0 |
| The same on the four camera models mixed, 16 threads | about 310,000 | 0 |
| Heavy calls at 4 and 16 threads, on one file and on different files: thumbnails decoded from the sensor data, full decodes (`CreateImageAtIndex`), `CIRAWFilter` renders, and all of them mixed with metadata reads | about 4,400 calls | 0 |
| Cold launches, the decoder's first use, with 3–16 threads at once from the first call, in 4 configurations | 600 launches | 0 |
| **The build that crashed** (`d70dfb4f`, just before the gate), in its Icons view, scrolling folders of RAWs whose sidecars turn them (2021–2024). Sampling showed 34 threads in `CopyMetadataAtIndex` and 38 making RAW thumbnails within 10 s. | 43 runs | 0 |

Not tested:
- real memory pressure, as simulating it needs root;
- a share or a slow disk.

Where it faulted makes the cache being emptied under memory pressure the likeliest trigger, but that is a guess.

## What reading one RAW at a time costs

Calls a second, on different ARWs:

| Call | 1 thread | 2 threads | 4 threads |
|---|---|---|---|
| Metadata / properties | 460 | 710 | 1,630 (3.5×) |
| Embedded thumbnail | 109 | 175 | 409 (3.7×) |
| Thumbnail decoded from the sensor data | 3.8 | 6.2 | 10.1 (2.7×) |
| Full decode | 2.4 | 3.3 | 4.6 (1.9×) |

The Previews facts read a folder of RAWs about 1.7 times as fast with a second reader (2.9–4.1 ms a RAW to 1.7–2.4 ms, measured on 2026-12-07).

## What was concluded

- The crash was real and in Apple's code: a race on RawCamera's own cache.
  Browsey did nothing wrong in how it read, beyond reading the same RAWs far more often than it needed to, which `OwnXMPReads`' cache fixed.
- Reads at once aren't enough to set it off. It needs a condition not found here, and it has happened once.
- Gating only some RAW paths gives no real protection while the Previews thumbnails enter the same step four at a time.
  Gating all of them would make RAW folders 2–4× slower to show, for a crash seen once.

## What changed

- Date Taken isn't gated (the outside review's A1, closed).
- The Previews facts are read by two readers, RAWs as any other file (the owner, 2026-12-12).
- `OwnXMPReads` keeps its cache, worth having for speed alone, and its lock per disk, which costs nothing once a RAW is read.
- Convert Images keeps one RAW at a time, as a RAW's rendering takes near a gigabyte.

If the crash comes back, it goes to Apple through Feedback Assistant with the RawCamera version, and this record is read again.

## Running it again

- `rawstress.swift` runs one kind of ImageIO call on RAWs from many threads at once, each configuration in a process of its own, so a crash names its configuration.
  Build it with `swiftc -O -o rawstress rawstress.swift`.
  Usage: `rawstress <op> <same|pairs|spread> <threads> <seconds> <list of paths>`.
  The ops are `meta`, `props`, `count`, `embthumb`, `decthumb`, `image`, `cifilter`, `mixed` and `mixedlight`.
- `matrix.sh <seconds> <list> <ops…> -- <modes…> -- <threads…>` runs every combination and prints `CRASH` with the exit code for one that crashes.
  Run it behind the test lock: `scripts/with-test-lock.sh --expect <minutes> --why …`.
- For the build that crashed, check out `d70dfb4f` in a scratch worktree and run `scripts/build-app.sh debug --out <folder>`, as the automation of that time was in debug builds only.
  Then run its binary with `--automation icons-scene.json --out <folder> --elements tools/capture/elements.json --user-data-dir <folder>`, with `CFFIXED_USER_HOME` set to a scratch home.
  Set the scene's `root` to a folder of RAWs whose XMP sidecars carry `tiff:Orientation`.
