# The Viewer: pictures

How the Viewer shows a picture: zoom and its keys, Sync Pictures, the pointer tools, faces, focus and Scores, Live Text, the histogram and the navigator, RAWs, how pictures are made, Compare, Rotate, HDR, full screen and the background.
The Viewer as a view, its bar, its menus and the filmstrip are in [viewer.md](viewer.md).
How the culling these tools serve was planned is in [records/photo-culling.md](../../records/photo-culling.md).
How pictures are decoded, sized, kept, scored and copied, and what each costs, is in [the previews' pipeline](../../records/previews-pipeline.md): what counts as sharp, how many are scored at once, the copied area's PNG settings and copies asked for one after another, the Live Text size and QR-code checks, the navigator's cost, and the cost of dehaze and Auto-Adjust among them.

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../../decisions.md).

## Zoom and the keys

### A picture zooms, and opens shrunk to fit
It opens shrunk to fit, never enlarged;
Actual Size shows its pixels as points (as Markdown's Preview draws one);
Zoom to Fit fits it in the pane, enlarging a small one;
a pinch zooms it.
↑ and ↓, and ⌥→ and ⌥←, move one larger than the pane, Space and Shift-Space a page, and a drag moves it.
The bottom bar gives its size in pixels and its scale.

### A picture's tools are plain letters while the viewer has the keyboard
The viewer never filters;
text being edited and the find bar type the letters.
Z shows 100% at the middle and goes back to fit;
a double-click zooms to 100% at the point clicked and back.
A picture smaller than the pane opens at 100%: Z and a click enlarge it to fit and take it back to 100%, so they always change what shows.
That is not a zoom chosen, so the next picture opens as pictures open.
⌘0 and ⌃Z still choose 100%.

### Z and a double-click zoom to the zoom last chosen in the pane
Zoom to Fit or Last Zoom goes from fitted to that zoom and from any zoom back to fit, as 100% of a 45 MP picture is closer than most culling wants;
with an area drawn, Z is Zoom to Area.
The zoom last chosen is where a zoom by hand rests above fit (⌘+ and ⌘−, a pinch, ⌘0, Zoom to 25%, 50%, 100% or 200% or to Fit, Zoom to Area), not where Z with no area drawn, a hold or a face step goes.
The pane keeps it while the app runs, through viewers closed and opened, never saved;
it is 100% before any is chosen, and never enlarges a picture past its fit.
The holds and the faces zoom to it too.
Zoom to 25%, 50%, 100% (⌃Z) and 200% or to Fit each toggle between that scale and fit on pictures, PDFs and Quick Look documents (from 50% for Quick Look).

### Use actual screen pixels for zoom
Settings → Previews ▸ Use actual screen pixels for zoom is the top item on that page, under Viewer;
off at first;
one value for the whole app, as it depends on the display rather than a folder.
On a Retina display, on, 100% shows one photo pixel on each screen pixel;
off, one photo pixel per display point, each as 2×2 screen pixels on a 2× display.
On a non-Retina display the two are the same.
On, a picture smaller than the pane opens at true 1:1 physical pixels (half its point size on a 2× display), as opening never enlarges past 100%.
Changing it while a picture is zoomed in resizes the picture at once around the same spot;
a window moved between a Retina and a non-Retina display adjusts automatically.

### The keys zoom to the place last zoomed to in the pane, the mouse at the pointer
Culling from the keyboard, the pointer rests anywhere, and a burst keeps its subject in about one place.
From a fitted picture, Z and the preset toggles (25%, 50%, 100%, 200%) zoom the select, or the lead among several, where it last rested zoomed in (a Z, a double-click, a drag, a face), the middle before there is one;
the pane keeps that place as it keeps the last zoom.
Already zoomed in past fit, a preset toggle zooms around the middle of what shows, so panning then switching scale never jumps back to an earlier place.
A double-click zooms at the point clicked.

### The mouse held springs back
Held 0.3 s without moving on a fitted picture, it shows the zoom last chosen at the point pressed, the part shown following the pointer, and fits again when let go, to check sharpness without losing the place.
Not with Select Area on, whose press begins an area, nor over the text Live Text found.
In Compare and over several shown the pictures follow with Sync Pictures on.
The window losing the keyboard, or another picture shown, lets go.

### Z has no hold
A Z pressed a little long would spring back where it was meant to stay, as a tap is told from a hold only by the key's repeat delay.
Z, then the arrows through a burst zoomed, then Z, does what a hold would, as a step keeps the zoom and the place.

### The viewer's other letters
J switches a RAW between its embedded JPEG and the RAW rendered;
H the histogram, E the exposure warnings, I the info over the picture, C Compare;
R and ⇧R turn the picture right and left (⌘R is Refresh, so Preview's keys can't be used);
F shows and hides the filmstrip, for every kind of file.
The same keys for every file: a tool's key beeps where it doesn't apply.
Each is a row under Viewer in Settings → Shortcuts;
what key a viewer command may be given there is in [viewer.md](viewer.md).

### A fitted picture comes within 6 points of the pane's edges
The same room on every side, as 16 looked too much and 4 too tight: the side that decides the fit (the top and bottom of a portrait, or of a landscape in a wide pane; the left and right of a landscape in a narrow one) is 6 points from the edges, and the other two take what is left.
This holds for a picture alone, each half of Compare, and Zoom to Area's fill.
Among several, a picture's place has its gaps already and the picture takes none.

### Sync Pictures (L) zooms and moves the pictures shown together as one
One toggle per pane, kept as the picture tools are, on at first, shared by Compare and several shown.
It is a Picture menu item with its checkmark, and a button on the Viewer's bar over every picture, dimmed while fewer than two pictures show, in Show in Toolbar and ticked at first.
It is about how they are viewed: the zoom, the place, the faces, the turn;
commands that change files act on the selection either way.
On, a zoom (a double-click, Z, a pinch, the zoom keys, a hold) gives the others its percentage and the same place of each as a share of its width and height;
a fit fits them;
a move (a drag, a scroll, a key's glide, the navigator) takes each the same distance on screen, so each keeps its own place against the others.
Off, each moves alone, and the keys act on the lead (Compare's candidate).
⌥, read as a mouse gesture begins, does the other way for that gesture;
the keys take no ⌥ and follow the toggle.
Turning it on moves nothing;
only what the person does is followed, never a layout fitting a picture again (a window resized).

## The pointer tools

### The pointer tools: Zoom, Select Area and Live Text, one at a time
What a single press on a picture does is the pointer tool's;
a double-click zooms with any of them.
Turning one on turns the one before off, and its own key, button or item turns it off.
Kept per pane as the picture tools are (the pane's, and the app's as chosen last; with a saved tab, at quit, by tab views and folder views).
Folder View Options and Tab View Options have a Pointer Tool line under Picture Tools: None, Zoom, Select Area, Live Text (only where the Mac reads text in pictures).
Settings saved with Live Text on read back with Live Text as the pointer tool.
Not built: an area of a presentation, a document or text, whose pictures are Quick Look's at a fixed size or which have no size of their own.

### A double-click zooms, a ⇧-double-click goes to 100% or fit
A double-click is Zoom to Fit or Last Zoom (Z), a ⇧-double-click 100% or fit (⌃Z), at the point double-clicked.
⇧ rather than ⌥, as ⌥ already does the other way from Sync Pictures for a click or a gesture.
A click zooms nothing: it gives the picture the keyboard and, among several, makes it the lead, as a click that zoomed did so by accident (one just off Live Text's text, too).
The first click of a double-click does what a click does, so no click waits to see whether a second comes.

### Zoom Tool
Its symbol is `plus.magnifyingglass`;
no key at first.
A click zooms as Z does, a ⇧-click as ⌃Z;
the second click of a double-click does nothing more, so a double-click zooms once.
The pointer is the system's zoom in, or zoom out where a click makes the picture smaller (a picture smaller than the pane, as it opens, is enlarged by a click, so its pointer is zoom in).
A drag moves a zoomed picture and a press held zooms while held, as with no tool.
It works over every picture shown: one, several, Compare.

### Select Area (M)
Its symbol is `rectangle.dashed`.
A drag over the picture's room draws an area on the picture, in the pixels of the picture as it shows (whole pixels, inside it, at least one each way).
A drag inside it moves it, held inside the picture;
one on a handle (the corners, and the middles of the edges where the area is long enough) resizes it, turning over past the edge across.
Its size in pixels shows beside it in a dark capsule out from the corner being dragged, inside the area where the view's edge would cut it off, at its lower right at rest, not in the bottom bar where it would be missed.
The picture outside it is dimmed a little.
A drag past the pane's edge with the picture zoomed moves the picture, a step each frame.
A click outside it clears it, and Esc clears it first;
so do another file, a turn, the file changed to another size, several shown and the tool turned off;
a zoom, a move and a resized pane keep it.
It works over one picture shown alone and still: with several shown, in Compare and over an animation, its button and its item are dimmed and M beeps.

### Zoom to Area
A double-click inside the area (on a handle too, as an area a few points wide is all handles), or Z with an area drawn: the area fills the pane at its middle, the side that fits first touching its margin, the picture keeping its shape, the area kept.
Again, or where the zoom would change nothing on screen (the area at the picture's edge too), the picture fits, as every zoom here goes back;
⌃Z stays 100% or fit.
It is a zoom chosen by hand, as ⌘+ and a pinch are: Z, a double-click, the holds and the faces go to it once the area is gone, a tiny area's 1600% too, until another is chosen.
Not built: a limit on what counts as a zoom chosen, as a rule harder to say than the zoom it guards against, which the bar shows.
Drawing, moving, resizing or clearing an area chooses no zoom.
An area that fills the pane already with the picture fitted (as wide as the picture where its width decides the fit) has nothing to zoom to: Z, a double-click in it and its menu item make the ordinary zoom at its middle instead, so Z always changes what shows.
A double-click outside it zooms as anywhere, and a ⇧-double-click goes to 100% anywhere.
It is in the area's right-click menu after Copy Selected Area, never in the Picture menu, which is long enough;
no setting zooms to an area as it is drawn, which would take the overview away just as the area is checked.

### ⌘C copies the area
While there is an area, ⌘C copies it (Edit ▸ Copy, its title still Copy), as it copies Live Text's selection.
Copy Selected Area and Zoom to Area lead the right-click menu inside the area, above the turns and the file's items;
the file's Copy Image stays in its place there, copying the whole picture.
What is copied is the file's own pixels, turned as the picture shows:
- a picture ImageIO reads is decoded as the file stores it and cut there, then turned upright, its colour space kept;
- a RAW is rendered from its data whichever version is drawn, as the embedded JPEG J shows is the camera's preview, often smaller than the sensor's pixels the size counts;
  with the saved edits or the auto adjustment the pane's RAW Files applies, so the copy looks as the picture shows;
  a RAW macOS can't render is cut from its embedded JPEG, then the picture's pixels;
- a CMYK or Lab picture, which a PNG can't hold, is rendered to RGB, and a float one drawn into RGB;
- a picture turned (by its orientation or in the Viewer) is drawn anew, at 16 bits a colour where the file has more than 8 (a 16-bit TIFF or PNG), so its own pixels are kept, and at 8 otherwise.

It goes on the clipboard as ImageIO's own PNG, which every app pasting a picture reads (Copy Contents gives a JPEG as its own bytes alone), without the light above white.
The clipboard is left as it was until the copy is ready, and isn't written if something else was copied meanwhile.
Past half a second a toast says "Copying…", as Copy Contents' does for a slow disk, then "Copied area" with the size of the picture put there, or that it couldn't be made.

### With no tool, the pointer over a picture is the open hand
It is the open hand fitted or zoomed, the closed hand while a drag moves it, over a picture alone, among several and in Compare.
Over the picture itself only: the room around it (the sides of a fitted portrait, the gaps between pictures) keeps the arrow, as the Zoom tool's pointer does.
The hand shows at fit too, though a drag there moves nothing, as an arrow would say nothing of what a press does (a double-click zooms, a press held shows the loupe);
the magnifier stays the Zoom tool's.
With Live Text on, the picture has no pointer of its own: the arrow, and VisionKit's I-beam over its text, which VisionKit sets itself and the hand hid now and then.
The ✕ of a picture among several is cut out of the hand (again as the ✕ shows, hides or moves), so the arrow shows over it.
Other files keep their views' own pointers: the I-beam over text and Markdown, PDFKit's over a PDF, Quick Look's over its documents, the player's over a movie, the arrow over a card and a tile among several.

## Faces, focus and scores

### Zoom to Next Face is D (⇧Z alternate), Zoom to Previous Face ⇧D
They zoom to the next face's eyes, or the one before, round from the last to the first and back;
Z or ⌘0 fits.
At the picture's zoom when zoomed in already, else at the zoom last chosen in the pane, at first 100%, so a shoot is checked at the zoom chosen.
"Face 1 of 3" shows briefly in a floating HUD at the picture's bottom right (clear of Info over Picture's tags and facts, the top-right overlays, and Scores' line among several shown), and stays in the status bar while zoomed in, until panned away or fitted;
panning keeps the walk's place, so D still advances.
Faces go left to right, one above another the largest first;
fitting the picture again starts the walk over.
Vision finds them on the Mac, from the picture drawn, the first time D (or ⇧Z) is pressed for the file, and they are kept with it.
With no face it walks the subjects (below).
With no face and no subject (a blank or flat frame), a notification at the window's bottom right says "No faces found", kept up while D is pressed again, not a beep, as a beep didn't say why.
Pressed before the picture is drawn, it waits and zooms once it shows, the presses meanwhile adding up;
another picture acted on by then lets them go.
Its button leads the bar's zoom, so it is found: `person.crop.rectangle`, a click the next face and an ⌥-click the one before.
It is over a picture only, not a PDF;
left out for room after the zoom's steps and before the zoom;
in ⋯ after the picture's zooms.

### In Compare and over several, one count walks every picture
With Sync Pictures on, the count starts at the first face and goes up by one each D (or ⇧Z), down each ⇧D;
quick presses add up.
With Sync Pictures off, the lead alone walks its faces.
Every picture shows its own face at the count, round its own faces left to right, so each with more than one moves on at every step.
One with no face follows the guide (the select, or the lead among several) on the same part of itself, as a frame where Vision missed a face would otherwise go elsewhere.
A guide with no face walks its subjects instead, and the others theirs, a face or not;
a guide with neither zooms where it is.
The pictures then move together with their differences kept, as Sync Pictures moves them.
The count starts over when the pictures are fitted again (Z, a double-click, ⌘0), when another set is shown (the selection changed, a page turned, one taken out), and when the Viewer closes or a picture is shown alone;
not when the lead moves, a picture is panned or Sync Pictures is turned, nor when Compare's candidate steps.
Another guide (Make Select, Swap, another picture made the lead) goes on at the count.
A candidate stepped to, or a picture coming in among several, goes to its face for the count once drawn;
a picture not drawn yet doesn't hold the others back.
Not built: each other picture going to its face in the guide's spot or nearest the guide's, or the picture with the most faces as the guide ([behavior-not-built.md](../../records/behavior-not-built.md) says why).

### Focus Peaking is ⌃P
A picture tool kept per pane as the others, off at first, over one picture or several.
It draws green over each sharp edge, from the picture drawn and, zoomed past it, from the part at its own pixels, whose marks replace the picture drawn's even where nothing in the part is sharp, so the smaller picture's marks don't show over a soft part.
Its button is the first the bar leaves out for room;
⌃P and the Picture menu always have it.

### Focus Point is A, Zoom to Focus Point ⇧A, Scores Q
These, and D (or ⇧Z) going to the subject on a picture with no face, are the Viewer's only, for the pictures on screen only (the one shown, Compare's two, up to eleven shown together), each costing something only while it is on;
nothing is shown for the filmstrip or the folder views.

#### Focus Point (A)
A picture tool kept per pane, off at first, with a button in the default bar (`viewfinder`).
It draws yellow corner brackets, 2 points over a dark edge at any zoom, around each area the camera focused on.
They are read the first time it is on or ⇧A is pressed for the file, from its header and maker's notes, never its pixels:
- in a TIFF-based RAW (ARW, CR2) or a JPEG, Sony's FocusLocation (a point, drawn as a square of 6% of the shorter side) or Canon's AFInfo2 (its areas in focus; EOS bodies only, as the compacts are said to count the areas' height the other way, unchecked);
- else EXIF's SubjectArea or SubjectLocation (an iPhone's).

Not read: Nikon's DSLRs (a numbered AF point), Canon's CR3 and Sony's and Canon's HEIF (notes in an ISO media file), and Fuji ([behavior-not-built.md](../../records/behavior-not-built.md) says why).
These show none, and the status bar says "Focus point not read for this camera" while the tool is on.
A file of a camera the reader knows that records none (an export, mostly), or of no camera (a screenshot, a scan), says "No focus point recorded".

#### ⇧A walks the focus areas
As D walks faces: at the picture's zoom when zoomed in, else the zoom last chosen in the pane;
round several areas;
in Compare and over several, each picture to its own with Sync Pictures on;
pressed before the picture is drawn, it waits for it.
With none, a notification says "No focus point recorded", or "Focus point not read for this camera" for a camera whose point isn't read (a Nikon, a Fuji, a Canon CR3), kept up while ⇧A is pressed again, as a beep on each said nothing of why.
It is in the Picture menu after the tools, and in ⋯ with the picture's zooms;
its button is in Show in Toolbar, unticked at first.

#### Scores (Q)
A picture tool kept per pane, off at first, its button in Show in Toolbar, unticked at first.
A panel at the top right, under the histogram, gives the sharpness (0 to 100, Sharp from 60, Soft from 35, Blurry below), Vision's aesthetics score as Quality, and the faces and how many have an eye closed, in orange.
Each face is boxed over the picture with Vision's face capture quality, orange with "Eyes closed" where one is.
Over several shown it is one line at the right of each picture's foot ("Sharp 82 · 1 of 3 with eyes closed"), as a panel would cover a small place;
in Compare each half has its own panel, "Sharper" on the sharper by 8 points or more.
- **What a score is**: it is worked out from a copy of one smaller size for every picture, so a picture scores about the same alone and among eleven.
  The sharpness is measured across the eyes of the largest face (a face's smooth skin has few edges sharp or not), else where the camera focused, else the middle half.
  So a portrait whose focus missed the eyes reads soft though the place the camera locked on is crisp.
  Closed eyes are found by Core Image's face detector, only where Vision found a face, matched to Vision's faces by where they are.
- **When**: once while it shows, a moment after it is drawn, so an arrow held down scores none of those passed.
  One no longer shown when its turn comes is skipped;
  a picture whose panel is hidden (behind several shown, in a pane not laid out yet) has nothing worked out until it shows again, its tools then running as its panel shows.
  The picture scored is the one drawn once the rest is over.
  What was found stays with a picture through a read again that changes nothing of it (its sidecar's stars), and goes with its file across Compare at Make Select and Swap.

#### D (or ⇧Z) on a picture with no face walks its subjects
It goes round the subjects Vision's attention saliency finds, the largest first, with no box drawn over the picture.
The faces' HUD shows briefly, and the status bar says "Subject 1 of 2 · no faces" while the picture stays zoomed in.
The commands are Zoom to Next Face or Subject and Zoom to Previous Face or Subject.
Subjects are looked for only when D (or ⇧Z) finds no face, and kept with the file.

## Live Text

### Live Text is T: the text in the picture is found on the Mac, to select, copy and click
Its dates, addresses, numbers and links can be clicked.
It is VisionKit's own overlay, the one Preview and Photos use, over the picture shown alone in the Viewer view, however it came.
It is never over several shown, in Compare, in Preview Grid or Rows, the Info panel's picture, the Navigator or Quick Look.
It is a pointer tool ("The pointer tools: Zoom, Select Area and Live Text" above), kept per pane, off at first, so a Mac that never turns it on never analyzes a picture;
the Live Text choice of the Pointer Tool line in Tab View Options and Folder View Options.
On, it takes the press over text;
turned off by Zoom or Select Area, its outlines go and nothing is analyzed.
Its button (`text.viewfinder`) is in the default bar in the pointer tools' group, blue while on.
With several shown or in Compare the button and the menu item are dimmed and T beeps;
back on one picture it acts again as the pane has it.
On a Mac whose VisionKit reads no text, neither shows.

### No network
Only text is asked for, never Visual Look Up, whose results come from Apple's servers, so no Look Up and no Copy Subject;
the overlay's menus lose Look Up and Translate where they offer them, and Quick Look Link, as it loads the page in the app.
For selected text the menu offers Search With Google (it opens the browser, the browser's own connection), Copy Text, Share Text…, Copy Image and Share Image…;
for a phone number, an address, a date or a link, the system's actions for it above those (a call or a message, Add to Contacts, Show Address and Copy Map URL, a new event, the link opened).
Show Address stays: macOS's own map card, a system service's, as Open Link is the browser's;
it can be told from Add To Contacts only by its English title.
A force click or a three-finger tap over the text doesn't bring up Look Up.

### No floating controls; Browsey's own Live Text banner
VisionKit's corner button and its bar of quick actions along the picture's foot are hidden, as nothing in Browsey floats over a picture as a bar of buttons.
While Live Text is on for a picture shown alone, every line found is outlined and the picture dimmed a little around them.
An accent-tinted banner under the viewer's bar (in the filter bars' style, hiding with the bars in full screen) shows the mode is on even when its toolbar button is hidden.
It says whether it is scanning, found no text, or how many lines were found, with a **Copy All Text** link when text is found (briefly confirming "Copied") and a `×` button to turn Live Text off.

### A press on text selects it; anywhere else the picture behaves as before
A drag over text selects, a double-click a word;
a click on a date, an address, a number or a link gives its actions.
Elsewhere a click clears a selection and does nothing more, a drag moves the picture and a double-click zooms it, so a press a little off the text never zooms instead of selecting.
⌘C copies the selected text while there is some, else the file (Edit ▸ Copy, one command acting on what is selected);
⌘A selects every line found ("⌘A selects what is in front" in [viewer.md](viewer.md)).
Esc clears a selection first, then goes back a level as before;
it doesn't turn Live Text off.
The arrows, T and the other keys stay the Viewer's while text is selected.

### No Copy Text in Picture
⌘A then ⌘C copies every line found while Live Text is on, and such a command would need it on too.
It has no button, Picture menu item, row in Settings → Shortcuts or in the command palette;
a key given to it and a Show in Toolbar tick for it are let go as the settings are read, and a bar left with the default's ticks follows the default again.

### When a picture is analyzed
The picture drawn is analyzed once, a moment after it is drawn (an arrow held down analyzes none of those passed), at the size it is drawn at, the screen's, as VisionKit makes a picture smaller itself, so a larger copy reads no more;
it refuses one past 8,192 pixels on a side.
Turned, it is analyzed again for the turn it shows at, as VisionKit places the text on the picture as analyzed;
each turn's is kept while that picture stays drawn, so turning back or Live Text off and on finds nothing again.
A RAW's embedded JPEG and the RAW rendered after it are each analyzed as drawn, the text found in the one before showing meanwhile where the two are the same shape at the same turn, so the outlines don't blink.
A picture drawn anew (another file, the same changed on disk, one picture again after several) is analyzed anew.
Nothing is analyzed while it is off, for a picture not on screen, or ahead of the one shown.
Not for an animation (a GIF of several frames), whose text would be its first frame's over every frame: T beeps and the item is dimmed.
QR codes and barcodes are not found, as VisionKit on macOS returns none, so there are no codes to click.

## The histogram, the exposure warnings, the info and the navigator

### The histogram
Red, green and blue over the picture's top right, with how much of it is clipped in the shadows and the highlights, counted from what is shown (the embedded JPEG or the RAW rendered).
Blown is a pixel whose brightest channel is at 254 or 255, blocked one whose brightest is at 0 or 1, so a deep blue sky with no red in it is neither.
The bars are drawn against the highest level but the two ends, which much black or white would make tower.

### The exposure warnings
Blown highlights in red and blocked shadows in blue over the picture, a block for each pixel, following its zoom and its turn.

### The info over the picture
The name, the camera and lens, the exposure and focal length ("1/250 s · f/8 · ISO 100 · 35 mm") and the time taken at the bottom left, and the tags at the bottom right, on the system's dark HUD panel, so it reads over a light picture and a dark one.

### The navigator
While a picture is larger than the pane (at 100%, ⌘+ or a pinch), the whole picture shows small at the top left, the part on screen marked with a light line and the rest dimmed;
it goes when the picture fits again.
A drag of the mark, or a click beside it, moves the picture there, held at its edges;
a scroll or a pinch over it goes to the picture.
The mark follows every pan, scroll, zoom and turn as it happens, and the overview is turned as the picture is.
It is on the same dark HUD panel as the histogram and the info, its longest side 176 points, or less in a small pane (a third of its smaller side at most), and none in a pane too small for 80.
It is at the top left as the histogram has the top right and the info and the tags the foot.
In Compare each picture has its own, under its caption.
- **Over several shown, every picture zoomed past its place has its own, all with one longest side**: 30% of the smallest place's shorter side, from 56 to 120 points, each in its picture's shape;
  none on any where the smallest place can't hold 56 (more than 45% of its shorter side).
- **It shows the picture the viewer drew already** at the screen's size (a RAW's embedded JPEG, then the RAW rendered), scaled down: nothing is decoded or drawn for it, a pan only moves its mark, and a step holds no picture of its own, so holding → costs what it does without it.
  A picture over 50 megapixels, made in parts once zoomed, has its overview from the same picture at the screen's size.
- **On at first; the Picture menu's Navigator turns it off and on**, kept with the viewer's other picture tools, each pane's.
  It has no button in the default bar, which is full enough (Show in Toolbar can tick one), and no key (Settings → Shortcuts can give it one).

## RAW files

### A RAW shows its embedded JPEG at once, then the RAW rendered in its place
ImageIO reads the camera's own JPEG without rendering the RAW;
Core Image's RAW filter renders the RAW off the main thread, and the picture changes in place, its zoom and place kept.
The bar's badge says which is shown, "Embedded JPEG" or "RAW", with a spinner while rendering;
"RAW · Edits" or "RAW · Auto" where a switch below applied something.
A camera macOS doesn't know shows its embedded JPEG, read from the file's own structure where ImageIO refuses the file, the badge saying "Embedded JPEG · RAW unsupported", its tooltip saying why.
A RAW with no embedded JPEG (a DNG saved without a preview) is rendered wherever its JPEG is asked for, under Embedded JPEG Only and for the files ahead and behind too, in the one turn RAWs are rendered in, its badge saying RAW and its spinner turning until it comes.

### The badge names whose edits in short words
"RAW · Edits (LR)" for Lightroom's, "(ACR)" for Camera Raw's in Photoshop or Bridge, "(C1)" for Capture One's, the tooltip naming the app in full.
Lightroom and Camera Raw save the same settings;
which saved them is told by the app the XMP names as having written it (`xmp:CreatorTool`): Lightroom where it is one of Lightroom's, Camera Raw for the rest and where it names none.
Not "XMP": that is where they are kept, not whose they are, and a DNG keeps them in itself.

### RAW Files, Use Saved Edits and Auto-Adjust are each pane's
RAW Files, in the Picture menu, is Embedded JPEG, Then RAW (at first), Embedded JPEG Only, or RAW Only.
J shows the other for the picture shown, its item Embedded JPEG ticked while the embedded JPEG is shown, the next file going back to the setting.
What RAW files show and the two switches below are each pane's, as the picture tools are: a pane that never chose starts with the app's, the last choice made in any pane;
a choice is the pane's from then on and the app's, part by part.
They are kept with the pane, its tab, at quit, taken by a pane opened from it, and by tab views and folder views that keep the Viewer's options, on their RAW Files line.
That line is one pull-down holding the menu's five, ticked and dimmed as there, its title naming them all in short words, "JPEG, Then RAW · Edits, Auto";
the Viewer's lines are 220 pt wide so it fits whole and the lines' names fit beside them.

### Use Saved Edits renders a RAW with the edits Lightroom or Capture One saved for it
Lightroom's, Camera Raw's and Bridge's develop settings (`crs:`) are read from the XMP sidecars beside it, or from a DNG itself.
Capture One's are read from a session's settings file beside it, `CaptureOne/Settings…/name.cos`, from the folder of the latest version of Capture One that has one: each version writes a folder of its own and carries the settings over, so `Settings1690` is read before `Settings1680`, the number read as a version (17.0 after 16.9).
Capture One's adjustments are those the picture was given (`AL`) against where Capture One started (`DL`): a picture it only saw, given none, has no edits.
- Where both apps saved edits, Capture One's are applied, not those saved last by the files' dates, as an XMP sidecar's date moves with any metadata written to it (stars or tags, by any app);
  Lightroom's are applied where Capture One's settings hold no adjustments.
- Of Lightroom's found in more than one place (a sidecar by the picture's whole name and one by its name without its extension, a DNG's own), those saved last are applied.
- A sidecar that says it is another picture's (`photoshop:SidecarForExtension`, a JPEG's beside a RAW of its name) gives the RAW none of its edits, as it gives it none of its stars.
- Only Adobe's develop settings (`crs:`) are read from an XMP: other apps keep their edits elsewhere (DxO, ON1, RawTherapee in files of their own, Photos and Capture One catalogs in databases, which aren't read), and darktable's history in its sidecars isn't read.
- What is applied is tone and color only: exposure, white balance (Lightroom's in kelvins and tint; Capture One's as the gains of its multipliers over those it started from), contrast, brightness, highlights, shadows, whites, blacks, levels, the point and parametric curves, texture and clarity, vibrance and saturation, HSL by band, color grading, black and white, Capture One's color balance, sharpening and noise reduction against each app's first values, and a vignette.
- Crops, straightening, turns, lens corrections, local adjustments and masks, healing, dehaze and grain are left out: geometry would change the picture's shape between its embedded JPEG and the RAW, and every overlay kept to the uncropped picture;
  dehaze costs too much at 100% for what it gives.
- macOS renders a RAW its own way, so the picture is an estimate of the app's, not the same: the camera profile or Capture One's base look isn't reproduced.

The edits are read as the RAW is rendered, and its part at 100% and its whole are rendered with them.
A sidecar beside it changing while it shows reads it again.
Capture One's settings sit in a folder that isn't watched, so a RAW shown again from what is kept looks for its edits again, off the main thread, once it has rested a moment (so stepping past reads nothing), and is rendered again where they changed, the picture kept drawn until then.
Nothing of a sidecar's develop settings or of Capture One's files is read until Use Saved Edits asks for a RAW's edits, as it is rendered (the files read ahead too) or shown again.

### Auto-Adjust meters a RAW's exposure, then applies Core Image's automatic adjustment
For a RAW with no saved edits applied.
Saved edits win: a picture with them is never auto-adjusted on top of them.
- **The exposure** is metered first, as Settings → Previews ▸ Auto-Adjust says (below), and set in macOS's RAW rendering, before its tone curve, where a highlight can still be brought back.
  It is read from the RAW's embedded JPEG where that is at least 614 pixels long and framed as the RAW (a camera's crop or aspect setting can frame it otherwise), as rendering a RAW costs its whole decode each time and a picture already decoded costs 10 to 30 ms to meter;
  the camera's JPEG reads about 0.19 EV brighter than macOS renders the RAW, which is taken off.
  The RAW rendered is metered again (13 ms), and where it asks for more than half a stop beyond what the JPEG gave (a camera that underexposes the RAW to keep its highlights, a preview with another app's edits), it is rendered again with its own reading.
  With no such JPEG, the RAW is rendered, metered, and rendered again where the exposure changes.
- **The whole frame** is metered by its log-average brightness, its darkest and brightest 2% left out, brought 70% of the way to a little under middle grey, from −1.5 to +2 EV;
  a change under 0.2 EV is none, and a raise stops before 2% more of the picture turns white.
- **Faces**, found on the Mac by Vision on the embedded JPEG (or the RAW rendered) at 1024 pixels, pull the whole frame's exposure towards their own middles' brightness, by up to three quarters of the gap and never more than 1 EV either way, less for faces covering under 2% of the picture;
  a raise for faces may turn 6% more of the picture white, but no more of a face, and never goes below what the whole frame asked for.
  With no face found, the whole frame is metered.
- **Darkening**, by Darken: Only to save highlights darkens just so far as brings the brightest 1% of the picture back to white, read from a small rendering of the RAW with the light above white it holds (a rendering of its own, made only where the whole frame would darken), and never further than Like It Brightens would;
  a blown sky over a dark foreground, for which the whole frame asks no darkening, isn't rescued, and Compensation is the way to darken it.
  A face too bright is brought down whatever Darken says.
- **Compensation** is added last, outside the range and the guards, so it is always applied as set.
- **Then Core Image's adjustment** (its face balance, vibrance, tone curve and shadow lift; no red-eye fix), worked out from the picture rendered at the screen's size with the exposure, which is never shown before it, where Also adjust color and tone is on.
- It is all worked out once and applied the same way to the part at 100%, the whole and Copy of a selected area, so zooming in shows the picture zoomed.
- A ProRAW shown in HDR has color and tone adjusted only, its exposure not metered: the meter reads standard range, and would take its light above white for highlights to bring down.

The badge says *RAW · Auto*, its tooltip what was done: "Auto-adjusted, exposure +0.7 EV metered from 2 faces", "… metered from the whole frame", "… exposure not adjusted", with the compensation where it isn't 0, and "exposure only" where color and tone are left.

### Auto-Adjust can adjust JPEG, HEIC and TIFF pictures too
With Settings → Previews ▸ Auto-Adjust ▸ Adjust set to RAW, JPEG, HEIC and TIFF, a JPEG, HEIC or TIFF still picture is metered and adjusted as a RAW is, its exposure applied to the picture decoded, then Core Image's adjustment, in half floats so it doesn't band.
It has nothing past white, so it is never darkened to save highlights.
One with a gain map isn't adjusted while Show HDR photos in HDR is on, on any display, so it looks the same on every one: it is shown as the camera made it.
An adjusted one shows *Auto* on the bar, with the tooltip a RAW's has; one left as it was shows no badge, as before.
Its part at 100%, its whole and a copy of an area are read whole, adjusted, then cut, not cut from the file as a JPEG's otherwise are (a TIFF's are read whole already).
Not a PNG, a GIF, a WebP or an AVIF: PNGs and GIFs are mostly screenshots and drawings, which an exposure set for a photo would spoil, and WebP and AVIF aren't adjusted yet.
A TIFF can be a scanned page, which is adjusted too: the choice says so.
A picture with transparency (a cutout TIFF or HEIC) isn't adjusted: its clear parts would be metered as black, and its subject brightened as far as Auto-Adjust goes.
Adjusting costs a TIFF what it costs a JPEG, about 40 ms more at the screen's size, as a TIFF is already decoded whole ("What was checked" in [the plan's record](../../records/auto-exposure.md)).

### Both switches are off at first
Today's look and speed until someone turns one on.
They stay ticked and are dimmed under Embedded JPEG Only, which renders no RAW, Auto-Adjust only while it adjusts RAWs alone;
one J renders there is adjusted as they say.
Each has a button for the bar in Show in Toolbar, under Picture Tools after Embedded JPEG, ticked at first so they are found, showing over every picture as Embedded JPEG's does.
A button is on while its switch is, and dimmed where its menu item is: only with no picture drawn and under Embedded JPEG Only, as they are the pane's settings, not the file's, so one turned on over a JPEG is how the next RAW is rendered.

### With either switch on, the picture changes twice, never three times
The embedded JPEG, then the adjusted RAW, never the RAW unadjusted between them.
A switch turned while a RAW shows renders it again at once, the picture rendered before standing in and the badge's spinner turning until the adjusted one comes.
So does a choice of Settings → Previews ▸ Auto-Adjust or of the meter items (in the Picture menu, or the arrow of the bar's Auto-Adjust button) changed, for every Viewer on screen showing a picture Auto-Adjust made, a JPEG, HEIC or TIFF among them;
a Viewer whose pane is hidden is made again once it shows, so it never goes before the pictures on screen;
one in a tab behind another is made again at once, as the Viewers on screen are.
What is kept of a file is kept for each way it is asked for, so turning a switch back shows the earlier rendering at once, and two panes asking two ways each keep their own.
The files ahead are asked for as the switches are now.

## How pictures are made

### Pictures are made off the main thread at the screen's size, and the files on either side ahead
Speed comes first.
A picture is decoded no larger than it shows fitted to the screen the viewer is on.
The files ahead in the direction the last step went, and behind it, are made ready, nearest first, each with its embedded JPEG, or its picture for one that isn't a RAW.
The RAW of every file ahead is rendered too, so → lands on a RAW rendered while the steps don't outrun it.
A step shows a picture after a picture without waiting for the file to be read, and holding → doesn't begin a decoding for each file stepped past;
work begun for a file stepped past runs to its end and is kept, so a step back finds it.
An animation (a GIF) plays;
a kind ImageIO can't read is Quick Look's.
What was measured to decide when a picture is made whole is in [whole-pictures.md](../../records/whole-pictures.md).

### Use more memory, disk and processor for speed: Standard or More
Settings → General ▸ "Use more memory, disk and processor for speed" is for stepping fast;
it also reads the Previews view's previews further ahead and keeps them in memory and on disk ("Previews" in [previews.md](previews.md)).
Standard makes three ahead and one behind, More six ahead and two behind.
More also keeps the part made at its own pixels of the file before, so ← back and Z show it at once.
With More, the picture shown is made whole fitted too, once it has rested half a second, so Z shows 100% at once.

### A RAW landed on by a fast step is rendered at the screen's size only until it has rested
A step less than half a second after the one before has its RAW, where the files ahead hadn't rendered it, rendered at the screen's size alone, so a step past it isn't held up by the heavier rendering;
once it rests, its whole is made.
A RAW landed on at rest, and the first one shown, is rendered whole with its picture at once.

### Zoomed past the size it was made at, the picture is made whole at its own pixels
Where its rules allow, so a pan and any zoom up to that need nothing more: the rules weigh its pixels against the Mac's memory;
where no whole is made, the part shown is made at the share of its pixels the screen shows.
The file just left keeps its whole as it kept its part, stepped back to as well as away from.
Pictures shown together are never made whole.
A whole is shared by every picture showing its file, counted once: Compare's after Make Select or Swap, another pane's on the same file.
A whole is drawn over the picture once the view is still, never on the frames of a zoom or a pan: zoomed in, once the zoom and the place have rested a moment, at once where they have, or on landing on a file that kept its whole;
fitted with More, after the rest a step takes.
Once drawn it stays, fitted too, so the next zoom shows it at once.
An area of the picture stays drawn until its whole takes its place in one frame.

### What is on screen is outside the pictures' memory
The whole or the part of each picture shown takes all it needs and pushes nothing out, so looking at a large picture never empties the pictures made ahead;
when macOS says memory is very short it is let go, the part shown made in its place.

## Compare

### Compare's key from anywhere is ⌃⌘Y, View ▸ Compare
In the Viewer it is C, beginning or ending Compare (the Picture menu's Compare too), from two pictures selected or more;
with several shown, of the lead and the picture after it.
What it does from another view is in "The Viewer shows the selection" in [viewer.md](viewer.md).
⌃⌘Y sits beside Quick Look's ⌘Y;
⌥⌘Y is Finder's Quick Look slideshow.
Settings → Shortcuts has one Compare row under View with two lines of keys, "App" (⌃⌘Y) and "Viewer" (C), as the tag keys' rows have;
the Viewer group has no Compare of its own, and the palette lists one Compare.

### Letters still filter the list; no command outside the viewer takes a key without ⌘, ⌃ or ⌥
Not built: a key that starts the filter (/) with single keys for a few commands, single keys set per view, a selection of two pictures or more turning the viewer's letters into commands, or ⌥ and the viewer's letter, as each brought edge cases for one modifier less, which ⌃1 to ⌃7 and the ⌘ keys already serve ([behavior-not-built.md](../../records/behavior-not-built.md)).
None of the viewer's other commands is brought to the list: its tools only change what the viewer shows next, rotation is on screen only, and the zooms and Compare's moves need the viewer open.

### Compare (C): the select on the left, the candidate on the right
The picture shown stays on the left as the select, and the next picture shows on the right as the candidate.
It is a layout of the selection ("The Viewer shows the selection" in [viewer.md](viewer.md)), the candidate its lead.
→ and ← step the candidate, past the select, through the selected pictures where three or more are selected, else through the folder's, the selection following, so the tag keys and Move to Trash act on it.
Zoom, place and rotation move together, by the share of each picture, so the same part of two pictures of other sizes shows.
Esc or C ends it, the selection kept, and the Viewer shows the two together;
another item the selection moves to ends it too, the Viewer showing the selection as it is then.
The bottom bar tells of the candidate (its pixels, its zoom and its size), and the bar's zoom its zoom, as the bar above names it and shows its tags.
Each half's caption is at its top left;
where a half is too narrow for it beside the histogram, the histogram goes under it, as it goes under the navigator in any pane too narrow for both.

### Make Select (S) and Swap (⇧S)
Make Select makes the candidate the select and the picture after it the candidate, passing over the old select, which leaves Compare.
With no picture after the candidate, S stops quietly, as → does at the last, the two left as they are, its button and menu items dimmed;
⇧S makes the last the select.
Swap changes the two round.
The candidate leads the selection, and stepping among the folder's pictures the selection is the two.
The turn, zoom and place go on as they were shown, the pictures each was made as taken again, nothing read twice.
They are in the Picture menu after Compare, dimmed outside it;
a right-click in Compare has Make Select over the candidate and Swap over either, with their keys, above the file's items.

## Rotate, HDR, full screen and the background

### Rotate for viewing (R, ⇧R)
The picture turns on screen only, a quarter at a time, while the viewer shows it;
nothing is written, and the next picture opens upright.

### HDR as HDR
A picture with a gain map, and a ProRAW, are made with the light above white they hold and drawn with the display's extra brightness where the display has it (Core Animation's high dynamic range);
on another display, and for any other picture, within the standard range.
A picture made without the light above white it holds is made again with it, the one made shown meanwhile, when its window goes to a display that shows it or the displays' settings change, and when it is stepped onto after being made ahead without it.
One made with it stays so on a display without, which draws it within its own range, as making it again each way went on without end for two windows on displays of each kind showing one photo;
it costs twice the memory of the plainer picture while kept.
One that holds no light above white is the same on either, and made once.
macOS raises the display's extra brightness over a moment once HDR is on screen, and lowers it once it goes, so such a photo brightens as it opens, each time, most visibly in the dark theme;
that is the system's, kept as it is ([hdr-setting-and-badge.md](../../records/hdr-setting-and-badge.md)), and the picture drawn is the one made, not made again.
With two panes or windows on the same photo, the photo made again for one (stepped away from and back to after the setting changed) is drawn in the other too, as it is the same file's.

### Settings → Previews ▸ Auto-Adjust is how Auto-Adjust works, the app's
Under Viewer, one value for the whole app, as Show HDR photos in HDR is: whether a pane uses Auto-Adjust is the pane's (above), how it works isn't, and no tab view or folder view keeps it.
- **Exposure**: Faces, Whole frame (at first), Off; under it, "Faces are metered first. With no face found, the whole frame is."
  Whole frame comes first until Faces has been tried on pictures of a wider range of people; a choice made is kept, and one never made follows the default.
  The Picture menu's Meter Faces, Meter Whole Frame and Don't Adjust Exposure set it too.
- **Darken**: Never, Only to save highlights (at first), Like it brightens; under it, "Bright scenes stay bright. Faces that are too bright are still brought down."
- **Compensation**: −1 to +1 EV in thirds of a stop, 0 at first; under it, "Added to the exposure Auto-Adjust picks."
- **Brighten faces even if the background turns white**: off at first.
- **Also adjust color and tone**: on at first; off, Auto-Adjust sets the exposure alone.
- **Adjust**: RAW (at first), or RAW, JPEG, HEIC and TIFF (kept as `rawJPEGAndHEIC`, its name from before TIFFs were added); under it, "A JPEG, HEIC or TIFF has less room to work with than a RAW: it was processed already. One shown in HDR is left as it is."
  One pop-up, not two switches, so Auto-Adjust is never on and adjusting nothing.

With Exposure Off, Darken, Compensation and the faces switch are dimmed, and Also adjust color and tone is dimmed and shown on, as it is then all Auto-Adjust does.
None of these is a command: none is in a menu, Settings → Shortcuts or the command palette.

### Show HDR photos in HDR
Settings → Previews ▸ Show HDR photos in HDR is under Viewer, below Use actual screen pixels for zoom;
on at first;
one value for the whole app, as whether HDR is wanted depends on the person and the display, not on a folder.
Off, every picture is made within the standard range, whatever the display.
Turned off, every picture the viewer keeps is let go (in memory only), as one made with the light would otherwise do for one asked for without;
turned on, nothing is, as a picture made without the light is made again with it as it is asked for on a display that shows it.
Either way, the picture on screen stays as it is until another file shows, and is made the new way when it is shown again;
zoomed in before then, its whole is made the new way and takes its place.

### The bar's badge says HDR for a picture that holds it
After a RAW's part where it has one (`RAW · HDR`, `RAW · Edits (LR) · HDR`):
- `HDR` drawn with the light above white;
- `HDR · Off` drawn without it as the setting was off when it was made (its tooltip saying so), until another file shows, the setting turned on again or not;
- `HDR` on a display that can't show it, however it was made and whatever the setting, its tooltip saying the display shows it in standard range, the bar following the window to another display.

A RAW's embedded JPEG, which holds none, says only `Embedded JPEG`.
The badge, its RAW part and its HDR part, is that of the picture the bar names: the candidate's in Compare, the lead's with several shown.
In a bar too narrow for it the badge is left out, as it is for a RAW: "HDR · Off" goes sooner than "HDR".
The status bar doesn't say HDR.

### Full screen is the system's (⌃⌘F)
With a picture shown in a pane alone, the viewer's bar and the filmstrip hide until the pointer nears the top or the foot (the right, for a strip there), and the window's toolbar hides with the menu bar, as the system hides them;
the keys work as ever.
With two panes a picture doesn't hide the window's toolbar.

### The background behind pictures
The Viewer's own, the pane's or its folder's view's (View ▸ Background Behind Pictures: Window, Neutral Gray, Black; "The Viewer has its own background behind pictures and sidecar choice" in [viewer.md](viewer.md)), however it came.
Neutral gray is 18% of white's light, the photographer's middle gray, which sRGB writes as 46%, the same in light and dark.

### The bars are dark over Neutral Gray and Black
While a picture, or the card of a file without one, shows on gray or black, the viewer's bar, its filmstrip and find bar, and the pane's status bar under it take the dark look, as the card does, as white bars framed the picture in glare in the light theme.
Over Window, and over text, a PDF or a document, they take the theme's.
A picture in full screen has them dark whatever the background.
