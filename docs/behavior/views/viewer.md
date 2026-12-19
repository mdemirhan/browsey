# The Viewer

The Viewer as a sixth view: its own options, the selection it shows, the ways in and out, its bar and keys, Read or Edit, Follow, keeping to its file and saving, the filmstrip, its right-click menus and Space.
Pictures in it are in [viewer-pictures.md](viewer-pictures.md), text, documents and movies in [viewer-documents.md](viewer-documents.md).
How it was planned is in [records/viewer-as-a-view.md](../../records/viewer-as-a-view.md).

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../../decisions.md).

## The Viewer as a view

### The Viewer is a sixth view of the folder, as Icons and List are

One file large, the folder's items in the filmstrip under it, and one selection, the pane's, with no list hidden under it.
View ▸ as Viewer (⌘6, the next key after the five views: Finder's Gallery is ⌘4, which is Preview Grid here), a sixth segment of the toolbar's view control, and the right-click's View As.
Starts In, a folder's View and a tab view's list the six views, so a folder, a tab view or a window view can keep it, and a shoot's folder opens in it.
It shows a folder or search results, which keep a view of their own;
over results Paste is dimmed and Reveal in Folder goes to the result's folder.
It is a view because a viewer that covered a live list made every command choose between the file shown and the list's selection out of sight ([behavior-not-built.md](../../records/behavior-not-built.md)).
Not built: the Viewer as today's ways in only, never a saved view, built as a view underneath, as a folder could never open in it, and Esc and ✕ would be its only ways out.

### Space, Return and a double-click choose the Viewer view, as ⌘6 does

Space (Open in Viewer), Return or a double-click set to Show in Viewer, Compare from another view, Open in Other Pane on a file, ⌘6, View ▸ as Viewer and the toolbar's segment all make the Viewer the pane's view, or search results' view over them.
The view on screen before is the one it goes back to.
What is on screen is what is kept: Remember View, Folder View Options' Keep box and Save Tab View… keep the Viewer, closing to the view it goes back to.
A new tab, a new window or a second pane opened from a pane in the Viewer view starts in it, on the same selection and file, Markdown as its Preview or its source as there, read rather than edited, going back to the same view ("A new tab is where you are" in [windows-and-panes.md](../windows-and-panes.md)).

### Choosing it in a folder that keeps a view leaves the folder's view as it is

⌘6 and Space make the Viewer the pane's view, nothing marked unsaved, where ⌘1 to ⌘5 change the folder's view on screen.
A folder is given the Viewer in Folder View Options, by Remember View or by its Keep box.
Space shows whatever is selected, folders alone and nothing too ("The Viewer shows the selection" below).

### It comes up in one go

Space, Return, a double-click, Open in Viewer and Compare from a list keep the view before on screen while the file is read and its picture made, for at most 150 ms.
Then the Viewer view comes up with the file, its background, bar, filmstrip and status bar in one frame.
A second Space brings it up at once;
Esc, or another folder, view or search meanwhile, takes it back.
⌘6, View ▸ as Viewer and the toolbar's segment come up the same way, a second ⌘6 bringing it up at once and another view chosen meanwhile taking it back.
However it comes up, a picture file is begun from the list before it is read, and no "No Files Here" shows while a file is read.

### Each pane keeps one viewer

A pane's viewer is made on its first Viewer view and kept, put away between its Viewer views (letting go of what it showed), so a Space after the first builds nothing.
Its PDF view, movie player, card, find bar and conflict bar are made the first time a file needs them.

### Back and Forward are folder steps only

Looking at files is selecting.

### Kept with the pane

Panes, tabs and windows keep the Viewer view as they keep any view, with the view it goes back to, the selection's lead, Read or Edit and the tools, Compare not kept.
A tab duplicated in the Viewer view is in it, and a pane whose Viewer view is under search results in a view of their own comes back in it over its folder.
A pane an earlier version saved as a passing look, or with a file shown in place, comes back in the Viewer view (on that file, the view it had as the one before);
a file it showed beside the other pane's list comes back as a Viewer view on its own.
A tab not read yet (in the background) keeps the file it came back on, and saves it, until it is read: its folder renamed or moved, the file goes along, read or edited as it was;
its folder left (its disk ejected, another folder opened in it first), the file is let go of, and isn't taken back as the tab is read.

## Leaving the Viewer

### Esc goes back one level at a time

A find bar, text selected in a picture (Live Text) or an area drawn on it (Select Area), then Edit (to Read), then Compare (to the selection as it shows, the selection kept), then out of the Viewer view to the view before.
Several items shown together are no level of their own: Esc over them goes back to the view before, the selection kept.
The bar's ✕ and Close Viewer leave it at once, after asking about edits not saved.
Esc, the ✕, Close Viewer and ⌘1 to ⌘5 leave the Viewer;
⌘1 to ⌘5 switch at once, the selection kept and the list scrolled to it.

### ⌘W closes the pane, or the tab, as in any view

After asking about edits not saved, it closes the pane the Viewer is in, or the tab where it is the only one ("⌘W closes the pane it is in first" in [windows-and-panes.md](../windows-and-panes.md)).
⌘\\ and Reopen Closed Tab bring it back in the Viewer view.

### Esc in the sidebar closes the active pane's Viewer view

Esc there means to see a different view.
With the keyboard in the folder tree or Favorites, Esc does what the ✕ does, at once, with no level of its own first (Edit, Compare, a find bar), asking about edits not saved, and to the same view Esc in the Viewer goes to ("Esc goes to the folder's view, else the view the pane was in").
The keyboard stays in the sidebar.
A filter typed in the tree ends first, and a name typed in Favorites is cleared first;
held down, Esc closes nothing, so a held Esc that ended the filter leaves the Viewer open.
Another pane's Viewer view is left alone.

### Esc goes to the folder's view, else the view the pane was in

Over a folder that keeps a view, that view (its Closes To where it is the Viewer);
else the last view other than the Viewer the pane showed folders in, whatever a folder's view showed on the way;
with none, Icons, as a new window starts.
The pane's own view goes back to that one too, so the Viewer left doesn't come back in the next folder.

### The view the Viewer was opened from comes back where it was scrolled

Over the same folder or results, the item shown stays where it was on screen, and a file the Viewer went to that is out of that view is brought into view from there, moving as little as it needs.
Another view, or another folder, starts at the top and brings the selection into view, as switching views does.
Search results go back to the view they were in before it, kept apart from the folder's.

### A folder's view or a tab view that starts in the Viewer says the view it closes to

Closing the Viewer needs a view to fall back to: Closes To beside the View in Folder View Options and Starts In in Tab View Options, any view but the Viewer, kept with the view.
A folder that opens in the Viewer by its own view closes to it.
The Viewer entered from a view closes to that view, by two rules: Esc goes back where it came from, and Closes To is for a folder or tab view that starts in the Viewer.
In Folder View Options the View chosen back to the Viewer takes the Closes To saved with it, so choosing it again there is no change.
A folder's view saved by an earlier version without a Closes To has Icons.

### Closing the folder's own Viewer is no change

Esc, the ✕ and Close Viewer in a folder whose view saved is the Viewer show the view it closes to with the folder's view still the Viewer, nothing marked unsaved.
That lasts until a view is chosen for the folder, ⌘6 opens it again, the folder's view changes its view, or the pane leaves the folder;
so a folder that opens in the Viewer shows no change to save after Esc.
The view showing is always its Closes To, so one changed meanwhile shows at once, and a view chosen for search results leaves it closed for when they end.
Folder View Options says the folder's view meanwhile (the Viewer), a tab view saved meanwhile keeps the view showing, and a session keeps none of it: coming back to the folder, a relaunch too, opens its Viewer again.
A folder renamed or moved while on screen is the same folder still: its own Viewer closed for now stays closed.
In a tab view, Closes To is the view the Viewer opens over, so a tab view an earlier version saved as opening the Viewer reads as Starts In Viewer, closing to the view it kept, or, kept with none, to the view the pane has as it is edited.

## Going to another folder

### Going to another folder keeps the Viewer view, unless the folder's own view keeps another

This is with Close the Viewer when opening another folder off; on, as it is at first, a folder a command opens shows as if the Viewer was left there ("Settings → General ▸ Close the Viewer when opening another folder").
The ways: the tree, the path bar, a folder's card and Return on a folder, a double-click in the strip, Back and Forward, Enclosing Folder, Go, a favorite, a folder link, after asking about edits not saved.
The new folder shows its remembered selection, or nothing selected.
Where the folder keeps no view, or keeps the Viewer, or keeps only other settings, the Viewer view goes on as the pane's view.
A disk ejected or a folder that can't be read takes the pane where the list would go, staying in the Viewer view.

### A folder whose own view keeps another view shows it

The pane's Viewer view is left as Esc leaves it, the pane going back to the view it had before the Viewer, so the Viewer doesn't come back in the next folder.
⌘6 or Space in that folder brings the Viewer back over its view.

### A tab view that sends a pane to a folder and opens the Viewer there shows the Viewer in that folder

So does a window view's tab, whatever the folder's own view keeps and with Close the Viewer when opening another folder on: the pane goes there as one sent to show a file does, as the Viewer is what was asked for there.
The Viewer a folder's own view brought goes on as the pane's view where the next folder keeps no view, by the same rule.

### Search results' Viewer view is theirs alone

A folder gone to from results in the Viewer view shows the view it would show from results in any other view (its own view's, else the pane's), and so does the folder they cover once the search is cleared, the view it had before the search.
The results' own view stays the Viewer, so Back brings them back in it and the next search opens in it.
Only the pane's own Viewer view, under results shown in their own view, goes on into a folder gone to from them, as from the folder.
This is so as results and folders each keep a view of their own ("A pane's search results have a view of their own" in [lists.md](lists.md); the full reason is in [behavior-not-built.md](../../records/behavior-not-built.md)).
Cost: a folder opened from results in the Viewer view shows in its own view, and Space brings the Viewer back.
Reveal in Folder on a result shown in the Viewer opens the result's folder in the view the pane was in, and the view search results use stays as it was.

### Where the pane goes to show a file, the Viewer stays whatever the folder keeps

Follow, Open in Other Pane on a file, a Markdown link to a file, a file a saved session showed elsewhere, as the file is what was asked for.
Why: opening a folder from the folder pane and finding the Viewer over a folder saved in another view reads as the saved view not being honored.
Cost: browsing pictures in the Viewer through the tree drops out of it at a folder saved in another view, and Space brings it back.

### Settings → General ▸ Close the Viewer when opening another folder

On at first.
On, every folder gone to shows as a folder whose own view keeps another does, the pane going back to the view it had before the Viewer (a folder whose own view is the Viewer still shows it), the ways that go to show a file still keeping it.
The app's, not the pane's: it says how one browses, not how a folder shows.
It lets both ways of browsing stand.

## The selection

### The file shown is the selection's lead

The lead is the item last clicked or moved to;
the other selected items are ringed in the strip, more lightly.
Switching views keeps the selection, the list scrolled to it.
← and → select the next and previous item, folders too, as a list's arrows do, stopping at the ends;
a folder shows its card.
With several selected they move the lead among them and keep the selection, the bar saying "3 of 12 selected", the status bar's right side the selection's count.
⇧→ and ⇧← (Extend Selection Right and Left in Settings → Shortcuts' Viewer group) run the selection from its anchor to the next or previous item, as a list's ⇧ and an arrow do;
held down they repeat.
They do so over every kind of file, text being read and a PDF too;
text being edited and the find bar keep them, as they keep ← and →.

### ⌘A selects what is in front

With one item shown, ⌘A selects inside it, what Copy then copies: all of a text's source or of Markdown's Preview, all of a PDF's text, every page, the text of a document Quick Look shows as a page (a Word document, HTML), every line Live Text found while it is the pointer tool, else the whole picture as Select Area's area.
For that, Select Area is chosen first from no pointer tool or the Zoom tool, as M chooses it (the pane's and the app's).
With two or more shown together, Compare's two among them, or nothing selected, it selects every item the strip shows, folders too, the item leading kept.
The keyboard goes to the file shown where it was elsewhere in the viewer, so Copy copies what was selected;
the pane's selection doesn't change with one item shown.
Where there is nothing to select, Edit ▸ Select All is dimmed and ⌘A beeps: a movie, a sound, a card, an animation, a picture not drawn yet, Live Text still finding the text or having found none, an empty text, a document Quick Look shows as pictures (Keynote, Pages and Numbers documents, slides) or to look at (a spreadsheet), as text that can't be selected (RTF, OpenDocument text) or with no page in it (a font), one Quick Look hasn't loaded yet, a folder with nothing in it.
A PDF with no text in it (a scan) beeps, as whether it has any isn't known before it is asked (reading a PDF's text each time the menu is brought up to date would cost too much).
The strip has no Select All of its own, as it never takes the keyboard: a click on its first item and a ⇧-click on its last, or Deselect All then Invert Selection, select every item.
Not built: a strip that takes the keyboard, or one "in front" after a click on it, as too much risk and work for little gain.

### Deselect All, Invert Selection, and items that leave the selection

Deselect All selects nothing, and the Viewer says so;
Invert Selection inverts, the first item leading.
Items that went from the selection (the Trash, another app, a filter that hides them) leave the item that took their place selected, or the one before it at the end, as ⌘⌫ goes on.
Nothing selected otherwise (a folder just opened, Deselect All) says "No Selection", → then selecting the first item and ← the last;
with nothing left in the folder, the Viewer says so.

### The strip is the list

The same items in the same order, after the filters and hidden files, with sidecars as the Viewer's own choice folds them.
Folders are in it, as their icons: one selected shows a card (its name, how many items its listing has, and Open), and Return, a double-click or Open goes into it as any way to another folder does ("Going to another folder"): the pane leaves the Viewer view while Close the Viewer when opening another folder is on, as it is at first;
the arrows stop at folders as at files.
The home folder's Desktop, Documents and Downloads aren't counted for a card, as macOS would ask for permission first though nothing was opened.
A click selects as a list's does: alone and shown, ⌘ adds or takes out, ⇧ runs from the anchor.
The strip never takes the keyboard, which stays with the large area.
A right-click on it follows the list's rule ("Right-click menus in the Viewer are the list's" below).

### Commands act on the selection, as in a list, however many items show

The keys, the menu bar and a right-click on any item shown act on everything selected, Compare's two too: the tag keys and ⌘⌫ on all of it.
To act on one, take the others out (a place's ✕, ⌫ on the lead, a ⌘-click in the strip) or select it alone.
What has the keyboard keeps its keys: text being edited takes typing and its editing keys, and a text, a PDF or a movie with a selection of its own copies that with ⌘C (Copy File copies the file);
with nothing selected in it, ⌘C over a movie, a sound, a PDF or text being read copies the file, as over a picture or a card.
Paste, Paste as File and Move Items Here go into the folder shown, and what comes in appears in the strip, selected.
Rename asks in the Rename dialog for one item and opens the Rename sheet for several, as there is no row to edit;
New Folder, New File and New Folder with Selection are named in the Rename dialog, then selected.
Not built: inline rename in the Viewer, as the dialog names.
Reveal in Folder switches to the view before, the item selected, its folder opened first over search results;
Show Original, from the menu or a card's button, leaves the Viewer view first too.
Over search results both open the folder first and leave the Viewer view there, so the view search results show in stays as it was.

### ⌘C over a picture copies the file, as ⌘X cuts it

So the two act on the same thing, and the clipboard's Add commands take the file too;
Copy Image (⇧⌘C) copies its pixels.

### Return on a card does what its button does; a double-click in the strip opens as a list's

A double-click in the strip opens what a list's double-click opens: an app opens, an installer, a disk image, an archive (extracted, as ⌘O extracts it) or a script opens, a link whose original isn't shown shows it, a folder goes in, whatever Opening Files says.
Return on a file the viewer shows does nothing, as it is shown already;
Return is the text's in Edit, and a card's one button is what Return presses in macOS.
A double-click in the strip on a file the viewer shows does what Opening Files says for Preview Grid and Rows: Show in Viewer (as at first) leaves it shown, as it is already;
Open with Its App opens it in its app;
⌥-double-click makes the other choice once.
The preview views' column is the one whose reason fits, a view of pictures being for looking at them.
Not built: a setting of its own for Opening Files, as the strip's double-click follows the preview views' column.
A double-click on the large picture still zooms.
A double-click in the strip acts on the item double-clicked, as its first click selects it alone.

### The strip marks what is cut or copied

With Settings' Mark copied and cut items, as the list and the Icons view do: a cut item dimmed, the scissors or the copy badge at its place's bottom right, the tags having the top right.
Quick Look and Share start from the item's place in the strip.

### Sort and filters reorder the strip; Group By is dimmed

Sort By, Folders First, Hidden Files, Sidecar Files, the filters and the folder view commands work, reordering or narrowing the strip.
Group By is dimmed, as the strip has no groups, and so are Columns and Open in Viewer.
Captions are the Viewer's own ("The Viewer has its own captions, background behind pictures and sidecar choice" below).
The size commands zoom the file.

### Type-to-filter is the one filter the Viewer doesn't have

Its letters are the viewer's tools ("the viewer never filters, so its letters are free"; "A picture's tools are plain letters" in [viewer-pictures.md](viewer-pictures.md)).
Every other filter works, and a name typed in another view shows in the filter bar ("A filtered Viewer says so" in [names-and-search.md](../names-and-search.md)).

### Edits not saved are asked about whenever the selection would leave them

An arrow, a click in the strip, a view switch, a folder change (the sidebar letting go of the folder too), a search beginning or ending, Follow turned on, a tab view, a window view in place of the window, and the writes that take the file or a folder it is in away (Move to Trash, Move To… once its folder is chosen, Move to Other Pane, New Folder with Selection);
Save, Don't Save or Cancel, Cancel keeping the file and its edits.
A write that would be refused is refused before it asks, and a drag doesn't spring folders open over edits.
Delete Immediately, which asks first already, lets them go with the file.
A filter that hides the file keeps it on screen with its edits, nothing selected, until another file is chosen;
a write that makes something (New Folder, Paste, Duplicate) leaves the selection on the file rather than asking;
Merge All Windows leaves a window with edits where it is, and a disk ejected takes such a tab Home rather than closing it.

### ⌘↑ and ⌘↓ in a text being read scroll it to its top and its end

They do so before Enclosing Folder and Open take them.

### Drag and drop as from and onto a list

A drag from the strip drags the selection, or the item pressed alone where it wasn't selected before the press;
in Compare, a picture pressed that wasn't selected goes alone.
Files dropped on the large area or the strip's empty part go into the folder shown, on a folder of the strip or a folder's card into that folder, copied or moved by the list's rules.

## The Viewer's own options

### The Viewer has its own captions, background behind pictures and sidecar choice

Its captions are those of several items shown together, a setting of the pane's, as a preview view's captions are: View ▸ Captions (None, Name, Details, then Under or Over) sets them in the Viewer view, a line of the Viewer's options in Folder View Options and Tab View Options keeps them, names under at first.
They are named "Several Shown" in the Viewer, as "Captions" there would read as Preview Grid's and Rows': the heading of the status bar's options and the toolbar's view menu in the Viewer view, the heading over View ▸ Captions' first choices (which names Preview Grid or Preview Rows in those views), and the line in Folder View Options and Tab View Options.
View ▸ Background Behind Pictures (Window, Neutral Gray, Black) and View ▸ Sidecar Files (Show as Files, Fold into Pictures) set them in the Viewer view.
The toolbar's view menu and the status bar's options (left of the folder view's symbol under a file) have them under headings, as Preview Grid and Rows have them, its captions with them.
Window and Fold into Pictures at first, as culling with Space then ⌘⌫ then carries a RAW's XMP along.

### Its own options show however the Viewer came

⌘6, Space, Return, a double-click, Compare, a folder that opens in it, Follow, a link, Open in Other Pane, a tab view that starts in the Viewer;
the commands change its own there.
The Viewer entered from Preview Grid on black shows its own, Window at first, until the Viewer is set to black once, as the Viewer looks one way and the Viewer's options in Folder View Options are always what it shows.

### Its options are the pane's and the app's, kept by a folder's view and a tab view

Its own is the pane's and the app's as set last, as a preview view's options are: kept with the pane in its tab and at quit, taken by a pane opened from it.
A folder's view keeps it in the Viewer's options of Folder View Options, offered in every view, and a tab view in the Viewer's options of Tab View Options' View page.
A change made in the Viewer in a folder whose view keeps it is that view's, unsaved until Save.
One sidecar choice serves the Viewer over a folder and over search results, where the preview views have one each;
over search results a folder's view doesn't decide it.

## Several items shown together

### The Viewer shows the selection

One item alone;
two or more together, every kind, up to twelve places;
Compare's two while Compare is on.
There is no mode to enter or leave for several, and no Return to show one of several alone.
Space, Return and a double-click set to Show in Viewer, on one of several selected items, show the selection in the Viewer view, together, the item they were on leading (for a double-click, the one double-clicked).
→ and ← move the lead through every item selected, page by page, and stop at the ends;
the bar says "3 of 12 selected" in place of "3 of 400", and the strip shows the whole folder, the selection ringed.

### Every item selected has a place

In the list's order, laid out in balanced rows: a picture as wide as its shape at its row's height, each row its own height, so the smallest picture is as large as it can be.
A picture is drawn;
anything whose content can be drawn (a PDF, a document, a slide, a movie) shows its preview at its shape, as large as a picture's place;
what has only its icon (a folder, an app, an archive) shows it at 128 points at most, on its row's line, taking no more room.

### Twelve places at most

Twelve selected show all twelve;
thirteen or more show eleven and a twelfth place, "and N more…", the page the lead's.
Pages are of eleven from the first, the last filled from the end, so twelve places show whenever more than twelve are selected, never a last page of two.
← and → past the eleventh turn the page, and a click on "and N more…" turns to the next, round from the last to the first.
Entering the Viewer view with more than twelve selected opens on the first page, the first item leading, unless an item was asked to lead (a double-click on it): ⌘A and a run selected leave the lead at their end, which would open on the last page;
the list keeps that lead after Esc.
A Viewer view following the other pane does the same when it is given another set of more than twelve;
within the same set, the lead moved is followed to its page.

### The lead is the keyboard's place

The selection's own: a thin ring in the accent.
← and → move it across every item and page, ↑ and ↓ a row, and a click on an item's place moves it there (on a picture a double-click zooming it too);
the bar names it and says its place, "3 of 12 selected";
the Info panel describes it.
It decides nothing of what commands act on.

### A place's ✕ takes its item out of the selection, ⌫ the lead

Nothing is done to the files;
one left shows alone.
Return does nothing, as over a picture shown alone.

### Over several, the zoom, the turn, J, the navigator, the exposure warnings and focus peaking act on every picture

The histogram and the info are off, as they would cover most of a small place.
Sharpness and clipping are what a burst is checked for side by side, and ⌘+, ⌘−, ⌘0 and ⌘9 are wanted there: the zoom commands and the bar's zoom act on the lead, the others following with Sync Pictures on, and a zoom over several is not kept for the next picture shown alone.
J switches every RAW shown to the other of what the lead was set to show (the first RAW where the lead isn't one), whatever each draws yet, all alike;
one chosen embedded by J stays so when zoomed, and a RAW coming in (a page turned, the selection grown or changed) takes J's choice while several stay shown, so they never end mixed.
C begins Compare from two pictures selected or more (the lead the select where it is a picture, else the first), and Compare ended shows the selection as it is.

### The strip chooses what is selected, the places the lead

A plain click in the strip selects that item alone, selected already or not, as in Icons and the lists;
⌘-click and ⇧-click as a list's, of any kind, with no count.
⇧→ and ⇧← run the selection from its anchor to the next or previous item, folders too, as the arrows go.
Not built: Capture One's click on a selected item moving the lead, as the strip would differ from every list.

### Nothing selected shows an empty Viewer, "No Selection"

⌘6 selects nothing, as no view's key changes the selection;
a folder opened in the Viewer view starts with nothing selected;
Space with nothing selected opens it so;
Follow shows it when the pane it follows has nothing selected;
→ and ← then select the first and the last item.
Items that leave the list leaving nothing selected (Move to Trash) have the item that took their place selected, as a step would go on.

### A new order keeps what is shown

It keeps it in its new place in the strip, as it keeps the selection in every view.

### Memory, RAWs and reading ahead

Each picture among several is made at its place's size, made again larger if its place grows, and at the screen's once it shows alone;
a RAW shows its embedded JPEG until zoomed;
nothing is read ahead while several show, the next page neither.
Items that leave stay in the cache as any file stepped away from.
How the pictures are sized and kept is in [the previews' pipeline](../../records/previews-pipeline.md).

## The file shown

### The ways in, and nothing else in the menu bar

File ▸ Open In ▸ Viewer (Space), and a file's right-click menu after Open With, for one file;
View ▸ as Viewer (⌘6), the toolbar's view control and View As;
each a view chosen.
Open in Other Pane (⌥⌘↓) takes a file as well as a folder: the other pane shows it in its Viewer view ("Follow links a Viewer view to the other pane" below).
Not in the menus: View File, a Viewer Pane toggle, Follow Selection, Next and Previous Item, Edit Text and Save, as they would be dimmed items, and a toggle that could disagree with Two Panes.

### The viewer shows a file's content, or a card for a file it has nothing to show of

Content is what a file is opened to be looked at: pictures (camera RAWs, DNG and HEIC among them), PDFs, text and source code, Markdown, movies and sound, fonts and 3D models, and the documents Quick Look draws (Word, Excel and PowerPoint, Pages, Numbers and Keynote, RTF), the kinds Settings → Previews names;
a name it doesn't know is content when the file holds text (a README, a Makefile).
Apps, installers (`.pkg`, `.mpkg`), disk images, archives, scripts that run when opened (`.command`, `.tool`, compiled AppleScript), web links (`.webloc`, `.url`, `.inetloc`), other packages and files of unknown formats that aren't text are not;
a link or an alias whose original isn't content is its own kind.
A shell or a Python script is source code, shown as text: opening it doesn't run it.
The rule is one, `ViewerContent` in BrowseyFoundation, and double-click and Return set to Show in Viewer go by it ("Opening files" in [windows-and-panes.md](../windows-and-panes.md)).

### Stepping never skips an item

Through the folder or through a selection, every item of the list is a stop, an app or another package too, and a folder, and the count counts them all;
only the files are read ahead.

### The card

It is centered on the stage as Quick Look draws a file it can't preview: the file's own icon at 128 pt, its name, its kind and size (none for a package, whose size is Calculate Size's to work out), "Modified" and its date, a line its kind has, and one button.
It is in the system's fonts, the details in the secondary color, light and dark, on the background behind pictures (grey and black take the dark look, and over grey nothing is dimmed: "Background behind pictures" in [previews.md](previews.md)).
Each button runs the command it names, by the same code, and is dimmed with a tooltip saying why where that command can't run now:
- an app's is Open, its line its version;
- an archive's Extract, as File ▸ Extract (dimmed while another file operation runs, as the menus dim it);
- a disk image's Mount, as opening it does;
- an installer's Open with Installer (the app macOS opens it with);
- a link's or an alias's Show Original, its line where it leads, the Viewer view giving way to the view before first;
- a web link's Open in the browser's name, its line the address;
- any other file's Open with its default app's name;
- a folder's Open, its line how many items it holds ("The strip is the list"), going into it in the Viewer view.

An archive's count of items isn't shown: reading it means reading the archive.
The tag keys, Move to Trash, the filmstrip and the bottom bar (its size) work on a card as on any file, and the bar has no picture tools for it.

### The right-click menu starts with Open

Open is above Open With, for every kind, so a card's action is there too: it is the list's item menu ("Right-click menus in the Viewer are the list's").
⌘O opens the selection, the file shown where it is the one selected.
Neither is on the viewer's toolbar.

### What the viewer does is in the viewer

Its bar shows what applies now (Read or Edit, Save while there are edits, Follow with two panes, the next and previous file, the buttons Show in Toolbar has ticked), and its menus the rest, with the keys it takes while it has the keyboard (⌘S, ⌘F, → and ←, the picture's letters, Esc).
Over a picture the Picture menu holds what acts on it, and ⋯ what every file has.
Save File, Next Item, Previous Item and the picture's tools can be given other keys in Settings → Shortcuts.

### ⌘S with nothing to save does nothing, without a beep

In Edit it does nothing, as an editor's Save does;
in Read, where there is nothing to save, it does nothing quietly too, as ⌘S never beeping is simpler than quiet in one mode and a beep in the other.

### Next Item stops at the last file and Previous Item at the first

The key does nothing there, without a beep, as no other view beeps there;
the bar's buttons and the ⋯ menu's items are dimmed.
So do First Item and Last Item at their end, ⇧→ and ⇧← at the end of the selection, the arrows over several shown past their first or last, a presentation's slides and Keynote's and Pages' pages stepped past the first or last, and a PDF's pages stepped by ← and → past the first or last.
Compare's candidate stops so too.
Move to Trash on the last file shows the one before it, and Compare begun on the last picture takes the one before it as the candidate.

### The rule: moving and reaching an end is quiet; a key or command that can't act beeps

As a list's arrows and a dimmed menu item's key do in macOS.
A zoom key at the largest or smallest zoom beeps at its press, not at each repeat while it is held.

### The bar says the file's tags after its name

The dots of its colored tags, as a row of the list draws them, then every tag's name ("Green, Keep") in the bar's secondary color, cut short at the end past 220 points with all of them in the tooltip;
nothing for a file with none.
They are the tags as the list knows them now, so a tag key changes them at once;
in Compare, the candidate's, whose name the bar says.
They are left out of the bar when it is narrow after each picture tool, before the place among the folder's files.

### A ✕ at the bar's right end leaves the Viewer

It is after the ⋯ menu, with the tooltip "Close Viewer (Esc)".
It is Close Viewer: edits not saved are asked about first, in Read or Edit, and the pane shows the view it was in before.
It stays where it is as Save comes and goes, and a narrow bar never leaves it out.
At the left end, macOS's side for closing, it would sit beside Previous Item, one click too far from closing while stepping through a folder.

### → and ← go to the next and previous file, for every kind

⌥⌘] and ⌥⌘[ are their second keys, and the list's order after the filter bar's choices is theirs;
they select it ("The file shown is the selection's lead").
Plain → and ← step the files, as stepping through a folder of pictures is the commonest use of the viewer, and ⌃ digits are the tag keys'.
They work the same over every kind of file in Read, taken before the view with the keyboard (a movie, Quick Look's preview) can keep them;
in text being edited and in the find bar they move the caret.
Within a file, ↑ and ↓, Space, ⇧Space and the page keys move it: they glide a PDF, a picture or text, and step a presentation's slides and Keynote's and Pages' pages.
⌥→ and ⌥← are the file's sideways movement: five seconds of a movie, and a picture or a PDF's page wider than the pane moved sideways;
in text being edited they move by a word.
⌥↑ and ⌥↓ move within a picture as ⌥→ and ⌥← do, whatever its zoom: ⌥ with any arrow moves within the picture, and one that fits the pane has nowhere to move.
A PDF's pages are stepped by the page keys and Go to Page, not by the arrows.
⌘→ and ⌘← are Back and Forward, and ⌃→ and ⌃← are macOS's for Spaces.
Where Settings → Shortcuts gives Next and Previous Item other keys, → and ← are the file's (a PDF's page, a slide, a picture moved sideways).
The bar's buttons are ← and → arrows, which name their keys, and not chevrons, which the toolbar's Back and Forward are.

### What the bar does, and the preset zooms, can be given keys, none to begin with (except ⌃Z for 100% and ⌥Z for 50%)

- First Item and Last Item (in Compare, the candidate's first and last picture past the select);
- Close Viewer (as the ✕: no steps back from Edit or Compare first; Esc still goes back a level at a time);
- Read or Edit (text);
- Follow (where the bar shows it);
- Zoom to 25% or to Fit, Zoom to 50% or to Fit (⌥Z), Zoom to 100% or to Fit (⌃Z) and Zoom to 200% or to Fit: a picture, the lead among several, a PDF or Quick Look's document, which zooms from 50% and so has no 25%.
  200% is to look closer than Z's 100%, 50% and 25% to see more.
  Each toggles between that scale and fit, dimmed only when the file is already both at that scale and fitted.

They are rows of Settings → Shortcuts' Viewer group and of the command palette, taken while the viewer has the keyboard, as the picture's tools are, and may be a letter on its own.
Not built: 75% and 150%, which ⌘+ and ⌘- step past.
A viewer's key of + (Settings records ⇧= as +) is what ⇧= pressed runs, as ⌘⇧= runs a command whose key is ⌘+.

### A viewer command may be given a letter or an arrow alone
Each of the viewer's keys (J, H, E, I, C, R, ⇧R, F and the rest) is a row under Viewer in Settings → Shortcuts, so it can be changed there.
A viewer's command may be given a letter or an arrow on its own, the viewer's only while it has the keyboard, so the list still filters by it;
no other command may.
Text being edited and the find bar type such a key, whichever viewer command has it, Save File's too, so Save File given S doesn't take the letter from the text in Edit;
a function key, which types nothing, stays the command's there, the tag keys' and Remove All Tags' too.
The tag keys and Remove All Tags have rows of their own there, with no key at first ("Each tag key has a row of the viewer's too" in [file-operations.md](../file-operations.md)).

## The bar

### Where the tools are

The bar shows the symbols of Histogram, Exposure Warnings, Info and Compare only while a picture shows, and Filmstrip's for every file, each key in its tooltip, so text, PDFs and documents keep their quiet bar.
The bar's menus hold only what applies to the file shown, each item with its key, rather than every tool, dimmed, and text's items under a picture.
Within a picture, a tool that doesn't apply to it (J for a JPEG, Compare with no other picture) is dimmed.

### Over a picture, a Picture menu left of ⋯ holds what acts on the picture

Otherwise ⋯ would have 31 rows for a JPEG, and nothing was to be hidden from it.
In order, each group between separators:
- its tools: Histogram, Exposure Warnings, Focus Peaking, Info over Picture, Navigator, Embedded JPEG (which names what its tick says is shown, with the words of the badge and the setting);
- the pointer tools: Zoom Tool, Select Area and Live Text;
- Focus Point and Scores;
- Compare and its moves (Make Select, Swap) and Sync Pictures;
- Extend Selection Right and Left;
- Rotate Right and Left;
- Auto-Adjust under a heading: Auto-Adjust, the pane's, then what it meters, the app's: Meter Faces, Meter Whole Frame and Don't Adjust Exposure, one ticked, dimmed while Auto-Adjust is off;
- RAW Files under a heading: its three choices of what RAW files show, then Use Saved Edits, in the menu itself, flat so it is more discoverable.

It is there over several shown too, and there is none for other files.
Not built: submenus in one ⋯, as both menus stay flat and they split by what an item acts on, which can be guessed, not by how often it is used;
nor a Viewer and a Picture menu in the menu bar, as the viewer keeps what it does in itself.

### ⋯ holds what every file has

In order:
- Save and Revert for text;
- Source and Preview for Markdown in Read (as a narrow bar leaves them out and nothing else switches them);
- Next and Previous Item;
- Find;
- Language for text;
- the zoom for what zooms, in three groups split by separators: the one-way View steps first (Zoom In, Zoom Out, Actual Size, Zoom to Fit);
  then the toggle zooms (Zoom to Fit or Last Zoom for pictures, and Zoom to 25%, 50%, 100% and 200% or to Fit, several shown too);
  then a picture's spot zooms (Zoom to Next Face or Subject, Zoom to Previous Face or Subject, Zoom to Focus Point);
- then Filmstrip and Show Next File After a Tag Key;
- text's look for text (the viewer's appearance and theme are its own, one for the app, in that menu);
- Toolbar (Show in Toolbar, below);
- Edit in Text Editor for text and RTF;
- Close Viewer.

### The two menu buttons show their symbol and a small chevron as one face, centered

A pop-up's arrow at the far edge leaves a gap after the symbol, and `ellipsis.circle` draws a circle inside the button's.
`camera.aperture` is Picture's, a photographer's sign over a generic settings one, and `ellipsis` is ⋯'s;
4 pt apart, never left out for room.

### Auto-Adjust's button has an arrow that opens its choices

One button, its symbol and the menus' small chevron as one face, 38 pt wide as the menus are.
A click on the chevron's end (its last 14 pt) opens the Picture menu's Auto-Adjust under it: Auto-Adjust, then Meter Faces, Meter Whole Frame and Don't Adjust Exposure, ticked and dimmed as there, then Auto-Adjust Settings…, which opens Settings on Previews scrolled to the Auto-Adjust section's top, as far as the page goes, also when Settings is open on that page scrolled elsewhere.
A click anywhere else turns Auto-Adjust on and off for the pane, as before;
on, the accent's fill covers the symbol and the chevron together, as Preview's Highlight button draws it.
Dimmed, a click on the chevron opens nothing either, the Picture menu still holding its items.
VoiceOver's Show Menu opens the choices, a right-click shows Show in Toolbar as on every button of the bar, and the menu's keys show only while it is open, as the two menus' do.
Not a second button beside it: the fill drew behind the symbol alone, so the two read as two controls.

### The bar's buttons sit in groups

They keep the viewer's own look rather than a toolbar's.
In order:
- the picture's tools (Histogram, Exposure Warnings, Focus Peaking, Focus Point, then Scores where ticked, Info, the Navigator, Embedded JPEG, Use Saved Edits and Auto-Adjust, its arrow in it, where ticked);
- the pointer tools (the Zoom tool, Select Area and Live Text), a group of their own so one turning the others off reads as one control;
- Compare, its moves, Sync Pictures and Extend Selection where ticked;
- text's (Find, Wrap Lines, Line Numbers, Smaller and Bigger Text, Edit in Text Editor, where ticked);
- then the faces, Zoom to Focus Point where ticked, and the zoom (Zoom Out, the zoom, Zoom In) for a picture, a PDF or a document that zooms;
- then Rotate Left and Right for a picture;
- then Filmstrip and Show Next File After a Tag Key;
- then the Picture menu, ⋯ and Close.

4 pt within a group, 12 pt between.
The filmstrip's group comes last, after the turn, as Show in Toolbar lists what every file has last: the bar reads left to right as Show in Toolbar reads top to bottom, for every kind of file.

### Each group has a shape behind it

Groups told apart by their gaps alone read as one row.
The shape is a rounded fill a little larger than its buttons (the system's tertiary fill, 2 pt past them, 8 pt corners), as a toolbar's group of items is drawn;
its buttons draw no bezel of their own, but one that is on keeps the accent's fill.
The steps, Follow, Save, Read or Edit, Source or Preview, the two menus and Close keep their bezels.
Not a wider gap, which takes room, nor a line between groups, which Finder's toolbar doesn't draw.

### The bar's zoom says the percent

As the bottom bar does, and a click sets 100% or goes back to fit, its tooltip naming the key that does the same: Zoom to 100% or to Fit (⌃Z), falling back to Actual Size and Zoom to Fit (⌘0, ⌘9) where ⌃Z has no key, not Z, which goes to the zoom last chosen.
Text's size is in ⋯, and in Smaller and Bigger Text where Show in Toolbar ticks Text Size.

### Over a picture the bar keeps its buttons in place

So nothing appears, disappears or moves as Compare or another picture tool is used: every picture button ticked shows over one picture alone, Compare's two and several shown alike, dimmed where it doesn't act, as its Picture menu item is.
Dimmed so: Sync Pictures, Make Select and Swap over one picture, Select Area and Live Text in Compare and over several, the histogram and the info over several, which are off there.
Live Text still shows only on a Mac that reads text in pictures.

### A narrow pane leaves buttons out a step at a time, the least needed first

Focus Peaking, the Zoom tool (Z and a double-click do what it does), the buttons ticked beyond the default's, Rotate, text's buttons, the zoom's steps, the faces, the zoom, Source or Preview, the RAW's badge, Find, the focus point, Select Area, Live Text, each other picture tool, Filmstrip, Compare, the tags, the place among the folder's files;
the Picture menu and ⋯, which hold all of it, and Close never.
Left out of the bar when it is narrow, after Source or Preview and the RAW's badge, before the place among the folder's files.

### Show in Toolbar ticks the buttons the bar shows

A right-click anywhere on the viewer's bar, its buttons too, as on a Mac's toolbar, and ⋯ ▸ Toolbar, list the buttons the bar can show for the kind of file shown (a picture, text, a PDF, a movie or a sound, another document).
They are under headings (Picture Tools, Compare, Sync and Selection, Text, Zoom and Rotate, Every File), each checked while ticked, then Restore Default Toolbar.
Ticked, a button shows wherever it applies, in its place in the order above, and a narrow pane leaves it out in the order above;
nothing is dragged or put in another order.
What can't be ticked: the steps and the name, Save, Read or Edit, Source or Preview, Follow, the RAW's badge, the two menus and ✕, which show by the file's state or lead to everything else.
Unticked, a command stays in the Picture menu or ⋯ with its key.
The app's, not the pane's: one choice for every viewer, kept with the viewer's settings;
none kept until a tick changes the default, and none again once the ticks are the default's, so a bar never changed takes the buttons later versions add to the default.
The default is the picture's four tools, the focus point, Use Saved Edits and Auto-Adjust (so they are found), the three pointer tools (so they read as one group), Compare, the filmstrip, the faces and the zoom.
Not the turn: a camera's orientation is applied already, so a picture is seldom turned by hand, and R, ⇧R and the Picture menu turn it;
its two buttons are Show in Toolbar's to tick, and their room is about the two switches'.
Not built: the sheet of a customizable bar (dragging items in and out and in order, a preview for each kind of file), as AppKit's sheet works only for a window's own toolbar ([behavior-not-built.md](../../records/behavior-not-built.md)).

### The tools are each pane's, as Read or Edit is

Filmstrip, Histogram, Exposure Warnings, Info over Picture and Navigator, at first the filmstrip and the navigator shown and the histogram, the warnings and the info hidden.
A pane that never chose starts with the last choice made in any pane, which is the app's;
a tool turned on or off in a pane is that pane's from then on, and the app's, so the next new pane starts with it (each tool on its own: one turned in another pane meanwhile stays as it was turned there).
They are kept with the pane in a saved tab and at quit and come back at launch, a pane opened from it takes them (Duplicate Tab, Two Panes on the active pane's folder, Open in Other Pane), and Swap Panes moves them with their panes.
A tab view sets them where its Picture Tools row is checked, all five together, as the pane's and the app's from then on, a viewer open in the pane showing them at once;
unchecked, a viewer it opens shows its pane's tools, as any viewer does.
A folder's view that keeps the Viewer's keeps them too, shown over the pane's while it shows that folder, a tool turned there being the view's, unsaved until Save ("A folder's own view" in [folder-views.md](folder-views.md)).
How RAW files show is each pane's in the same way ("A RAW shows its embedded JPEG at once" in [viewer-pictures.md](viewer-pictures.md)).
The text's size, Wrap Lines and Line Numbers are each pane's in the same way ([viewer-documents.md](viewer-documents.md)).
Show Next File After a Tag Key, the theme, the Light or Dark appearance and Show in Toolbar stay the app's;
the background behind pictures is the Viewer's own ("The Viewer has its own captions, background behind pictures and sidecar choice").

## The status bar, Read or Edit and Follow

### The pane's status bar tells of the file

On the left, in place of the folder's path, only what the item on screen is (a text's line, language and format, a picture's pixels and zoom, a PDF's page), giving way first;
with nothing said of it, the path.
On the right the selection's count and size, Calculate for folders, as in every view.
The folder view's symbol stays at its right end, with its dot, in the Viewer however it came: a change made in the Viewer is the folder's view's where it keeps the Viewer's options, and nothing else would show it unsaved.

### The status bar stays the file's through a step

So the folder's "1 of 240 selected · 12 MB" doesn't flash at every step: while the next file is read, what was said of the one before stays for up to 0.4 s, then the line is empty.
The folder's line and path come back only where nothing is said of what shows (a folder's card, no file), never between two files.

### The selection's size is as the file is now

One another app rewrote since its details were read takes the size the folder read again gives, though the Viewer view has no rows on screen to read its details again as the List's do;
one the listing gives no size (a link) has its details read again.
The Info panel's facts and total of several items (their kinds, dates, modes and sizes) follow the same rule (`DetailsNow`, one for all of them), so a folder another app wrote into shows its new date, and a file rewritten its new size, though no row on screen reads them again.

### A viewer's Read or Edit and Follow are the pane's

Each pane has its own, kept with it in a saved tab and taken by a pane opened from it, as its sizes are.
Read or Edit starts at the one chosen last in any pane, which is the app's, and one chosen by hand is the pane's and the app's from then on.
A tab view can set both for a pane, and a folder's view its Read or Edit, over the pane's while it shows that folder ("A folder's own view" in [folder-views.md](folder-views.md)).
The picture tools follow the same rule ("The tools are each pane's, as Read or Edit is").

### Return, the bar's Read or Edit and Esc from Edit each choose Read or Edit

Whichever way the text went to Edit or back to Read, the next file opens that way, so Edit chosen in the bar, then Esc, Esc, opens the next file in Read, as Return then Esc, Esc does.
In a folder whose view keeps the Viewer's Read or Edit, Return and Esc never mark it unsaved: they change it only back to the one saved, taking back a choice made in the bar there (Edit chosen in the bar, Esc, Esc, and the next note opens as the folder saved it), and otherwise are the file's alone.
Otherwise Esc out of every note in a folder kept in Edit would mark its view changed and open the next note in Read ("Closing the folder's own Viewer is no change").

### Markdown's Source or Preview is the pane's too

Chosen in the bar or ⋯, the next Markdown file the pane opens opens the same way, after the Viewer view is closed too, and it is kept with the pane in a saved tab and taken by a pane opened from it;
it starts at the one chosen last in any pane, which is the app's, Preview at first.
Neither a folder's view nor a tab view keeps it, as the pane already remembers it ([behavior-not-built.md](../../records/behavior-not-built.md)).
A saved tab's file comes back as it showed, as Read or Edit does.
It is one choice for every file that has a Preview, HTML, SVG, CSV and JSON too: Source chosen on a JSON file opens the next Markdown file as its source.

### Follow starts on

Turned on or off by hand it is the pane's from then on, and Open in Other Pane links the other pane's Viewer view or not as that pane's says.
A Viewer view entered by ⌘6, Space or a double-click starts unlinked, showing its own pane's selection, whatever the setting, as Space shows this pane's selection by its nature;
only Open in Other Pane, a saved session and a tab view link it.

### Follow links a Viewer view to the other pane

The viewer beside the list is the Viewer view of the other pane, which can follow this pane's selection, so there is one kind of viewer.
Follow is offered in a Viewer view whenever the tab shows two panes;
on, the pane selects what the other pane selects, a moment after the last change (as the Info panel waits), going to its folder first where it is another;
off, it is a pane in the Viewer view on its own selection.
Each pane keeps its own view and selection.
Open in Other Pane on a file opens the other pane in the Viewer view at that file, its view from then on, linked as its Follow says;
with one pane, the second opens first.
The keyboard stays where it was.
Follow keeps the Viewer over a folder's own view, as the pane goes there to show a file ("Where the pane goes to show a file, the Viewer stays whatever the folder keeps").
An item the follower's filters hide leaves it on its own selection, its filters kept.
Following goes on while editing: a new selection asks Save, Don't Save or Cancel when there are edits.

### One pane follows the other at most

Follow turned on in one turns it off in the other, so neither sends back what it was sent;
a tab view giving both a following Viewer view makes the one not active follow.
Follow doesn't outlive the second pane: the pane left alone is unlinked, and a saved first pane without a second, or beside one that follows it, reads back unlinked.
Two Panes closes a pane and brings it back as it was, its Viewer view and its link with it;
a tab view keeps whether its Viewer view followed, and one of one pane closes the pane that isn't active, as Two Panes does, a Viewer view that followed it then a pane on its own.

### Follow replaces its own Back steps

While the pane is still where Follow took it, the next folder Follow takes it to takes that place in Back and Forward, so Back goes to where the pane was before it followed;
arrived somewhere another way, the next is a step of its own.

## Keeping to its file, and saving

### The Viewer view keeps to its file

Never because of what the pane reads on its own (its first folder, the folder again, the folder above one that went, a folder followed to its new name, Home for a disk that went) does the file shown change but as the list's selection does.

### With edits, a command that sends the pane to another folder asks Save, Don't Save or Cancel before the pane moves

Save or Don't Save, and the pane goes where it was sent, staying in the Viewer view unless the folder's own view keeps another or Close the Viewer when opening another folder is on ("Going to another folder keeps the Viewer view, unless the folder's own view keeps another");
Don't Save puts the text back as the file has it, so edits let go never show as if saved.
Choosing the folder search results show the items of moves the pane too, from the results to the folder: it asks the same.
Cancel leaves the pane, the file and its edits as they were, and the sidebar's row goes back to the folder on screen.
A Viewer view following the other pane isn't asked about when that pane goes elsewhere: its own pane hasn't moved, and Follow asks only once it brings another file.

### It knows its file by what it is, not by its path

Renamed or moved, by this app or another, the file is shown, watched and saved where it went, its edits kept, and the selection follows it where the list shows it;
moved out of the folder, it has left, as a file moved to the Trash leaves, the next file taking its place.
What Browsey itself renames or moves it follows by the write, on any disk;
what another app does, only on a disk that tells which file is which ("What moves is followed by what is known, never by a guess" in [decisions.md](../../decisions.md)).
Moved to the Trash, or no longer to be found (deleted, moved to another disk, or renamed by another app on an exFAT or FAT32 disk), the file leaves the selection and the next takes its place.
With edits they stay, the viewer saying how it went, "was moved to the Trash" or "is no longer there", never "was deleted", which it can't know.
Save then asks first, then makes a new file where it was, the one in the Trash staying there, as the viewer says in those words.

### Read or Edit is remembered; Save is ⌘S

Read or Edit is remembered for the next file, and with each pane in a saved tab.
Save is ⌘S, only in the pane that shows the file, written beside the file and put in its place so it keeps its permissions, tags and dates.
Edited means the text differs from the file.

### Save doesn't replace a version written since the one the edits were made to, as far as the file's date tells

Just before the write, the file's date is compared with the one the viewer read, wrote, or showed changed with the bar.
A file written since that no watch told of (by another Mac, on a share) isn't replaced, the save says so and keeps the edits, and the bar then offers the edits or the file on disk, after which Save writes over it.
What the date can't tell is left: a write with the same date, a file whose date the viewer never knew, and one written in the moment between the look and the write.
A leave question answered Save after the file was written meanwhile, or came back, doesn't leave: the answer was about the version before, and the file stays with the bar that offers the edits or the file on disk.
A file that went and is put back goes only where nothing is now: another file there, or a link, even one that leads nowhere, is never replaced.

### Save is written off the main thread, so a disk that stops answering holds the save, never the app

A share or a USB drive, say: the save goes through `BlockingWork`, the text as it was when Save was pressed.
What is typed meanwhile stays an edit, measured against what was saved;
the edits count as unsaved until the save ends, so whatever would leave the file waits for it.
One save at a time: Save asked for again while one runs saves once it ends, if there are edits made since, and does nothing otherwise, without a beep, as a Save that did nothing during a save would leave what was typed meanwhile for a second press, and as the system's documents queue a save asked for during another.
After half a second the bar says "Saving…" in place of "Edited", Save dimmed unless there are edits made since;
a save that ends sooner changes nothing on screen but the edits it saved, so a quick one never flickers.
The file's watch is held back while the save runs, and the disk looked at once it ends, against what was written: the app's own write never raises the bar that says another app changed the file, nor takes the file it replaced for one gone.
Leaving (another file, another view or folder, Close Viewer, closing the pane, tab or window, quitting) waits for the save without a question, and goes on if it saved everything;
edits typed during it, or during the question's own Save, are asked about after, and so is a file in another pane or tab edited while a quit or a close waited;
one that fails keeps the file on screen with its alert, as the question's own Save does.
One question about edits is on screen in a window at a time: the other pane's file, asked to be left meanwhile, stays with its edits, as Cancel would leave it, rather than a second question over the first, which a click meant for the first might answer;
a pane waiting for its save holds up no question of the other pane's own, though Follow waits for both panes' questions and saves before it brings the follower another file.
No Quit Anyway: a quit waits until the disk answers or gives up, as what else is left waits.
Revert to Saved or Use Their Version chosen during a save goes back to the file as the save leaves it, once it ends.
A file Browsey renames or moves after the save wrote it is the file saved, under its new name.
One gone from its place when the save comes to write it (moved, renamed or deleted meanwhile) isn't written anew there, as a file that went is never put back unasked: the save says it couldn't, and the edits stay, to save where the file is now.

### The keyboard goes into the text when its pane is focused

A click anywhere in the viewer makes its pane active and gives it the keyboard.
In Read the arrows, Space, Home and End move the text, and Tab goes on to the next pane.
Esc in Edit goes to Read and Return in Read goes to Edit, what the next file opens in too ("A viewer's Read or Edit and Follow are the pane's");
Esc in Read goes back a level, out of the Viewer view to the view before where nothing else is open ("Esc goes back one level at a time").
With the keyboard in a find bar, Esc closes the bar only and gives the keyboard back to the text, in Edit and in Read, so Esc in the find bar never goes on to leave Edit too;
the next Esc is the viewer's.
With the bar open and the keyboard back in the text, Esc is the viewer's, as in TextEdit.
The match Return went to stays selected, so typing replaces it, drawn in the theme's color of a match until the selection moves (a selection made before the bar opened, the bar finding nothing since, keeps the color of a selection).
In Edit its line is marked as the caret's line is: a selection within one line marks its line, as otherwise after Esc the caret would seem lost, the match in the pale color of a selection with no caret and no line marked.

## The filmstrip

### The filmstrip shows the folder's items under the file shown

After the filter bar's choices and in the list's order, each with its tags at the top right of its place, whatever the place draws, on a dark backdrop as Preview Grid's.
The tags are on the strip, as under the picture they took room from it, and on the place's corner rather than the picture's, unlike Preview Grid, as a strip's places are small and side by side: the tags line up and cover less of each picture, as they already sat on a file's icon.
The file shown is ringed in the accent, the rest of the selection more lightly, and in Compare the select marked with a small "S";
a click selects as a list's does ("The strip is the list").
Every place shows its name on hover, whatever the captions show, as a name below or on top is often cut.

### Its previews are the Icons view's, from Quick Look

They are asked for only near the part of the strip on screen, so a folder of thousands costs what a screen of it does;
they are asked for as soon as the strip has its width, so they show the first time.
A filter changed brings back the files it hid with their previews kept, not checked again, as the list's views do, even through a filter that showed none of them;
the folder read again (a change in it, a tab come back), the strip checks its previews against the files once for that reading, the old ones shown until their checks answer.
A place whose preview is being checked again, or made at a new size, keeps the old one until the new one comes, and asks again if the strip is hidden before then;
shown again, the strip asks for its places' previews at once.
Hidden (turned off, or the bars hidden in full screen), it asks for no preview, and asks again for those of its places as it shows.
Opening the Viewer view asks for the strip's first previews ahead only while the strip is on, and takes them back if the view doesn't come up.

### It is one setting for every kind of file

Shown or hidden by the file's kind is confusing: shown at first, F or its button in the bar turns it off or on, and it stays so for whatever file shows.

### Up to 128 points, for now

So as not to take on the pictures' questions now.
At 128 points the Icons view's largest previews from Quick Look, 256 pixels, are as sharp as a Retina screen shows them, and nothing about the pictures changes;
past it they were drawn larger than they were made, and looked soft ([the record](../../records/filmstrip-pictures/README.md)).
A size kept larger, by a pane, a tab view or a folder's view, is read as 128.

### A step moves the strip only near an edge

It moves only when the file shown comes within two places of an edge, as far as keeps two beside it, gliding there (at once with Reduce Motion);
a new list opens with the file shown in its middle.

### It scrolls as Finder's Gallery strip does

A sideways swipe or ⇧ and the wheel move it, and an up or down swipe moves it only by its sideways drift, as AppKit gives it, slowly and back and forth.
Not built: turning up and down into sideways, as the Compact List does, as it would differ from Finder ([behavior-not-built.md](../../records/behavior-not-built.md)).

### It has a size and captions of its own

Its top edge dragged sizes its places from 48 to 128 points, 64 at first, a point for a point dragged, drawn at each size as it goes.
The status bar says "Filmstrip: 96 pt" in place of the file's status as it goes and for a moment after, as a view's size shows while its slider moves;
⌘+ and ⌘− stay the file's zoom.
Its captions are the name alone, below each place: None at first, One Line (cut in the middle as Finder cuts a name, the strip a line taller) or Two Lines (wrapped, the second cut in the middle as Finder does, the strip two lines taller).
They are in a preview view's colors (the theme's text, light over grey or black) and a size smaller, a selected item's name on the accent's pill as a preview view's is, as the secondary color was too washed out.
A name takes the place's width and most of the gaps beside it, the pill reaching 3 points past it, two selected side by side keeping their pills apart;
a name has as much room under it as above it.
View ▸ Captions ▸ Filmstrip, the status bar's options and the toolbar's view menu choose them in the Viewer view, under a Filmstrip heading after the Viewer's own captions, dimmed in the other views.
Not built: names on top, white on a fade at the picture's foot, as on a strip's small places they can't be read.

### Its size and captions are the pane's, as the Viewer's other options are

Kept with its tab and at quit, taken by a pane opened from it, the app's as set last, and kept by a folder's view and a tab view on a line of their own.
That line, Filmstrip, holds its size (which can be typed) and its captions together, after the Viewer's Captions, a line of its own rather than sharing the Captions line, though the popover grows by a line.

### It runs along the bottom or down the right side

On Right puts it down the Viewer's right side, under its bar and over the status bar, the file shown left of it.
A wide pane's landscape picture keeps more of its height, and names under its places make each place's step down the strip longer rather than the strip wider.
A narrower pane loses by it, so At Bottom stays the first, as Finder's Gallery has it, and each pane has its own ([behavior-measurements.md](../../records/behavior-measurements.md)).
Not the left, where the folder tree is.
On the right its left edge sizes it as its top edge does at the bottom, a point for a point dragged toward the picture;
an up or down swipe scrolls it, as a sideways one scrolls it at the bottom;
in full screen it shows as the pointer nears the right.
← and → step whichever side it is on: ↑ and ↓ stay the file's own movement (a picture zoomed, a PDF, text, a presentation's slides), which stepping files would have taken from them.
Chosen under the Filmstrip heading of the status bar's options and the toolbar's view menu (At Bottom, On Right, after its names), in the Viewer's ⋯ menu after Filmstrip, and from the command palette (Filmstrip at Bottom, Filmstrip on Right).
No menu bar item, as a side is no caption and the View menu has nothing else of the strip's.
No key at first;
Settings → Shortcuts can give them one.
The pane's, as its size and captions are: part of its look, kept with its tab and at quit, taken by a pane opened from it, the app's as set last, and kept by a folder's view and a tab view on the Filmstrip line, under its size and names.

## Right-click menus

### Right-click menus in the Viewer are the list's

They are reused rather than built again for the Viewer.
The strip follows the list's rules in every layout: on a selected item, the menu is for the selection;
on another, for that item, selected first;
on its empty part, the list's background menu (New Folder, Paste, View As, Sort By).
The large area has the list's item menu for the item under the pointer: in one file, the selection's lead, so the menu is for the selection when the lead is selected with others, Compare's and several shown's too.
With no item shown (nothing selected, a folder with nothing in it), a right-click on the large area gives the folder's menu, as a list's empty part does.
Above the item menu, the viewer's own items for what it shows: Compare's moves (Make Select over the candidate, Swap over either), Rotate Left and Right over a picture, with their keys.
Left out is Open in Viewer, as the Viewer shows the items already;
New Folder with Selection names its folder in the Rename dialog.
The zoom and the viewer's tools stay in the Picture menu and ⋯.
Copy Image is Copy Contents, which names it so for a picture (⇧⌘C in the list), and the turns are R and ⇧R's;
no command was added.
Reveal in Folder switches to the view before, the item selected;
Move to Trash goes on to the next file, as ⌘⌫ does, and isn't offered where ⌘⌫ wouldn't take it;
Rename asks for the name in a dialog;
Duplicate puts the copy beside the file.

### Over a selection in the file shown, one Copy leads the menu, named for what it copies

Copy Selected Text over text being read, Markdown's Preview, an HTML page, a PDF, a Quick Look document or Live Text;
Copy Selected Rows over a table's or a tree's rows;
Copy Selected Area over Select Area's area, Zoom to Area after it.
The list's Copy is named Copy File beside it, as Copy Text and Copy Image below it are the file's contents, and another plain Copy in that menu would confuse;
Edit ▸ Copy and ⌘C keep the name Copy.
None of the system's own items for a selection (Look Up, Translate, Search with Google, Speech, Share).
Text being edited has Cut, Copy, Paste and Select All above the file's menu (none of the system's Look Up, Translate, Search with Google, Font, Spelling, Substitutions, Transformations, Speech, Share or Services), the file's own Cut and Copy named Cut File and Copy File beside them;
a movie, an HTML or SVG Preview and a Quick Look preview have the list's menu in place of their own, the viewer taking the keyboard first.

### The keys shown are those that would act there and then on the same items

As the menu bar's: over the selection, Compare's and several shown's too, as the keys act on it;
⌘C beside Copy where it copies the files (a picture, several shown, a card, text being read with nothing selected in it), none where text, a PDF's selection or a field takes ⌘C;
⌘X beside Cut;
R and ⇧R beside the turns;
no ↩ beside Rename, as Return in the Viewer is the file's (File ▸ Rename shows F2 there).
Paste into Folder shows no ⌘V, as ⌘V pastes into the folder on screen, not the one right-clicked.

## Trash, zoom and Space

### ⌘⌫ moves the selection to the Trash and goes on to the next file

On the selection, Compare's and several shown's too;
the last file goes and the one before it shows.
Undo brings it back.
Edits not saved are asked about first.

### The next file of a kind opens at the zoom the one before was given (a number, or Fit)

Stepping through a folder of PDFs, pictures or documents, with Next Item or a viewer following the list, keeps a chosen scale (⌘+, ⌘−, a pinch, ⌘0, or a preset / ⌃Z to a percentage), each kind its own.
Going back to Fit (⌘9, Z, or the second press of any preset or ⌃Z) clears the kept scale so the next file opens as its kind opens (for pictures, a large picture shrunk to fit and a small picture at its real size — never carrying an enlarged Fit to the next picture).
A viewer opened anew starts as a file opens.

### A picture zoomed in opens on the same part as the one before

So two similar pictures can be compared quickly around the same area: the middle of what showed, as a share of the picture's width and height, upright, as near as the new picture's edges allow.
A point of a picture shown turned is taken back to where it is on the picture upright, as the next one opens upright.
A picture of another size or shape shows the same part of the scene, as Compare lines two pictures up.
Fitted, or as it opened, the next opens whole;
the zoom itself is kept as a scale, not a share.

### Space is the file's while it has the keyboard

It scrolls a PDF, a document or a picture and plays a movie, never the selection's Open in Viewer or Quick Look.

### Space opens the selected file in the viewer

It chooses the Viewer view, as ⌘6 does;
⌘Y is Quick Look, which shows the selection in the Viewer as in a list, Space staying the file's there.
The viewer shows what Quick Look shows and more (it draws a Word document, a presentation or a movie the system can't play with Quick Look's own preview), with the keyboard, the page keys and zoom.
Quick Look isn't its fallback on folders: the Viewer shows them as it shows any selection, and nothing selected says so.
Several items selected: "The Viewer shows the selection" above.
Settings → Shortcuts can give Space back to Quick Look, and no other command can have it.
