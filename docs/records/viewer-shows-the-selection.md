# The Viewer shows the selection: no Survey, one Sync toggle

Built 2026-12-05; condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan is in git history at commit 38f234de, as `docs/plans/viewer-shows-the-selection.md`.
How it works today is in [behavior/views/viewer.md](../behavior/views/viewer.md) and [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md) ("Sync Pictures (L)").

The Viewer view shows what is selected, all of it: one item large, several side by side, up to twelve places, with no mode to enter and none to leave.
Survey went, and so did Link Pictures Again and the ⌥-drag that moved one picture alone.
In their place is **Sync Pictures**, one toggle per pane, shared with Compare.
It followed [photo-culling.md](photo-culling.md), which built Survey (item 8).

## Why

Survey was a mode with pictures of its own inside a selection that could hold anything, and every rule kept the two in step at a cost: a run selected the files between pictures, other kinds stayed selected and ringed, the keys stopped at six with a beep while a ⇧-click went in with ten, Return left a Survey waiting behind one picture, and L linked pictures again in a state the screen showed only as "Unlinked".
Capture One shows the selection as it is, with no mode (the owner, 2026-12-05: "I love the simplicity of this - no special mode, nothing"), and this took that, with one toggle where Capture One has a modifier alone.

## Decided (the owner, 2026-12-05)

- **The Viewer shows the selection**: one alone, two to twelve together, thirteen or more as pages of eleven and a twelfth place, "and N more…". Twelve selected show all twelve: "1 more" in place of a picture would be silly.
- **Commands act on every selected item, in the Viewer as in a list**: no command acts on one picture of several.
- **The lead is the keyboard's place**: a thin ring, moved by ← and → and by a click on a place; it no longer chooses what commands act on.
- **The strip chooses what is selected, the places choose the lead.** A plain click in the strip selects that item alone, as a plain click on one of several selected does in every list. Capture One's way, a strip click moving the lead, was left: the strip would differ from every list in the app.
- **A picture's ✕ takes it out of the selection, and ⌫ the lead**, nothing done to its file.
- **Sync Pictures (L), per pane, on at first**: it covers the zoom, the place zoomed to, faces and the turn, never commands on files. The keys follow it; ⌥ with the mouse does the other way for that gesture. Turning it on moves nothing. Compare shares it. Its button shows on the Viewer's bar only while two pictures or more are shown.
- **With Sync on**, a click zooms every picture to the same percentage at the same share of each picture, lining them up; a drag moves every picture by the same amount, each keeping its place against the others. The same share of each picture at one zoom was left: it shows each picture's pixels at another size.
- **Every selected item has a place.** Anything Quick Look can draw takes a place by its shape, as a picture does; what has only an icon is drawn at 128 points at most, always. Places for pictures alone, with "and N more…" counting the rest, were left.
- **Nothing selected shows an empty Viewer**, "No Selection": ⌘6 selects nothing, a folder opened in the Viewer starts with nothing selected, Space with nothing selected opens it, Follow shows it, and → and ← select the first and last file. This replaced "As Viewer with nothing selected selects the first file".
- **The status bar is every view's**: its right side the selection's summary; its left side only what the item on screen is.
- **A new order keeps the selection in the Viewer view** (decided while building), else a sort would leave "No Selection" on screen.
- **Memory**: pictures shown together are decoded at their place's size, a zoomed one only the part shown; RAWs show their embedded JPEG among several; nothing is read ahead while several show.

## The layout

**Balanced rows**: each picture as wide as its shape at its row's height, each row its own height, the heights set so the smallest picture is as large as it can be and what height is left going to the rows not yet the room's width.
The way whose smallest picture is largest is taken, then the one covering most of the room, then the fewest rows, then the rows most even in count.
The pictures stay in the list's order.

It replaced Survey's layout of equal rows and equal places, which took ties to the first split (four pictures as [1, 3], leaving the most room empty) and gave a portrait and a landscape sharing a row the same width.
Measured on a room of 995 × 670 points (the smallest picture and the cover, as shares of the room):

| Pictures | Equal places | Balanced rows |
|---|---|---|
| Four: portrait, landscape, two portraits | [1, 3]: smallest 9.5%, cover 39% | [2, 2]: smallest 9.5%, cover 50% |
| Five, mixed | [2, 3]: 9.5%, 61% | [2, 3]: 9.5%, 72% |
| Three: landscape, portrait, landscape | [3]: 10.6%, 45% | [1, 2]: 13.7%, 58% |
| Twelve, mixed | [4, 4, 4]: 3.8%, 63% | [4, 4, 4]: 3.5%, 84% |
| A burst of six, one shape | [3, 3]: 10.6%, 64% | the same |

A grid as a setting was weighed and left (the owner, 2026-12-05): its one gain, places that move less as pictures come and go, is small beside pictures sliding to their new places.
"And N more…" takes the average shape of the pictures shown.

## Weighed and not taken

- **Space on several from a list showing one large**, stepping with ← and →: it shows them side by side, as the Viewer does.
- **The Info panel showing the selection's**, as Finder's Get Info on several: it shows the lead's.
- **A level between several shown and the view before**: Esc goes straight back, the selection kept.
- **Compare as a pinned picture** (C pinning the lead while the selection moves on): Compare stays as it was, on the shared toggle.
- **A second icon size** for a selection of folders alone: 128 points always.
