# Names, search and filters: how they work

How names are ordered and matched, what search and the filters find, batch rename's patterns, and the Go To, Move To and Extract To box.
How the filter bar was planned is in [records/quick-filters.md](../records/quick-filters.md).

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../decisions.md).

## Order and matching

### Names sort one way everywhere, in the user's language, with numbers in order

One order (ICU's collator for the user's locale, numeric, ignoring case and accents, read once at launch) serves the folder listing, the tree, path suggestions, search results, Open With and volumes, so `file2` comes before `file10` in search results as in a folder, and a Swedish or Turkish user gets their alphabet's order, as in Finder.
Kind labels and extensions compare as words, digit by digit.

### Names the language holds equal come in a fixed order

`a.ts` and `A.ts`, `Résumé.pdf` and `résumé.pdf`, `file1` and `file01` compare equal in the user's language;
they are then ordered by their text, byte by byte, in folders, the tree and search results, whatever order the disk gave them.
A descending sort reverses it with the rest.

### Accents match one way, however a name is stored

Wherever a name is matched against what is typed (the filters, Plain Text search, the folder tree's filter, Go To), a plain letter finds the letter with or without an accent, and a letter typed with its accent finds only that letter, whether the disk keeps it composed or decomposed.
One matcher (`NameMatcher`) holds the rule;
a stored name is never changed.
Everywhere else paths compare byte for byte (`DiskPath`).

- Only Latin, Greek and Cyrillic letters lose their accents;
  a letter that isn't an accent on another (ø, ł, ı) stays its own.
  In scripts whose marks don't compose with their letter, the letter alone finds it under any marks, and typed with marks finds those marks only.
- Case folds as Unicode folds it where that gives one letter ("ſ" is "s");
  "ß" stays "ß".
  A ligature is found by its letters, and a full-width letter or digit by the plain one.

### A name that can't be read is shown, and nothing acts on it

APFS refuses a name whose bytes aren't UTF-8, but a disk that doesn't check names, such as a share of another system, can hold one.
A folder's listing and a search show such a name with "�" in place of the bytes, and mark its row (`DiskNames.read`, `DirectoryEntry.nameIsUnreadable`);
a search result in a folder so named is marked too.
A path made of that text reaches no item, or another one that really has it, so every action on the row is refused, with a notification: "Browsey can’t act on this item. Its name can’t be read on this Mac. Rename it on the server it comes from."
That holds for the menus' and the keys' commands on the selection (Open, Quick Look, Rename and the Rename sheet, Move to Trash, Delete Immediately, Duplicate, Move To, Copy, Cut, Compress, Make Alias, Copy Path and the rest), a double-click, Return, a drag out, the menu on the row, tags, and the Info panel's Open, Open With and Sharing & Permissions (`MainWindowController.refusesUnreadableNames`).
The status bar's Calculate size leaves such a folder out, and Move To, Make Alias In… and the other boxes that suggest folders as a path is typed never suggest one.
Where another item of the folder really has the repaired name, both rows have one path, so the selection can't tell them apart: that item is refused with the row until the bad name is renamed where it comes from.
The tree's folders and a write's own reads of a folder aren't marked.

## The filter

### Typing finds names by their letters in order

In a folder, Fuzzy keeps a name that has the letters typed in that order, with no rule about where words start;
Contains keeps the letters side by side.
Fuzzy is the default.

- The mode belongs to the view, a pane's folder list or a search's results.
  A view opens in the mode chosen last anywhere, and after that only its own bar changes it;
  no other view changes with it, nor any filter already typed.
  A pane is saved with its folder's mode;
  the mode of a search's results is not saved, as the results aren't.
  There is no setting for it.
- Over search results the folder a result is in is always matched as Contains, as letters scattered over a path would match nearly every result.
- The selection goes to the first name starting with the text, then the first containing it, then the best fit.
  An item selected by hand that the filter comes to hide leaves the selection, so no key acts on an item out of sight.
- A filter that only grew looks only through what it kept, unless a key changed a letter typed before (a mark after "ạ" makes "ậ"): then it looks through everything.

### The filter bar is across the top of the pane

It is for the typed name and the filters chosen.
From the left: the name typed (no caret), its count, how it matches (a menu of Fuzzy and Contains) and Add to Filters while a name is typed;
from the right: a button that hides the bar, Clear, then a button for the names added and one each for Tags, Category, Date and Extension.
A filter saved when Category was called Kind reads back the same.
The list starts under it, so no item is under it;
text typed that matches nothing turns it red.
Its controls take only clicks, so typing stays in the list, and a press anywhere on it makes its pane the active one.

- **The toolbar's funnel** (Filters, no text) is in the default toolbar, left of Search, and shows or hides the active pane's bar.
  It is on (the system's pressed look) while the bar shows, so the funnel and the bar are never out of step;
  its funnel is in the accent while the bar's filters narrow the list, and it says Show Filters or Hide Filters.
- **Every button that opens something looks the same**: a symbol, a title while there is room, no arrow, as an up-down arrow on one, a down arrow on another and none on the rest would read as three kinds of control.
  A menu with something chosen is highlighted, and names it ("● Green", "Pictures", "Tags · 2").
- **Tags, Rating, Category, Date and Extension open popovers that stay open** while values are chosen, each value with a ✓ (a − when some of it is chosen), a tag's dot and how many items choosing it would leave, as a menu that closed after each choice would make several tags a trip each.
  A long list has a field to narrow it, and each has a Clear of its own, a link as the bar's Clear is.
  They look and work as Tags… does, so they can be worked from the keyboard: ↓ and ↑ move a highlight while the field (in a short list without one, the list) has the keyboard, Return chooses or takes off the value highlighted and nothing with none, typing highlights the first value left, and Esc empties the field, then closes.
  The names button's menu ends with Remove All Names, which takes every name off and leaves the name typed and the menus' values.
  While one is open the bar's buttons keep their titles and places, so the popover doesn't move under the pointer;
  they catch up as it closes.
- **Clear is always there**, a link, dimmed with nothing to clear, so nothing moves when the first value is chosen;
  in a menu it is enabled whenever that menu has a choice, though no row here shows it (a value of another build, or a period this folder has no items in);
  it never becomes an icon, as an icon for it reads as a close button.
  A separate ✕ hides the bar.
- **It is one line, and gives way a step at a time**: the titles of the menus with nothing chosen, the count of items, values as counts, then the names and menus one at a time from the right end into a » menu, as the toolbar's items go, and how a name matches last, rather than all at once.
- **Folders are filtered as every item is**: by their tags, Category (Folders), their date and the names;
  a folder has no extension, so a value chosen in Extension hides it.
  The menus' counts include them, so a count is what choosing the value leaves on screen.
- The folder is read with its items' tags only while the bar's Tags menu is open or a tag is chosen, so the menu says "Reading tags…" the first time it opens in a large folder.
- Not built: conditions typed in the filter, as `tag:red` would filter by "t", "a", "g" on its way.

#### The menus list what the whole folder has

A name typed changes their counts, never which values they list, as filters are about the folder, not about what typing left.
A value chosen that no item here has stays listed, under "Not in This Folder", with 0;
a date period chosen in another folder that holds items here but is coarser than the menu's top rows (a month where the top rows are days) shows under "Selected" with its live count.
A value this build doesn't understand, written by a later one, is kept as it was read and listed under "Not in This Folder";
with only such values chosen, the menu filters nothing.
A menu holds at most 100 values, as many as are read back: one more is refused with a beep, and the popover's foot says so for a moment.
Rating lists exact single ratings, highest to lowest (`★★★★★` down to `★`, `Unrated`, `Rejected`), so counts partition the folder's pictures cleanly and any combination can be chosen;
saved 3.x threshold ratings (`rating:N`, "N stars or more") expand once into the matching exact stars so restored views show the same pictures.
Category uses the categories ("Kind is what the system calls an item; Category is the app's own broad group" in [views/lists.md](views/lists.md#kind-is-what-the-system-calls-an-item-category-is-the-apps-own-broad-group)), Folders first;
Extension, the extensions in lowercase.
Values in a menu are either, the menus and the names all.

#### Date lists Finder's recent spans, then the calendar as a tree

It lists them for the date its picker at the top reads: Date Modified (to begin with), Date Created, Date Last Opened, Date Added or Date Taken.

- **Today, Yesterday, Previous 7 Days and Previous 30 Days** come first, each shown only when it holds items, as Finder groups them: Previous 7 Days is the six days before Yesterday, Previous 30 Days the 23 before those.
  3.x's saved choices of them are these rows.
- **Under a line, the calendar's periods, newest first**: days when the items' dates fall on 14 days or fewer, however far apart; else months when in 18 months or fewer; else years.
  What decides is how many periods hold items, not how far apart the oldest and newest are, so one folder made today among a 2022 shoot shows its day beside the shoot's days.
  A month at the top has its year when not every month there is this year's; a day, when it isn't this year's.
  There are no weeks and no hours.
- **A year opens to its months, a month to its days**, by the chevron before it or →, and closes by it or ←, which on a row inside goes to the row it is in.
  A row has a chevron only where it opens to two rows or more; a level of one row is passed through (a year of one month opens to that month's days).
  Which rows are open is never kept: the menu opens with the rows partly chosen open, so a choice inside one is in sight, and closes them as it closes or the field changes.
  The tree is the whole folder's, so typing a name changes counts, not rows.
  The menu's field, where it shows, looks through the top rows alone.
- **The row of the items without the date comes last**, under a line: No Date, Never Opened, No Date Added or No Date Taken.
  The "Selected" and "Not in This Folder" headings are under a line too when rows are above them, and the row right under a heading has none.
- **A period is chosen as a rule, in or out, the same in every folder**: checking a row puts it in, and unchecking a row inside a period that is in takes it out of it ("2022 except June").
  A row is checked when every day of it holding items here is in, − when some are;
  checking a − row puts it in whole, and unchecking a checked one takes off everything chosen inside it.
  Unchecking the last checked row inside a period unchecks the period, and so on up, as a tree's checkboxes do: nothing stays chosen that shows no mark here.
  A month emptied day by day becomes an exception of its own in place of its days'; a period no rule puts in, or one already out, is passed over as it is, so what was chosen inside it in another folder stays.
  A period with a choice of its own or inside it whose days holding items here are all out shows −, as a row of the tree (open, so the choice shows) or under "Selected", as it still filters.
  The Recent rows and the row without a date are choices beside the calendar: an item is shown when the calendar puts it in or any of them holds it.
  The bar's button says the choices so: "2022 except June", or "Date · 2" for two.
- **The date field is the pane's**: kept with the pane, its tab and at quit, and by tab views;
  a new tab and a pane opened from this one take it, with nothing chosen and the bar hidden.
- **Dates the folder's listing doesn't give are read only when wanted**: Date Last Opened, Date Taken and a link's dates, off the main thread, while the Date menu is open or a date is chosen, and cancelled when no longer wanted.
  While they are read, the Date filter is held off and the menu says "Reading dates…".
  They are kept while they still hold: a change the watch names reads its items again, one that names none reads them all, a tab or window coming back reads Last Opened and a link's dates again, and only Date Taken depends on the time zone, so a zone change reads it again.

### Space keeps its command while a filter is typed, and ⇧Space types a space

Space never starts a filter.
Once one is typed, in a folder or over search results, Space runs the command Settings → Shortcuts gives it, as without a filter (Open in Viewer, or Quick Look), and the filter stays, so the file found opens without ending the filter first;
⇧Space types the space, unless a command was given ⇧Space.
A space is rarely needed, as Fuzzy finds the letters in order with anything between them.
The filter bar doesn't say so; the guide's Finding Files page does.
With Space given to no command, Space types the space.
The arrows always move the selection;
the filter has no caret.
⌥⌫ takes the filter's last word back.

### The name typed is for its folder; Add to Filters keeps it

Typing opens the bar when it is hidden;
the name ends with its folder (any way of leaving it) or Esc, and a bar typing alone opened goes with it unless something is chosen in it.
It can't be kept by default, as typing to find a folder and going into it would filter that folder by what was typed.
Esc clears only the name typed, never the filters chosen.

- **Add to Filters** (View ▸ Add Name to Filters, the + beside the name) moves the name into the bar's filters, matching folders as it did while typed, so nothing on screen changes.
  One name shows by its text, several as "Names · 2";
  each can match otherwise, keep the names it doesn't match, or be removed.
- **Shown, the bar's filters apply in every folder the pane goes to; hidden, nothing filters and they are kept**, so a key doesn't lose a culling set.
  Only Clear empties them.
  Typing brings a hidden bar back with them on.
  When they leave nothing, the pane says so in place of the items, its lines wrapped in a narrow pane, with no Clear button of its own: the bar's Clear is on screen beside it.
- **Each pane has its own bar**, carried where a pane's view is (Duplicate Tab, Reopen Closed Tab, Swap Panes, a pane opened as a copy of the active one), saved with its pane at quit, and kept whole by a tab view where its Folder part checks Filters;
  a new tab or window starts without.
- **Showing an item the bar's filters hide** (Reveal, Go To a file, a paste, a rename) hides them, kept, and a toast says so.
- Search results keep their own filter field;
  the bar is for folders.

### A filtered Viewer says so, and every filter but typing works there

Nothing is typed in the Viewer view, whose letters are its tools ("The Viewer is a sixth view of the folder" in [views/viewer.md](views/viewer.md#the-viewer-is-a-sixth-view-of-the-folder-as-icons-and-list-are)).
Entering it with a name typed in another view, the bar opens if it was hidden and shows the name as an item, read-only, with an ✕ that clears it as Esc does in a list;
Fuzzy and Contains are left out.
The name stays a typed name: not one of the bar's filters, ending with its folder, and back in another view it is the text typed again, to go on typing or take back with ⌫.
Add Name to Filters (View menu, the + beside it) moves it into the bar's filters;
Clear and hiding the bar do what they do everywhere;
Esc in the Viewer doesn't clear filters, as it goes back a level there.
A bar opened only to show the name goes when the Viewer is left or the name ends, unless something was chosen in it.
⇧⌘F shows and hides the bar in the Viewer, and what it narrows narrows the strip;
a filter that hides the file shown moves the selection on to the next file the strip shows.

## Search

### Search walks the disk itself

A search lists the disk live, in the app, and hands each name to the search's matcher;
nothing is bundled, started or indexed for it.
How the walk reads the disk, and why, is in [records/search-walk.md](../records/search-walk.md).
A search from `/` or from `/System` leaves out `/Volumes` and `/System/Volumes`, the other disks and the startup disk's data volume, which the firmlinks already reach: from `/System`, `/System/Volumes/Data` would be the whole of the user's data a second time.

- A search says why it would find nothing, rather than run: a Plain Text Name search with a "/" in a word the name must hold (no name has one), and a Glob or Regex that only finds names starting with a dot while hidden items are left out.
  A Glob or Regex search is refused as finding nothing only where the pattern leaves no doubt: a slash in a set or beside a choice, or a leading dot that may be absent, is searched for, since it can find names.
  A glob that starts with `**/` is matched against the name without it.
- Not built: Skip Files Ignored by Git, as following `.gitignore` as Git does is a large piece of its own.

### A search's conditions are typed in its text

Kind, Category, Extension, Size, Date Modified, Created, Added and Last Opened, Tags, an attribute, permissions, and folders to leave out are words of the search field's text: `kind:pdf`, `category:code`, `ext:heic`, `size:>10mb`, `modified:7d`, `tag:red`, `is:locked`, `not:hidden`, `perm:755`, `skip:node_modules`.
The rest of the text is the name to find;
a condition alone is a search.
A word and a colon lists, under the field, what it can be;
a plain word that is also a category, an extension or a tag offers that condition, its name staying the first choice;
`kind:` takes words of the kind the system calls an item, as the Kind column shows it, each matched from the start of a word of it, capitals and accents aside (`kind:image` is JPEG image, PNG image and Disk Image; several words in quotes, `kind:"plain text"`), and its list offers a word of each kind the system gives the commonest files, the first of what Launch Services calls it ("Swift" of "Swift Source Code"), as Spotlight's kind of a file, the Kind column's, starts with it too ("Swift Source");
`category:` takes the categories by their words (`picture`, `code`, `folder`…) and their other names;
a word whose value can't be read is searched for once it can, and is marked once the caret has left it.
The magnifier's menu lists each condition after the options, flat, with its word, and picking one types it;
a condition chosen from the results bar's Options goes into that pane's search, which becomes the active pane.
Edit ▸ Advanced Search… (⌥⌘F, and the button at the field's end) opens the search in a box that wraps its text, says how it reads and lists every word to click;
with the results closed and nothing typed it brings the pane's last search back first, text and results, in the folder it was made from, as ⌘F does.
It is named for who looks for it: someone who wants to search by size, date or kind ([records/behavior-not-built.md](../records/behavior-not-built.md)).
It does no more than the field does.
Coming back to the field, or Cancel in Advanced Search, keeps what was typed since the last search (a condition not finished yet).
Clear Search Conditions takes the words out of the text, with no key by default.
It goes through the field wherever it is chosen from: the field takes the keyboard, and ⌘Z there brings the words back.
It keeps the place searched whatever is left of the text.
There is no + in the results bar, no chip row and no editor of a condition's own: the text is the one place a condition is added and changed.
They are called conditions, not filters, as the results bar already has a filter.
The walk asks the conditions the cheapest first, so that what costs most is asked of the fewest items: the order and what each costs are in [records/search-walk.md](../records/search-walk.md).
Nothing opens a file to read what is in it;
the status bar counts the items read.
Not built: Picture Size (`picture:`) and Date Taken (`taken:`), as they alone would open each file ([records/behavior-not-built.md](../records/behavior-not-built.md)).
The condition words are tinted in the accent as the Rename sheet's marks have it, darkened on a light ground, as a yellow or green accent as it is can't be read as text.
Never opened counts as long ago.
How the conditions were designed is in [records/search-conditions.md](../records/search-conditions.md).

### How a search's words combine, and what they say

A space is AND, every word must match, a condition's as much as a name's;
a comma in a condition's value is OR (`tag:red,blue`), for kinds, categories, extensions, tags, attributes, permissions and folders skipped.
`is:link,alias` is either, `is:hidden is:locked` both, and `not:hidden,locked` neither, as one `!` is for all of a word's values;
with a space already AND, a comma is how “link or alias” is asked.
After a comma the list offers the attributes not yet typed.
`is:file`, `is:folder` and `is:tagged` are attributes too: a folder is what `category:folder` finds, a package not being one;
a file is anything else but a link, apps, other packages and aliases included (`is:file not:alias` leaves aliases out);
tagged is having any tag, told from the list of the item's attribute names that `tag:` reads.
`not:` is in the magnifier's menu and the Advanced Search box after `is:`, as Attribute Is Not.
A word turns once: `!not:executable` and `not:!executable` are `is:executable`;
`!not:!executable`, `!!` and `not:not:` can't be read, say so, and offer nothing, as three turns are more likely a slip than meant.

- **Quotes.**
  A tag's or a folder's name with a space or a comma in it is typed in double quotes after its word (`tag:"To Do"`, `skip:build,"My Builds"`), and the list types it so;
  a quote left open runs to the end of the text, the word being one still typed.
  A name in quotes typed before other words is the name up to the caret, and the words after it stay.
- `skip:` names a folder as Plain Text names one: whole, whatever its capitals, a plain letter being the letter with or without its accent, however the disk stores it.
- **`!`** asks for what follows it not, before a value or the whole word alike (`kind:!pdf` is `!kind:pdf`; `ext:!tmp`, `perm:!777`, `size:!1mb`, `modified:!today`; `is:!hidden` is `not:hidden`), and before a word of the name (`!draft`);
  a folder skipped is already left out.
  One `!` is for all of a word's values, for kinds, extensions and permissions as for tags.
  Of a condition, `!!` can't be read, nor one `!` before the word and another before its value, nor one before a value that isn't the first (`tag:!red,blue` is neither; `tag:red,!blue` says nothing, and `kind:pdf,!doc` can't be read).
  Before a word of the name a second `!` is part of the word (`!!draft` leaves out names with “!draft”).
- **Sizes.**
  A size not asked for is still a file's: folders, which have none, aren't found by it.
  A size alone is that size to its last digit typed, as the Size column starts (`1mb` is 1 MB up to 2 MB, `2.11kb` 2.11 up to 2.12 KB, `2.10kb` 2.10 up to 2.11, `1000b` 1,000 bytes);
  `k`, `m` and `g` are `kb`, `mb` and `gb`.
  A size alone with a digit finer than a byte (`1.5b`, `1.2345kb`) is no size and can't be read, nor is a size past a million terabytes or a count of more than four digits.
  A size is compared to the byte at any size, a range's ends included: what a decimal leaves over when multiplied is not a part of a byte.
  `>` and `<` with a part of a byte compare by whole bytes, and a size is said with every digit typed.
- `>=` and `<=` take the size or the day itself in (`size:>=1mb` is 1,000,000 bytes or more, `modified:>=2026-03` from March 1 on, `<=2026-03` to March 31);
  `=>` and `=<`, as easily typed, are read the same but shown nowhere, and `=` alone isn't read, a value alone being that value already.
- **Dates.**
  A day is read in the calendar it is written in (`2026-03-15` is that day on a Mac that counts years otherwise), in the Mac's time zone.
  A day ends where the next starts, also where the clock skips midnight.
  A count is of whole days, today the first: `7d` is today and the six days before it, `1w` the same seven, `1m` and `1y` end today as they do, and `>7d` is whatever `7d` leaves out, so an item is in one or the other;
  before a count `>=` is `>`.
  A range of days typed the later one first is the same days;
  a day to its own month (`2026-03-15..2026-03`) runs to the month's end.
- **Permissions.**
  `perm:` is an item's permissions exactly, as three or four octal digits or the letters `ls` shows;
  `?` is any digit or any letter, each form read by what its own characters say (`?5?` is a group digit of 5 and anything else, set-group too; `???r-x???` a group of r-x, which a set-group 2755, `r-s`, isn't).
  Permissions pasted from `ls -l` are read with its closing `@` or `+`.
- **The list under the field** hangs just under it, over the tab bar where the window has one.
  It goes as the window is resized or another window comes forward, and the next key brings it back under the field.
  It highlights nothing once what is typed reads as it is, so Return and Tab keep it, nor before any of a value is typed (`kind:`, `tag:red,`), so Return says what is missing rather than take a value nobody chose.
  A tag or a folder name that reads as typed has no row highlighted, since it may be a name of one's own ("B" beside Blue): Return searches for it and Tab completes it.
  A range is offered only once `..` is typed.
  The date list's month row is named in the calendar it types, and four digits offer the year first, as its months (`2026-01..2026-12`), since a year alone is no date.
  While no row is highlighted the list is only an offer, and Return searches for the text as it is; ↓ and ↑ go into the list whenever it shows, over results too, so a condition's word half typed (“ki”) is finished from the keyboard, and Tab takes its first row.
  Esc closes the list and keeps the text, and ↓ then goes into the results;
  in the Advanced Search box ↓ and ↑ move the caret between the text's lines where it has them.
  The pointer passing over the list doesn't choose for Return: it moves the highlight only where a row already has it, and a click takes any row.
  A row says what it types, “Not” and all, wherever the `!` was typed.
  The Advanced Search box offers only a condition's values, as its buttons list the words;
  a Syntax Help link at the foot of every list opens Help at Search (a row of its own would read as a word to type).

### Cloud, downloaded, broken, owner, tag color, where from, no extension

What each costs is in [records/search-walk.md](../records/search-walk.md).
`is:cloud` is a file whose data is only in iCloud or another cloud (`SF_DATALESS`), never downloaded by being found.
`owner:` takes `me`, a user's name or a number, a name no user on this Mac has being one that can't be read.
The list under the field offers me, root and the people of this Mac, the accounts it keeps itself and never a directory's on the network, read once for as long as the app runs, in the background from the first key typed in a search;
a name typed is asked of the system once, as a Mac joined to a company's directory can take seconds to answer.
`ext:none` is a name without an extension, `ext:.none` the extension itself.
`is:downloaded` is the quarantine mark a browser or Mail gives what it downloads (not `curl`'s, and gone once `xattr -d` takes it off), and `from:` any part of an address the item was downloaded from, case aside, as Get Info's Where from.
`color:` is a tag of that color, whatever its name, as `tag:` is a name whatever its color.
`is:broken` is a symbolic link or an alias whose original is gone: a link followed once, an alias resolved without mounting anything;
one whose original is on a disk under /Volumes that isn't connected isn't counted, as it may still be there, nor is a link whose original can't be reached (a folder on the way that can't be entered: gone is only what the system says is gone), nor an alias kept only in a cloud, which resolving would download.
Not built: duplicates and anything read inside a file, as nothing opens a file, and `depth:`, which Search Subfolders and `skip:` cover.

### Plain Text search finds what the filters find, word by word

Each word of the text must be in the name, in any order, and words in double quotes are one, spaces and all: `annual report` finds "Report, annual.pdf", `"annual report"` only that run, and `"kind:pdf"` is a name, not a condition;
a quote with no other after it is an ordinary character.
The filters keep the text as one run.
The app's matcher (`NameMatcher`, Contains) decides each word, on the name or the whole path, as "Accents match one way, however a name is stored" says, case aside, so a search and a filter typed over the same names agree.
An ASCII name is matched from its bytes, without a string.

- Plain Text always ignores case;
  Glob and Regex match case only when the pattern has a capital of its own (not one of an escape such as `\S`).
- A Glob is translated to a regular expression that matches the whole name or path;
  the longest run of plain text it requires is looked for first, so most names are told without the regular expression.
- A regular expression too slow on a name ends the search with "The pattern takes too long to match some names."
  The time limit and how it is read are in [records/search-walk.md](../records/search-walk.md).
- Not built: fuzzy search across a disk, as letters in order over a disk find tens of thousands of names and would need a best-match order and a limit of their own.

### Typing narrows the results after a short rest, and costs nothing at each key

Text that only narrows the results on screen narrows them once the keyboard has been still for 0.15 s, so a word typed at speed filters and draws them once, at its end;
Return doesn't wait, and a new search still starts after 0.4 s.
↓ pressed while a new search waits for the keyboard to rest starts it, and its first result is selected, as after Return.
The keyboard leaving the field narrows the results at once, without the rest, so that ↓ selects one of them.
A condition's word being typed after the name changes nothing on screen until it reads.
What a key costs is in [records/search-walk.md](../records/search-walk.md).

### A search says nothing of folders it couldn't read

Finder says nothing of them either: what is in them is left out of the results.
The walk still notes that some were met, and nothing shows it, as a note would show on every search of Home or the disk, even with Full Disk Access ([records/behavior-not-built.md](../records/behavior-not-built.md)).

### Search doesn't look inside archives

Finder's doesn't either.
The filter still narrows what is on screen.

### Search stops at 50,000 results

Fixed, with no setting.
What a keystroke of the filter costs over 50,000 results is in [records/behavior-measurements.md](../records/behavior-measurements.md).

### What a search or a filter matched is boxed in yellow in each name

It is boxed in every view and in the folder tree's filter, a selected item's name too, where the box shows grey over the selection's color.

### The search-result highlight uses `NSRegularExpression` for Regex searches

The search and batch rename use it too.
Plain Text is marked by the app's own matcher.
A regular expression gets 5 ms of the main thread per name while results are marked;
one that takes longer stops marking for that search, so a slow pattern can't hold up the window.
The search itself goes on.

### A pane's search options are its own

Match, Match As, Search Subfolders and Skip .git Folders are chosen in the search field's menu for the pane it drives, and are saved with the pane: every search the pane opens after uses them, and no other pane's search changes with them.
A pane opened from another takes that pane's;
one with nothing to copy starts with those chosen last in any pane, which each choice also saves.
A tab view doesn't keep them: they change what a search finds, which nothing on screen shows but the search field's mark, so a tab view applied would change it unseen.
There is no Settings page for them.
How results are shown, their order included, is the pane's too ("A pane's search results have a view of their own" in [views/lists.md](views/lists.md#a-panes-search-results-have-a-view-of-their-own)).

### Results are sorted and grouped from the same places a folder is

While a pane shows results, View ▸ Sort By, the toolbar's Sort menu and the palette sort them, checked as they are sorted, with Folder after Name: an item there and in the palette, dimmed over a folder as Group By ▸ Folder is.
View ▸ Columns shows or hides the results' own columns while they show, with Folder first: an item there and in the palette, dimmed over a folder.
The List's header menu groups by the column clicked, and the empty space under the results has a short menu of View As, Group By and Sort By (none of a folder's own items: there is no one folder behind the results).

### The options can be found from the results as well as from the magnifier

They also show when one has been changed.
The results bar has an Options button that opens the same menu.
It gives up its title, to its symbol alone, before the filter gives up any of its 200 pt and before the scopes become a pop-up, as three places to search in are worth more than the word.
While any option differs from a new install's, a dot in the accent sits on Options, and on the field's magnifier while the field has the keyboard, and their tooltips name what differs.

### The results' bar keeps its filter at least 200 pt wide

With less room the scopes are one pop-up.
The scopes (the folder searched, Home, the disk) are segments, at most 160 pt each and with no "Search:" or quotes, as the toolbar's title already says what is searched, while they fit beside a filter of 200 pt, the filter giving up its width from 280 first;
with less room they are one pop-up button naming the place searched, cut short down to 72 pt so the filter keeps its 200.
Only a bar with room for neither takes the filter lower.
The pop-up is a plain button of the pane, as the segments are: a click leaves the keyboard with the results, and no arrow changes the scope while it is closed.
The filter has no icon: its mode chip and placeholder say what it is.

### A folder found takes a drop; the rest of the search results don't

A drag onto a folder among the results goes into it, whatever it came from, by the same rules as anywhere.
The results' background and files take nothing: the results come from many folders, and a drop into the folder searched would put items where they may not show again.
Resting on a folder doesn't open it, as that would leave the search.

### Search results change only where a write acted on them

They are never searched again by it.
A write started in the tab on screen (or a move dragged out to another app) acts on the results when one of its items is a result or it put items into a folder found.

- What it trashed, deleted or moved to another folder leaves the results, with every result inside it.
  What it renamed keeps its row and selection under the new name, though the search would no longer find it;
  a filter still hides a row whose new name doesn't match.
- What it put inside the folder searched is not added: a banner says "Items added since this search may not be listed." with Search Again.
  A search still running when a write changes its results shows the banner too.
  Results put away change as shown ones do.
- Writes that touch no result, writes in other tabs and windows, and Empty Trash leave the results alone.
  Nothing watches the folders searched: a search of Home or the disk would see every change on the Mac.

## Batch rename

### Batch rename's regular expressions are `NSRegularExpression`'s

The pattern is handed to it as typed: `\d`, `\w`, `\s` and `\b` are Unicode's, case folds as ICU does, and a pattern it can't read says only "The pattern isn't valid.", as the system says no more.
`$1`, `$&`, `$<name>` and `$$`, named groups and Match case stay;
plain-text Replace Text matches letter by letter.
JavaScript-only syntax (`\u{…}`, `[]`, `[^]`, `\0`) is refused, and a saved preset that holds it says so.

- A pattern that takes too long, on one name or on all the names together, makes the sheet say the pattern takes too long, and nothing is renamed;
  the limits are in [records/search-walk.md](../records/search-walk.md).

### Format's Name and Date by Date Taken leaves an item without a date taken under its name

Such an item is a picture or movie without the date, a file in iCloud only, anything else and a folder.
It is never given another date in its place.
Its row says "No change" and "Skipped: no date taken", as a row skipped for a taken name says why, and the footer counts it among those skipped.
Until the dates taken are read, the sheet says it is checking names and no item is shown as without one.
The dates are read from the files as the List's Date Taken reads them: a picture's EXIF, a movie's own metadata ([views/lists.md](views/lists.md#date-taken-is-a-group-an-order-and-a-list-column), "Date Taken").

### The Rename sheet's preview lists every item

It lists them however many, so every new name, and every clash, can be found before anything is renamed.
How long 50,000 rows take to lay out is in [records/behavior-measurements.md](../records/behavior-measurements.md).

## Go To, Move To and Extract To

### Go To, Move To and Extract To are one box with two purposes

Make Alias In…, Make Symbolic Link In… and Make Relative Symbolic Link In… are Move To's box too, with their own title ("Make Alias of “Report.pdf” In", "Make Symbolic Links to 3 Items In") and button (Make Alias, Make Link, Make Relative Link); all that is said of Move To below holds for them.

They share the field, the completions, the ranking and the keys, so a fix to the field is made once.

- A few letters find the folders opened before and the favorites, then the folders of the folder on screen, each said to be "In this folder", so a folder right under the one shown, never opened, is found by its name without "./" first.
  They come from the list already read, so nothing is asked of the disk;
  they match by name alone, as the folder they are in would match them all;
  none is listed before something is typed, and none over search results.
  The field's placeholder names "./" beside "/" and "~".
  Not built: the folders beside the one shown, as they would need its parent read at every open, and "../" lists them.
- Go To (⌘K, ⇧⌘G) opens empty with the best place selected, and Return or a click on a row goes there at once: going somewhere is quick and Back undoes it.
  Typing a path to a valid file, alias, symlink to a file, or package (without a trailing `/`) opens its containing folder, scrolls to the item and selects it, and focuses the list;
  a package typed with a trailing `/` or picked from recent or favorite folders opens inside it, while a regular file with a trailing `/` stays in the box with an error.
  If the containing folder is already on screen, Go To stays there without pushing a duplicate history step and still scrolls to the file;
  if the file is hidden while Hidden Files is off (or a sidecar folded with its picture), the folder opens and a toast says so.
  In Go To's path mode, completions suggest folders first and then files and packages (without a trailing `/`), while Move To, Extract To and the path bar remain folders-only.
- Paths wrapped in matching single or double quotes (`'…'` or `"…"`, including shell-escaped quotes inside) are unwrapped for Go To, Move To, Extract To and the path bar while preserving spaces inside the quotes;
  unquoted shell backslash escapes fall back to unescaping when the literal path does not exist on disk.
- Move To and Extract To choose where items go, so they open on the folder shown with nothing in the list selected;
  a click only puts a folder in the field, the pointer over a row selects nothing, and Return or a double click sends the items where the field says.
  Their list adds the folders chosen there before and puts the other pane's folder first.
- A folder typed that doesn't exist yet, in one that does, is made after a second Return, the button saying Create Folder and Move (or Extract, Make Alias, Make Link, Make Relative Link).
  Before any Return, once the disk says such a folder can be made, the empty list says so and how, in place of "No folders match this path": "No folders match this path. Press Return twice to create the folder “test” and move the item into it." (extract the archive, make the alias, the link or the relative link; "the 3 items" for several).
  It says it only where the first Return would offer to make it: not for a folder in one that isn't there either, in the Trash, inside an item being moved, or with a name a folder can't have.
  It is a New Folder of its own, undone apart from the move, and none is made inside an item being moved or in the Trash.
- ↑ and ↓ put the selected folder's path in the field;
  Esc gives back what was typed, and a second Esc closes the box.
  Tab completes, and moves the focus only when there is nothing to complete;
  ⇧Tab always moves it.
  "./" and "../" are paths from the folder on screen.

#### ⌘↩ in Go To, or ⌘ held with a click, opens a new tab

⌘↩ in Go To, or ⌘ held with a click on a row or on Open, opens a new tab instead, right after the tab and in front, and the box closes first, as a dialog up holds the tabs (at the tab limit the notice says why none opened).
A folder opens in it with the list given the keyboard; a file or package opens its folder there selected as Return selects it, a hidden or folded one with Return's toast instead.
The visit counts as a Go To, at once, as Return's does; a tab opened any other way (⌘-double-click, the menus) counts its folder once it has stayed or been used.
The path is resolved as Return resolves it, and a folder that isn't there, isn't a folder or can't be opened stays in the box with Go To's own error, an opened folder that is gone leaving the list, with no tab opened: a new tab that can't read its folder opens the one above it.
While ⌘ alone is held, Open reads Open in New Tab, the name the app gives the action elsewhere, growing to fit with Cancel moving left beside it, and back when ⌘ is let go of; ⌘ still down from ⌘K as the box opens leaves it Open, and so does the window ceasing to be the key one.
The hint above the list ends with "⌘↩ New Tab", after "⇥ Complete" or "⌘⌫ Remove from List" where those show.
Move To and Extract To open no tab: they have no such hint, their button keeps its title, and ⌘↩ does nothing there.
