# A setting to show HDR photos in standard range, and HDR shown where a photo has it

Built 2026-12-14; condensed on 2026-12-16. The full record is in git history at commit 38f234de, as `docs/records/hdr-setting-and-badge.md`.

How it works today is in "HDR as HDR" in [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md#hdr-as-hdr).

## Why

An HDR photo (a gain map, as an iPhone 16 Pro Max's HEIC has, or a ProRAW) is made with its light above white and drawn with the display's extra brightness.
macOS doesn't give that brightness at once: it raises the display's headroom over a moment once HDR is on screen, and lowers it again when it goes.
So each time such a photo opens in the Viewer it shows, then brightens, most visibly in the dark theme.

Looked into on 2026-12-14 with an iPhone HEIC: three openings in a row, each frame noted (`viewerOpening`), drew the same decoded picture each time (one `CGImage`, HDR, 2979×2234), in one look.
The app makes nothing again; **the brightening is the system's**.
The owner kept that as it is ("Leave it"), and asked for a way to turn HDR off and to see which photos have it.

## What the owner settled

- **Settings → Previews ▸ Show HDR photos in HDR**, on at first. Off, the next photo shown is made in standard range; the photo on screen stays as it is until another is shown ("it is ok to keep the photo being displayed as is and until the user moves to the next photo").
- **The setting is the app's**, one value everywhere, as HDR depends on the person and the display, not on a folder ("both as proposed").
- **A badge in the Viewer's bar**: "HDR", "HDR · Off", joined with a RAW's ("RAW · HDR"). On a display that can't show HDR it says "HDR", with a tooltip saying the display shows it in standard range ("both as proposed").
- **An HDR row in the Info panel**, after Color: "Gain map" or "ProRAW".
- **The status bar doesn't say HDR**: "Let's just do badge and info panel. not status", as it would repeat the badge just below it.

## What was built

- `viewerShowsHDR` in `AppPreferences`; it reaches the shared loader from `AppDelegate`, at launch and on every change, so a viewer opened before any exists hears it. `pictureRoom(on:showsHDR:)` answers no HDR while it is off.
- Turning HDR off lets go of every picture the loader keeps (memory only); turning it on lets go of nothing, a plain picture being made again with HDR as it is asked for (`PictureVersions.lacksLight`).
- The badge is its own type (`PictureHDRBadge`), beside `PictureBadge`, which other code compares (`.embedded`); it reads the display's own HDR (`ViewerPictures.displayShowsHDR`), not the setting folded into it.
- One gain-map check shared by the Info panel, the Viewer and Convert Images (`PictureGainMap.has`): it reads the file's list of auxiliary pictures (7 ms for the iPhone HEIC) rather than decoding the gain map (50 ms).
- In Compare the badge is the picture's the bar names (`namedSlot`).

## Left

- Zooming in on the photo kept on screen after the setting changes makes it again the new way: allowed by the owner's "ok to keep the photo being displayed as is", and guarding it would key the cache by HDR. Written in viewer-pictures.md.
- With two panes or windows on the same HDR photo, the photo made again for one is drawn in the other too: the same file's, by design. Written in viewer-pictures.md.
- In a narrow bar the badge is left out, as a RAW's is.
- Turned off while a whole picture is made for the photo shown (More), the photo is made again at once: rare and harmless.
- The Info panel reads a HEIC's properties twice (about 7 ms, off the main thread): negligible.
- An iPhone DNG from another app counts as ProRAW, as the Viewer already took it: older than the change.
- In automation, the first click on a Settings switch with no Viewer open did nothing (the zoom switch too): not looked into, maybe the automation's.
