# Plan: Auto-Adjust meters exposure, from faces or the whole frame, and can adjust JPEG and HEIC

**Status:** landed on 2026-12-19 (see "What was checked"). Still the owner's: Meter Faces tried on a wider set of people, after which it becomes the default.
The go came on 2026-12-19 from the owner's orchestration session, once the refactoring had landed; the branch was rebased onto `main` at d110bdec (every path a `DiskPath`, [paths.md](../process/paths.md)).
The order, at the owner's go: rebase onto `main` once the refactoring has landed, and learn the standards it sets, so the code follows them;
commit this plan; then Neon's design review and Part 0's measuring side by side; then the speed findings reported to the owner; then building; then Neon's code review; then landing.
Nothing is committed before the go ("wait for my go to commit anything").
The owner will be away from the Mac: "for #4, just report them to me, and keep working and landing the changes."
So Part 0 does not wait for the owner's yes: its findings are written here and reported, and the work goes on to landing on `main` (not pushed).
Part 0 still runs only on a quiet Mac, waiting for one rather than asking.
The go comes from an orchestration session the owner set up: "once you get the go signal from an orchestration task i set up, go through all items and land everything. also if you need help with decisions, ask orchestration task that started you."
So a decision this plan leaves open goes to that session, and so does a change to [decisions.md](../decisions.md), its exact words included: "even for decision changes, ask orchestrator. dont wait for me. report it in your final result".
Every such change is listed, word for word, in the final report to the owner.
Written on 2026-12-18 from a discussion and a prototype; the owner's answers are quoted below.

**Size and risk:** large (several parts across the viewer's rendering, its settings, its menu and bar, and the docs) and critical (it adds settings that must keep loading, and it touches how a picture shown in the Viewer is made, a path whose speed people feel).
So it goes through [reviewed-changes.md](../process/reviewed-changes.md): this plan, a design review by Neon, the owner's checkpoint, a code review by Neon, and a QA agent.

**Part 0 comes first and decides the rest:** the cost is measured on a quiet Mac before anything is built, and the owner says yes to it ("we also need to measure the cost of this before we begin").

## What it adds

Auto-Adjust today applies Core Image's `autoAdjustmentFilters` to a RAW with no saved edits: face balance, vibrance, a tone curve and a shadow lift, chosen by Core Image from the picture.
It never changes the exposure, and it works on RAWs only.

This change:

- **meters the exposure** before Auto-Adjust runs, and sets it where a RAW's exposure is set, in Core Image's RAW filter, before its tone curve, where highlights can still be brought back;
- **meters from faces where it finds them**, and from the whole frame where it finds none, or as chosen;
- **can adjust JPEG and HEIC pictures too**, which ImageIO decodes and Core Image never touches today.

Core Image has no auto exposure of its own: the metering is the app's, on pixels Core Image renders, and faces are found by Vision on the Mac, nothing sent anywhere.

## What is true today

- **Auto-Adjust** ([viewer-pictures.md](../behavior/views/viewer-pictures.md), "Auto-Adjust renders a RAW with no saved edits with Core Image's automatic adjustment"):
  worked out once from the RAW rendered at the screen's size in half floats (`PictureReader.developed`), kept with the file's pictures (`PictureVersions.develop`, a `RawDevelop` holding an `AutoAdjustment`), and applied the same way to the part at 100% and the whole, so zooming shows the same picture.
  Saved edits win over it.
  The adjustment is `AutoAdjustment.analyzing` in `Sources/BrowseyAppKit/Viewer/Pictures/RawDevelop.swift`: `autoAdjustmentFilters(options: [.redEye: false])`, no crop or level.
- **Where it lives:** `RawFilesOptions.autoAdjust` (`Sources/BrowseyFoundation/PictureViewer/RawFiles.swift`), each pane's, kept with the pane, its tab, at quit, by a pane opened from it, and by tab views and folder views that keep the Viewer's options on their RAW Files line;
  the app's is the last chosen in any pane.
  The decision behind it: "A pane owns how it shows things" ([decisions.md](../decisions.md)).
- **What a picture is asked for with:** `RawAdjustments` (saved edits, auto-adjust) is part of `PictureKey`, so a picture made one way is never shown for another (`PictureLoader`).
- **Where it is turned on:** the Picture menu's RAW Files group (three choices, Use Saved Edits, Auto-Adjust, flat under a heading, [viewer.md](../behavior/views/viewer.md), "Over a picture, a Picture menu left of ⋯ holds what acts on the picture");
  a button on the viewer's bar (`wand.and.stars`, `ViewerHeaderView`), on while the switch is;
  the RAW Files pull-down of View Options, Folder View Options and Tab View Options.
  The command is `viewerAutoAdjust` in `ShortcutCommands.all`.
- **The RAW badge** says `RAW · Auto` (`PictureBadge`, `PictureSlot.badge`); a JPEG or HEIC has no badge.
- **App-wide viewer choices** sit in Settings → Previews, section Viewer (`SettingsPages`): Use actual screen pixels for zoom, Show HDR photos in HDR (`AppPreferences.viewerShowsHDR`).
- **Faces are already found** for Zoom to Next Face by `FaceFinder.faces(in:)`, with Vision's face landmarks, off the main thread.
- **The Picture menu is flat on purpose**: no submenus ([viewer.md](../behavior/views/viewer.md)); and the menus fit a laptop's screen with no scrolling ([decisions.md](../decisions.md), "Rules over every key, list and menu").

## What the prototype found

A standalone prototype (not in the repo) rendered the owner's 79 test pictures in `~/zz-test-templates/_Main Tests/_pictures` (58 ARW, 2 NEF, 2 DNG, 16 JPEG, 1 HEIC) as the viewer does, RAW through `CIRAWFilter` at 3456 px, four ways: plain, Auto-Adjust, Auto-Adjust after a whole-frame meter, and Auto-Adjust after a face meter.

- **How it looks:** brightening dim pictures worked well, and best with Auto-Adjust after it.
  The whole-frame meter pulled bright scenes (a sunny park, white clouds, a salt flat) towards grey and washed out close portraits.
  The face meter fixed the portraits and left bright scenes with people in them bright.
  The owner: "the results are great".
- **What Core Image returns:** `CIFaceBalance`, `CIVibrance`, `CIToneCurve` and `CIHighlightShadowAdjust` on nearly every picture (`CIFaceBalance` on 74 of 79, not only where there are faces).
- **macOS renders these RAWs darker than the camera's JPEG:** median log-average brightness 0.115, where middle grey is 0.18; the embedded JPEG reads about 14% brighter.
- **Cost, first run** (Mac in use, not quiet; RAW medians):
  plain 408 ms, Auto-Adjust 437 ms, the whole-frame meter added about 40 ms over plain, both 474 ms.
  The meter's small render shares the RAW filter's decode; a new filter only to meter cost about 380 ms.
  Metering the embedded JPEG instead cost about 23 ms and agreed within 0.25 EV on 50 of 62 RAWs.
  JPEG and HEIC: a 117 ms decode, Auto-Adjust +24 ms, the meter +20 ms.
- **Cost, second run:** not usable (another session's build ran, load average 16 to 21; even plain was 50% slower).
  Its one relative figure: finding faces added about 36 to 39 ms per picture over the whole-frame meter.
- **Faces** were found in 74 of 79; the face meter differed from the whole-frame meter by 0.2 EV or more in 50.
- **Darkening, a third run** (the 17 pictures the whole-frame meter darkened, at most −1.06 EV; the meter darkens and brightens alike, from −1.5 to +2 EV, but macOS renders these RAWs dark, so most were brightened):
  darkening only to bring back clipped highlights, from the RAW's headroom past white, darkened 2 of the 17 (−0.29 and −0.55 EV) and left the rest at 0, as never darkening would; a JPEG or HEIC has no headroom, so it is never darkened that way.
- **The face meter's 1 EV limit:** 6 of the 79 reached it, and raising it to 1.5 or 2 EV changed none of them.
  Two close portraits asked −1.04 and −1.03 EV, so the limit trimmed 0.04 EV, which doesn't show.
  The other four, backlit people outdoors, asked +1.04 to +2.36 EV and were held by the guard on clipping (6% more of the frame, no more of a face, may reach white), not by the limit; with the guard off they got +1.04 to +1.60 EV: brighter faces, the sky and background washed to white.
- **Not covered:** almost every face in the set is one family's.
  The face meter's limits are the guard against pushing darker or lighter skin too far, untested on a wider range of people.

## The owner's answers

- Where the options live: "per pane seems like the right one to start with … folder view options is getting really bloated and we need to avoid it. may be we can treat this as a per pane thing, but not something you can specify in folder view options."
- The menu: "ok let's start with flat."
- Its words: "from faces should be sufficient, wouldnt it? in the settings we can explain the fallback to scene exposure, but we dont need to write it to the menu items, do we?";
  "Meter is a better one. this is meant for photographers.";
  "Use that wording" (Meter Faces, Meter Whole Frame);
  "dont adjust exposure might be better though" (Don't Adjust Exposure).
- Scene against face: the face meter falls back to the whole frame where it finds no face (the owner's request for the comparison).
- Cost: "we also need to measure the cost of this before we begin."
- When: "we can implement this once i give you the go - not yet though."

At the checkpoint on the open questions (2026-12-18), the owner chose:

1. The exposure choice and which pictures: the app's ("App-wide").
2. A JPEG or HEIC gets the badge only when it was adjusted.
3. Which pictures: one pop-up.
4. A JPEG or HEIC shown in HDR: "Never adjust them".
5. Meter Faces at first, after Part 0 tries it on a wider set of people.
   Part 0 couldn't (it needs pictures downloaded on the owner's own yes), so the orchestration session chose: "Land with Whole Frame as the default until the test is done", stored so that a later default reaches whoever never chose.
6. Whether the whole frame darkens bright scenes: "let's decide this by looking at all these options side by side".
7. The meter commands: "they should be assignable. also RAW file choices should be assignable as well, we should change that too".

Decided by the owner's orchestration session on 2026-12-19, with Fable at medium, on Part 0's findings ("Exposure: B, with a safety check"; "HDR: both as you proposed"; "Darken: keep the cap"; "The skin-tone test: (b)"): see "What is metered", "Applying it" and scenarios 17 and 19.

Then, on which of the meter's choices people get: "Some of these options would be best to given to the user - in the settings, not assignable or not in the command palette like the metering mode selection."
Of the candidates offered, "Lets add the options you answered as Yes. Skip strength.": Darken, Compensation, Brighten faces even if the background turns white, and Also adjust color and tone; the range of the whole frame and of faces stay fixed.
On compensation added after the meter, outside its range and guards: "got it. makes sense."

## Scenarios

1. With Auto-Adjust off, every picture looks and loads as today.
2. Auto-Adjust turned on over a dim indoor RAW of a person: the embedded JPEG, then the RAW brighter, the face lit as it should be, the badge `RAW · Auto`, its tooltip naming the exposure and that it came from the face ("+0.6 EV, metered from 1 face").
3. The same over a sunny landscape with no one in it: metered from the whole frame, the tooltip says so.
4. Meter Whole Frame chosen from the Picture menu: the picture shown is rendered again at once, metered from the whole frame, the face ignored.
5. Don't Adjust Exposure: Auto-Adjust as today, no exposure change.
6. A RAW zoomed to 100% and the whole made for it: the same exposure as the picture at the screen's size, so zooming in shows the picture zoomed, never another one.
7. A RAW with saved edits and Use Saved Edits on: the edits, never the meter.
8. The wand's click turns Auto-Adjust on and off for the pane; its chevron opens the three exposure choices and Auto-Adjust Settings…, ticked as the Picture menu ticks them.
9. Settings → Previews → Auto-Adjust: Exposure (Faces, Whole frame, Off), with the fallback explained under it; Adjust (RAW pictures, or RAW, JPEG and HEIC pictures).
10. With RAW, JPEG and HEIC pictures chosen: a JPEG shown is adjusted, at the screen's size, at 100% and its whole alike, and its badge says `Auto`; a JPEG Auto-Adjust left as it was has no badge.
11. A second pane, a tab view and a folder view: each keeps its own Auto-Adjust on or off as today; the exposure choice and which pictures are the app's, the same in every pane.
12. Quit and open again: every choice as it was.
13. An older 3.x build opening the settings a newer one wrote: it loads, and writes back what it doesn't know as it read it.
14. Copying the picture shown (viewer-pictures.md's copy) copies it as adjusted, as today for Auto-Adjust.
15. The histogram and exposure warnings read the picture as drawn, so they show the adjusted one.
16. Stepping through a folder of RAWs with Auto-Adjust on: no picture shows three times (embedded JPEG, adjusted RAW, never the plain RAW between), and the next pictures are made ahead as today.
17. With RAW, JPEG and HEIC pictures chosen, a HEIC with a gain map, Show HDR photos in HDR on: not adjusted, on any display, its badge `HDR` alone; with Show HDR photos in HDR off, the same HEIC in standard range is adjusted.
18. Settings → Shortcuts lists Meter Faces, Meter Whole Frame, Don't Adjust Exposure and the three RAW Files choices; a key given to one works from the viewer, and is kept at quit.
19. Darken set to Never, over a sunny landscape with no one in it: Auto-Adjust with no exposure change; Only to save highlights, over a bright RAW with a blown sky: darker, the sky's detail back (a blown sky over a dark foreground isn't rescued: Compensation darkens it); over a JPEG: never darker.
20. Compensation at −1: every adjusted picture a stop darker than at 0, even one the meter left alone, the tooltip saying so; with Exposure Off, the slider dimmed and no change.
21. Brighten faces even if the background turns white, over a backlit portrait: the faces brighter, the sky whiter.
22. Also adjust color and tone off: the exposure changes, the colors are the RAW's own; with Exposure Off, the checkbox dimmed and ticked.

## What must stay as it is

- Auto-Adjust is off at first; nothing changes until someone turns it on.
- Saved edits win over Auto-Adjust.
- With either switch on, a RAW changes twice, never three times.
- Folder View Options and Tab View Options get no new line; the RAW Files pull-down keeps Auto-Adjust's on and off as today.
- The Picture menu has no submenu, and still fits a laptop's screen.
- Nothing leaves the Mac: Vision runs on it.
- The thumbnails, Previews views and the filmstrip are untouched (a separate question, [raw-thumbnails-with-edits.md](../plans/raw-thumbnails-with-edits.md)).

## Design

### Where each choice lives

| Choice | Where | Kept by |
|---|---|---|
| Auto-Adjust on or off | each pane, as today (`RawFilesOptions.autoAdjust`) | the pane, its tab, at quit; tab views and folder views on the RAW Files line, as today |
| Exposure: Meter Faces, Meter Whole Frame, Don't Adjust Exposure | the app's (`AppPreferences`) | Settings |
| Which pictures: RAW, JPEG and HEIC | the app's (`AppPreferences`) | Settings |

The on and off stays where the owner placed it.
The two new choices are how Auto-Adjust works rather than whether a pane uses it, as Show HDR photos in HDR is the app's and not each pane's;
kept each pane's, every pane, tab and saved view would carry them, with no gain unless someone wants faces in one pane and the whole frame in another.
The owner chose this at the checkpoint.

### The Picture menu: a flat Auto-Adjust group

Auto-Adjust leaves the RAW Files group, as it adjusts more than RAWs, and gets a group of its own under a heading, just above RAW Files, as RAW Files is built:

```
Auto-Adjust                (heading)
✓ Auto-Adjust
✓ Meter Faces
  Meter Whole Frame
  Don't Adjust Exposure

RAW Files                  (heading)
✓ Embedded JPEG, Then RAW
  Embedded JPEG Only
  RAW Only
  Use Saved Edits
```

- Four rows and one heading where there was one row: to be checked that the menu still fits a 13-inch laptop's screen at its default size.
- The three meter items are dimmed, still ticked, while Auto-Adjust is off, as Use Saved Edits and Auto-Adjust are under Embedded JPEG Only.
- Each meter item has a tooltip; Meter Faces's says "With no face found, the whole frame is metered."
- Three new commands, rows of `ShortcutCommands.all`, following [commands.md](../process/commands.md): `viewerMeterFaces`, `viewerMeterWholeFrame`, `viewerNoExposure`, labels "Meter Faces", "Meter Whole Frame", "Don't Adjust Exposure", group `.viewer`, no keys by default, and not `keyless`: a key can be given to each in Settings → Shortcuts (the owner's choice);
  each with its Help line under Photos, and the palette and its tests.
- **The three RAW Files choices stop being `keyless`** (Embedded JPEG, Then RAW; Embedded JPEG Only; RAW Only), by the owner's word, so they too are listed in Settings → Shortcuts with no key by default.
  Their rows in `ShortcutCommandTable.swift` lose `keyless: true` and the comment that says why;
  [windows-and-panes.md](../behavior/windows-and-panes.md)'s list of keyless commands drops them.
  A key someone saved for them under an older build was dropped then, so nothing comes back.

### The wand on the viewer's bar

**Set aside** (see "Decided while the owner was away"), **then built on 2026-12-19 as a change of its own**, at the owner's word through the orchestration session: the wand and the menus' chevron as one button, a click on the chevron opening the Picture menu's Auto-Adjust and Auto-Adjust Settings… (Settings opens on Previews, scrolled to the Auto-Adjust section, at the owner's word), and its fill, on, covering both. First built as an arrow beside the wand; the owner asked for the fill to cover both, as is standard (Preview's Highlight button).
What follows was the design.

- A click turns Auto-Adjust on and off for the pane, as today.
- A chevron beside it, as one control, opens a menu: Auto-Adjust, the three meter items, Auto-Adjust Settings… (which opens Settings → Previews at the section).
- A right-click on the bar still lists the bar's buttons, as on every Mac toolbar: the choices are in the chevron, not the right-click.
- How the chevron is built (a segmented control with a menu on one segment, or a button and a pull-down side by side) is chosen by what AppKit gives on macOS 26 and how it looks beside the bar's other buttons ("The two menu buttons show their symbol and a small chevron as one face" in viewer.md is the nearest the bar has); `windowShot` for both looks.

### Settings → Previews: an Auto-Adjust section

Under the Viewer section:

- **Exposure:** a pop-up, Faces, Whole frame (at first, until Meter Faces is tried on a wider set of people), Off;
  under it: "Faces are metered first. With no face found, the whole frame is."
- **Adjust:** a pop-up, RAW pictures (at first), RAW, JPEG and HEIC pictures;
  under it: "A JPEG or HEIC has less room to work with than a RAW: the camera already processed it. One shown in HDR is left as it is."
  One pop-up, not two switches, so Auto-Adjust can't be on and adjust nothing; JPEG alone is left out until someone asks for it.

- **Darken:** a pop-up, Never, Only to save highlights (at first), Like it brightens;
  under it: "Bright scenes stay bright. Faces that are too bright are still brought down."
  It is the whole frame's darkening, used alone or under the faces; a face's own pull down is kept in every case, as the washed-out portraits needed it.
  Only to save highlights never darkens a JPEG or HEIC (see Metering).
- **Compensation:** a pop-up (Settings has no slider), −1 EV, −2/3, −1/3, 0 (at first), +1/3, +2/3, +1 EV; under it: "Added to the exposure Auto-Adjust picks."
- **Brighten faces even if the background turns white:** a switch, as Settings has, off at first.
  On, the faces' raise is no longer held to 6% more of the frame reaching white; still, no more of a face may.
- **Also adjust color and tone:** a switch, on at first: Core Image's face balance, vibrance, tone curve and shadow lift, as Auto-Adjust is today.
  Off, Auto-Adjust sets only the exposure.

With Exposure set to Off, Darken, Compensation and the faces checkbox are dimmed, and Also adjust color and tone is dimmed and ticked, since Auto-Adjust is then color and tone alone; so Auto-Adjust is never on and adjusting nothing.
None of the four is a command: not in the menus, the wand's chevron, Settings → Shortcuts or the command palette (the owner's word).

```
Auto-Adjust
  Exposure:      [ Faces                     ▾ ]
                 Faces are metered first. With no face found, the whole frame is.
  Darken:        [ Only to save highlights   ▾ ]
                 Bright scenes stay bright. Faces that are too bright are still brought down.
  Compensation:  [−1 ─────●───── +1]  0 EV
                 Added to the exposure Auto-Adjust picks.
                 [ ] Brighten faces even if the background turns white
                 [✓] Also adjust color and tone
  Adjust:        [ RAW pictures              ▾ ]
                 A JPEG or HEIC has less room to work with than a RAW: the camera already processed it. One shown in HDR is left as it is.
```

One new `AppPreferences` value, `viewerAutoAdjust`, an object read back part by part (as `RawFilesOptions` is), its exposure written only once chosen, with `PreferenceKey` cases, `PreferencesSanitizer` lines and their defaults, read back as [decisions.md](../decisions.md) promises (a file written by a 3.x release is read by every later 3.x release; an older build writes back what it doesn't know).

### Metering

In `BrowseyFoundation`, as plain functions over an array of linear luminances, so they are tested without pictures:

- **The whole frame:** the trimmed log-average luminance (the darkest and brightest 2% left out), aimed at 0.16, 70% of the way;
  under 0.2 EV, no change; −1.5 to +2 EV at most;
  a raise stops before more than 2% more of the frame reaches white.
- **Darkening the whole frame,** by the Darken setting:
  Never, no darkening;
  Like it brightens, as the line above;
  Only to save highlights, darkening only so far as brings the brightest 1% of the frame back to white, read from a small render that keeps the RAW's headroom past white (`extendedDynamicRangeAmount` 1), and never further than Like it brightens would.
  Nothing past white, no darkening; a JPEG or HEIC has nothing past white, so it is never darkened this way.
  On the 17 pictures the whole frame darkened, it darkened 2 (−0.29 and −0.55 EV) and left 15 alone.
- **Faces:** the inside of each face's box (its middle 60% across, 70% down, so hair and background are left out), log-averaged, aimed at 0.20, 70% of the way;
  it pulls the whole frame's exposure towards that by up to 75% of the gap, less where the faces cover under 2% of the frame, and never by more than 1 EV either way;
  a raise for the faces may let 6% more of the frame (any amount, with Brighten faces even if the background turns white), but no more of a face, reach white, and never goes below what the whole frame asked for.
  With no face, or faces too small to meter, it is the whole frame's.
- **Compensation** is added last, outside the range, the dead zone and the guards, so it is always applied as set: +0.5 is half a stop over what Auto-Adjust would have picked, on every picture, and may take the total past +2 or push highlights to white, as a camera's does.
  With Exposure Off, there is none.
- The 1 EV limit on faces and the whole frame's range stay fixed, not settings: on the 79 pictures neither was ever what held a picture back.
- The numbers are the prototype's, set by eye on the owner's pictures; Part 0 and the checkpoint may move them.
  The prototype's code is described here, not kept: it was a throwaway in a scratch folder.

**What is metered** (Part 0 found every rendering of a RAW pays its decode, so the plan's first answer, a small rendering then the screen's, cost +80%): the RAW's embedded JPEG, where it is at least 614 px long and framed as the RAW within 1%, its luminance taken down 0.187 EV, the median by which the camera's JPEG reads brighter than macOS renders the RAW;
the exposure is then set in the RAW filter before its one rendering.
The RAW rendered is metered again (13 ms), its exposure taken back out; where it asks for more than 0.5 EV beyond the JPEG's reading (Canon's Highlight Tone Priority, Fuji's DR200 and DR400 and Nikon's Active D-Lighting underexpose the RAW by 1 to 2 stops while the JPEG looks right; a Lightroom preview in a DNG may carry edits), it is rendered again with its own (the orchestration session's safety check).
With no such JPEG, the RAW is rendered, metered and rendered again where the exposure changes.
How far past white the brightest 1% goes is read from a small rendering of the RAW with `extendedDynamicRangeAmount` 1, only where Darken would darken to save highlights.
For a JPEG or HEIC, the picture already decoded, made small.
**Where faces are found:** Vision's `VNDetectFaceRectanglesRequest` (boxes only, lighter than `FaceFinder`'s landmarks) on the RAW's embedded JPEG at 1024 px where it has one that large, else the RAW rendered at that size; on a JPEG or HEIC, the picture decoded.
Faces in groups are too small to find at 384 px.
Only with Meter Faces chosen.

### Applying it

- **A RAW:** the exposure joins `AutoAdjustment` (its EV, and what it was metered from, for the badge).
  `RawDevelop.prepare` adds it to `CIRAWFilter.exposure`, as it adds saved edits' exposure, so the picture at the screen's size, its part at 100% and its whole are all rendered with it.
  `PictureReader.developed` meters before it renders the half-float picture Auto-Adjust is worked out from, so `autoAdjustmentFilters` sees the exposed picture;
  with Also adjust color and tone off, `autoAdjustmentFilters` isn't asked, and only the exposure is kept.
- **A JPEG or HEIC** (with that switch on): the screen's picture, the part and the whole go through Core Image when adjusted: `CIExposureAdjust`, then the Auto-Adjust filters worked out at the screen's size, kept with the file's pictures as a RAW's are.
  Today these are ImageIO's alone; the part at 100% and the whole of a JPEG need the same develop passed to them as a RAW's.
  A picture shown in HDR (a gain map, with Show HDR photos in HDR on) is never adjusted, by the owner's choice: it is shown as the camera made it, with no badge.
- **What a picture is asked for with:** `RawAdjustments` stays as it was (Use Saved Edits, Auto-Adjust: the pane's), and `PictureLoader.autoAdjust` holds the app's choices, as `showsHDR` holds the HDR setting, each step of the work taking them as it begins.
  Changed, every picture kept or being made with Auto-Adjust goes, and work running is dropped as it ends, as for a file changed on disk; a Viewer on screen asks for its file again, its picture standing in, and one not on screen once it shows (Neon's finding 4).
  So the key isn't 2,016 ways (Neon's finding 3); a choice switched back is made again rather than taken from what was kept.
- **A ProRAW shown in HDR** keeps today's Auto-Adjust, color and tone, its exposure not metered (the orchestration session's answer).

### The badge

- A RAW: `RAW · Auto`, as today; its tooltip says the exposure and its source: "Auto-adjusted, exposure +0.6 EV metered from 2 faces", "… metered from the whole frame", "… exposure not adjusted", with the compensation where it isn't 0 ("+0.6 EV metered from 2 faces, +0.3 compensation") and "exposure only" where color and tone are off.
- A JPEG or HEIC: `Auto` only when Auto-Adjust changed it, with the same tooltip as a RAW's; none otherwise, so a JPEG looks as before unless it was changed.
  `PictureSlot.badge` returns one for a non-RAW only then.

## Open questions for the checkpoint

All settled: the owner's answers on 2026-12-18, then the orchestration session's on Part 0's findings (quoted under "The owner's answers").
Still the owner's: the test of Meter Faces on a wider set of people, on openly licensed samples the owner approves; Faces becomes the default after it, a one-line change (`AutoAdjustSettings.defaultExposure`).

## Decided while the owner was away

Each as it would have been put, the answer taken and why, and what to revert for another.

- **Where the app's choices live in the picture's key.** Held by the loader, not in `RawAdjustments`: the key's 4 ways stay 4, not 2,016 (Neon's finding 3), at the cost of a choice switched back being made again. The smaller change.
- **The wand's chevron**: set aside. The Picture menu and Settings hold every choice; the chevron needed its own width, bezel and right-click in the bar's layout (Neon's notes), past twice the part's size. Revert: none; building it is a change of its own. Built afterwards, on 2026-12-19, as that change ("The wand on the viewer's bar").
- **Compensation as a pop-up, switches for the two on-and-off choices**: Settings has no slider or checkbox in its cards; a pop-up of seven values, and the switches every other on-and-off there is.
- **Settings' rows aren't dimmed, only their controls**, as Settings' rows have no dimmed look (Neon's note).
- **The RAW Files pull-down's title under Embedded JPEG Only** still names no switch, though Auto-Adjust adjusts JPEGs there when it covers them: the pull-down is the pane's and doesn't know the app's choices. Left as it was.

## Parts

Each part builds, passes its tests and is committed, as [changes.md](../process/changes.md) ("Building") says; the change lands as one commit.

0. **Measure, and report to the owner.**
   On a quiet Mac, waited for rather than asked of the owner, who is away, a slim before and after on the owner's 79 test pictures (the measure [code.md](../process/code.md), "Speed", gives for a path whose speed is felt):
   the RAW at the screen's size plain, with Auto-Adjust as today, and with each meter;
   the meter's small render alone, finding faces alone, a JPEG and a HEIC with each;
   the memory peak of a RAW so rendered (the largest, a DNG).
   The small render with the RAW's headroom kept, alone and against the meter's plain one.
   Meter Faces tried on a wider set of people, and Only to save highlights on the 79 (above), at the same time.
   Written up here with a recommendation and reported to the owner; the work goes on without waiting (the owner's word).
1. **Metering in BrowseyFoundation**, with tests: the whole frame and the faces, on arrays made in the test (a dark frame, a bright one, a backlit face, no face, tiny faces, a face already clipped);
   each Darken choice (a bright frame with nothing past white, one with highlights past white); Compensation past the range and through the dead zone; the faces' guard on and off.
2. **A RAW metered:** `AutoAdjustment` with its exposure, `RawDevelop.prepare`, `PictureReader.developed`, the key; faces found with Vision; the badge's tooltip.
   Checked against scenarios 2 to 7, 14 to 16.
3. **The choices:** `AppPreferences` and its sanitizer (Compensation kept to −1…+1 in thirds); Settings → Previews, its six controls and which are dimmed; the three commands with their Help lines and palette; the RAW Files choices given keys; the Picture menu's group; the wand's chevron.
   Checked against scenarios 4, 5, 8, 9, 11 to 13 and 18 to 22; `windowShot` of the menu, the bar and Settings, light and dark.
4. **JPEG and HEIC:** the screen's picture, the part and the whole through Core Image when adjusted, a picture shown in HDR left as it is; the badge.
   Checked against scenarios 10, 14 to 17 with JPEGs and HEICs.
5. **The docs**, in the commits that change what they describe: viewer-pictures.md (Auto-Adjust, the switches, the badge, and the Settings section, which it describes beside Show HDR photos in HDR), viewer.md (the Picture menu, the bar), windows-and-panes.md (the keyless list), features.md, the guide's Photos page (`site/pages/photos.html`, then `bun site/build.ts`), and this plan's record of what was checked.

## Checking

- Tests: the metering (Part 1); `RawAdjustments` in `PictureKey`; the preferences read back with the new values, missing, and unknown; `ShortcutsTests`, `CommandPaletteTests`, `CommandPaletteMenuTests`, `HelpContentTests` for the three commands and the RAW Files choices now listed.
- `scripts/ci.sh --affected` while working, the full `scripts/ci.sh` before landing.
- The `*GUITests` suites that would run: the viewer's and Settings', for the owner to say when.
- The QA agent gets the scenarios, the cases to try ([changes.md](../process/changes.md), "Building") and the bar, not the code.
- Hand checks: the menu on a 13-inch screen; the bar's chevron; a JPEG adjusted at 100%; light and dark.
- Speed: Part 0's runs again on the built app, the same pictures, the same quiet Mac.

## Reviews

### Design review: Neon (gemini-4-neon-high, the newest agy listed), 2026-12-19, read only

| # | Finding | Level | Checked | What was done |
|---|---|---|---|---|
| 1 | A JPEG or HEIC isn't rendered again when a choice changes: `PictureVersions.shared` keeps a non-RAW's picture, and `PictureSlot.renderedAgain` stands in only for a RAW | blocker | read in the code: real | the design: an adjustable JPEG or HEIC goes the RAW's way through both, and `isRendering` |
| 2 | 100% and Copy of a selected area skip the develop for a JPEG or HEIC (`PictureReader.part`'s `jpegPart`, `PictureAreaCopy.image`, `developShown`, `RawDevelop.workedOut`) | blocker | read in the code: real | the design: the develop applied to the decoded picture before the crop, and in each of the four |
| 3 | The six choices in `RawAdjustments` make `every` 2,016 keys, walked on every miss, forget and move | should fix | read: real | the design: one normalized options value, `nil` with Auto-Adjust off; `every` gives way to the keys held for the path |
| 4 | An app-wide choice changed re-renders the Viewers of hidden tabs, which take `shown` | should fix | read: real | the design: only a Viewer on screen renders again; the others when shown |
| 5 | A ProRAW in HDR would be metered against standard range; a gain-map picture on an SDR display; `workedOut`'s `hdr: false` | should fix, choices | read: real | put to the orchestrator |
| 6 | Embedded JPEG Only dims Auto-Adjust while it still adjusts JPEGs | should fix | read: real | the design: dimmed only while it covers RAWs alone |
| 7 | Face boxes from an embedded JPEG cropped otherwise than the RAW | should fix | read: real (`PictureReader.scored` has the same check) | the design: faces from the embedded JPEG only where its shape matches, else from the render |
| 8 | Scenario 19 can't happen under the cap on darkening | should fix, a choice | read: real | put to the orchestrator |
| — | Exposure applied once only (in the RAW filter or after, never both); `extendedDynamicRangeAmount` put back; no half-float render without color and tone | should fix | read | the design |
| — | Space's open asks for the picture without the app's choices | should fix | read | the design: the key built in one place |
| — | The Picture menu's height on a 13-inch screen | should fix | to measure | before Part 3 |
| — | The RAW Files choices with keys need `menuTools` and Settings' hints | should fix | read: real | Part 3 |
| — | Color and tone held ticked with Exposure Off in the model, not only in Settings | should fix | read | the design |
| — | Several pictures shown together would meter every JPEG; the whole of a large adjusted JPEG off the RAW lane | can wait | read | Part 4 measures the whole's peak |
| — | Settings has switches, no slider, no dimmed rows, no opening at a section | can wait | read: real | Part 3 builds what it needs |
| — | The wand's chevron needs its own width, bezel and right-click | can wait | read | Part 3 |
| — | Compensation as whole thirds | can wait | read | the design |
| — | Scenario 17's badge (`HDR` stays); a RAW with nothing changed | nit | read | the scenarios |

### Code review: Neon (gemini-4-neon-high, the newest agy listed), 2026-12-19, read only

| # | Finding | Level | Checked | What was done | Real? |
|---|---|---|---|---|---|
| 1 | `meterFrame`'s rows are bottom-up, so faces are metered on their mirror | blocker | reproduced: wrong (`theMeterReadsAPictureFromItsTop`: the first row is the top, as the prototype found) | a test kept | wrong |
| 2 | `normalized` never used: Exposure Off with color and tone off adjusts nothing while Settings shows it on | should fix | read: real | `AutoAdjustSettings.options` is normalized; test | real |
| 3 | The safety check divides highlights the rendering clipped, so it may render again too bright with Compensation | should fix | read: real; measured on the 62 RAWs: the readings compared included the raise cap | the check compares the middle tones only (re-renders 1 of 62 at 0 EV, 0 at +1 EV, as the one that needed it); a test | real, narrower |
| 4 | A hidden tab's Viewer asks for its files ahead at once | should fix | read: real | asked at its next step | real |
| 5 | `prefersEmbedded` kept a JPEG or HEIC from standing in under Embedded JPEG Only and several shown | should fix | read: real | it counts for a RAW only | real |
| 6 | Show HDR turned on left a gain-map picture adjusted in what was kept | should fix | read: real | what Auto-Adjust made goes; test | real, rare |
| — | Copy of an area's key left out the app's choices | should fix | read: real | in the key | real, rare |
| — | `workedOut` took a ProRAW as not in HDR | should fix | read: real | `hdr` passed | real, rare |
| — | A corrupt file's huge Compensation would stop the app | should fix | read: real | `Int(exactly:)`; test | real |
| — | `developShown` nil for a JPEG left plain, so a copy re-metered | can wait | read: real | `.plain` | real |
| — | `adjusted` rendered half floats with nothing to apply | can wait | read: real | skipped | real |
| — | The meter items had no tooltip | can wait | read: real | Meter Faces's added | real |
| — | Help's Auto-Adjust line and the guide named it under RAW Files | can wait | read: real | reworded | real |

### QA: an agent (Claude Opus 5.5, default effort), 2026-12-19, the debug build of 06024799, every run in the background

| # | Finding | Checked | What was done | Real? |
|---|---|---|---|---|
| 1 | Exposure Off with color and tone off: Auto-Adjust on, nothing adjusted, Settings showing color and tone on | reproduced by QA, 3 times | the code review's finding 2, fixed after the build QA ran (`AutoAdjustSettings.options` normalized); test | real |
| 2 | Settings → Shortcuts cut "RAW Files: Embedded JPEG, Then RAW" and "… Only" to one "RAW Files: Embedded JP" | reproduced by QA | a row's label wraps where it is longer than its column; test | real |
| 3 | The bar's buttons give way as a badge appears (RAW · Auto, a JPEG's Auto) or the spinner turns | reproduced by QA | left: the bar drops what doesn't fit as a badge takes room, as for every RAW's badge before; a JPEG's Auto is one more badge of the kind | older, extended |
| 4 | Brighten faces drawn off after Exposure changed, then saved off | not reproduced (`autoAdjustsSwitchKeepsItsValueAfterTheExposureChanges`): QA's own guess, the automation clicking a switch replaced | a test kept | couldn't be made concrete |
| 5 | Meter Faces a little darker than Whole Frame on a portrait | read: as designed, a face brighter than its target is brought down | none | not a fault |
| 6 | The Adjust pop-up is wider than the others, its note wrapping | seen in QA's pictures | left: Settings sizes each pop-up to its items | harmless |

Not checked by QA: the badge's tooltip (no step reads one), the wand's click (no identifier), the Picture menu's height (a step can't open it), screen pictures and the active look (its run taking the front was refused), scenario 13 (no older build with automation), the pixels of a copied area.

## What was checked

### Part 0, 2026-12-19, a quiet Mac (load under 3, behind the test lock), the 79 pictures at 3456 px

- **A RAW, medians:** plain 450 ms; Auto-Adjust today 478 ms, as it adjusts the one render.
  Every render of a RAW pays its decode, about 360 ms, at 384 px as at 3456 px, in draft mode or not;
  a second render after the exposure is set pays it again, +331 ms.
  So the meter then a render in the RAW filter (as designed) is 478 → about 870 ms, +80%, on each RAW whose exposure changes (about 60%).
  Metering a picture already rendered: 12 ms. Faces on the embedded JPEG: 29 ms.
- **The embedded JPEG metered instead:** uncorrected, it reads 0.187 EV brighter than the RAW rendered (median; 10th to 90th percentile −0.05 to +0.55), its exposure within 0.25 EV of the RAW's on 44 of 62, the RAW's 0.11 EV higher at the median, so it would under-brighten.
  Corrected by 0.187 EV: within 0.25 EV on 55 of 62, within 0.5 on all 62, 0.47 at most, no bias.
  (The 54 of 62 given to the orchestration session came from the prototype's first run, which corrected it already.)
- **The safety check:** the RAW rendered with the JPEG's exposure, metered (13 ms) with the exposure taken back out, reads within 0.23 EV of the RAW's own reading on all 62 (median 0.03); it would render again 1 of the 62, the one whose reading differs by more than 0.5.
- **Exposure after the render** (`CIExposureAdjust` on the half floats, +30 ms), against in the RAW filter, on 32 RAWs: alike for small raises;
  darkening can't bring back a clipped highlight (a blown cloud goes flat grey), a raise clips more (white 1% → 6% on some), and lifts past +1 EV differ to the eye.
- **JPEG and HEIC, medians:** plain 112 ms, Auto-Adjust 136, +22 with the whole frame, +26 with faces.
- **Memory peak** (one picture, the process's): the largest ARW 1.18 GB with Auto-Adjust, 1.28 with the face meter; the DNG 2.38 and 2.41.
- **Not done:** Meter Faces on a wider set of people, which needs pictures downloaded on the owner's yes (put to the orchestrator).

### After, 2026-12-19, as built, the same 61 RAWs, `PictureReader.developed` at 3456 px, the code built with `-O`

| | median | 90th percentile |
|---|---|---|
| RAW, nothing applied | 440 ms | 494 ms |
| Auto-Adjust, exposure not adjusted (today's) | 404 ms | 455 ms |
| Auto-Adjust, Meter Whole Frame | 464 ms (+60, +15%) | 827 ms |
| Auto-Adjust, Meter Faces | 469 ms (+65, +16%) | 828 ms |

- The median pays the embedded JPEG's meter and the check of the RAW rendered: no second decode.
- The tenth of RAWs past the 90th percentile pay a second rendering: the small one with the RAW's headroom, made only where the whole frame would darken to save highlights (17 of the 79 in the prototype), or, for 1 of 62, the rendering again after the check.
- In a debug build (`swift test`), the meter's own Swift loops make each RAW about 750 ms: the app is built with `-O`.
- **The Picture menu**: 783 points tall with the Auto-Adjust group, about 660 before; the smallest laptop screen leaves 863 below the menu bar, and macOS moves a menu up to fit it whole (`theSwitchesSitInRawFilesAndDimUnderEmbeddedJPEGOnly`).
- **Tests**: the full `scripts/ci.sh` passed before the reviews (8,860 tests, 67 skipped: those that run only when asked or need the fixtures) and again before landing; GUI suites not run (none was asked for).

### TIFF, 2026-12-19, added at the owner's word ("TIFF should be included"), with Settings opening at the section

Four of the owner's pictures (three JPEGs, one HEIC), each also as an 8-bit TIFF, an 8-bit TIFF with LZW and a 16-bit TIFF, at 3456 px, the code built with `-O`, medians of five.
The Mac was busy (load 20 falling to 8, another session building), so the times are high; what Auto-Adjust adds is the measure.

| | decoded (plain) | Meter Whole Frame | Meter Faces | 100% part, plain → adjusted |
|---|---|---|---|---|
| JPEG | 109 to 150 ms | +34 to +45 | +42 to +54 | 34–85 → 39–51 ms |
| HEIC | 46 ms | +37 | +46 | 33 → 33 ms |
| TIFF, 8-bit | 56 to 105 ms | +33 to +44 | +40 to +51 | 19–44 → 20–43 ms |
| TIFF, 8-bit LZW | 56 to 240 ms | +31 to +45 | +39 to +53 | 43–158 → 46–163 ms |
| TIFF, 16-bit | 112 to 185 ms | +37 to +51 | +45 to +62 | 39–296 → 40–296 ms |

- Auto-Adjust adds the same to a TIFF as to a JPEG: it works on the picture already decoded at the screen's size.
- A TIFF's own decode is the larger cost, by its compression and depth, with or without Auto-Adjust: ImageIO decodes a TIFF whole, where it decodes a JPEG or HEIC smaller.
- Its part at 100% costs no more adjusted: a TIFF's part is read whole already, where a JPEG's is cut from the file.

