# Plan: RAW previews that show saved edits (for a future version)

**Status:** not started, and not decided.
Written on 2026-12-08 for whoever carries it out, person or agent.
It is for a future version: nothing here is to be built before the owner takes it up again.

**This may not be worth doing.**
The first part of the work is deciding what the user should see and measuring what is unknown.
Write up what was found with a recommendation, and stop for the owner's answer.
Nothing in the design or the building is started before it.

## The question

The Viewer can render a RAW with the edits Lightroom or Capture One saved for it (Use Saved Edits), or with Core Image's automatic adjustment (Auto-Adjust) (`docs/behavior/views/viewer-pictures.md`).
Either can change how a picture looks a great deal, while its preview in the Previews view, the Icons view and the filmstrip stays the camera's own.
Remaking every RAW's preview when a switch is turned on or off would be too much churn.
What, if anything, should the previews show, and at what cost?

## What is true today

- **No preview of a RAW is a plain rendering of it.**
  The Previews view reads a RAW with ImageIO and takes the camera's embedded JPEG whenever it has nine tenths of the pixels asked for, which it nearly always has; it decodes the sensor's data otherwise.
  The Icons view and the filmstrip draw Quick Look's previews, which for most RAWs show the camera's preview too.
  So every preview looks as the camera made it: a neutral starting point.
- **The disk cache keeps one picture per file and size step** (`PreviewDiskCache`).
  Its entry is named by the file's volume, its file ID and the step; the sidecar's turn is checked against the entry and replaces it where it differs, but it is not part of the name.
  A preview with edits kept the same way would replace the plain one and be replaced by it at every turn of the switch.
- **The two switches are each pane's**, kept with the pane; the disk cache is the app's.
- **The develop code lives with the Viewer**: `RawDevelop` and the reading of XMP develop settings and Capture One's settings are in `Sources/BrowseyAppKit/TextViewer/Pictures/`; the preview renderer and the disk cache are in `Sources/BrowseyFileSystem/Icons/`.
- **What it costs to render a RAW** ([previews-quick-look-and-imageio.md](../records/previews-quick-look-and-imageio.md)):

  | A picture each | Time |
  |---|---|
  | ImageIO, the RAW's embedded JPEG | 15–30 ms |
  | Core Image's RAW filter at 2560 px, Sony a1 (50 MP) | 477–612 ms |
  | Core Image's RAW filter at 2560 px, other cameras | 123–230 ms |
  | Writing a JPEG to the disk cache | about 15 ms |

  One rendering peaked at about 900 MB (a DNG).
  Nothing was measured at the preview sizes (256 to 2048 px); unpacking the sensor's data may set a floor whatever the size made.
- **The filmstrip on ImageIO was measured and turned down** on 2026-12-08 ([filmstrip-pictures/](../records/filmstrip-pictures/README.md)): one late frame each scroll at 160 points, not traced, four times Quick Look's memory a picture, 36 KB on disk a picture.

## What was first proposed, and why it isn't enough

**Write the preview from the Viewer's rendering, when a picture is shown with edits.**
It is cheap: the Viewer has the picture at the screen's size already, and making a step from it and writing it costs what a preview written today does.
But:

- The previews would differ by which files were opened, which nothing on screen says.
- The switches are each pane's and the cache is the app's: a pane with edits off would show previews made by a pane with them on.
- Turning the switch off would not undo it.
- It goes stale: the cache checks the RAW's modification time and size, and an edit in Lightroom rewrites only the sidecar; Capture One's settings folder isn't watched.
- The filmstrip beside the picture, on Quick Look, would still show the camera's JPEG.

**Keep both pictures, only for files with saved edits** was the better shape:
the cache entry named by the file, the step and a fingerprint of the edits applied; a file with no edits keeps its entry as it is; the switch turned off and on again only looks up the other entry; the edited picture made by a lane of its own for the files on screen with edits, and written by the Viewer when it renders one.
Work grows with the files edited, not the folder: 80 edited in 2,000 are 80 renderings once.

**Auto-Adjust stays the Viewer's.**
Saved edits are the photo's, what the photographer decided, and Lightroom's and Capture One's grids show them.
Auto-Adjust is a way of looking, worked out from the picture at the screen's size; a small copy analyzed gave visibly different results on dark pictures, so previews of it would be either costly or unlike the Viewer.

## What has to be settled first

### 1. A different base picture, not only the edits

The unedited RAWs show the camera's JPEG, its picture profile.
An edited RAW would be rendered by Core Image's RAW filter, Apple's base rendering, with Lightroom's tone and color edits on top.
A file given +0.1 EV would look clearly unlike its unedited neighbours, mostly from the base rendering.
And only tone and color are applied: crops, straightening, local adjustments and lens corrections are not, so a preview with edits is uncropped where Lightroom's grid shows it cropped.

The choices: a grid of two looks; every RAW rendered with Apple's base while the switch is on (the churn again); edited previews only where the edits are large enough to matter (hard to define).
This is the owner's, and it comes before any cost.

### 2. What the user should see

- Which views follow the switch: the Previews view, the filmstrip, the Icons view.
- Which switch they follow: the pane's Use Saved Edits, so the grid and the Viewer agree, or a setting of their own (every new setting is asked about first, `docs/principles.md`).
- What else stays the camera's: the Info panel, the Quick Look panel (Space), the drag image, Finder.
- A preview with edits swapped in when ready, without a fade as a sharper one is today, or waited for before the place shows.
- Whether a preview with edits carries a mark, as Lightroom's edit badge.
- Reading develop settings for previews: today nothing of them is read until Use Saved Edits asks for a RAW's edits as it is rendered.

## What has to be measured

Behind the test lock, on a quiet Mac, as the filmstrip's record did; its harness and scripts can be taken up again.

- Core Image's RAW filter at 256, 512, 1024 and 2048 px: time and peak memory, on a Sony a1, a Nikon D850, an iPhone ProRAW DNG and an older camera.
  Whether draft mode or half-size output lowers the floor.
- What the fingerprint costs: Lightroom's from the header and sidecar already read for the facts, Capture One's by one listing of `CaptureOne/Settings*` a folder.
- How far a rendering at a preview's size differs from the Viewer's rendering made smaller (noise reduction and sharpening depend on the scale).

Then each way below in the worst cases (`docs/process/code.md`, "Speed is measured on demand, in the worst cases"):

- 2,000 RAWs of 50 MP, with 0%, 10% and 100% edited.
- First visit, return, relaunch, the switch turned off and on, edits changed in Lightroom while the folder shows, a Capture One session.
- On battery, at Standard and with More.
- Noted: the time until the screen is right, the CPU in all, the peak memory, what is written to disk, and frame times and the main thread's stalls (`scripts/frame-times.sh`, `scripts/stalls.sh`).

As a first guess of the worst case: 300 edited RAWs of a Sony a1 are on the order of 150 s of every core on a first visit, which matters on battery ([battery.md](../state/battery.md)).

## The ways to compare

- **a.** Written by the Viewer only.
- **b.** Made for the files on screen only.
- **c.** As b, and made ahead in the background, perhaps only with More.
- **d.** Quick Look kept everywhere it is; only the Previews view follows the switch.

Compared on: never stale or wrong, one look across the grid, the cost above, battery, and how much code it takes.

## What a design would have to answer

- **The cache.**
  The fingerprint part of the entry's name: a hash of only the settings applied, with a version of the develop code, so stars written to a sidecar make nothing again and teaching the code a new setting does.
  One rendering at the largest step wanted, the smaller steps made from it, not a rendering each.
  Old edits' entries left to the trim; edited files take more of the 1 GB; files moved from Quick Look add entries Quick Look's cache kept (36 KB each). The rules for encrypted volumes and files in iCloud only stay as they are.
- **The fingerprint known before the cache is looked in.**
  Lightroom's taken with the facts and kept on disk with them (`PreviewFactsDiskStore`); Capture One's settings, not read for facts nor watched today, read anew.
- **A lane of its own.**
  The decode gate lets two decodes go at once, and the Viewer renders its RAWs one at a time with those read ahead; two renderings of 900 MB beside them would take from both, the CPU and the memory budgets.
  One at a time, at a lower priority, giving way to the Viewer, dropped when scrolled past.
- **One picture whoever makes it.**
  The cache counts on one read back and one made being the same. One written by the Viewer, which may render light above white, has to be made smaller, held to white and kept in sRGB or Display P3 as the lane would make it.
- **Where the code lives.**
  The develop code moved down to `BrowseyFileSystem`, or handed down from `BrowseyAppKit`.
  The pane's switch part of what a preview is asked by, so two panes of a folder with different switches keep both in memory.
  A change of switch asks again for the pictures on screen, each kept drawn until its new one comes, as a change of screen color space does.
- **Quick Look and ImageIO in one view**, if the filmstrip or the Icons view follows: two sizes, two color paths, two caches side by side, and a file back from edited to plain that Quick Look may no longer have.
  The Icons view is best left on Quick Look; the filmstrip is the hard case, as it sits beside the picture with edits.

## The order of the work

1. The owner settles "What has to be settled first".
2. The measurements, written up as a record in `docs/records/`, with a recommendation; stop for the owner's answer.
3. The design on paper: the cache, the lane, cancellation, the code's place.
4. The smallest version first: the Previews view only, edited files only, following the pane's switch. The filmstrip and the Icons view only where the numbers make the case, as the filmstrip's pictures were decided.
5. The behavior in `docs/behavior/views/viewer-pictures.md`, the feature in `docs/features.md` and the guide's page, and this plan moved to `docs/records/` once built.
