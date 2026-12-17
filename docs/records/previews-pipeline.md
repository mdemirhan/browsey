# The previews' pipeline

How previews and the Viewer's pictures are made, cached and read ahead, with the measurements behind it: the detail under [behavior/views/previews.md](../behavior/views/previews.md).

> **Not a decision.** This file records how the previews are made and why; it binds nothing. The owner's decisions are only in [docs/decisions.md](../decisions.md).

## Reading the pictures' facts

The pictures' shapes, exposures, pages and dates are read from their files' headers (ImageIO's properties, never the pixels) off the main thread and outside Swift's shared pool.
A movie's shape is read from its header too, with AVFoundation (its first video track's size, turned as it is shown), awaited on the reader's thread with the read's task on a dispatch queue at the reader's priority (`AwaitedRead`), as the movies' dates taken are; following no reference of a reference movie.
Measured on this Mac (2026-12-13): a median 0.5 to 0.7 ms a movie once AVFoundation is loaded (6 ms the first), 202 movies of a test folder in 151 ms, a 30-minute 60 fps clip whose 435 KB header is at the end in 0.55 ms; against 18 ms for the Quick Look preview a movie's shape came from before, which waited its turn behind the pictures'. A read given up after 10 seconds, or no longer wanted as the list was replaced, is unanswered: read again by the next reading, never kept on disk.
The files in view are read at the pictures' priority, so their reads don't wait behind the pictures' on a slow disk.
A file that holds the reading past 0.3 s (a share that stopped answering) lets another reader go on with the list, up to four, and what was read before it is told at once;
so the files behind a late file aren't late.
Two readers read the list, a camera's RAWs as any other file, in the list's order, the files in view first.
Until 2026-12-12 RAWs were read one at a time, after a crash in macOS's RAW decoder that no test reproduced since ([the investigation](raw-reads-at-once/README.md)).

## The facts kept on disk

The facts read (the shape, the exposure, the pages and the date taken of each file, with the rating and the turn) are kept in one small file a folder beside the previews' cache (`PreviewFactsDiskStore`), checked against each file's modification time and size, looked up before any header is read, behind the facts kept in memory for the session.
Nothing is kept for a folder on an encrypted volume other than the cache's own, as for the previews, asked each time.
Nor for a link, or a picture whose sidecar is one (as the listing gives it, or as found when it is read), nor looked up for one: what it leads to may be on an encrypted disk.
A disk of this Mac's that doesn't say whether it is encrypted is taken for one; a share isn't.
At most 20,000 folders are kept, the least recently written or read first out.
A folder's facts are written once they stop coming for a second, at most every 30 seconds while a large folder is read, and at quit.

## The average colours and the fade

A picture fades in over its place's colour in a tenth of a second when it comes 0.15 s or more after its place showed;
one that comes sooner shows at once.
The colour is three bytes, worked out from a copy of the preview 16 pixels a side when it is made, and kept apart from the previews, fifty thousand at most, after the preview itself is let go, so a place scrolled back to shows its colour while Quick Look or the disk cache gives the picture again.
A file that isn't a picture shows its icon if its preview hasn't come in a fifth of a second.

## Sizes asked and pages read ahead

Previews are asked for at a square twice the size in Rows (which a picture up to twice as wide as high fills at the row's height) and the size in Grid, at most the screen's longer side, in steps of 256 pixels, again once a new size has rested a quarter of a second.
A picture that fills a Rows place of another shape (a panorama past 8:1, a strip past 1:3, cropped to its middle) is asked for as much more as its middle needs to cover the place, up to 2048 pixels, the largest the disk keeps; an item whose place turns into such a crop (the pane resized, Grid switched to Rows) asks again.
Four are asked at once.
Pages ahead load the way the pane last scrolled, and fewer the other way: two and one at Standard, four and two with More ("Use more memory, disk and processor for speed"), More's further pages only as far as half the previews' memory holds them and the screen, so the pictures read ahead don't push each other out.
One page ahead where a page holds more than 120, as at the smallest sizes, where the pictures coming in held the scroll's frames up: 32% of a slow scroll's frames were late at 64 pt in a folder of 20,000 JPEGs with two pages ahead, 21% with one, 15% with none.

## ImageIO's readers

The picture the file holds of itself is taken when it has nine tenths of the pixels across asked for (a RAW's own JPEG, as its camera shows it; a HEIC's thumbnail at the smallest sizes), and the image itself is decoded otherwise (a RAW from its sensor's data), two at most at once, which a picture too large for Quick Look in the Icons view shares.
A decode that hasn't returned in 5 seconds (a file on a share gone away) gives its place to the next, eight at most so, each keeping its thread, so two such files don't hold every first visit's pictures up.
Why ImageIO with a cache of the app's own: ImageIO brought a screen of 2,000 24 MP pictures in twice as soon as Quick Look on a first visit for JPEGs, four times for RAWs and as soon for HEICs, but never sooner than that on a return (0.65 to 1.2 s a screen every time), and Quick Look's own cache held none of 2,000 across a relaunch;
the same pictures read back from a cache of JPEGs of the app's own came in 40 ms a screen and a second the folder, after a relaunch too, for about a millisecond a picture written on the first visit ([previews-quick-look-and-imageio.md](previews-quick-look-and-imageio.md)).
The viewer's pictures aren't kept on disk: at the screen's size one is decoded in 60 to 80 ms, which the next picture read ahead hides, and kept it would take half a megabyte, twelve times a preview.

## Colour spaces

Each picture is made in the colour space of the screen the window is on (sRGB until one is known), its bytes in the order Core Animation draws as they are, where it is made, off the main thread, and so is one read back from the disk cache.
Pictures in Display P3, Adobe RGB and the like converted by Core Animation on the main thread as each place drew them held a scroll's frames up at the smallest sizes.
Each pane asks for its pictures in its own window's screen's space, and a picture is kept in memory with the space it was made in: two windows on screens of other spaces each get pictures made for theirs, and a window moved to a screen of another space asks for its pictures again, each drawn one kept until its new one comes from the disk cache, drawn in the new space.
One space for the whole app would let two windows on two such screens empty each other's previews, and the window that set it last would get its pictures in the other's space, converted on the main thread.
The disk cache keeps each picture in sRGB where it is in sRGB, and in Display P3 otherwise, whatever the screen it was made for: kept in the screen's space, a picture made while its window was on an sRGB display would come back with its colours clipped on a Mac's own P3 screen, until the file changed.

## The disk cache

The disk cache (`PreviewDiskCache`) is in `~/Library/Caches/app.browsey.mac/Previews/`, spread over 256 folders by a hash of the name, so none holds tens of thousands of files.
A picture kept in it waits for its turn among those made four at once, as one made anew does.
- One JPEG at 0.8 for each file and size step (a PNG for a picture with transparency, which a JPEG would lose);
  HEIC was half the size but cost 25 ms a picture to write and three times as long to read.
  The steps are 256, 512, 768, 1024, 1536 and 2048 pixels on the longer side: the view asks in steps of 256, from 256 to 1024 in Grid and to 2048 in Rows;
  up to 1024 each step is kept, as each is a half to two and a quarter again the pixels of the one before, while 1280 and 1792 (rows of 320 and 448 points) take 1536's and 2048's, a third to a half more pixels, drawn scaled.
  A picture is made at its step, so one read back and one made are the same;
  past 2048 nothing is kept.
- Its key is the file's volume (its UUID; for a share without one, what it was mounted from) and file ID, and the step: a rename or a move on the same volume keeps it, a copy is another file.
  Each entry holds the version it was made from, the file's ID, its modification time to the nanosecond and its size, checked on every read: a file changed is made again and its entry replaced, so an old picture never shows.
  Its change time isn't taken, as a rename, a tag or a permission changes it.
  A file changed while its folder is on screen is told by the folder watch: the previews in memory are checked against it, the entry on disk is found of another version, and the new picture shows.
  A picture of a file that changed while it was read isn't kept.
- It is read before ImageIO is asked, and written after, on a queue of its own at a low priority, never in the way of a picture on screen;
  more than 64 MB of pictures waiting to be written are dropped rather than held, and written the next time.
  A file in iCloud only is never read nor written.
  A picture of an encrypted volume other than the cache's own is neither written nor read (behavior/views/previews.md says why).
- Its size: 1 GB at Standard, about 25,000 pictures at the default size (40 MB per 1,000), 2 GB with More;
  least recently used first out.
  A read sets an entry's date at most once a day;
  the entries are walked in the background 20 seconds after launch, after every 50 MB written once the limit may have been passed, and when the limit is lowered, and the oldest removed down to 80% of the limit;
  temporary files a write left go once an hour old.
  None of it runs on the main thread.
- An entry is written to a temporary file and renamed into place;
  one damaged, cut short or of another format is a miss and is replaced.
  A full disk, or a folder that can't be written, means nothing is written for a minute, then it is tried again.

## The previews in memory

The Previews views' cache in memory is apart from the Icons view's: a thirty-second of the Mac's memory at Standard, a sixteenth with More, no less than 128 MB and no more than 1 GB, counting the pictures' bytes only, least recently used first, 8 bits a color.
A 16 GB Mac keeps 512 MB at Standard;
those let go come back from the disk cache, or from Quick Look's cache for what isn't a picture.
The oldest half is let go when macOS says memory is short, all of it when very short;
leaving a preview view lets nothing go, and nothing is let go by time: the budget and memory pressure bound what is kept.
With More, the previews of the last three folders a pane left are kept apart, in half of that at most, those that were on screen first, so the next folder's don't push them out and Back shows them at once;
at Standard the next folder's push them out, the least recently used first.
Leaving a folder offers the store only the files on screen and, nearest them first, twice as many more as it keeps pictures (`keepTheFolderLeft`).
Offering every file, nearest the screen first, took 32 ms of the main thread for a folder of 100,000 in a debug build;
offering about 6,300 for a store of 3,000 pictures takes 2.5 ms (2026-11-30, commit dbf8c75a).
They go first when memory is short.
Quick Look's own disk cache is left alone.

## What the stars and the sidecars cost

The views that read no facts read a picture's own XMP once (about 2.4 ms for a NEF or an ARW), and later asks cost a `stat`.
On a slow disk that still answers (a share), a first visit to a folder of RAWs that sidecars turn waits for up to 16 reads in a line, one RAW of a disk at a time, where they would otherwise run side by side;
later visits read nothing.
A picture's own XMP is read from the header already open: 2.08 ms an ARW header with it or without.
The stars and the sidecars take 3 to 9% more of the main thread in a folder of 5,000 RAWs with their XMPs, and a folder without any measures as before ([photo-culling-speed.md](photo-culling-speed.md)).

## Memory and requests at once

The Icons view's previews take a sixty-fourth of the Mac's memory, no less than 128 MB and no more than 512 MB, counting the pictures' bytes only.
512 MB keeps all of a folder of 10,000 files at 64 pt, so going back into one asks Quick Look for nothing again.
The answers that a file has no preview cost nothing and are kept apart, 50,000 at most, so they never push a picture out.
A file in iCloud only is another version from the same file downloaded, whose date and size downloading leaves as they were, so a preview Quick Look couldn't make of it offline is asked for again once it is downloaded.
Sixteen previews are asked of Quick Look at once: Quick Look limits itself to about three cores however many are asked, so more costs no more, and past sixteen nothing came sooner.
The icons drawn for the views take a five-hundred-and-twelfth of the memory, from 48 to 128 MB.
macOS's own icons are kept by number, 2,048, as their memory can't be counted;
the names laid out, the Compact List's name widths and Open With's answers keep their numbers and let the least recently used go first.
When macOS says memory is short, one listener tells every cache, and each lets go of its oldest half;
when very short, the pictures go whole and the names by half.
Open With's answers are not told: they are few, and all go each time a window comes forward.
No setting and no time-out: the share follows the Mac, and a cache lets go of what it no longer needs only when memory is wanted.
The measurements are in [preview-loads-and-cache/](preview-loads-and-cache/).

## Previews turned off by kind

With only pictures, movies, PDFs and presentations on in Settings → Previews, a folder's previews came in 2 to 5 times sooner the first time and Quick Look did 60 to 90% less work;
the same once its cache had them ([preview-kinds.md](preview-kinds.md)).

## Several pictures in the Viewer

Each picture among several shown together is made at its place's size, with a quarter more, in steps of 256 pixels;
it is made again larger if its place grows, and at the screen's size once it shows alone.
None of them is made whole, at More too, so 100% makes only the part its place shows, outside the budget as anything made for the screen is.
A RAW among them shows its embedded JPEG until zoomed.
Nothing is read ahead while several show, the next page neither.
Items that leave the selection stay in the cache as any file stepped away from.

## Focus Peaking in the Viewer

Focus Peaking draws green over each edge whose Sobel |x| + |y| on the luminance is 180 or more (`FocusPeaking`).

## Scores in the Viewer

A score is worked out from a copy 1536 pixels on its longest side: a RAW's embedded JPEG, else the picture drawn made smaller, or a JPEG or HEIF decoded at that size where it is drawn smaller than that, among several or in a small pane.
A PNG or a TIFF is scored as drawn, as it would be decoded whole.
The sharpness is the variance of the Laplacian of the copy's luminance across the eyes of the largest face, else where the camera focused, else the middle half;
a variance of 60 scores 50.
Closed eyes are Core Image's face detector's (`CIDetectorEyeBlink`), matched to Vision's faces by where they are.
Vision's eye outlines aren't used for closed eyes, as a smile's squint measured as a closed eye does and small faces' outlines were noise on the portraits tried.
A picture is scored 150 ms after it is drawn, at most four at a time across the app (`ScoringLimit`).
Measured on an M4 Max before the copy was made: 20 to 30 ms a picture for the requests and the sharpness, about 0.1 s for eleven, against the 50 to 470 ms the Viewer spends drawing them.
The copy adds a decode of up to 1536 pixels for a JPEG or HEIF among several ([viewer-focus-and-scores.md](viewer-focus-and-scores.md)).

## Live Text in the Viewer

The picture drawn is analyzed 150 ms after it is drawn, at the size it is drawn at.
A larger copy reads no more, as VisionKit makes a picture smaller itself: measured, 0.2 s at 2,048, 3,456, 4,096 pixels and at full size alike, the same lines of small print read at each.
VisionKit refuses a picture past 8,192 pixels on a side.
VisionKit on macOS returns no QR codes or barcodes: on macOS 26.2 a generated QR code 580 pixels wide, which Vision's own barcode reader reads, gave none.

## Copying a selected area

The PNG put on the clipboard is ImageIO's own, at its settings: measured, its simpler row filters saved under 0.1 s on a whole 50 MP picture, or none, and it has no compression level.
A copy is made off the main thread, one at a time.
Copy asked again for the same area while it is made is that copy, unless something else was copied since it began, when it is a copy of its own after it;
a copy of another area waits for the one before, whose result is let go;
a RAW's waits its turn with the RAWs the loader renders.

## Pictures in the Viewer: sizes and work ahead

A picture is decoded no larger than it shows fitted to the screen the viewer is on, so a 24-megapixel picture on a 3456-pixel-wide screen is decoded at 3351 pixels wide.
Two pictures are made at a time, three with More, the file shown's first;
RAWs are rendered one at a time, a part at its own pixels for the file shown before any rendering ahead, as a 24-megapixel rendering takes near 1 GB while it runs, and no rendering ahead begins while the file shown waits for its own.
Every rendering of a RAW runs at the file shown's priority, a rendering ahead too: the file shown may come to wait for the turn it holds, and one begun at the low priority the rest of the work ahead runs at took 3.3 to 4.4 s for a 50 MP RAW against 0.45 s, the embedded JPEG shown with the spinner turning all that time while stepping every 0.25 to 0.4 s.
A step takes back the work not begun for the files left behind, while work begun runs to its end (ImageIO and Core Image can't be stopped part way) and is kept, so a step back finds it;
that work no longer holds the file shown's place, and no more than two pieces of it run beside the pictures being made, so holding → doesn't begin a decoding for each file stepped past: the file shown waits first in line for one to end, and is taken back if stepped past before it begins.
What the folder's files are, and which are pictures, is worked out once for each list the pane shows, and a step finds the next item beside the last: a step and Compare's step cost the same in a folder of thousands, and the filmstrip moves its ring without being given its files again.
The filmstrip's previews are asked for the strip on screen and a screen either side only.

## Pictures made whole in the Viewer

With More, the picture shown is made whole fitted once it has rested half a second: a RAW rendered then is rendered whole once and its picture at the screen's size made from that (0.02 to 0.2 s more than that picture alone);
any other picture is decoded whole by a step of its own after its picture at the screen's size, which shows as soon.
A RAW landed on by a step less than half a second after the one before, where the files ahead hadn't rendered it, is rendered at the screen's size alone;
once it rests, its whole joins that rendering where it hasn't begun, and otherwise comes by a step of its own (a second rendering, 0.2 to 0.65 s).
Rendering every RAW landed on whole at once left that heavier rendering (0.6 to 0.7 s for 50 MP against 0.45 s) holding the one turn the next file's rendering waited for, when a step went past it.
Zoomed past the size it was made at, the picture is made whole at its own pixels where `PictureWholeRules` allow (measured in [whole-pictures.md](whole-pictures.md)): a RAW of up to 37 megapixels on any Mac and a larger one from 16 GB of memory, as its rendering whole took 2.1 to 3.4 GB while it ran against 1.0 to 1.6 GB up to 36 MP, and past 50 MP, beyond what was measured, from memory in proportion (a 100 MP RAW from 32 GB);
any other picture of up to 50 megapixels;
never one past 16,384 pixels on a side, which the GPU doesn't draw as one;
a RAW's light above white counted as twice its pixels, and any picture's as 8 bytes a pixel in the room it takes.
A RAW of 37 MP or fewer is made whole at once (it took 0.02 to 0.07 s more whole than at the screen's size, and an area as long);
a larger one zoomed in to half its pixels or more has the area shown made first (0.35 s against 0.64 s whole, a 50 MP A1), then its whole once it is moved or has rested half a second, so a step before then begins no rendering that can't be stopped.
The size of what is on screen is bounded by those rules: about 150 MB for a RAW on an 8 GB Mac, 200 MB at 50 MP, 400 MB with light above white.
A whole is made by the loader one RAW at a time with the RAWs rendered ahead, and drawn only once the view is still, as handing 150 to 400 MB to the screen takes the frame it is handed on.
RAWs are rendered one at a time, as each takes near 1 GB; one held past 20 s (its disk stopped answering) lets the next go beside it, three at most, so a share that stopped holds back its own RAWs and not those another window shows.
With More, a RAW auto-adjusted is not rendered whole with its picture: its whole comes by a step of its own once the picture rests, as its adjustment comes from that picture.

## Parts of large pictures in the Viewer

A part, where no whole is made, is the part shown with a quarter more on each side, made at the share of its pixels the screen shows below 100% (rounded up to a step of a half of a power of two), so it takes about what the screen does.
The part is cut from the picture as ImageIO decodes it, a half, a quarter or an eighth as large where the share shown allows, and drawn upright alone.
A JPEG of 144 megapixels made whole took 1.2 GB while it was decoded, 3.4 s, and kept 576 MB;
a part of it 4500 by 3000 takes 0.06 s and about 115 MB while it is made, half its pixels 0.03 s, a quarter 0.03 s and 21 MB;
read whole into Core Image, it took 0.09 s and 250 to 380 MB at every share.
A picture made at its own size already, and an animation, has no part made: the first would be decoded twice, and over the second a still part would stop it.
One part is made at a time for each picture, and the last asked for waits in place of any before it, so a pan with pauses renders two parts at most, not one for each pause side by side;
the histogram and the warnings likewise.
A JPEG is decoded by ImageIO and handed to Core Image: Core Image reading the file itself took 2.5 s for a 50 MP JPEG saved without chroma subsampling (an export at the highest quality), 0.3 s so, and as long for every other JPEG.

## Memory for the Viewer's pictures

The pictures made are kept under a thirty-second of the Mac's memory, from 256 MB to 1 GB (with More a sixteenth, from 512 MB to 2 GB), the least recently used first out, half let go when macOS says memory is short and all when very short, as the other caches do, the part kept of the file before too.
What is on screen is outside it.
The part kept of the file left counts in it and uses only what the pictures at the screen's size of the files wanted (shown, ahead, behind) leave free, giving way to them as the read-ahead fills;
the pictures of files no viewer wants any more (stepped past long ago) give way to it, the least recently used first, so a long session keeps room for it.
A whole is shared by every picture showing its file, counted once.

## The Viewer's navigator

The navigator shows the picture the viewer drew already, scaled down by the graphics card: a pan only moves its mark, about 30 µs a move, measured in a debug build.

## RAW edits and Auto-Adjust measured

Measured on an M4 Max, a 50 MP Sony A1 and a 36 MP Nikon D800.
Dehaze is left out of Use Saved Edits, as it costs 30 to 60 ms on 50 MP at 100%.
Capture One's settings are looked for again once a RAW shown again from what is kept has rested 0.15 s.
Auto-Adjust's analysis takes 8 to 20 ms with the faces looked for, and the adjusted picture comes 15 to 20 ms after the plain one would;
a small copy analyzed gave visibly different results on dark pictures, the picture at the screen's size none.

## The Viewer's bar and Quick Look's documents

The bar's look (button kind, sizes, gaps) is one value (`ViewerBarStyle`), so another look is tried there alone.
A zoom changing alone (a pinch) writes the zoom and nothing else, the ⋯ menu made again as it opens.
Show in Toolbar's ticks are kept in `TextViewerSettings.toolbarItems`.
Quick Look's style sheet turns selecting off with `-webkit-user-select: none !important`, which no style of the page's undoes;
the viewer takes it out as each document loads with `_removeAllUserStyleSheets`, asked first as Quick Look's other calls are.
Find in a document Quick Look shows in a web view runs the app's script in every frame, as a spreadsheet's sheet comes in a frame from an origin of its own, and the page asks each frame by messages.
The calls of Quick Look's preview used beyond its headers are `_previewFirstResponder` (the part given the keyboard), `numberOfPages` and `currentPage` (its pages) and `displayedDisplayBundle` (the moment it has loaded).

## Markdown's Preview

The pictures of a Markdown file are read off the main thread, after the text shows.
Each is decoded at most 2048 pixels on a side, and at most 256 MB of pixels are decoded for one file, so a file of many photos can't take gigabytes;
a picture past that is told by its size in pixels and not decoded.
The Preview itself is made off the main thread: the parse and the text's attributes take about a second for a megabyte of Markdown, and a Preview made on the main thread held the window that long on every file shown, every picture landing and every theme or size changed.

## The text previews' types

Which files have a Preview (HTML, SVG, CSV and the other separated values, JSON) is decided by `TextPreview`, from the text's language and its name.
An HTML page is given to the web view by `PreviewPages`: the text from the viewer, and what it names beside it from the disk.

## The Info panel's picture details

A picture's details are read from its header by ImageIO, off the main thread, for the one item shown.
A RAW's (CR2, CR3, NEF, ARW, RAF, DNG…) embedded JPEG's size is given by ImageIO's RAW reader without decoding it (its `{raw}` thumbnails), as a HEIC's thumbnails are in its file contents.
A JPEG's EXIF thumbnail is found in its own header, in its first 256 KB, as ImageIO doesn't say whether there is one and asking it for one decodes the whole picture where there is none.
