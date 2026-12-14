# A setting to show HDR photos in standard range, and HDR shown where a photo has it

Under way on `claude/image-rerender-viewer-bug-fca15d`.

## Why

An HDR photo (a gain map, as an iPhone 16 Pro Max's HEIC has, or a ProRAW) is made with its light above white and drawn
with the display's extra brightness ("HDR as HDR" in [behavior/views.md](../behavior/views.md)). macOS doesn't give that
brightness at once: it raises the display's headroom over a moment once HDR is on screen, and lowers it again when it
goes. So each time such a photo opens in the Viewer it shows, then brightens, most visibly in the dark theme.

Looked into on 2026-12-14 with `/Users/tcmudemirhan/tmp/TamBoy/2025_04_03_180920_001.HEIC`: three openings in a row, each
frame noted (`viewerOpening`), drew the same decoded picture each time (one `CGImage`, HDR, 2979×2234), in one look. The
app makes nothing again; the brightening is the system's. The owner kept that as it is ("Leave it"), and asked for a way
to turn HDR off and to see which photos have it.

## What someone does and sees

1. Settings → Previews, the Viewer group, has a checkbox **Show HDR photos in HDR**, on at first, below "Use actual
   screen pixels for zoom". On, the Viewer is as today.
2. Turned off, the next photo shown is made in standard range: no extra brightness, no brightening as it opens. The photo
   on screen as it is turned off stays as it is until another is shown (the owner: "it is ok to keep the photo being
   displayed as is and until the user moves to the next photo"). A photo stepped back to is made again, in standard range.
3. Turned on again, the next HDR photo is made with its light above white again on a display that shows it.
4. A photo that holds HDR shows **HDR** in the viewer's bar, where RAW shows for a RAW:
   - shown in HDR: "HDR";
   - the setting off: "HDR · Off", its tooltip saying Settings → Previews ▸ Show HDR photos in HDR is off;
   - on a display that can't show HDR: see "Open for the owner".
   With a RAW it joins the RAW's badge: "RAW · HDR", "RAW · Edits (Lightroom) · HDR", "RAW · Auto · HDR · Off". A ProRAW
   showing its embedded JPEG, which has no HDR, shows "Embedded JPEG" alone, as today. The badge says what is drawn: the
   photo kept on screen after the setting is turned off still says "HDR" until another is shown. With several shown, the
   lead's, as the RAW badge is today. A photo with no HDR shows no badge, as today.
5. The Info panel has a row **HDR** for a picture that holds it, below Color: "Gain map", or "ProRAW". A picture without
   has no row. It shows in every view, so a photo's HDR is known from the List or Previews without opening it.

What stays as it is: the status bar, which doesn't say HDR (the owner, 2026-12-14: "Let's just do badge and info
panel. not status", as it would repeat the badge just below it); a photo with no HDR (made once, the same either way); the Previews view's and filmstrip's previews
(standard range already); Copy Image (standard range already); Convert Images (keeps or drops HDR by format, as today).

## Design

- **The preference**: `viewerShowsHDR: Bool`, default `true`, in `AppPreferences`, `PreferenceKey`,
  `PreferencesSanitizer` (a bad value goes to the default), and `PreferenceAreas` beside `viewerZoomPhysicalPixels`. An
  older settings file without it loads with it on.
- **The checkbox**: `SettingsPages.buildPreviews`, in the Viewer section, after "Use actual screen pixels for zoom", with
  a line under it: "When this is off, HDR photos show in standard range, without the display's extra brightness."
- **HDR off where pictures are made**: `TextViewerController.pictureRoom(on:)` is the one place that tells everything
  making the viewer's pictures whether the display shows HDR (the photo shown, those made ahead, Compare, several shown,
  the whole and the part at 100%). It answers `false` while the setting is off. The viewers hear the setting as they hear
  `viewerZoomPhysicalPixels` (`MainWindowController+Viewer.swift`, `MainWindowController.swift`).
- **The kept pictures**: the loader keeps one entry per file (and RAW adjustments), not per HDR state, and an HDR picture
  kept does for a request without HDR (`PictureVersions.lacksLight`). So when the setting changes, `PictureLoader.shared`
  lets go of every picture it keeps (`removeAll()`, which exists): all in memory, nothing on disk, and the files ahead are
  made again once, tens of milliseconds each. The slots keep what they draw, which is why the photo on screen stays as
  it is (scenario 2). Turning it back on needs nothing more: the existing check makes a plain picture again with HDR on
  a display that shows it.
- **The badge**: `PictureBadge` today covers RAWs only. It gains the HDR state, taken from the header (`holdsHDR`), what
  is drawn (`DecodedPicture.isHDR`) and the setting, and its `text` joins the RAW part and the HDR part with " · ".
  `PictureSlot.badge` returns one for a picture that holds HDR, RAW or not.
- **The Info panel**: `InfoDetails.Image` gains `hdr: String?`; `InfoDetailsReader.fillFromHeader` sets it from the
  ImageIO source it has open (a gain map: `CGImageSourceCopyAuxiliaryDataInfoAtIndex` for the ISO and Apple gain maps,
  as `PictureReader` and `ImageConverter` check; a ProRAW: a RAW whose make is Apple, as `PictureReader` says). The
  check goes in one function shared by the three. Spotlight's details, used where the header can't be read, say nothing
  of HDR: no row then. `InfoPanelContent.imageRows` adds the row after Color.

## Parts

1. The preference, the checkbox, HDR off in `pictureRoom`, and the cache let go on a change. Tests: the checkbox saves
   it (`SettingsWindowTests`), the key (`PreferenceKeyTests`), an older settings file (`StateFilesFrom300Tests`), the
   sanitizer cases in `Tests/Golden/prefs-sanitize.json` (written by hand), and a loader test that a picture with HDR
   asked for after the change is made without it while the one drawn stays.
2. The badge. Tests: the badge's text and tooltip for each state, a RAW's included.
3. The Info panel row. Tests: the reader on a picture with a gain map and one without, and the row.
4. Docs: "HDR as HDR" in [behavior/views.md](../behavior/views.md), the Info panel's rows there, the setting's line and
   scope, [features.md](../features.md), and the guide's Viewer page.

## Checks

Critical by `docs/process/changes.md`: it changes saved settings, which must keep loading. So a design review, the
owner's checkpoint, a code review, a QA agent and hand checks. Hand checks in a debug build, in the dark theme, on a
copy of the TamBoy folder: the badge and the Info row on the HEIC and on a JPEG; the setting turned off
with the HEIC shown (it stays), then a step away and back (standard range, "HDR · Off"); turned on again.

## The owner's answers

- **Scope of the setting: the app's**, one value everywhere, as HDR depends on the person and the display, not on a
  folder, as "Use actual screen pixels for zoom" is the app's for the same reason. The owner, 2026-12-14: "both as
  proposed".
- **The badge on a display that can't show HDR: "HDR"**, with a tooltip saying this display shows it in standard range,
  rather than a longer badge, as nothing can be done about it there. The owner, 2026-12-14: "both as proposed".
- The status bar doesn't say HDR: "Let's just do badge and info panel. not status".

## Reviews

None yet.

## What was checked

Nothing yet.
