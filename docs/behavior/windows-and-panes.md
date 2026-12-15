# Windows, tabs, panes and menus: how they work

Two panes, tabs, saved views, the toolbar, the menus and their keys, Back and Forward, the sidebar and Settings.

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../decisions.md).

## Two panes

- **A tab can show two panes side by side.**
  Each pane has its own folder, history, view, order, Folders First, filter, search and selection;
  the toolbar, the tree, the Info panel and the commands follow the active pane.
  Panes are side by side only.
  - **The tab keeps one tree for both panes**: it follows the active pane, marks the folders both panes show, and each pane has it start where it had it: a pane switch takes the tree back to where it started for that pane while the pane's folder is inside it, and a new pane starts with the tab's, as the bar under the tree names the active pane's place.
    ⌥-click or ⌥Return in it opens a folder in the other pane, which stays inactive.
  - **Hidden Files is the tab's, not a pane's.**
    The tree is the tab's and would otherwise change at each pane switch, and hidden items are wanted for what is being done in the tab (a `.git`, a `.env`), as Finder's ⇧⌘. is one setting too.
    Turning it on or off keeps each pane's selection and scroll, but for a hidden item that goes, as after a Refresh.
    A tab saved while each pane had its own takes its active pane's.
  - **Two Panes (⌘\\) opens the second pane where it was last closed in the tab, or else as a copy of the active pane**, and closes the pane that isn't active.
    Coming back where it was is wanted for going back and forth between two places.
    A copy has the active pane's folder, view, order, Folders First, sizes, filter mode, selection and scroll, and Back and Forward with the places they go back to, as Duplicate Tab copies a tab;
    what is typed stays behind.
    Go ▸ Show This Folder in Other Pane opens the same copy while the tab has one pane.
  - **Duplicate Pane always opens the copy**, and with two panes puts it in place of the other one, on its side and at its width.
    From one pane the copy opens with the room shared evenly, not where the divider was for the pane closed last;
    the pane it replaces is asked about its edits first;
    a pane in the Viewer view is copied in it, as any view is, going back to the view that pane goes back to.
    It has no key to begin with, as it is used too rarely to keep a key a slip of ⌥ away from Two Panes';
    Settings → Shortcuts can give it one.
    It is an item of its own, as an item that only ⌥ shows is hard to find.
    Its toolbar button is in Customize Toolbar only.
  - **The divider between the panes moves with the pointer only**: a drag, and a double-click to share the room evenly.
    It takes no keyboard and is no stop in the Tab order, as Finder's split views aren't;
    the tree's and the Info panel's resizers do take ← and →.
  - **Copy and Move to Other Pane are ⌃⌥C / F5 and ⌃⌥M / F6**, with ⌃⌥C and ⌃⌥M in the Edit menu and F5 and F6 kept as alternates handled by the window.
    On most Mac keyboards F5 and F6 need fn, so ⌃⌥C and ⌃⌥M work without it.
    They sit in the Edit menu in a group of their own after Cut, Copy and Paste, as AppKit lets an item with ⇧ take the press of the same key without it, should anyone give them ⇧⌘ keys.
    Not built: ⇧⌘C and ⇧⌘X for them, as ⇧⌘X a key away from ⌘X would move files at once.
    They do nothing with both panes on one folder (the menu dims them, and the keys do nothing alike) and are dimmed while the other pane shows the Trash;
    Go to Other Pane's Folder is not, as going there writes nothing, nor while the other pane shows search results.
  - **Open in New Tab is ⌃⌘↓, Open in Other Pane ⌥⌘↓ and Swap Panes ⌘U.**
    A swap keeps the active pane active, on the other side, and the keyboard where it was.
    Tab walks the tree, the left pane and the right pane in that order (⇧Tab back; a hidden tree is left out).
  - **View ▸ Panes ▸ Close Other Pane closes the pane that isn't active**, its file's edits asked about first, the active one kept on its side's place as the only pane;
    dimmed with one pane, and with no key until one is given in Settings → Shortcuts.
    Two Panes (⌘\\) closes the same pane, but opens a second one with one pane.
  - **The right-click menus have one Other Pane submenu while the tab shows two panes**, an item that can't run now dimmed, not hidden, so the submenu keeps its shape.
    A folder in the tree or the favorites has Open in Other Pane itself.
    With one pane, the right-click menus have Open in Other Pane, which opens the second: for a folder of the tree or the favorites, and for one folder or one file of a list, the file shown there in its Viewer view ("Follow links a Viewer view to the other pane" in [views.md](views.md));
    an app or an alias too, as its key takes them.
  - **When a copy, a move or a drag ends, both panes are read at once**, rather than the one not active waiting for the folder watch, and what arrived is selected in the pane that shows it.
    A drag from one pane onto the other's list goes into the folder it shows, search results included, and the pane that takes it becomes active.
  - **New Window and New Tab open with one pane**;
    Duplicate Tab, Reopen Closed Tab, Move Tab to New Window and Merge All Windows keep both.
  - **Merge All Windows leaves a window with a file edited and not saved where it is, and says so**: a notification, "A window with unsaved changes wasn't merged" ("2 windows with unsaved changes weren't merged"), as a beep alone would say only that something went wrong.
  - **A new tab is where you are**: New Tab and New Window open on the active pane's folder with its selection, the item leading it, and its scroll, in every view, and in the Viewer on the same file, Markdown as its Preview or its source as there;
    a second pane opened as a copy of the active one (⌘\ with none to bring back, Duplicate Pane) does the same.
  - **Settings → General ▸ New windows and tabs open in: Current Folder (at first), Home or Other…**, as Finder's "New Finder windows show": the folder New Tab, the tab bar's +, and New Window open on, in a window, from the Dock's menu, while Settings has the keyboard, and with no window open (a click on the Dock icon, a second launch).
    Current Folder is the new tab above; with no window open, the tab that was in front in the window closed last.
    Home and a folder chosen with Other… open a new tab or window on that folder with the pane's view, as a folder opened in a new tab or window does, the folder's own view and Close the Viewer when opening another folder taking it from there, and the tab view for new tabs after them;
    from that folder itself, as Current Folder.
    A window opened with none open keeps the place, size and panels of the window closed last.
    Other… shows the folder chosen by name above it, and keeps it while another choice is made; Cancel changes nothing.
    A chosen folder that is gone (deleted, on a disk not connected) opens the home folder, in a new tab as in a new window, with no message, rather than the nearest folder above it, which for a disk is `/Volumes` (the owner, 2026-12-14: "Yes, open Home"): nothing reads the disk before the tab opens.
    One value for the whole app, not each pane's (the owner, 2026-12-14: "an app wide value"), as it is where a pane starts, not how it shows its folder.
    Opening the app is "Reopen windows and tabs when Browsey starts": on, its windows and tabs come back; off, one window in the home folder, whatever this says.
    Why: the Viewer shows the selection, so a new tab from it on nothing selected would come up empty;
    and switching views already keeps the selection and scroll, so a new tab in the same view keeps them too.
    Left behind: Back and Forward (a history of its own, as in Finder and browsers; Duplicate Tab copies it), the filter bar ("a new tab or window starts without" in [names-and-search.md](names-and-search.md)), a name typed and a search (over search results, the folder opens with nothing selected and at the top), a file being edited (it opens read), Follow (one pane has nothing to follow) and the second pane.
    A tab view new tabs open with still applies once the folder is read;
    a tab or window opened on another folder (Open in New Tab, Open in New Window) starts with nothing selected, as any folder opened does, and so do a window view's tabs, a saved layout rather than where you are.
    A saved tab keeps its second pane, the active pane and the divider in optional fields, so a file from before panes reads as one pane.
  - **When a disk is ejected, a pane showing it goes Home**, and the tab closes only when every pane of it was on that disk;
    a tab whose tree alone was rooted there stays, with the tree at Home.
  - Closing the other pane changes nothing of the active one.
    Return acts in the list that has the keyboard, the other pane's too after a right-click there.
- **A line along the top of the active pane says where the keyboard is**, with one pane as with two: the accent with a narrow glow while the pane has the keyboard, the accent at 45% with no glow while the keyboard is elsewhere in the window, grey while the window is in the background.
  It follows the same signal as the selection, so the two always agree, and it shows where the keyboard is with nothing selected.
  It stays on the active pane while the sidebar has the keyboard, as the tree drives that pane.
  What is drawn under it starts 10 pt below the pane's top (`DesignTokens.paneContentTop`).
  Not built: a border or focus ring round the pane, as the drop target's ring is one already.

## Tabs and closing

- **⌘W closes the pane it is in first**.
  In a tab with two panes, File ▸ Close Pane (⌘W) closes the active pane and the other takes the whole width;
  with one pane the same item is Close Tab, and on the last tab it closes the window.
  Close Tab (⌥⌘W), the tab's close button and the window's close the tab with both its panes.
  Closing the innermost thing first is what ⌘W does one level up and in apps with independent splits;
  the cost is a second press to close a tab with two panes.
  - A key chosen for Close Tab before stays Close Tab's, ⌘W too;
    otherwise Close Pane has ⌘W, whatever other keys Close Tab has, or none, so giving ⌥⌘W to another command never takes ⌘W off Close Pane.
    Settings → Shortcuts says under each what it closes.
  - A rename being typed or a dialog open holds ⌘W.
    With Settings or Help in front the item reads Close Tab, as ⌘W closes that window.
  - The Viewer view is no level of its own: ⌘W there closes the pane as in any view, after asking about edits not saved.
- **A closed tab or pane comes back as it was**.
  Reopen Closed Tab (⇧⌘T) brings back each pane's folder, view, order, sizes, filters, selection and scroll, its Back and Forward with the place in each folder of the history, the tree, the two panes and the divider, and where the tab was in the row.
  A pane closed with ⌘W or ⌘\\ comes back with ⌘\\ the same way.
  - A search showing as it closed doesn't come back, as it would run again, nor a read error that was on screen.
  - A pane closed inside a tab is not part of the tab: the tab reopened has none to bring back, so ⌘\\ in it opens a copy of the active pane, as in a new tab.
  - Duplicate Tab carries the second pane's selection, filters and scroll too, as it does the first pane's.
  - Neither closed tabs nor closed panes are kept between launches: a launch brings back what was open at quit, and what was closed was put away.
- **A tab dropped into a window that already has 25 goes back out** into a window of its own, with the tab-limit notice.
  The session save cuts at 25.

## Changes made outside the app

- **The folder each window shows in front is watched**, so what another app, Terminal or a download changes there shows without a refresh.
  A tab at the back isn't watched: it reads its folder again when it comes back, compares it with what it showed, item by item, by date and size, and draws again and checks the previews of only what changed.
  The rows found changed have their details (size, dates, permissions) and tags read again, and a picture's stars are read again when its sidecar's date or size changed.
  Found changed means the item itself, its dates (Date Added among them), size, kind, permissions or tags, and its group's date or first tag between listings grouped alike (by Date Taken, in the same time zone), never what was read with it for an order or other groups, so a new order leaves the details be; an item listed again whose details were read before (a hidden file shown again) is read again, and so is a link's, which has no date of its own.
  The tags read of the rows are read again too, as the rows on screen ask: a tag renamed in another app keeps its color, which is all the listing can tell.
  A selected item the filter showed before the read and hides after it is no longer selected, as when a watch names it; one selected outside the filter on purpose and unchanged stays.
  Search results over the folder keep it so too: its rows found changed show their new details as the results close.
- **A window that can't be seen stops watching after 1.5 s**: hidden with the app, minimized, or covered whole by other windows (`WindowWatchVisibility`).
  The grace period lets a Space switch, Mission Control or a tab dragged between windows pass without stopping anything.
  The Trash isn't paused, as its watch is one on each disk's Trash, which can't all say when they run again, nor is a window whose tab a floating Info panel describes while that panel can be seen.
  - Paused, the folder's listing kept for a few seconds is let go of when no other window still watches it, or when a change was waiting to be told, so another window opening it meanwhile reads the disk.
- **A window coming back reads its folders as a tab coming back does.**
  Once each front pane's watch runs again, that folder's kept listing is let go of and the folder is read again and compared with what the pane shows, item by item: a file edited in place is found by its date and size, and only what changed is drawn again, has its details read again and has its preview checked.
  ⌘R reads everything again, the details of every item included.
  The read waits for the watch to run, so nothing changed in between is missed, and it waits, as any change from outside does, while a dialog, a menu, a drag, a rename or a file operation holds the pane's changes.
  - A navigation to another folder under way as the watch runs drops the read; if that navigation fails, the pane reads its folder once the navigations settle, keeping on screen the message saying why the other folder didn't open.
    A read of the folder begun after the watch asked, by a change from outside or a navigation that shows the folder, takes the place of that read.
  - A tab of the window that was at the back while it was paused reads its folder when it comes to the front, as any tab does.
- **Any use of a paused window resumes it at once**, in case the system didn't say the window can be seen again: the window coming to the front, a click, a scroll, a key, a drag coming over it, and Refresh.
  Each is a single look at whether the window is paused, and does nothing more unless it is; resuming then goes as the window coming back into view does.
- **Refresh (⌘R) reads everything again**, in a window paused or not: the listings kept are thrown away, every row's details are read again and every preview is checked against its file.

## Saved views: tab views and window views

- **A tab's settings and a window's tabs are saved by name as tab views and window views, beside folder views**.
  One menu of its own, Layout, after View, holds the three: Folder View's items, then Tab Views, then Window Views, each under a heading;
  past the first five tab views, the ones that can have keys, the rest are in More Tab Views.
  Window views are in two submenus, each listing them all: Open Window View, in a new window, and Open Window View in This Window, in place of this one, each item with its own key or none.
  The two show once a window view is saved.
  Open Window View in This Window's items are dimmed where Save Window View… is (no explorer window has the keyboard, or a sheet or dialog holds it), as nothing could be replaced there.
  Not built: the window view and its "in This Window" as one item, with ⌥ showing the other, as AppKit swaps two items only while their keys differ by ⌥ alone: a key given to one and not the other split them into two items, and ⌥ with the first's key then did nothing.
  One window, Views, lists them.
  The menu is Layout, one word as View and Window beside it.
  The plan, with the tests behind it, is [plans/tab-and-window-views.md](../plans/tab-and-window-views.md).
  - **A tab view keeps only what is checked, and applies once to the tab you are in** (Layout ▸ Save Tab View…, the Tab View Options sheet).
    One or two panes, the divider (even, a share between 20% and 80% as now or typed, or the left pane's width now), hidden files, and for each pane its folder, the view it starts in, its grouping, order and Folders First (one each for the pane, in every view, as a pane carries them), each view's own options apart (the icon size; the List's columns, their order and widths; the Compact List's column width; each preview view's size, captions, background and sidecar files; and the Viewer's background, sidecar files, Read or Edit, Follow, picture tools, pointer tool and RAW files, each line apart), and its search results' view, all of it under one Search View checkbox with no setting of it apart (Search View, as Search Results would read as the results themselves).
    What isn't checked comes from the tab, its folders included.
    Panes not kept: it is for the active pane.
    With one pane kept, Forget the Second Pane has the tab forget everything it keeps of the second pane closed (its folder, history, view, selection and filters, its Viewer view, and where the divider was), so Two Panes opens a new one, the room shared evenly, instead of bringing back the one a two-pane tab had.
    One pane keeps the active pane and closes the other, as Two Panes does;
    a Viewer view that followed the closed pane is then a pane in the Viewer view on its own selection.
    A pane closed with a file's edits not saved asks first.
    Starts In can be Viewer, the sixth view, with the view it closes to beside it (Closes To): any pane, one, either of two or both, starts with the Viewer as its view, as ⌘6 makes it, closing to that view, which the rest of what the tab view keeps for the pane is for.
    So a pane can start in the Viewer closing to Icons, and its view, order and options show once the Viewer is left.
    The Viewer goes on into a folder that keeps another view, as it does however it came.
    A tab view saved in the Viewer, however it came, starts in it, closing to the view the pane goes back to;
    one saved while a folder's own Viewer is closed for now keeps the view showing.
    A tab view saved with the older Opens the Viewer checkbox reads as starting in the Viewer, closing to the view it kept, or, kept with none, to the view the pane has as it is edited.
    With Follow on and two panes, its Viewer view follows what the other pane selects, as Open in Other Pane links it;
    one pane follows the other at most, so where both would, the one that isn't active does;
    otherwise it shows its own pane's selection, a file of it selected where none is, as the Viewer shows a file while there is one.
    A tab view keeps whether its Viewer view followed, and one that keeps Viewer as the view doesn't take away a Viewer view that follows;
    a tab view applied over a Viewer view with edits not saved asks first, and one that turns Follow on over edits too.
    Read or Edit and Follow are the pane's own ("A viewer's Read or Edit and Follow are the pane's" in [views.md](views.md)): a tab view sets them for the Viewer view it opens and for any opened in the pane after, except where a folder's view keeps the Viewer's Read or Edit, which wins while it shows that folder;
    a tab view sees and keeps the pane's own, not the folder's.
    The text's size, Wrap Lines and Line Numbers are the pane's own too ("The text's size, Wrap Lines and Line Numbers are each pane's" in [views.md](views.md)): Tab View Options has a Text line for them under the Viewer's, as Follow's, a pop-up of sizes and a pull-down ticking Wrap Lines and Line Numbers, kept together where checked, and one saved before keeps none.
    The folder tree and the Info panel are the window's, so a tab view doesn't keep them.
  - **Applied, it does what the commands would**: Two Panes opens or closes the second pane as ⌘\ does;
    a folder kept is a step of Back;
    a setting kept is the pane's, as one chosen in the View menu (columns, widths and sizes the pane's, and the app's from then on; a search results view kept shows at once on results the pane shows).
    A folder that is gone opens the nearest one above, with a notice.
    Nothing stays linked: no item is checked, and a tab doesn't take later changes of the tab view.
  - **A tab view leaves folder views alone**.
    A folder with a view of its own shows it over what a tab view gave the pane, as in any pane.
    Not built: a choice in each pane of whether the folder's view or the tab view comes first, as it held only in the folder the pane was on yet read as lasting, and changing the folder's own view covers the case.
    A tab view saved with such a choice reads without it.
  - **A window view is a number of tabs, what each opens with (the settings it keeps of its own, a tab view, or nothing), the tab in front, and, if checked, the window's size (as now, typed between the smallest an explorer window can be and the screen's room, Maximized, or Full Screen), folder tree and Info panel.**
    A size kept on a larger screen is held to the room of the screen it opens on.
    It refers to its tab views by name, so a tab view changed shows in every window view that uses it;
    one removed leaves its tabs plain new tabs, and asks first, naming them.
    A tab's own settings are kept in the window view alone, as a tab view keeps them, and no tab view is made for them.
    Each tab starts as a new tab from the pane you are in, then takes its tab view or its own settings as it is first shown, a folder that is gone opening the nearest folder above it, with the notice a tab view gives.
    A tab not shown yet is saved and edited as it will be (Save Window View…, Edit…), and what it waits to take is kept with it at quit (`keepsWaiting` in the tab's saved state), however many times the app quits before it is clicked: brought back unread, it takes it as it is first shown.
    Merge All Windows and Move Tab to New Window hand it over waiting; a new window started from the tab doesn't take it.
    Until it is shown, its title, its tooltip and its name in the Window menu are the folders it opens ("Beta | Alpha" for two panes), not the one it starts on.
    Clicked, it reads that one first, then stops waiting and goes on to its own; until each pane is there, the title names the folder that pane goes to (the one above a folder that is gone), and only the title (`BrowserPane.arrivingFolder`): another navigation of the pane, by any way, or its own ending without arriving, ends it.
    A quit in that moment saves the tab as it is then, as nothing waits any more.
    In `app-state.json` a tab's own settings are kept apart, under `windowViewTabs` by window view, the tab `null` in its window view's `tabs`: 3.1 and 3.2, which read a tab only as a tab view's id, open it as a plain new tab and write the apart ones back as they read them.
    Reading puts each back where its tab is `null` still; one for a tab or a window view an earlier release changed in between is dropped at the next write.
    It opens in a new window, or, from Open Window View in This Window, in place of this one.
  - **A tab view can be the one new tabs open with** (the Views window's Tab Views pane, None by default): New Tab and New Window take it once their tab is ready, New Window wherever it is chosen (in a window, from the Dock's menu, while Settings has the keyboard, with no window open).
    With no window open New Window's tab is the one that was in front in the window closed last, with one pane, at that window's place and size, on the folder New windows and tabs open in names if it names one, and it takes the new-tab view as any new tab;
    a click on the Dock icon with no window open, and a second launch then, open the same.
    A place of the Go menu chosen with no window open brings that tab back as it was and goes to the place: a tab opened for a folder.
    Duplicate Tab, Reopen Closed Tab, Move Tab to New Window, a window view's tabs, windows at launch and a tab opened for a folder don't.
  - **Keys: ⌥⌘1 to ⌥⌘5 apply tab views 1 to 5;
    the window views have none to begin with**, as a whole window is opened from a view far less often than a tab is given one.
    The keys go by the list's order, and Settings → Shortcuts gives the first five window views theirs.
    "In This Window" has none to begin with either, and its key is its own: nothing gives it the window view's key with ⌥.
    Not built: ⇧⌘1 to ⇧⌘5, as ⇧⌘3, ⇧⌘4 and ⇧⌘5 are macOS's screenshot keys.
  - **The Views window** has Settings' layout: a toolbar of Folder Views, Tab Views and Window Views, its title the pane's.
    Folder Views is the Folder Views window as it was.
    Tab Views and Window Views list each by name with its key and what it keeps: drag to reorder (the first five can be given keys in Settings → Shortcuts), double-click to rename, Apply or Open, Edit…, Duplicate, Remove (which doesn't ask, but for a tab view in use) and Remove All… (which asks).
    Several rows can be selected: Duplicate copies each after its own, a drag moves them together in their order, and Remove (and ⌫) takes them all;
    Apply or Open, Edit… and a rename act on one alone, and are dimmed for several.
    Settings lists nothing of them.
  - **The sheets' Name is AppKit's combo box**: typed, or a saved view chosen from its list to save over it, which asks whether to load that one's settings into the sheet or keep the sheet's and save them in its place.
    A name counts as chosen only once the list closes on it.
  - **Tab View Options and Window View Options have a sidebar, and keep one height**.
    The Name is in the header;
    the sidebar lists the parts (for a tab view: Tab, then each pane's Folder, View and Search Results, under Left Pane and Right Pane, The Pane or The Active Pane; for a window view: Tabs and Window), and one part's rows show beside it, as Xcode's scheme editor does.
  - **Window View Options' tabs: each tab's pop-up offers As It Is Now, Its Own Settings, None (a plain new tab), then the tab views**.
    As It Is Now is the window's tab at that place with every row of Tab View Options checked: the panes, the divider (with two), hidden files, and in each pane its folder, every setting and line of every view, Follow, Text, search results and filters.
    Saving from a window starts every tab As It Is Now; the tab view applied to a tab earlier isn't offered for it, as the tab may have changed since.
    As It Is Now is offered for each tab the window has, the window the sheet is over when a window view is edited; Its Own Settings where the tab keeps settings that aren't the tab as it is now (a window view's being edited, or Edit…'s), kept while another choice is made, until the tab is taken away.
    Edit… beside each tab, dimmed unless the tab keeps its own settings, opens Tab View Options over the sheet for them, over the window's tab at that place: no Name and no All Tab Views…, its button Done, dimmed while it keeps nothing.
    Done puts what it keeps in the tab, Cancel nothing; nothing is saved until Window View Options' Save, and nothing is added to Tab Views.
    The list of window views names such a tab by its folders ("1: Pictures, Desktop"), "its own settings" where it keeps none.
    A pane's View has Starts In, with Closes To beside it where it is the Viewer (each name over its pop-up, as Folder View Options' View);
    In Every View (Group By, Sort By, Folders First);
    and Each View's Options, as Folder View Options has them, one view at a time so the page isn't too tall.
    The view is chosen by its icon in a bar of the six (Icons, List, Compact List, Preview Grid, Preview Rows, Viewer), each with a check while its options are all kept and a dash while some are, whatever the view it starts in.
    The chosen view's checkbox ("Stays as the pane has it" beside it while none are kept) and its lines show, each line with a checkbox of its own where the view has more than one;
    the view chosen at first is the one the pane starts in.
    A checkbox over them keeps every line of every view or none, as in Folder View Options.
    The page is as tall whichever view shows.
    **Each preview view's lines**: Size, Captions (what, then where: two pop-ups), Background and Sidecar Files, each kept on its own, in the order the toolbar's view menu and the status bar list them.
    **The Viewer's lines**, in one place as in Folder View Options rather than split over two parts: Background, Sidecar Files, Read or Edit, Follow and Picture Tools (one pull-down, as Folder View Options has it), each kept on its own by a checkbox of its own.
    Follow is the one line Folder View Options hasn't.
    A new tab view from a pane in the Viewer keeps all five to begin with.
    Its Folder has the folder and Filters, the pane's filter bar kept whole: shown or hidden and what is chosen in it, an empty bar taking a pane's filters off.
    Every value starts at what the pane has now, or at what the tab view being edited keeps;
    Columns names the columns, "as this pane has them now" or "as saved".
    **The sheet shows everything a tab view sets**: no value is kept without a row of its own.
    Left out because a tab view doesn't set them: the app's own settings (Use More Memory for Speed, the opening rules, the tag keys) and the moment's state (the selection, the scroll, the zoom).
  - **The sheets are made once**: every control exists from the start, and a change shows itself in the controls it touches;
    a row that doesn't apply is hidden or dimmed, never made again, so a field keeps what is typed and the keyboard stays where it is.
    The sidebar's list alone is made again when the panes kept change, as its rows hold nothing typed.
    Tab goes from the Name to the sidebar, whose arrow keys choose the part, then along each row of the part shown, then down.
    A sheet taller than the window scrolls under its buttons.
  - **Names are unique ignoring case and how an accented letter is stored**, up to 80 characters;
    at most 20 of each are kept, as 50 was more than a menu can hold.
    Saving under a name another has saves over that one, which keeps its place and its id.
    A new one past the limit isn't saved, and a notice, Too Many Tab Views (or Window Views), says how many are kept and how to go on: remove one, or save over one by choosing its name;
    the sheet stays up under it, and its Manage Tab Views… (or Manage Window Views…) closes the sheet and opens the Views window.
    Duplicate past the limit adds nothing, and its notice says how many more copies fit.
  - Kept with the preferences in `app-state.json` (`tabViews`, `windowViews`, `newTabViewID`);
    a file's `workspaces` is no longer read and is dropped at the next write.

## Back, Forward and the sidebar

- **Back and Forward move the history before the folder is read**, so two quick Backs go two folders back;
  the hold menus do the same.
  While such a move hasn't arrived, the pane remembers where the folder on screen is in the history and puts the index back there when a folder is opened, a read in place starts, or the move fails with the old folder still on screen.
  Back doesn't follow a folder renamed since it was visited, and Quick Look does nothing of its own when the window's folder changes.
- **A click on a sidebar row opens its folder at once.**
  Nothing waits to see whether a second click follows;
  the second click of a double-click only opens or closes the folder's branch in the tree.
  With Expand Folders with a Single Click on (View ▸ Folder Tree, the options bar's panel), the first click already does both, and the second does nothing more.
  A click on a path bar segment still waits 250 ms, as a double-click there edits the path.
- **The tree opens down to a folder in one step.**
  The folders on the way that aren't read yet (every one of them when the folder is read again) are read first, then drawn together, so the tree never shows itself opening from its top a level at a time:
  a tab shown for the first time since launch, Go To a folder deep in a branch not yet open, a folder outside the tree's top, View ▸ Refresh.
  A folder on the way that can't be read shows why in that same draw, and the rest of the way still opens.
  On a slow disk nothing new shows in the tree until the last folder on the way is read.
  Showing each level as it came once a moment had passed was weighed and left out (2026-12-15): more code than so rare a case is worth.
  `SidebarModel.syncTree` does it; `refreshBranches` reads the tree's open branches again the same way.
- **Opening files: what a double-click and Return do is the app's, set apart for the file views and for Previews**.
  Settings → Files → Opening Files is a small grid, its columns Icons, List, Compact List and Previews, its rows Double-click a file (Open with Its App, or Show in Viewer) and Return (Rename, or Show in Viewer), and under it "Apps, folders, installers, disk images and scripts always open."
  At first a double-click opens a file in its app in the file views and shows it in the viewer in Previews, as a view of pictures is for looking at them, and Return renames in both, as Finder's does.
  The setting is the app's, not each pane's: how the app answers a key or a click is the same everywhere, as the keys are.
  - **What isn't content always opens**: Show in Viewer sends a file to the viewer only where the viewer shows its content ("The viewer shows a file's content, or a card" in [views.md](views.md));
    a folder or a browsable package goes in, an app launches, an installer, a disk image, an archive or a script opens, as Open does.
    Return set to Rename renames.
  - **⌥-double-click makes the other choice once**, between the viewer and the file's app, for a file the viewer shows;
    what always opens opens.
  - **The Viewer's filmstrip follows the preview views' column** for a double-click: a file the viewer shows stays shown under Show in Viewer, or opens in its app under Open with Its App ("A double-click in the strip on a file the viewer shows" in [views.md](views.md)).
    Return in the Viewer is its own: a card's button.
  - **A double-click on one of several selected items acts on them all**, as in Finder: Open with Its App opens them all, Show in Viewer shows the selection in the Viewer view from the one double-clicked ("Several items selected are stepped through as the selection" in [views.md](views.md)).
    The first click of the double-click narrowed the selection to the item clicked, as a click does;
    the second gives the selection back, the item leading.
  - ⌘O, ⌘↓ and the right-click menu's Open always open, whatever the setting.
  - **"Open" is no choice of Return**: Show in Viewer opens a folder, an app or what the viewer doesn't show, and shows the rest.
  - Edit is File ▸ Edit in… (⇧⌘E) and the file's context menu.
    A saved "Double-click a file to: Edit" is ignored.
- **An item opened from another app waits for the items given before it for 3 seconds at most**, so a disk that doesn't answer holds up only its own item.

## The folder tree's options

The plan they were built from, with the reasons for each and what was dropped, is [records/folder-tree.md](../records/folder-tree.md).

- **Six options, each on or off on its own, the app's**: Fold Folders You've Left and Shorten Long Folders are on at first;
  Pin Parent Folders While Scrolling, Button Back to Your Folder, Expand Folders with a Single Click, and Favorites in Their Own Section are off at first.
  They are the app's, not a window's or a tab's, as how the app answers a click is the same everywhere;
  what the tree shows stays the tab's: its root and its open and folded folders, kept as each tab and window is left.
  The options are saved;
  the open and folded folders aren't kept over a quit.
- **No Return to Home Automatically, and no pin to keep a folder open**: taking the tree back to Home by itself would move the whole tree, often under the click that opened a folder, and the pin was more clutter than it was worth.
  The root moves only for a folder outside it;
  Home in Locations, the home folder kept as a favorite, and Go ▸ Home root it at Home, and Use as Tree Root at the folder until one outside it opens.
  Another favorite in Home leaves the root where it is: rooting the tree at Home for each would be Return to Home Automatically, for favorites.
- **They are in an options bar at the sidebar's foot, View ▸ Folder Tree, and a toolbar item**, Folder Tree Options, in Customize Toolbar only.
  The bar is the status bar's height, its line one with the status bar's across the window.
  It names the tree's top, or the Trash while the folder on screen is in it: the tree, which doesn't show the Trash, stays where it was.
  It holds the root as a pop-up of the places in Locations, each opened as a click on its row there opens it, and Use "…" as Tree Root;
  Fold Folders You've Left and Shorten Long Folders as buttons, the two turned on and off most;
  and the button of the options panel, which has all of them.
- **A root change keeps the tree's open folders**, so Home comes back as it was left after a trip to the disk;
  a branch kept while the tree was elsewhere is read again when it comes back.
  Go ▸ Home with the tree already at Home keeps them too.
- **A branch folds after two moves away**, a move being any folder opened in the pane, so going back and forth doesn't fold and unfold.
  A favorite or a place in Locations reached by a step of the keyboard opens and leaves the tree's top where it is;
  a click on one roots the tree.
  Steps of the keyboard through the tree (the arrows, Page Up/Down, ⌘↑) aren't moves: they are looking around, and fold nothing;
  a click, and a folder opened any other way, is a move.
  The tree knows a step by its open request, which the window hands back with the folder.
  Never folded: a folder above the one on screen and above the other pane's folder;
  that folder itself folds by the same rule as the one on screen, so a folded row opened in the other pane (⌥-click) stays folded.
  A folder opened only to look in, never gone into, folds too, drawn as a closed row: with nothing inside to lose it is one, and keeping it out of folding would leave folders open for good.
  Opening a folder never opens or closes its own row: a folded or closed row stays so until a hand opens it, so nothing opens by itself;
  a folded row whose folder is opened keeps its trail.
  A folded row keeps the folders open inside it and a trail to the last one used, which a click opens, and ⌘↓ (Open Selected Item) on the row too, where Return stays opening and closing it;
  ← closes it and what it kept, and on a folded row drawn as a closed one (no trail, nothing open inside) also goes to its parent, as on a closed row.
  The trail is plain grey text, in a pill only under the pointer, and the chevron is a closed row's, in its color too: a closed row never has a trail, so the trail is the mark, where a doubled chevron would read as "skip ahead" and a pill at rest looks uneven.
  A click on the trail opens its folder, or that folder's parent when it is gone.
- **A long folder is one of more than 9 subfolders; on the path it shows one unbroken run of two on each side**, stretched for the folders open in it (folded ones too), those shown by hand and the other pane's way, with one "N more" above and one below;
  one folder left out is shown rather than counted.
  A click on "N more" shows its own folders only, until the folder is closed.
  "N more" is a row the arrow keys stop on: it opens nothing;
  → or Return shows its folders and goes on to the first, ← goes to its folder.
  A long folder has a run of its own: made two on each side of the way in when the way enters it, kept while the keyboard steps among the folders it shows, so nothing slides under the selection and the arrows reach "N more", and made again around the folder for a click (which shows the folders around the one clicked, once the tree tidies) and for a folder it doesn't show (typed, from the pane, Go);
  a folder it shows, reached any way but a click, keeps it.
  Opening a folder in a long folder shown whole (the one on screen) shortens it around that folder.
  The top of the tree, the home folder and a folder never been in list everything;
  so does the folder on screen, unless it was drawn short as it was opened: opening a folder doesn't change how its subfolders are listed, as it doesn't open or close its row.
  A folded row draws none of its subfolders, so it isn't drawn short: a folded long folder unfolded by a double-click lists everything.
- **A click or a key in the tree waits to tidy until the pointer or the keyboard leaves the tree**.
  A click opens and selects its folder at once, but nothing folds or shortens and no row moves while the pointer is on the tree: the rows are only added to, by the branch a click or double-click opens and the folders "N more" shows.
  A key in the tree waits in the same way, a click before it or not: the arrows, Page Up/Down, ⌘↑, Return, ⌘↓, Space and a name typed.
  It waits as rows moving around the pointer distract, even with the clicked row kept still.
  The tree tidies, folding and shortening as the moves made say, counted in the order they were made, once the pointer leaves the tree (after a drag or a menu holding the pointer has let it go) or the keyboard leaves the sidebar (Tab, a click in the file list, the path bar).
  There is no wait after the pointer leaves.
  The selected row stays where it is on screen, as far as the tree can scroll for it, the "Folders" label over the tree, which keeps its height while the tree waits, included;
  the rows that were in view slide to where they now are and those new to the view fade in, at once with Reduce Motion.
  A key keeps the tree waiting, a text typed in it too: while the tree is filtered it doesn't tidy at all, not even for the pointer leaving, so nothing folds under the filter, unless a click opened a row of it ("Typing in the tree filters it").
  Anything else tidies first: a folder opened any other way (the file list, the path bar, Go, Back and Forward, File ▸ Open), another pane, tab or window in front.
  While it waits, each folder opened is drawn as the folder on screen is, so the rows are only added to, and a hidden folder or a package listed for the way to the folder on screen stays listed;
  the tree is scrolled to the selection only for an arrow's step, not for rows coming or going around it, nor to a clicked row the tree's foot cuts.
  A chevron pressed, a "N more" clicked and a pinned parent clicked wait in the same way as a click on a row.
  A folder read again above the row last pressed, or a note under a row coming or going, doesn't move that row: the tree scrolls for it, as far as it can, with no room added.
  A branch closed near the foot of a scrolled tree still pulls the rows down, as the tree can't stay scrolled past its end;
  that is the hand's own change, not tidying.
  Not built: tidying only once the keyboard reaches the file list, as browsing the tree and then only looking at or scrolling the files would leave it untidy.
- **The button back to your folder is at the tree's right edge**, at most half its width, past where most names end.
- **Typing in the tree filters it** (the mock is `docs/mocks/tree-filter.html`).
  Typing with the keyboard in the tree starts it, as in the file list.
  A bar across the top of the tree shows it, the list's filter bar with the name typed alone (no Add to Filters and no menus of filters, for want of room): the text typed (no caret), how many rows match of those it looked through, a menu of Fuzzy and Contains, and a ✕ that ends it;
  red while nothing matches.
  It takes the place of the Folders label, or in the integrated layout sits over the list.
  ⌫ takes a letter back, ⌥⌫ a word, ⇧Space types a space.
  With folding and shortening hiding folders the tree knows, the filter shows every match at once.
  - **Fuzzy or Contains, from the bar's menu**, as in the list, Fuzzy at first.
    The tree is the tab's, so the choice is the tab's, saved with it and kept by Reopen Closed Tab and Duplicate Tab;
    a new tab or window starts with the mode chosen last in any tree.
    It is apart from the list's mode.
  - **It looks in the rows the tree lists, every "N more" opened.**
    At the first letter each "N more" shows its folders, and they are filtered with the rest;
    they stay shown when the filter is cleared or ended with Esc, and are shortened again only at the tree's next tidy (the pointer or the keyboard leaving the tree, or a folder opened another way).
    A folded row is matched by its own name only, drawn without its trail: it doesn't unfold, and what it keeps isn't looked in, as a folded row is a branch left on purpose.
    A closed folder's subfolders, never listed, aren't either;
    nothing is read from the disk for it.
    Go To finds the rest.
    In the integrated layout the favorites and the places in Locations are filtered with the folders, by their names, under their headings;
    the separate Favorites list, which hides nothing, keeps selecting the first name that starts with what is typed.
  - **Each match shows with the rows above it**, dimmed, at their indents, and the way to the folder on screen always shows, so the filter never hides where you are;
    with nothing matching, nothing is shown.
  - **The selection** goes to the nearest name from the row the keyboard is on down that starts with the text, then one that contains it, then the best fit, as in the list.
    ↑ and ↓ go through every row shown, the dimmed ones too;
    Home, End, Page Up and Page Down too.
  - **Nothing opens while typing or stepping with the arrows**, so the pane changes only when asked, where each letter would otherwise open a folder.
    The row the keyboard is on is drawn selected, and the folder on screen, where it is another row, as an inactive selection.
    Space opens the selected folder in the pane and keeps the filter: no move, as a step of the arrows.
    Return, →, ⌘↓ and File ▸ Open open it and end the filter, a move that waits to tidy as a key's does ("A click or a key in the tree waits to tidy");
    a favorite or a place opens as Return opens it.
    → also opens the folder's branch, as → opens a row drawn closed (a folded row opens with what it kept open), so its subfolders are there to go on into;
    Return and ⌘↓ leave the branch as it was.
    ← and ⌘↑ do nothing while filtering;
    ⌥Return opens the row in the other pane, ⌘-click in a new tab.
  - **A click opens its folder, and the filter stays while the pointer is on the tree**, so no row goes from under it;
    it ends, and the tree tidies, when the pointer or the keyboard leaves, unless the text was typed further or erased after the click: the keyboard has the filter again.
    Meanwhile the way to the folder that was on screen before the click stays shown, dimmed, so the rows are only added to.
    A click is a move.
    An ⌥-click opens the row in the other pane and leaves the keyboard's row as it was.
    A chevron, a heading or a double-click opens and closes nothing while filtering.
  - **Esc ends it on the folder on screen**, its row selected and kept where it was drawn, as far as the tree can scroll for it: the last one Space opened, whatever row the arrows reached since, or the one it started on.
    It counts no move and folds nothing.
    The filter also ends when the keyboard leaves the sidebar, when another folder is opened another way (the list, the path bar, Go, Back and Forward), and when another pane or tab comes in front;
    it isn't kept for a folder, as the list's typed name isn't.
  - While filtering, the pinned parents and the button back are hidden: the dimmed parents and your folder's way say the same.
  - **The window's commands act on the row drawn selected** (Copy, Copy Path, Open in Terminal, Use as Tree Root, Add to Favorites…): the filter's row, not the folder on screen.
    A press on the empty space of the filtered tree keeps the folder on screen, and the filter.
    The pointer on the filter's bar is on the tree.
    A favorite or a place opened from the filter by Space or a click leaves the tree's top where it is, as a step of the arrows onto one does, so no row moves under the filter.
    A long folder opened from the filter is short again once the tree tidies, as the tree would have drawn it.
- **Favorites and Locations in their own section look as they do in the tree**: the same headings, chevrons and indents;
  only the list they are in is their own.
- **Favorites are changed where they are shown**, as Finder's sidebar is: Add to Favorites, a drag to reorder, Remove from Favorites, and Change Icon… in a favorite's right-click menu.
  Where they show is Favorites in Their Own Section, among the folder tree's options.
  - **Change Icon… offers about 240 of the system's symbols** (SF Symbols), in groups of what they are about, each found by a word for it (its name, its symbol's name, words such as "pets" or "git");
    no icons of the app's own.
    They are a list kept in the app (`FavoriteSymbols`), which a new symbol joins in one line.
    What is typed is split into words as the symbols' names are, at spaces, dots and dashes, so "Wi-Fi", "doc.text" and "aid" (of "first aid") find theirs.
    Only the symbols the running macOS has are offered;
    a favorite saved with a symbol it hasn't (from a later macOS) shows a folder.
    Not built: every symbol the system has, about 8,600, read with Apple's search words from the system's undocumented CoreGlyphs files, as a later macOS may change them, and most are letters, numbers and arrows.
  - **The picker is a popover as Tags… is**: a title, a filter with the keyboard, then the symbols in a grid of 8 with the favorite's own marked, and the name of the one highlighted at its foot.
    The arrows move the highlight while the filter keeps the keyboard, Return or a click gives the favorite that icon and closes it (a favorite has one icon, where an item has several tags), and Esc clears the filter, then closes it.
  - The file keeps a favorite's symbol (`symbol`) and the nearest of the 23 icons older releases had (`icon`, a folder for the others), so an older release keeps the favorite, with that icon.
    A favorite whose icon a file doesn't name, or names wrongly, is kept with a folder's.

### How the folder tree behaves

Each line is a test in `Tests/BrowseyAppKitTests/Sidebar/FolderTreeBehaviourTests.swift`, 24–27 in `TreeFilterBehaviourTests.swift`, numbered as here:

1. A click opens the folder and leaves its row as it is; a double-click also opens or closes its branch; with "Expand with a single click" a click does that too.
2. ↑ ↓ move one row and open it, past the Favorites and Locations headings, and stop on "N more", which opens nothing.
3. → opens a closed branch, goes into an open one, unfolds a folded row, and on "N more" shows its folders and goes to the first.
4. ← closes an open folder, even an empty one; on a closed one goes to its parent; on a folded row closes it, and also goes to the parent when it looks closed (no trail); on "N more" goes to its folder.
5. Return opens or closes the branch, and on "N more" shows its folders; ⌘↓ does the same, but on a folded row with a trail goes to the trail's folder.
6. Space on "N more" does what → does, on a folder what a click does; Page Up/Down move a page, ⌘↑ goes to the parent.
7. Typing filters the tree: the rows that match, Fuzzy or Contains, each with the rows above it dimmed, and the way to your folder; the keyboard goes to the best match, and nothing opens.
8. An arrow onto a favorite or a place in Locations opens it and leaves the tree's top; a click on Home or a disk roots the tree there, and so does Home kept as a favorite.
9. An open folder folds after two moves away; steps of the keyboard aren't moves.
10. Folders above your folder, and above the other pane's, never fold.
11. A folded row: a closed row's chevron and a trail to where you last were, which a click (or ⌘↓) opens; →, its chevron or a double-click unfolds it with what was open; opening its folder keeps it folded, and its trail.
12. A long folder you pass through shows two on each side of the way, one "N more" above and one below; a single folder left out is shown, not counted.
13. A click in the list makes it again around the folder clicked, two on each side, as the tree tidies.
14. Steps of the keyboard keep the list as it is, so ↓ reaches the "N more" below.
15. A folder the list doesn't show, reached another way (typed, the pane, Go), makes the list again around it; one it shows keeps the list.
16. "N more" shows its folders by a click, →, Return or Space, until the folder is closed.
17. The list stretches for open subfolders, the other pane's way and folders shown from "N more".
18. Your folder lists all its subfolders, unless its list was short when you opened it; a folded row is no list, so a folded long folder double-clicked lists everything.
19. Home, the tree's top, and a folder never been in list everything.
20. A long folder you've left, while still open, shows the run around where you last were.
21. A click or a key in the tree waits to tidy: until the pointer or the keyboard leaves the tree, nothing folds or shortens and no row moves; then it tidies, the selected row staying where it is as far as the tree can scroll for it.
22. Each pane has its own tree top, and each tab its own tree.
23. The bar names the tree's top, or the Trash while it is on screen; its menu lists the places in Locations and "Use … as Tree Root", dimmed where it would do nothing.
24. While filtered, ↑ ↓ go through every row shown and open nothing; Space opens the row's folder and keeps the filter; Return, → and ⌘↓ open it and end the filter, a move that waits, → opening its branch too; ← does nothing.
25. The filter looks in every "N more", which stays shown after it until the tree next tidies; a folded row matches by its name only, and nothing in it is looked in.
26. Esc, the bar's ✕ or the text erased ends the filter on the folder on screen, the last one Space opened; a click opens its row and keeps the filter until the pointer or the keyboard leaves the tree; the keyboard leaving, or a folder opened another way, ends it.
27. Fuzzy or Contains is chosen in the bar and is the tab's, saved with it; a new tab starts with the one chosen last in any tree.

## The Info panel in a window of its own

- **The Info panel can be a window of its own, one for the app**.
  The button left of the panel's close button (the symbol of Advanced Search's button) puts it in a window beside the app's windows;
  the same button there puts it back in the window.
  It is an ordinary window, which goes behind the app's windows as Finder's Inspector does, and is never the main window.
  When the app comes to the front from another (⌘Tab, the Dock, a click on one of its windows), it comes up too, over the window it describes, when that window has the keyboard, so it isn't left behind that window and other apps' windows;
  not while it is minimized, nor over Settings, a sheet or an alert in front.
  It describes what the window in front selects, and follows another window as it comes to the front.
  ⌘I shows the panel the way it was last shown, in the window or in its own: there, it comes to the front with the keyboard, and goes when it has the keyboard already.
  It has no key of its own: ⌘I and the toolbar's button are the one way.
  Where it is and whether it is shown are kept between launches (`infoPanelPoppedOut`, `infoPanelPopOutShown`), and its size and place as they change, so it opens again as it was.
  It is resized but never zoomed or full screen, and it can be minimized: ⌘I brings it back from the Dock.
  Tab gives the keyboard back to the window it describes.
  Its buttons and the panel's close button are 24 pt, their symbols 13 and heavy, in the text's own color, as smaller ones are hard to see and grey ones look dimmed.
  While it is out, no window shows the panel in its column: one asked to (a window view) shows the other window instead.
  While it has the keyboard, the menus act on the window it describes, ⌘I among them, and Copy and Paste on its text when text in it is selected.
  It comes to the Space in front and beside a window in full screen, hides while the app is hidden, and hides when the window it describes closes until another window comes to the front.

## The toolbar

- **The default toolbar is groups in pills of their own, and only the title and a search field are always there**.
  A toolbar not customized holds the folder tree;
  Back, Forward, the title and the clipboard;
  the View Mode Menu and Sort;
  Filters and Search;
  Two Panes and the Info panel, each group a glass pill of its own.
  A customized toolbar keeps its items;
  one saved as an earlier version's default, never customized, takes today's.
  The title says where the window is, and ⌘F needs a search item on the toolbar.
  View ▸ Customize Toolbar… and a right-click on the toolbar customize it.
- **Customize Toolbar offers the items in groups, as the menus group them**: going about, the title, how the folder is shown, the search field, the panes and panels, opening the selection, changing files, the clipboard, undoing, where items are, the app, and the space last, where the system puts its own.
- **The toolbar's title is in the label's color**, dimmed only while the window isn't key, as Finder's grey reads as disabled beside the toolbar's black symbols.
- **The View Mode Menu is the view switch in one button**, for a toolbar short of room: 36 pt where the five-segment switch is about 170.
  It shows the symbol of the view on screen, and its menu has the five views.
  It is in the default toolbar;
  the switch stays in Customize Toolbar, and both can be in a toolbar at once.
  Not built: a switch that folds itself into the button, as Finder's does, as the two are items to choose from.
- **The search field folds to its magnifier when the toolbar is short of room, and Compact Search is the field folded until it is used**.
  Once the title is down to its least width the field folds, before any other item goes to the » menu, and opens again when there is room for it and 12 pt more, so a window at the edge doesn't open and fold it in turn.
  The room is reckoned with the field at its own width: let go, it narrows before the toolbar decides, or a full toolbar would fold it for want of room it only lacked while the field was wide, and open it again in the room it left.
  In use (the keyboard, text, or results in its pane) it is open whatever the room.
  Compact Search, in Customize Toolbar, is the same field folded until used;
  a toolbar holds one of the two.
  The saved order names the item, never its form.
  Not built: Finder's one item that decides for itself, as the two are there to choose from;
  the system's round magnifier around a stand-in field, as items came back from the » menu about 60 pt late;
  holding the system's field folded with width constraints, as Esc had to be pressed twice;
  hiding an item for a moment to lay the toolbar out again, as it flickered.
- **The hidden-files button is one symbol, shown on while hidden files show**, so it never looks like Quick Look's eye.
- **Sort's menu has Folders First, and the View Mode Menu has Hidden Files and Folder View; there is no View Options item**.
  Folders First is an order, so it sits under Ascending and Descending, beside Group By;
  Hidden Files and Folder View ▸ choose which files show and what the folder keeps of its view, so they end the View Mode Menu, after the view's own options, the same in every view.
  In the » menu Sort's entry ends with Folders First and the View Mode Menu's with Hidden Files.
  A View Options item would have nothing left to hold: those three are in these menus, the Info panel has its own button beside it, and Customize Toolbar… is in the View menu and a right-click on the toolbar.
  A toolbar saved with it loses it, as an item the app doesn't know.
  Sort is not required: all three are in the View menu, Hidden Files on ⇧⌘., Folder View in the list's right-click menu, and each has a button in Customize Toolbar.

## Menus and keys

- **The menus keep Finder's order and groups, and what Finder doesn't have sits beside the item of Finder's it is most like, in the menu it would be looked for.**
  So Calculate Size sits where Finder has Get Info;
  Compress, Extract and Extract To stay together;
  Deselect All (⌥⌘A, Finder's key) and Invert Selection follow Select All, Deselect All as an item of its own where Finder shows it with ⌥;
  and what goes to and from the system's clipboard (Copy Path, Copy Contents, Paste as File) follows Cut, Copy and Paste.
  Layout is the app's own menu, after View, as Finder has nothing like it.
  The commands for the two panes stay in the five menus they are in (File, Edit, View, Go, Window), each with the commands of its kind, not in a menu of their own;
  View's four after Two Panes are its Panes ▸ submenu (below).
  Window keeps Finder's four tab items together, with Switch to Other Pane after them.
- **An item's right-click menu starts with Open and Open With**, as Finder's does, and has Compress, Extract, Extract To and Convert Images in a group after Rename, Duplicate, Make Alias, Make Symbolic Link, Move To… and New Folder;
  the tag colors and Tags… come after both (Tags… under the colors, as in Finder).
  Share…, Save as Template, Add to Favorites, Open in Terminal and Show in Finder are one group after them, what hands the items to something else and leaves them as they are.
- **⌃↩ opens the context menu for the selection**, anchored beside the lead item (scrolled into view first) in every folder view, the sidebar and the Viewer, or the folder's menu in the middle of the pane when nothing is selected.
- **The File and View menus fit a laptop's screen, with no scrolling**: a group of items that share a name is a submenu, so the File menu's end (Move to Trash, Eject, the Close items) is never cut off below a scroll arrow.
  - File ▸ Open In ▸ has Viewer, New Tab, New Window and Other Pane, under Open With ▸;
    Open in Terminal and Show in Finder keep their own items, with what hands the items on.
  - File ▸ New File ▸ has Save as Template, beside Open Templates Folder.
  - View ▸ Panes ▸ has Duplicate Pane, Swap Panes, Close Other Pane and Make Panes Equal Width, under Two Panes, which stays an item of View.
  - The right-click menus keep them as items of their own, as they list only what fits what was clicked and are short already;
    their keys work wherever they are, and the palette, Help and Settings → Shortcuts name the submenu.
- **The File menu is in the right-click menu's groups**: opening and looking (Open, Open With ▸, Open In ▸, Edit in, Quick Look, Calculate Size, Reveal in Folder, Show Original);
  what changes the items (Rename, Duplicate, Make Alias, Make Symbolic Link, Move To…);
  what makes files of them (Compress, Extract, Extract To…, Convert Images…);
  the tag colors and Tags… (Finder has them at the end of its File menu, where this one has closing);
  what hands them on (Share…, Add to Favorites, Open in Terminal, Show in Finder);
  then Move to Trash, with Delete Immediately… as the item ⌥ shows in its place, and Eject.
  Calculate Size is with opening and looking as it changes nothing.
  Open With ▸ is in File as in Finder's.
  Edit keeps its clipboard items at the top level.
- **A menu shows a key the window handles, and never takes it.**
  The menu bar takes only keys with ⌘ or ⌃ (`ApplicationMainMenu`), so an item may show F2, F5 or F6 while a text field or a dialog keeps them.
  A menu shows no Return, Space, Esc, Tab, Home, End, Page Up, Page Down or arrow beside its items, so those keys always act on the highlighted item while it is open.
  Rename shows no key while Return renames, as in Finder, and F2 while Return opens the viewer or in the Viewer view; Help, Settings → Shortcuts and the command palette still show ↩ and Space.
  The right-click View As and Sort By submenus show the keys View has.
- **⌘⇧= is ⌘+** when a key is recorded or compared in Settings → Shortcuts, as most keyboards type + with Shift;
  not with ⌥, which types another character.
- **A long name in a menu loses its middle, so the menu keeps its width.**
  Past 24 letters (a Chinese, Japanese or Korean letter or an emoji counts as two) a name keeps balanced start and end halves around "…", with no spaces touching the ellipsis, as Finder does, in every menu that names a file, a tab, a saved view or a preset.
  Only menus are shortened: the undo history, notices, tooltips and titles keep the whole name.
- **The keys that differ from Finder's** are a decision of the owner's, with why each differs: [decisions.md](../decisions.md), "The keys that differ from Finder's".
- **Keys too rarely used are left for Settings to give, and choices made once are never given one**.
  No key to begin with, each can be given one in Settings → Shortcuts: Window View 1 to 5, Browsey Help, Duplicate Pane, Show Clipboard, and a second key for Open in Other Pane or Open in Viewer.
  ? on its own is no command's, so the list types it as it types any other character.
  Never given a key, and not listed in Settings → Shortcuts (`keyless` in the shortcut table): the captions and the filmstrip's captions, the background behind pictures, the sidecar files, the List's column toggles, four of the folder tree's options (Pin Parent Folders While Scrolling, Button Back to Your Folder, Expand Folders with a Single Click, Favorites in Their Own Section), Customize Toolbar…, Manage Folder Views…, Keyboard Shortcuts, Revert to Saved View, Update Folder View and Folders First, and the Viewer's Wrap Lines, Line Numbers and the three RAW Files choices.
  Every other command can still be given a key, as one no one gives is harmless: so the two other folder tree options, the filmstrip's side, Window View in This Window, Save Tab View and Save Window View, Remember and Reset Folder View, Make Panes Equal Width, Merge All Windows, the templates' two, and the Sort By and Group By fields Finder gives no key, can each have one.
  The menus and the command palette keep the keyless ones, and a key saved for one is dropped, so it goes back to the command that has it by default.

- **The command palette lists every command.** ⇧⌘P, or View ▸ Command Palette…, lists every row of the shortcut table and the menu items that aren't in it, so a command with keys but no menu item can be found too.
  The Viewer's ⋯ and Picture menus are in it too: Source or Preview, Revert to Saved and Show Next File After a Tag Key, which take keys, and Wrap Lines, Line Numbers and how RAW files show, which don't.
  Their lists of choices aren't: the language, the appearance and its themes, and Show in Toolbar, settings as Settings' own are.
  Each row has the command's name, where it is in the menus, its keys and a check for what is on, and the selected command's line from Help says what it does.
  What a new command needs to be in it is in `docs/process/commands.md`.
  - **A command that can't run now is dimmed**, as the menu dims it, and listed after the ones that can;
    Return on it beeps.
    Hiding it would make the command seem missing.
  - **Typing matches the name as the list filter does in Fuzzy**, and the menu place after any name, so "go doc" finds Go ▸ Documents.
    Among commands that fit alike, the one named just what was typed comes first, so "copy" and Return run Copy and not Copy to Other Pane;
    then the one run from the palette most recently;
    then a command whose whole name begins another's.
    With nothing typed it lists up to five run lately, then every command by group.
  - **Help's lines say more than the command's name**, so a command whose name isn't enough (Two Panes, Add Name to Filters, Copy Contents) is explained where it is found.
  - **The pointer selects the row it is over only once it has clearly moved** since the keyboard last chose a row, so a hand brushing the trackpad on its way to Return doesn't change the command Return runs.
  - **The command goes as its menu item does**: the box closes first and gives the keyboard back to what had it.
    From Settings or Help, ⇧⌘P brings the browsing window in front and opens the box there.
  - **Nothing is typed into a command** (Go To takes paths), **and files and folders are not listed** (Go To finds them).
    In a tab with one pane, Close Tab isn't listed beside Close Pane, which reads Close Tab there.
    Any key given to the palette in Settings opens and closes it.

## Help

- **The guide is on the web; the app keeps the reference**, as a guide rich in pictures, videos and things to try would make the download bigger.
  Browsey Help (the Help menu, the toolbar's Help button, any key given it in Settings) opens the guide at `HelpSite.address` in the browser.
  The guide is built from `site/` with the README's screenshots, which `scripts/readme-screenshots.sh` takes from the real app ([site/README.md](../../site/README.md)), and published to the `gh-pages` branch by `scripts/help-site.sh publish`, by the owner or with the owner's yes.
  A page opened in the browser is the browser's connection, as About's GitHub button is, not one of the app's ("No network connections" in [privacy.md](../privacy.md)).
  The Help window stays for what a web page can't do: each command with the keys the person has given it, and the lines the command palette shows.
  Help ▸ Quick Reference and the search field's Help open it, titled Browsey Quick Reference so it is told apart from the guide.
  Its ten topics are the guide's ten guides, in their order, each a short line for each thing with the keys it has now, and each section has a "Guide ↗" link to its place in the guide (`HelpSection.guide`);
  the search syntax stays whole, as it is needed while typing a search, offline too.
  Each of its topics has Open in the Guide, which opens the guide's page for it (`HelpSite.topicPages`);
  `site/app-links.json` lists the same pages, so the site's build fails when one is gone, and a test checks that the two agree.
- **The first launch shows a Welcome window**.
  It names four things to try, each with the keys its commands have, and Open the Guide (Return) opens the guide and closes it;
  Close or Esc closes it.
  It comes only while the favorites haven't been set up, which the first window does at once: so once, and only for a new install, never for someone updating.
  A run a script drives starts from nothing every time and never shows it.
  - **It is a sheet on the first window**, so it is in front of the window and answered before the window is used.
- **An update says once what is new in it**, as Browsey makes no network connections, so the people who use it hear of a new version's features only from the app itself.
  The first launch of a new minor or major version shows a note, a sheet on the first window: "Browsey was updated to 3.1.0", with See What's New (Return), which opens that release's notes on the guide's What's New, and Close (Esc).
  The app compares its own version with the one it noted at its last launch (`lastRunVersion`);
  nothing is fetched, and the notes open in the browser, as the guide does.
  A patch, which only fixes things, says nothing;
  one reached straight from an older minor version (3.1.2 from 3.0.0) does, and What's New lists the releases since just under it.
  It never comes at the first launch (the Welcome comes then), for an older version, for a build made after a release (it has the release's numbers), or in a run a script drives.
  A launch that noted no version is taken to be after 3.0.0, the last release before the note.
  Not built: a Check for Updates… command, as it would be a connection of the app's own, nor word through Homebrew alone, which tells only those who install with it.

## Settings and the app's files

- **Settings keeps its own row and card layout.**
  Its controls are the system's, but the page layout is not a control: `SettingsMetrics` keeps its layout constants, and a dozen layout tests pin its frames.
  Moving it onto `NSGridView` and `NSStackView` would mean redoing those layout tests.
- **Settings opens at 800 by 600, its page at most 600 wide**, as smaller leaves Shortcuts' rows little room and 860 by 640 is too big.
  It can be made as small as 680 by 420, and opens at the same size each time.
- **Settings → Shortcuts has fixed columns: ↺, Key 1 and Key 2**, so every row shows where a key goes, not only the row under the pointer, and keys don't move as they are given, which would make them hard to scan.
  Every row has them at the same place, each key as wide as the longest (⌃⌥⇧⌘Space), so nothing moves: an empty key is dashed and named "Key 1" or "Key 2", an empty Key 2 fainter, as most commands have one key or none.
  A click on an empty Key 2 of a command with no key records Key 1, where its key goes.
  ↺ is Restore Default, named by its tooltip, shown only on a row whose keys differ from the default, or a tag key's whose tag isn't its default;
  its column stays, so the keys don't move.
  It puts a tag key's default tag back with its keys, and Restore Defaults every tag key's, as the tag keys' defaults are the page's too ([file-operations.md](file-operations.md), "The tag keys start with Finder's seven colors").
  A row with keys of the viewer's too has a second line of them, "App" and "Viewer" before the lines, and one ↺ for both.
- **Settings → Shortcuts can be searched by the keys pressed**.
  The keyboard button before the search field takes the keys pressed next, before the menu or the window: a shortcut lists the command that has it, or "No command has ⌥9.";
  modifiers alone, every key with just those.
  Esc or the button again goes back to the words searched;
  the keys found stay when the keyboard goes elsewhere, and typing searches words again.
- **The app's own files are written at most twice a minute**.
  `app-state.json`, `folder-views.json` and the files beside them share one limit: a deliberate change (a size, a column, a setting, a folder's view saved) is written about 1 s later, and after that no sooner than 30 s after the last write, so ⌘+ pressed six times doesn't write the state file six times.
  Where the user goes (the folder, the view, the tabs, the window) waits up to 5 minutes.
  What is unwritten is written at quit, a file whose text hasn't changed is not written again, and a crash loses at most 30 s of changes.
