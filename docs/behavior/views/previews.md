# Previews

Preview Grid and Preview Rows: sizes, layouts, captions, clicks, the status bar, how pictures arrive and are kept, and the background behind them.
How it was planned is in [records/previews-and-viewer.md](../../records/previews-and-viewer.md);
timings, budgets and how the readers and caches work are in [the previews' pipeline](../../records/previews-pipeline.md).

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../../decisions.md).

## The two views

### Preview Grid and Preview Rows are two views

View ▸ as Preview Grid (⌘4) and as Preview Rows (⌘5), the toolbar's view switch (`photo.on.rectangle`, `rectangle.grid.1x2`), Starts In and a folder's View list have them among the six views, the Viewer's included.
Each keeps its own size, its captions (what, then where) and how it shows sidecar files, the pane's and the app's as set last, by a tab view and by a folder's view (Preview Grid's and Preview Rows' options in each, each with its Size, Captions, Background and Sidecar Files lines, a folder's view keeping each apart).
Both start with the name below each picture and with sidecar files folded into their pictures.
There is no command to go from one to the other: ⌘4 and ⌘5 do it.
Opening Files' second column is "Preview Grid and Rows", the two opening pictures alike.
What below says of "the Previews view" is said of both, each with its own options.

### Previews is the fourth view, a browser of pictures

A preview view shows a pane's files as large previews.
Everything else is the Icons view's: selection, keys, drags, rename, every command;
it scrolls, selects and keeps its place as the other views do.

### Not built in the preview views

- A triage mode with single-letter keys, as tag keys with ⌃ do it in every view.
- One picture at a time in the view, as the viewer shows one picture.

## Sizes

### Any size from 64 to 512 pt

Set by the status bar's slider, Make Bigger and Make Smaller (⌘+, ⌘-) and a pinch on the trackpad.
**Grid starts at 160, Rows at 192**, and Default Size gives the same.
The size is a row's height in Rows and a place's side in Grid.
A pane, app or file with a size of its own keeps it;
only what has none starts at the default.

### Grid and Rows each have their own size

The same number showed pictures at very different sizes in the two, and they step differently: Grid by 8 points, Rows by the pictures a row holds.
The slider, Make Bigger, Make Smaller, Default Size (each layout's own), a pinch and the size the status bar shows act on the layout shown;
switching layout brings back that layout's last size, and nothing is converted between them.
Each layout's size is kept wherever the size was:
the pane's own, with its saved tab and at quit;
the app's as set last in any pane (`previewPointSizes`), which a pane with none to copy starts from;
a pane opened from another (Duplicate Tab, a second pane) takes that pane's;
a tab view and a folder's view keep each preview view's apart;
search results have both of their own (`searchPreviewSizes`).
As every size is, the pane's are its own from its first folder on: a layout the pane never set keeps the app's as they were then, not as another pane sets them after.
A file saved with one size starts both layouts at it, so nothing jumps;
a layout's size that a file doesn't have, or has as something other than a number, is the other layout's, then the default.

### A preview view's size in Folder View Options and Tab View Options is chosen from a list or typed

A combo box, as the Fonts panel's size is: the list has every fourth step of the slider (64, 96 … 512), and the size on screen where it is between two;
a number typed, with or without "pt", is held to 64–512 in steps of 8.
In the popover a size typed is taken by Return, Tab or a click elsewhere (Return then doesn't press Save, and the popover's buttons take a size still being typed first), and Escape drops it with the popover;
in the sheet it is kept as it is typed, as Return saves the sheet at once, and held once the field is left.
The Icons view's size and the Compact List's width stay pop-ups: their lists have every step already.

### In Rows, Make Bigger and Make Smaller go by the pictures a full row holds

As Photos steps its grid, so ⌘+ reaches the largest size and the same view steps the same after a scroll.
Each step is the row height at which pictures of the folder's shape on average fill the pane's width with one picture fewer or more a row, from the most at the smallest size down to the fewest the sizes allow (one, or two in a wide pane);
it is worked out from the whole folder's shapes and the pane's width, so the steps are the same wherever the pane is scrolled.
The largest size is a step too where mixed shapes still hold fewer a row there;
pictures that all fit in one row go 8 points a step.
The slider and a pinch set any size.
A filled row changes only when a picture more or fewer fits, which is why the steps go by pictures and not by points.

## Layout

### Two layouts: Grid at first, and Rows

Rows lays every picture at the row's height and its width by its own shape, and fills each row to the pane's width by growing its height a little, or shrinking it where that is nearer the size chosen (taking the next picture in), as Photos and Lightroom lay out;
the last row of each group keeps the size chosen.
A file without a picture (a document Quick Look draws, a folder) takes its preview's shape, or a square.
Grid has square places of the size, the columns sharing the pane's width, each picture whole and in the middle of its square.

### A movie's shape is read from its header, as a picture's is

Its first video track's shape as shown (a phone's portrait clip upright), by AVFoundation, which reads the header (its `moov` box, wherever it is in the file) and none of the frames, and follows no reference of a reference movie to another file or the network.
A movie AVFoundation can't read (an MKV, a WebM, an AVI, a damaged file) is laid out 16:9, most movies' shape, and takes its preview's shape as a document does.
A TypeScript file (`.ts`, which macOS takes for a movie too) is a square.

### A shape past 8:1 or 1:3 is laid out at that and fills its place, its middle shown

A shape past eight times as wide as high, or three times as high as wide, is laid out at that limit, so a panorama doesn't make a row a few points high nor a strip a place a few points wide.
A picture filling a place of another shape shows only its middle, so its preview is asked for as much larger as its middle needs to cover the place, up to 2048 pixels, the largest the disk keeps;
that costs about an ordinary photo's preview in time and memory ([measured](../../records/preview-rows-shapes.md)).

### A picture is drawn at most twice its pixels, or at an icon's size where that is larger

A point a pixel, twice at most, or an icon's size (two thirds of the row's height, 128 points at 192) where that is larger, in Rows and Grid alike, so a small picture isn't blown up across a row.
In Rows it fills its place, cropped where its shape is another, where that enlarges it no more;
otherwise it is drawn whole inside its place, as large as that allows, standing on its foot in the middle across, and laid out about as wide as it is drawn, or as an icon.
So a 16×16 favicon is drawn 128 by 128, as the document icon beside it, an 88×31 button 176 by 62, a 468×60 banner 936 by 120 beside the other pictures of its row, and a 12000×400 panorama fills its 8:1 place at every size.
A picture's size in pixels is read from its header with its shape;
a drawing that scales (an SVG, an EPS), a PDF and a movie have none, and are drawn as their shapes say.

### A row of pictures all drawn smaller than their places is as high as its tallest

Never under half the size chosen, with room for the caption below them where captions are over the pictures, so a row of buttons or favicons has no empty band over it.
Its places keep their widths, and the icon's size goes by the size chosen, not the shorter row.

### Shapes are read from the files' headers ahead of their previews

ImageIO's properties, never the pixels;
AVFoundation's, never the frames.
The files in view first, then the rest of the folder, in Grid too, off the main thread ("What the folder on screen needs is read for it, ahead of the scroll" in [app.md](../app.md)), so a row is laid out once:
those known already are in place before the first row is laid out, the files in view are told of as soon as they are read, and as the pane scrolls the files coming into view, and the next screen the way it goes, are read before the rest.
A movie's header is read for 10 seconds at most: one given up (a share that stopped answering), or no longer wanted as the pane went to another folder, has no shape for now, isn't kept as having none, and is read again by the next reading of the folder.
A movie's sidecars (its subtitles, a camera's low-resolution copy) aren't read with it, nor have it read again when they change.
A document's shape, or that of a movie whose header can't be read, comes with its preview once that is checked against the file, and follows a new preview of another shape, as a file edited has, or goes back to 16:9 or a square when the file turns out to have no preview (not when one is only slow to come);
the old picture shown while a changed file is checked says nothing of its shape.
A file in iCloud only is not read, and is looked at again by the next reading of the folder, so its shape comes once it is on the Mac.

### The shapes learned from previews are kept for the reading of the folder

Whatever a filter shows: a movie a filter hid and brought back is laid out at its shape at once.
Another reading of the folder (another order, a folder that may have changed unseen) lays a movie out by the preview kept of it in memory, unless the file was said to have changed;
a file changed, put in or taken out gives up what was learned of it, a movie put in being laid out 16:9 until its own preview comes.
Shapes that come are laid out at once for the items within a screen of the view, from the row they change until the rows fall in step with those before;
those further away wait until the scroll rests, at most once a second, so a folder being read doesn't lay itself out ten times a second for items no one sees (while rows wait to show too).
Files put in or taken out go in place, as in the Icons view, the shapes known kept;
a file changed in place (a picture cropped or turned and saved, one still being copied in when it was first read) has its header read again.

### Rows fill in from the top, and a row shown never moves

A row shows once the shapes of its pictures are known, and that of the picture after it, which it looked at to choose between growing and shrinking;
every row after the first that isn't waits with it, and the rows before it never move whatever shapes come.
Their previews are asked for while they wait, so a row shows whole;
the files in view are read first and told a frame's worth at a time.
Grid waits for nothing, as no shape moves its squares.

### A file whose read takes more than half a second is late

While its row waits on screen, its row shows with it as a square, and the rows after go on as theirs come.
The files behind it in the list aren't late, as another reader goes on to them.
Its shape, once it comes, is drawn whole inside its place, narrower or wider, standing on its foot, within the size its pixels allow: no place moves, so the row keeps its edge at the pane's right.
So is a shape that comes for a picture shown, or for the picture a row shown looked at, while that row is on screen or above it (a document's or a movie's, from its preview);
below the screen, where nothing seen moves, it is laid out with the rows after it, as a new layout would.
A file put in, or changed in place (turned, cropped), is laid out by its shape with the rows after it, which its coming moved already.
The next listing lays a late picture out by its shape;
so does any new layout of the pane (another width, size or order).
On a disk where every read is slow, the rows come in as their files are read;
where every reader is held (a share that stopped answering), the first row waiting on screen shows at once with the files not read yet as squares.

### A pane gone past the rows waiting shows them with the shapes known

A jump deep into a folder never seen, or Back to a place far down it, shows the rows laid out with the shapes known, and moves them as the rest come: waiting would leave its screen empty until every shape above it is read.

### Two readers read a folder's files, a camera's RAWs as any other file

Two are faster than one on a folder of RAWs, and many reads at once didn't crash macOS's RAW decoder in any test ([the investigation](../../records/raw-reads-at-once/README.md));
the pictures of the Previews view go through the same decoder four at a time.

### The facts read are kept on disk between launches

The shape, the exposure, the pages and the date taken of each file, beside the previews' cache, checked against each file's modification time and size, so a folder seen before is laid out once, at once, after a relaunch too.
Files and folders are told apart byte by byte: two names that differ only in how an accent is written (a share or a disk that keeps both) each have their own facts.
A file's facts are let go, at its folder's next write, only once nothing in the folder may be it, its name written either way.
Nothing is kept for a folder on an encrypted volume other than the cache's own, as for the previews, asked each time.
Nor for a link, or a picture whose sidecar is one, as the listing gives it or as found when it is read (a file replaced by a link since), nor looked up for one: what it leads to may be on an encrypted disk, which the look at the link's own folder wouldn't see.
A disk of this Mac's that doesn't say whether it is encrypted is taken for one, here and for the previews;
a share isn't.

## Captions and the status bar

### Captions: None, Name or Details, and Below or On Top

What they show, then where, named so as captions are of every item, not only pictures.
Name below at first.
Details is the name and a second line: the exposure for a picture with EXIF ("1/250 s · f/8 · ISO 100", written as the Info panel and the viewer write it), otherwise the file's size and, for a PDF, its pages.
**Below is on one line for each row, as Finder sets icons on a line**: a picture that doesn't fill its room (in Grid, one not square; in Rows, one drawn at the most its pixels allow, or one that came late) and an icon (a folder, a file with no picture, two thirds of the room) stand on the room's foot in its middle across, and every caption of a row is under the rooms, on one line.
On Top is white on a fade from clear to dark at the picture's foot, for pictures and movies' frames only.
A folder, a document's page, an icon, and a picture drawn smaller than its place (its pixels too few) or too thin to carry it (a panorama in Grid, a strip, under 24 points or under its caption's height) keep their caption below them, inside their place, with no fade, as the dark fade spoiled their light shapes and would cover a small picture.
The name loses its middle where it doesn't fit, balanced around "…" as Finder does, with what a search matched marked.

### The status bar's options are one small pull-down

Left of the slider, small as the slider is, with the captions' symbol.
Its menu has the view's Captions (what, then where) and Sidecar Files, under headings and checked, the same groups as the toolbar's view menu lists;
Sidecar Files is there in every folder, as in the toolbar's view menu, so the menu is the same in every folder.
What each chose shows already, in the pictures and in the status text's "with sidecars" while they fold, so one button does, and leaves the path its room.
View ▸ Captions has the same, under the preview views, dimmed in the other views, and the captions' place is dimmed while they show nothing.

### The toolbar's view menu has the view's own options under the five views

Checked, dimmed and named as the View menu has them: in a preview view, Captions (what, then where) and Sidecar Files under headings, then the size;
in Icons and the Compact List, the size (Make Bigger, Make Smaller, Default Size);
the List has none.
Hidden Files and Folder View ▸ end it in every view.

### The list keeps the keyboard through the status bar and the view's options

Using the status bar, ⌘+ or ⌘− never leaves the list without it: the bar's controls never take the keyboard, and using one gives it to that pane's list as a click on the bar does.
The commands that change how a pane shows its folder (the view, its size, layout, captions, sidecars, Hidden Files, Folders First, the background, Sort By and Group By) give it back to the list if the change left it with nothing or in the status bar, at once and again once the change has settled.

### In a narrow pane the status bar gives way in an order

First the view's options, then the slider (with the size it shows), then the status text's details, the room left on the disk first, then the size and its Calculate size, refresh button or Stop (its first part stays: "3 of 120 selected"), then the status text.
The path keeps 160 points or three tenths of the room, whichever is more, shortening its middle folders as it does;
the folder view's symbol at the right end stays.
Each comes back in the reverse order as the pane widens, and nothing is drawn over the path.
Everything that gives way is in the toolbar's view menu and the View menu.

### The layout, the captions and their place are kept with the size

The pane's own, the app's as set last, kept with its tab, by a tab view and by a folder's view that keep that preview view's options (Folder View Options' and Tab View Options' Each View's Options), and at quit.
How sidecar files show is kept with them ([sidecars-and-xmp.md](sidecars-and-xmp.md)).
Search results have their own, as their size.

## On the pictures

### Tags as dots at the top right, and the clipboard's badge

On a dark backdrop, the clipboard's badge beside them, on the corners of what is drawn, the picture or the icon (an icon is two thirds of its place, whose corners would leave them far from it).

### The format at the top left, only where Settings → Previews ▸ Show the format on pictures turns it on

Off at first, as the pictures are busy enough and a caption's name already ends in the extension.
Then only where the folder has pictures of more than one format (to tell a RAW from a JPEG of the same shot; a document's page says what it is): RAW for a camera's RAW, JPG for a JPEG, the extension in capitals for the rest.
The switch is the app's, not a pane's nor each view's as the captions are: whether one wants the format drawn is a taste, not something of a folder.
It is in a section "Preview Grid and Preview Rows", below the Viewer's zoom switch and above the icon previews' kinds.

### The selection is a ring of 3 points in the accent, never a tint

A tint shows the picture in the wrong colors.
In Preview Grid and Preview Rows alike it is a ring of 3 points in the accent on the edge of what is drawn, a thin gap of the background inside it, as Photos marks a picture;
grey where the pane hasn't the keyboard or the window is behind.
It reads on any picture and background, where a thin light border around the place hardly shows.
The ring stays within the place, so it never reaches over the next.
Around a picture drawn smaller than its place and under 24 points on a side, the ring is just outside it, reaching at most a few points into the gap around its place, and its tags, badges and stars go on the corners of its icon's square (where its icon would be), so they don't cover it.
When selected, a caption below is on the Icons view's pill, in its text color; a caption on top keeps its fade.

### A click in Previews takes only what is drawn

So a click on empty space doesn't select the nearest item: the picture or the icon as drawn, a few points around it, and the caption's text as wide as it shows.
**A picture drawn thin takes a click on itself thickened to a third of its row's height or square's side, never under 32 points**: a wide one upward from its foot, a tall one to each side of its middle, so a panorama in Grid (160 by 5 points, taken on 160 by 53) or a 1-pixel strip isn't taken only on a sliver.
A picture drawn at least that thick takes it on itself, so the room above an ordinary wide photo in its Grid square stays empty space.
The room above a wide picture in its square, beside a short name, around an icon, is empty space, where a click clears the selection and a drag starts a box, which touches an item on screen only where a click would take it.

### Groups have their titles over their rows

Held at the top as the group scrolls, as in the Icons view;
each group starts a row of its own.
The titles, and the captions under the pictures, are light over grey or black.

### Each place shows its picture's average color at once

The picture fades in over it in a tenth of a second when it comes late;
one that comes sooner shows at once, as those read ahead of the scroll do, so a scroll down doesn't show every row fading in from its color;
no fade with Reduce Motion.
Another picture of the file a place shows (the folder read again, a sharper size, another screen) takes its place without a fade, and lets a fade under way end.
The color is kept after the preview is let go: a place scrolled back to, or a folder gone back into, shows its color while the picture comes again.
The first time, before a color is known, a place shows a faint grey;
a page or a cut-out, which has transparency, has no color behind it, and a file that isn't a picture shows its icon if its preview hasn't come in a fifth of a second.

## How pictures arrive

### Previews are asked for at a size sharp on the screen

And again once a new size has rested.

### An item the view no longer shows takes back the preview it asked for

Icons, Preview Grid and Preview Rows alike: an item a filter took out, scrolled away from or dropped by another size, and every item of a view switched or a pane closed.
AppKit keeps such items ready for other places, and their previews, still asked for, were made before those on screen: a filter typed a key at a time made the previews of every list it went through.
A preview being made when it is taken back is stopped;
one made already stays in memory, so the item shown again has it at once.
A file that changes while its preview is being made shows what was read, and is checked again at once for the item that asked.

### A preview kept is checked against its file once for each reading of the folder

By its date and size, which a changed file differs by, not at each key typed in the filter: a filter typed, changed or cleared, its mode and the bar's filters narrow the same reading.
Every other redraw of the list is a new reading (another order, the folder read again in full, Refresh), and so is a folder that may have changed while its tab was away (a file come down from iCloud, which keeps its date and size): an item drawn after it checks its preview, however the list was drawn since.

### The pages ahead of the scroll load before they show

The way the pane last scrolled, and fewer the other way, so the rows a scroll brings in have their pictures;
more with More (Settings → General, "Use more memory, disk and processor for speed"), and fewer at the smallest sizes, where the pictures coming in would hold the scroll's frames up.

### Every picture ImageIO reads is read by ImageIO; everything else is Quick Look's

With a cache of the app's own on disk, from the numbers and the recommendation in [the record](../../records/previews-quick-look-and-imageio.md).
A picture is a file of a kind of image ImageIO lists (JPEG, HEIC, PNG, TIFF, WebP, GIF, whose first frame shows, a camera's RAW, a DNG…), but not an icon file (`.icns`, `.ico`, `.cur`), which Quick Look draws as the icon it is.
Documents, PDFs, vector drawings, movies and folders are Quick Look's, and so is a file in iCloud only, which Quick Look has the system's preview of and ImageIO would download, and a picture ImageIO can't read.
The picture the file holds of itself is taken when it is large enough (a RAW's own JPEG, as its camera shows it; a HEIC's thumbnail at the smallest sizes), and the image itself is decoded otherwise (a RAW from its sensor's data).
A file that doesn't answer (on a share gone away) doesn't hold every first visit's pictures up.
Each picture is made in the colour space of the screen its window is on, so two windows on screens of other spaces each get pictures made for theirs, and a window moved to a screen of another space gets its pictures again.
The viewer's pictures aren't kept on disk.

### The previews disk cache: 1 GB, 2 GB with More

Previews are kept on disk in the user's Caches (`~/Library/Caches/app.browsey.mac/Previews-2/`, the facts in `PreviewFacts-5/` beside it), so a folder seen before shows at once, after a relaunch too.
It holds 1 GB at Standard and 2 GB with More, the least recently used first out.
There is no command to empty it: the system's own cleaning and the limit keep it, and an entry never shows for a file it wasn't made from.
The facts are trimmed back to 80% of 100 MB of disk or of 20,000 folders once past either, the least recently used first, at launch and after every 200 folders or 20 MB written.
The caches' trims take only their own entries.
Nothing is written beside the pictures, so it serves disks and shares that can't be written;
the system may empty it when space is short.
A rename or a move on the same volume keeps a picture's entry;
a copy is another file.
A changed file is made again, so an old picture never shows;
a file changed while its folder is on screen shows its new picture.
A file in iCloud only is never read nor written, so nothing is downloaded.

#### A picture of an encrypted volume other than the cache's own is neither written nor read

An encrypted external disk or disk image: the cache is on the startup disk, and only the trim would remove such a picture, so it would stay readable there after the encrypted disk was ejected.
Unencrypted volumes and network shares keep the cache, and so does the startup disk itself, encrypted by FileVault or not;
an encrypted volume's pictures are made again on every visit.

#### The folders of older formats are removed

Each cache's folder is named with the format of what is in it: a build that writes another format starts a folder of its own.
20 s after launch the folders of older formats are removed, the one named `Previews` of the builds before included, once no build has written one for a day (an older build may be running beside this one).
Each goes by its own entries only, files in its 256 folders of entries named as it names them, never through a link, and the folder too where nothing else is left in it.
Never a newer format's, and never in a test or while a scenario drives the app (a timed run uses this Mac's own caches);
a folder whose last write can't be told is left.

### The previews' cache in memory is apart from the Icons view's

A share of the Mac's memory, larger with More, the oldest let go when macOS says memory is short;
leaving a preview view lets nothing go.
With More, the previews of the last three folders a pane left are kept apart, so the next folder's don't push them out and Back shows them at once.
Those let go come back from the disk cache, or from Quick Look's cache for what isn't a picture.

## Background Behind Pictures

### Background behind pictures: Window, Neutral Gray or Black

Window is the pane's own background, at first;
Neutral Gray is 18% gray, a photographer's gray card, 118 of 255 in sRGB, the same in light and dark, so a picture is judged against the same gray;
Black is black.
In the List, the Icons view and the Compact List the commands are dimmed, as Captions are.

### Each preview view has its own, kept by the pane

So Grid and Rows can have different backgrounds, kept with the view's captions: with the tab and at quit, by tab views, by folder views and for search results.
View ▸ Background Behind Pictures, the status bar's options and the toolbar's view menu set the one of the preview view on screen;
Folder View Options and Tab View Options have a Background line in each preview view's group.
A file from before with one background for the app gives it to both views, and a pane saved without one takes the app's.

### The Viewer view has its own

("The Viewer has its own captions, background behind pictures and sidecar choice" in [viewer.md](viewer.md)), set there by the same commands;
the viewer's ⋯ menu has none.
The Viewer shows its own however it came, and the commands change the Viewer's there.
A Viewer view following the other pane keeps the background of the pane it is in, not the one it follows.

### Light text over gray and black

Over gray and black the captions and the group titles are light, and so is what the pane says in place of items (an empty folder, Loading, no matches), which in the theme's colors would all but vanish there.
Over gray nothing written is dimmed: white on 18% gray is about 4.6 to 1 and no color does better, so anything dimmed falls well below what reads easily;
what matters less is told by its size and weight.
Over black the details stay dimmed, as the dark look has them, at 6 to 1 or more.
