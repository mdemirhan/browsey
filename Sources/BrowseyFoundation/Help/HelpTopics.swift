// The Help window's topics, in the order its sidebar lists them, as the guide on the web orders its guides: a short
// line for each thing, the keys it has now, and each section's place in the guide (`guide`).

extension HelpContent {
    public static let topics: [HelpTopic] = [
        HelpTopic(
            id: .navigation, title: "Getting around",
            intro: "Move between folders with the folder tree, the list and the path bar under it.",
            sections: [
                HelpSection(
                    title: "Folders", guide: "getting-started.html#the-window-at-a-glance",
                    rows: [
                        HelpRow(
                            label: "Folder tree",
                            description:
                                "Click a folder to open it. Click its arrow to show its subfolders without opening it. Double-click a folder to open it and show its subfolders, or to hide them."
                        ),
                        HelpRow(
                            label: "File list",
                            description:
                                "Double-click a folder to open it. Back and Forward go to the folders you were in before and after. Hold either button for a list of them."
                        ),
                        HelpRow(
                            label: "Go To",
                            description:
                                "{openLocationSheet} finds a folder you have opened, or a favorite, from a few letters of its name. Start with `/`, `~` or `./` to type a folder or file path. Tab completes the path. ⌘↩ opens the folder in a new tab."
                        ),
                        HelpRow(
                            label: "Path bar",
                            description:
                                "Click a folder in it to go there. Click a › for a list of the folders in the folder before it. Double-click the bar to type a path."
                        ),
                        HelpRow(
                            label: "Favorites",
                            description:
                                "Right-click a folder and choose Add to Favorites, or use {toggleFavorite}. Drag favorites to reorder them. Right-click one and choose Change Icon… to give it another icon."
                        ),
                        HelpRow(
                            label: "Disks",
                            description:
                                "Disks, disk images and servers appear under Locations. Click ⏏ beside one, or use {ejectVolume}, to eject it before you disconnect it."
                        ),
                        HelpRow(
                            label: "Tree root",
                            description:
                                "{rootTreeAtSelection} makes the selected folder the top of the tree. {goHomeRootTree} opens your home folder and makes it the top again."
                        ),
                    ]
                ),
                HelpSection(
                    title: "The folder tree’s options", guide: "views.html#the-folder-tree",
                    rows: [
                        HelpRow(
                            label: "Fold Folders You’ve Left",
                            description:
                                "An open folder folds into one row once you have opened two folders outside it. The row shows the way back to the last folder you were in inside it."
                        ),
                        HelpRow(
                            label: "Shorten Long Folders",
                            description:
                                "A long folder on your path shows only the two subfolders on each side of the one you went through. Rows such as “14 more” stand for the rest."
                        ),
                        HelpRow(
                            label: "Show where you are",
                            description:
                                "Pin Parent Folders While Scrolling keeps the folders above yours at the top of the tree. Button Back to Your Folder shows a button that scrolls back to your folder when it is out of sight."
                        ),
                        HelpRow(
                            label: "Nothing moves under the pointer",
                            description:
                                "The tree doesn’t fold or shorten folders while the pointer is over it. It does so once the pointer leaves the tree."
                        ),
                        HelpRow(
                            label: "Where they are",
                            description:
                                "The bar under the folder tree, View ▸ Folder Tree, or the toolbar’s Folder Tree Options button."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Keyboard", guide: "getting-started.html#the-keys-worth-learning-first",
                    rows: [
                        HelpRow(
                            label: "Arrow keys",
                            description: "Move the selection. In the tree, ← and → close and open folders."),
                        HelpRow(
                            label: "Type in the list",
                            description:
                                "Narrows the folder to the names with those letters. Esc shows everything again, and {focusFileSearch} searches the subfolders instead."
                        ),
                        HelpRow(
                            label: "Type in the folder tree",
                            description:
                                "Narrows the tree to the folders with those letters. Space opens the selected folder and keeps the filter. Return opens it and ends the filter."
                        ),
                        HelpRow(label: "Tab", description: "Moves the keyboard between the folder tree and the panes."),
                        HelpRow(
                            label: "Command palette",
                            description:
                                "{showCommandPalette} finds any command by name, with its keys and its place in the menus."
                        ),
                    ]
                ),
            ]),
        HelpTopic(
            id: .search, title: "Finding files",
            intro:
                "Search the folder you are in and every folder inside it as you type, or narrow what is on screen. Return or ↓ moves into the results, and Esc shows the folder again.",
            sections: [
                HelpSection(
                    title: "Plain text", guide: "finding-files.html#search",
                    rows: [
                        HelpRow(
                            label: "draft", code: true,
                            description: "Names containing “draft”"),
                        HelpRow(
                            label: "annual report", code: true,
                            description: "Names containing both words, in any order: Report, annual.pdf too"),
                        HelpRow(
                            label: "\"annual report\"", code: true,
                            description: "Words in double quotes are found together, spaces and all"),
                        HelpRow(
                            label: "!draft", code: true,
                            description: "Names without “draft”: `report !draft` finds report.pdf, not report-draft.pdf"
                        ),
                        HelpRow(
                            label: "\"report (1).pdf\"", code: true,
                            description: "Found exactly as typed: brackets, dots and `+` have no special meaning"),
                    ],
                    note:
                        "A new search matches plain text. To search with a pattern instead, choose Glob or Regex under Match As in the search options. A pattern is matched as typed, with its spaces and quotes."
                ),
                HelpSection(
                    title: "Glob patterns", guide: "finding-files.html#search",
                    rows: [
                        HelpRow(
                            label: "*.pdf", code: true,
                            description: "Names ending in .pdf"),
                        HelpRow(
                            label: "report*", code: true,
                            description: "Names starting with “report”"),
                        HelpRow(
                            label: "*draft*", code: true,
                            description: "Names containing “draft”"),
                        HelpRow(
                            label: "photo-??.jpg", code: true,
                            description: "Each `?` is exactly one character: photo-01.jpg, not photo-123.jpg"),
                        HelpRow(
                            label: "*.{jpg,png,gif}", code: true,
                            description: "Any of several endings"),
                        HelpRow(
                            label: "[a-c]*.txt", code: true,
                            description: "Starts with a, b or c. `[!a-c]` means any other character."),
                    ],
                    note:
                        "A glob must match the whole name: `report` only finds a file called exactly “report”, so add `*` where more text may follow."
                ),
                HelpSection(
                    title: "Regex patterns", guide: "finding-files.html#search",
                    rows: [
                        HelpRow(
                            label: "draft", code: true,
                            description: "Names containing “draft”"),
                        HelpRow(
                            label: "^report", code: true,
                            description: "Names starting with “report”"),
                        HelpRow(
                            label: "\\.pdf$", code: true,
                            description: "Names ending in .pdf"),
                        HelpRow(
                            label: "\\.(jpg|png)$", code: true,
                            description: "Names ending in .jpg or .png"),
                        HelpRow(
                            label: "^photo-\\d{2}\\.jpg$", code: true,
                            description: "“photo-”, two digits, “.jpg”"),
                    ], note: "A regex matches anywhere in the name unless you anchor it with `^` (start) or `$` (end)."),
                HelpSection(
                    title: "Upper and lower case, and accents", guide: "finding-files.html#search",
                    rows: [
                        HelpRow(
                            label: "report", code: true,
                            description: "Plain text ignores case: finds report.pdf and Report-final.pdf"),
                        HelpRow(
                            label: "resume", code: true,
                            description: "A plain letter finds its accented forms: résumé.pdf and Resume.txt"),
                        HelpRow(
                            label: "résumé", code: true,
                            description: "A letter typed with its accent finds only that letter: résumé.pdf"),
                        HelpRow(
                            label: "Report", code: true,
                            description:
                                "In a glob or a regex, a capital letter makes the search case-sensitive: only Report-final.pdf"
                        ),
                    ]),
                HelpSection(
                    title: "Conditions", guide: "finding-files.html#conditions",
                    rows: [
                        HelpRow(
                            label: "Typing one",
                            description:
                                "Type a word and a colon, such as `kind:`, and the list under the field offers its values. Press ↓ to go into the list, and Esc to close it. The rest is the name to find."
                        ),
                        HelpRow(
                            label: "kind:image", code: true,
                            description:
                                "Kind, as the Kind column shows it: `kind:image` finds JPEG and PNG images, `kind:pdf` PDFs. Quotes for several words: `kind:\"plain text\"`."
                        ),
                        HelpRow(
                            label: "category:code", code: true,
                            description:
                                "Category, as the Category column shows it: picture, movie, music, document, pdf, spreadsheet, presentation, text, code, archive, application, folder and others. Plain words work too: `photo`, `video`, `doc`."
                        ),
                        HelpRow(
                            label: "ext:docx", code: true,
                            description:
                                "The name’s extension, typed without its dot; `ext:none` for names without one, `ext:.none` for the extension “none”."
                        ),
                        HelpRow(
                            label: "size:>10mb", code: true,
                            description:
                                "Larger than 10 MB. `<500kb` finds smaller than 500 KB. `>=1mb` and `<=1mb` include 1 MB itself. `1mb..10mb` finds sizes between the two. Units are `b`, `kb`, `mb` and `gb`, or `k`, `m` and `g`."
                        ),
                        HelpRow(
                            label: "size:1.5mb", code: true,
                            description:
                                "A size alone is that size to its last digit: 1.5 MB up to 1.6 MB; `size:1mb` is 1 MB up to 2 MB, and `size:1000b` exactly 1,000 bytes."
                        ),
                        HelpRow(
                            label: "Dates",
                            description:
                                "`modified:`, `created:`, `added:` and `opened:` take `today`, `week` or `year`. `7d` means the last 7 days, and `2w`, `3m` and `1y` work the same way. A day `2026-03-15` or a month `2026-03` can follow `<` or `>`. `2026-01..2026-03` finds dates between the two."
                        ),
                        HelpRow(
                            label: "tag:red", code: true,
                            description:
                                "Finder’s tags, by name, in quotes when the name has a space: `tag:\"To Do\"`."),
                        HelpRow(
                            label: "color:red", code: true,
                            description:
                                "A tag of that color, whatever its name: red, orange, yellow, green, blue, purple or gray (`grey` too)."
                        ),
                        HelpRow(
                            label: "is:locked", code: true,
                            description:
                                "File, folder, alias, link, hidden, locked, readonly, executable, empty, tagged, cloud, downloaded or broken. A comma for either (`is:link,alias`), `not:` for neither (`not:hidden,locked`). `is:cloud` finds files kept only in iCloud, without downloading them."
                        ),
                        HelpRow(
                            label: "owner:me", code: true,
                            description: "Who owns an item: `me`, a user’s name such as `root`, or a user’s number."),
                        HelpRow(
                            label: "perm:755", code: true,
                            description:
                                "Permissions as digits (`644`) or as `ls` shows them (`rwxr-xr-x`); `?` matches any digit or letter."
                        ),
                        HelpRow(
                            label: "from:github.com", code: true,
                            description:
                                "Downloaded from an address with those letters, as Get Info shows under Where from."),
                        HelpRow(
                            label: "skip:node_modules", code: true,
                            description:
                                "Leaves out every folder of that name, and what is in it, whatever its capitals; quotes for a name with a space: `skip:\"My Builds\"`."
                        ),
                        HelpRow(
                            label: "All or either",
                            description:
                                "Every word must match: `tag:red tag:blue` finds items with both tags. A comma gives a choice: `tag:red,blue` finds either."
                        ),
                        HelpRow(
                            label: "Not",
                            description:
                                "`!` asks for anything else: `kind:!pdf`, `tag:!red`, `size:!1mb`. A name without a word: `!draft`."
                        ),
                        HelpRow(
                            label: "No text needed",
                            description:
                                "A condition alone is a search: `kind:pdf size:>100mb` finds every PDF over 100 MB where you search."
                        ),
                        HelpRow(
                            label: "From the menu",
                            description:
                                "The magnifier’s menu lists each condition after the options: picking one types its word into the field. Edit ▸ Clear Search Conditions takes them out of the text."
                        ),
                        HelpRow(
                            label: "More room",
                            description:
                                "Edit ▸ Advanced Search…, or the button at the field’s end, opens the search in a larger box that says how it reads and lists every condition to click."
                        ),
                    ]),
                HelpSection(
                    title: "Matching the full path", guide: "finding-files.html#search",
                    rows: [
                        HelpRow(
                            label: "**/src/**/*.ts", code: true,
                            description: "Glob: .ts files anywhere under a folder named “src”"),
                        HelpRow(
                            label: "**/docs/*", code: true,
                            description: "Glob: items directly inside any folder named “docs”"),
                        HelpRow(
                            label: "/src/.*\\.ts$", code: true,
                            description: "Regex: the same .ts files under “src”"),
                    ],
                    note:
                        "With Match set to Full Path, the pattern is compared with the whole path from the top of the disk, including the folders above the one you search. Start a glob with `**/`. For names alone, use Match: Name."
                ),
                HelpSection(
                    title: "Options", guide: "finding-files.html#search",
                    rows: [
                        HelpRow(label: "Match", description: "Name, or Full Path from the top of the disk."),
                        HelpRow(
                            label: "Match As",
                            description: "Plain Text, a Glob or a Regex pattern. Conditions read the same in all three."
                        ),
                        HelpRow(label: "Search Subfolders", description: "Also look in the folders below this one."),
                        HelpRow(
                            label: "Hidden files", description: "Found when the list shows them ({toggleHiddenFiles})."),
                        HelpRow(label: "Skip .git Folders", description: "Keeps Git’s own files out of the results."),
                    ]
                ),
                HelpSection(
                    title: "Results", guide: "finding-files.html#search",
                    rows: [
                        HelpRow(
                            label: "Search elsewhere",
                            description:
                                "The bar above the results switches to Home, the disk the folder is on, or the startup disk."
                        ),
                        HelpRow(
                            label: "Filter",
                            description:
                                "The Filter field narrows the results by name or folder without searching again."),
                        HelpRow(
                            label: "Open",
                            description:
                                "Opening a folder in the results goes there and ends the search. {revealInFolder} shows a result in its folder, and {showLastSearchResults} brings the results back."
                        ),
                        HelpRow(
                            label: "After changes",
                            description:
                                "Results don’t search again by themselves. Items you move or delete leave the results, and items you rename stay. Search Again in the note above them, or {refreshOrApplySearchSort}, searches again."
                        ),
                        HelpRow(
                            label: "Limits",
                            description:
                                "Search stops at \(FormatLocale.count(SearchLimits.resultLimit)) results. What you have no permission to read is passed over."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Narrowing the folder", guide: "finding-files.html#the-filter-bar",
                    rows: [
                        HelpRow(
                            label: "Filter Bar",
                            description:
                                "{toggleFilterBar} shows the Filter Bar, which narrows the folder by tags, rating, category, date or extension. What you choose in it stays as you go to other folders."
                        ),
                        HelpRow(
                            label: "Dates",
                            description:
                                "Date lists the years, months or days the folder’s dates fall in: → opens a year or month and ← closes it. The menu at its top chooses which date it reads, such as Date Taken."
                        ),
                        HelpRow(
                            label: "Keep a name",
                            description:
                                "{togglePinFilter}, the + beside a name you typed, keeps it as a filter in every folder."
                        ),
                    ]
                ),
            ]),
        HelpTopic(
            id: .files, title: "Copying and moving",
            intro: "Copy, cut and paste files, gather them from several folders, and undo any of it.",
            sections: [
                HelpSection(
                    title: "Copy, cut and paste", guide: "copy-and-move.html#cut-copy-and-paste",
                    rows: [
                        HelpRow(
                            label: "Copy, cut, paste",
                            description:
                                "Paste and New Folder go into the folder on screen. Right-click another folder to paste into it."
                        ),
                        HelpRow(
                            label: "Gather from several folders",
                            description:
                                "{addToCopied} and {addToCut} add to the clipboard instead of starting over. One paste then copies and moves everything, and one Undo takes it back."
                        ),
                        HelpRow(
                            label: "Move instead of copy",
                            description: "{moveItemsHere} moves everything on the clipboard here, copied items too."),
                        HelpRow(
                            label: "What was copied",
                            description:
                                "Copied and cut items keep a mark. The toolbar’s Clipboard button, or {showClipboard}, lists them to switch, take off or clear."
                        ),
                        HelpRow(
                            label: "From the folder tree",
                            description:
                                "With the tree active, Copy and Cut take the folder it is on, never the list’s selection."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Moving", guide: "copy-and-move.html#between-two-panes",
                    rows: [
                        HelpRow(
                            label: "Two panes",
                            description:
                                "{copyToOtherPane} copies the selection into the other pane’s folder, and {moveToOtherPane} moves it there."
                        ),
                        HelpRow(
                            label: "Move to a folder",
                            description:
                                "{moveSelection} asks where: type a few letters of a folder’s name. A folder that doesn’t exist yet is made on the way."
                        ),
                        HelpRow(
                            label: "Drag",
                            description:
                                "Drag items onto a folder to move them there. A folder on another disk gets copies instead. Hold Option to copy, or Command to move. Hold the items over a folder to open it."
                        ),
                        HelpRow(
                            label: "With other apps",
                            description:
                                "Drag in from Finder, and out to Finder, the Dock, an email or the desktop, by Finder’s rules."
                        ),
                    ]
                ),
                HelpSection(
                    title: "To and from other apps", guide: "copy-and-move.html#with-other-apps",
                    rows: [
                        HelpRow(
                            label: "Files",
                            description:
                                "Files copied or cut in Browsey paste in Finder and other apps. Files copied in another app paste here as copies, and {moveItemsHere} moves them instead. Finder has no Cut: it copies files you cut in Browsey, and Finder’s Move Item Here moves them."
                        ),
                        HelpRow(
                            label: "Text in between",
                            description:
                                "Copying text or a picture leaves your files on the clipboard: Paste still pastes them here. The Clipboard button’s list then offers to copy them again for other apps."
                        ),
                        HelpRow(
                            label: "Put Back",
                            description:
                                "When a copy here or in another app replaces the items you gathered with Add to Copied Items or Add to Cut Items, Browsey keeps them. A red dot on the Clipboard button shows this. Put Back in the button’s list brings them back."
                        ),
                        HelpRow(
                            label: "Image or text as a file",
                            description:
                                "{pasteAsFile} saves an image or text copied in another app as a new file in the folder on screen."
                        ),
                        HelpRow(
                            label: "A file’s image or text",
                            description:
                                "{copyContents} puts the selected file’s picture or text on the Mac’s clipboard, to paste in another app."
                        ),
                        HelpRow(label: "Paths", description: "{copyPath} copies the selected items’ paths as text."),
                        HelpRow(
                            label: "Sharing",
                            description: "{shareSelection} opens the share menu: AirDrop, Mail, Messages and more."),
                    ]
                ),
                HelpSection(
                    title: "When names collide", guide: "copy-and-move.html#when-names-collide",
                    rows: [
                        HelpRow(
                            label: "Each item or all",
                            description:
                                "For each item already there, choose Skip, Keep Both or Replace, or Merge for a folder. To answer for all of them at once, choose Skip, Add Missing, Keep Both or Replace All. Each row shows the size and date of both items."
                        ),
                        HelpRow(
                            label: "Replace if Newer",
                            description:
                                "Merges folders, and replaces a file only if the one being pasted is newer, to bring a copy up to date. Not offered on FAT disks such as most USB sticks."
                        ),
                        HelpRow(label: "Nothing is lost", description: "Replaced items go to the Trash."),
                    ]
                ),
                HelpSection(
                    title: "Undo and Redo", guide: "copy-and-move.html#undo-and-what-keeps-your-files-safe",
                    rows: [
                        HelpRow(
                            label: "Undo",
                            description:
                                "{undo} takes back the last change to your files, then the one before, and Edit ▸ Undo names it. {redo} does it again."
                        ),
                        HelpRow(
                            label: "What you can undo",
                            description:
                                "Renames, moves on one disk, Move to Trash, New Folder, copies, Duplicate, Paste as File, Convert Images, Compress, Extract, Replace and Merge, tags, and permissions."
                        ),
                        HelpRow(
                            label: "Nothing is deleted",
                            description: "What Undo takes away goes to the Trash, so Redo or the Trash brings it back."),
                        HelpRow(
                            label: "What can’t be undone",
                            description:
                                "Moves to another disk, Delete Immediately and Empty Trash. Undo says so, and goes on to what you did before."
                        ),
                        HelpRow(
                            label: "If something changed",
                            description:
                                "Undo checks first, asks before moving an item you edited to the Trash, and never puts anything in another item’s place."
                        ),
                        HelpRow(
                            label: "When you quit",
                            description:
                                "Browsey remembers what you did while it is open; after a relaunch there is nothing to undo."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Trash, aliases and tags", guide: "copy-and-move.html#everyday-file-commands",
                    rows: [
                        HelpRow(
                            label: "Move to Trash",
                            description:
                                "{trashSelection} moves the selection to the Trash, and {undo} puts it back. To bring back something older, drag it out of the Trash."
                        ),
                        HelpRow(
                            label: "The Trash",
                            description:
                                "The Empty button at the top of the Trash empties it, after asking. {deleteImmediately} deletes the selected items there for good."
                        ),
                        HelpRow(
                            label: "Aliases and Symbolic Links",
                            description:
                                "{makeAlias} makes an alias beside each item. An alias finds its item even after the item moves. {makeSymbolicLink} makes a symbolic link, for Terminal, scripts and git. It breaks if the item moves. A relative symbolic link keeps working when the link and the item move together, for example when you rename, copy or zip the folder that holds both. File ▸ Aliases and Symbolic Links also makes them in a folder you choose. {showOriginal} selects the original of an alias or link."
                        ),
                        HelpRow(
                            label: "Tags",
                            description:
                                "Right-click for Finder’s colors, or Tags… ({editTags}) for any tag. {tagKey1} to {tagKey7} add a tag with one key, and {removeAllTags} takes every tag off."
                        ),
                    ]
                ),
            ]),
        HelpTopic(
            id: .tabs, title: "Tabs and panes",
            intro: "Work in several folders at once, and bring back a layout with a key.",
            sections: [
                HelpSection(
                    title: "Tabs", guide: "tabs.html#tabs",
                    rows: [
                        HelpRow(
                            label: "New tab",
                            description:
                                "{newTab} opens a tab on the folder you are in, with the same items selected, up to \(AppPreferenceLimits.openTabsLimit) in a window."
                        ),
                        HelpRow(
                            label: "Open in New Tab",
                            description:
                                "{openSelectionInNewTab}, right-click a folder, ⌘-double-click it, or press ⌘↩ in Go To."
                        ),
                        HelpRow(
                            label: "Each tab",
                            description:
                                "Keeps its own folder, history, folder tree, view, order and search. A search keeps running in the background."
                        ),
                        HelpRow(
                            label: "Moving between tabs",
                            description:
                                "{selectNextTab} and {selectPreviousTab}. Drag a tab out of the window for a window of its own."
                        ),
                        HelpRow(
                            label: "Closing",
                            description:
                                "{closePane} closes the pane you are in when the tab has two, or else the tab, in the Viewer too. {closeTab} closes the tab with both its panes. {reopenClosedTab} reopens the last tab closed, as it was."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Two panes", guide: "tabs.html#two-panes",
                    rows: [
                        HelpRow(
                            label: "Two Panes",
                            description:
                                "{toggleTwoPanes} shows a second pane, with its own folder, history, view and search. {duplicatePane} opens a copy of the pane you are in."
                        ),
                        HelpRow(
                            label: "Moving between panes",
                            description:
                                "Tab goes from the tree to the left pane and the right one. {swapPanes} swaps them."),
                        HelpRow(
                            label: "Open in the other pane",
                            description:
                                "{openSelectionInOtherPane} opens the selected folder in the other pane, or shows the selected file in that pane’s Viewer. Option-clicking a folder in the tree opens it there too."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Windows", guide: "tabs.html#tabs",
                    rows: [
                        HelpRow(
                            label: "New window", description: "{newWindow} opens a window on the folder you are in."),
                        HelpRow(
                            label: "Moving tabs",
                            description:
                                "Window ▸ Move Tab to New Window gives a tab a window of its own. Window ▸ Merge All Windows brings every window’s tabs into one window."
                        ),
                        HelpRow(
                            label: "Closing",
                            description:
                                "{closeWindow} closes the window. Browsey stays open when its last window closes."
                        ),
                        HelpRow(
                            label: "Next launch",
                            description:
                                "Browsey reopens your windows, tabs and panes. Settings → General → Reopen windows and tabs when Browsey starts turns this off."
                        ),
                    ],
                    note:
                        "Only one copy, move or delete runs at a time, across all windows. The rest of Browsey stays free to use."
                ),
                HelpSection(
                    title: "Saved views", guide: "tabs.html#save-a-layout-bring-it-back-with-a-key",
                    rows: [
                        HelpRow(
                            label: "Tab views",
                            description:
                                "Layout ▸ Save Tab View… saves the parts of this tab you check as a named tab view. Apply it from Layout, or with {applyTabView1} to {applyTabView5}."
                        ),
                        HelpRow(
                            label: "Window views",
                            description:
                                "Layout ▸ Save Window View… saves this window’s tabs as a named window view, each as it is now or with a tab view. Layout ▸ Open Window View opens it in a new window, and Layout ▸ Open Window View in This Window in place of this window."
                        ),
                        HelpRow(
                            label: "The Views window",
                            description:
                                "Layout ▸ Manage Folder Views…, Manage Tab Views… and Manage Window Views… open the Views window, to edit or remove views, and to reorder or rename tab and window views."
                        ),
                    ]
                ),
            ]),
        HelpTopic(
            id: .views, title: "Views",
            intro: "Choose how a folder looks, and give a folder a view of its own.",
            sections: [
                HelpSection(
                    title: "The six views", guide: "views.html#five-views",
                    rows: [
                        HelpRow(
                            label: "The views",
                            description:
                                "{viewAsIcons} Icons, {viewAsDetails} List, {viewAsList} Compact List, {viewAsPreviewGrid} Preview Grid, {viewAsPreviewRows} Preview Rows and {viewAsViewer} Viewer, the selected file large over a strip of the folder. Icons, Compact List and the preview views each keep their own size. The preview views and the Viewer also keep their own captions."
                        ),
                        HelpRow(
                            label: "Size",
                            description:
                                "The slider in the status bar, {increaseSize} and {decreaseSize}, or a pinch change the size. {resetSize} goes back to the default size. Each pane keeps its own size."
                        ),
                        HelpRow(
                            label: "Columns in List view",
                            description:
                                "Right-click a column heading to choose the columns, and drag a heading to move its column."
                        ),
                        HelpRow(
                            label: "Sort",
                            description:
                                "The sort button, View ▸ Sort By, or a click on a column heading. Choose the same order again to reverse it."
                        ),
                        HelpRow(
                            label: "Groups",
                            description:
                                "View ▸ Group By groups by name, a date, size, kind, category or tag. Date Taken groups photos by the day each was taken."
                        ),
                        HelpRow(
                            label: "Hidden files",
                            description: "{toggleHiddenFiles} shows them, faded, in the tab on screen."),
                    ]
                ),
                HelpSection(
                    title: "Pictures", guide: "views.html#captions-on-pictures",
                    rows: [
                        HelpRow(
                            label: "Captions",
                            description:
                                "View ▸ Captions shows nothing, the name, or the name and the exposure, under each picture or on it. In the Viewer it also sets the filmstrip’s names."
                        ),
                        HelpRow(
                            label: "Background",
                            description:
                                "View ▸ Background Behind Pictures: the window’s, a neutral gray, or black. The Viewer has its "
                                + "own."
                        ),
                        HelpRow(
                            label: "Marks",
                            description:
                                "Tags show as dots, and stars from Lightroom and other apps at a picture’s bottom left. Settings → Previews can also show each picture’s format."
                        ),
                        HelpRow(
                            label: "Sidecar files",
                            description:
                                "View ▸ Sidecar Files ▸ Fold into Pictures hides XMP and other sidecars and marks their pictures. Whatever you do to a picture, such as copying, moving or renaming it, happens to its sidecars too."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Folder views", guide: "views.html#a-view-for-each-folder",
                    rows: [
                        HelpRow(
                            label: "A view of its own",
                            description:
                                "{folderViewOptions} gives a folder its own view, order, columns, size and Viewer look. With Apply to "
                                + "Subfolders, the folders inside it use that view too."
                        ),
                        HelpRow(
                            label: "Save and Revert",
                            description:
                                "A change shows at once and is kept with Save ({updateFolderView}). Revert ({revertFolderView}) drops the change."
                        ),
                        HelpRow(
                            label: "Manage",
                            description: "Layout ▸ Manage Folder Views… lists every folder with a view of its own."),
                    ]
                ),
                HelpSection(
                    title: "Look", guide: "keys.html#look-and-feel",
                    rows: [
                        HelpRow(label: "Full screen", description: "{fullScreen}, or the window’s green button."),
                        HelpRow(
                            label: "Light, Dark, accent",
                            description:
                                "Settings → General → Appearance. Auto follows macOS. Quick Reference uses the same appearance."
                        ),
                        HelpRow(
                            label: "Toolbar",
                            description:
                                "View ▸ Customize Toolbar…, or right-click the toolbar, and drag buttons in, out and along it."
                        ),
                        HelpRow(
                            label: "Dates",
                            description:
                                "Recent dates show as Today, Yesterday or a weekday. Rest the pointer on a date for the full date and time."
                        ),
                        HelpRow(
                            label: "Permissions",
                            description: "The Permissions column shows `644`. Rest the pointer on it for `rw-r--r--`."),
                    ]
                ),
            ]),
        HelpTopic(
            id: .photos, title: "Photos",
            intro: "Look through photos and RAW files at full speed, check them with one key, and choose the best.",
            sections: [
                HelpSection(
                    title: "Looking", guide: "photos.html#open-a-photo",
                    rows: [
                        HelpRow(
                            label: "Open",
                            description:
                                "{viewFile} shows the selected photo in the Viewer. ← and → select the next or the previous photo in the folder. Esc goes back to the view you were in before."
                        ),
                        HelpRow(
                            label: "RAW files",
                            description:
                                "The camera’s JPEG shows at once, then the RAW. {viewerRawPreview} switches between them. Picture ▸ RAW Files chooses which one the RAW files in this pane show."
                        ),
                        HelpRow(
                            label: "RAW edits",
                            description:
                                "Picture ▸ RAW Files ▸ Use Saved Edits shows a RAW with its Lightroom, Camera Raw or Capture One edits. Auto-Adjust adjusts the RAWs that have no saved edits."
                        ),
                        HelpRow(
                            label: "Filmstrip",
                            description:
                                "{viewerFilmstrip} shows the folder’s files in a strip under the picture. The ⋯ menu or the view options put it down the right side instead. Drag the filmstrip’s inner edge to make its pictures bigger or smaller."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Checking", guide: "photos.html#check-a-shot-with-one-key",
                    rows: [
                        HelpRow(
                            label: "Zoom the picture",
                            description:
                                "{viewerZoom} zooms the picture to the same spot as last time, and back to fit. A double-click zooms where you click, and holding the mouse down shows a loupe. {viewerZoomActual} goes to 100% and {viewerZoom50} goes to 50%, and each fits the picture again when pressed twice."
                        ),
                        HelpRow(
                            label: "Faces",
                            description:
                                "{viewerZoomToFace} zooms the picture to the next face’s eyes, and {viewerZoomToPreviousFace} to the previous face’s. In a picture with no face, they zoom to its subjects."
                        ),
                        HelpRow(
                            label: "Histogram and exposure",
                            description:
                                "{viewerHistogram} shows the histogram. {viewerExposureWarnings} marks blown highlights in red and blocked shadows in blue."
                        ),
                        HelpRow(label: "Focus", description: "{viewerFocusPeaking} marks the edges in focus in green."),
                        HelpRow(
                            label: "Focus point",
                            description:
                                "{viewerFocusPoint} marks where the camera focused, as Sony ARW and JPEG, Canon CR2 and JPEG, and iPhone files record it. {viewerZoomToFocusPoint} zooms to that point."
                        ),
                        HelpRow(
                            label: "Scores",
                            description:
                                "{viewerScores} scores the pictures shown: how sharp each is where it matters, its faces with closed eyes in orange, and its quality."
                        ),
                        HelpRow(
                            label: "Info",
                            description: "{viewerInfo} shows the camera, lens, exposure and time over the picture."),
                        HelpRow(
                            label: "Pointer tools",
                            description:
                                "One at a time: {viewerZoomTool} zooms with a click, {viewerSelectArea} draws an area to copy at full resolution, and {viewerLiveText} selects the text in the picture."
                        ),
                        HelpRow(
                            label: "Live Text",
                            description:
                                "{viewerLiveText} finds the text in the picture. Select text to copy it, or press {selectAll} to select all of it. Click a date, address, number or link in it to use it."
                        ),
                        HelpRow(
                            label: "Rotate",
                            description:
                                "{viewerRotateRight} and {viewerRotateLeft} turn the picture on screen only. The file isn’t changed."
                        ),
                        HelpRow(
                            label: "Navigator",
                            description:
                                "When you zoom into a picture, a small view at its top left shows which part you see. Drag the box in it to move around."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Comparing", guide: "photos.html#compare-two-shots",
                    rows: [
                        HelpRow(
                            label: "Compare",
                            description:
                                "{viewerCompare} keeps this picture on the left and steps through the others on the right, zoomed together. From another view, {compare} opens Compare."
                        ),
                        HelpRow(
                            label: "Choose the better one",
                            description:
                                "{viewerMakeSelect} makes the picture on the right (Candidate) the one on the left (Select), and shows the next picture on the right. {viewerSwapCompare} swaps the two."
                        ),
                        HelpRow(
                            label: "Sync Pictures",
                            description:
                                "With {viewerSyncPictures} on, zooming or moving one of the pictures shown together moves the others too. Hold Option to do the opposite for one click or drag."
                        ),
                        HelpRow(
                            label: "Several at once",
                            description:
                                "Select several and the Viewer shows them side by side. Delete takes the picture you are on out of the selection, and {viewerExtendSelectionRight} adds the next file."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Culling", guide: "photos.html#culling",
                    rows: [
                        HelpRow(
                            label: "Tag keys",
                            description:
                                "{tagKey1} to {tagKey7} put a tag on with one press, and {removeAllTags} takes every tag off. Settings → Shortcuts → Tags chooses the tags and their keys, and can give each a key for the Viewer alone."
                        ),
                        HelpRow(
                            label: "On to the next",
                            description:
                                "Turn on Show Next File After a Tag Key in the Viewer’s ⋯ menu. A tag key then tags the photo and shows the next one."
                        ),
                        HelpRow(
                            label: "Ratings",
                            description:
                                "Stars and rejections from Lightroom and other apps show on the pictures, and the Filter Bar’s Rating narrows by them. Browsey never changes them."
                        ),
                        HelpRow(
                            label: "Rejects",
                            description:
                                "{trashSelection} moves the picture shown to the Trash, and the next one shows."),
                        HelpRow(
                            label: "Your keys",
                            description:
                                "The Viewer’s keys work while the Viewer has the keyboard. Settings → Shortcuts → Viewer changes them."
                        ),
                    ]
                ),
            ]),
        HelpTopic(
            id: .reading, title: "Reading files",
            intro: "Read code, Markdown, PDFs, documents and media right in the pane.",
            sections: [
                HelpSection(
                    title: "The Viewer", guide: "reading.html#open-a-file-in-the-pane",
                    rows: [
                        HelpRow(
                            label: "Open in Viewer",
                            description:
                                "{viewFile} shows the selected file in the Viewer. ← and → move through the folder, and Esc goes back. Settings → General → Close the Viewer when opening another folder decides whether it stays open in other folders."
                        ),
                        HelpRow(
                            label: "Quick Look",
                            description: "{quickLookSelection} previews the selected item without opening it."),
                        HelpRow(
                            label: "Several selected",
                            description:
                                "The Viewer shows the selected files together, and the arrow keys move through them. The bar says where you are, such as “3 of 12 selected”."
                        ),
                        HelpRow(
                            label: "The bar",
                            description:
                                "Read or Edit, Save, Follow, the Picture menu for pictures and the ⋯ menu; right-click the bar to choose its buttons."
                        ),
                        HelpRow(
                            label: "Cards",
                            description:
                                "An app, installer, disk image, archive, link or folder shows a card with a button to open it."
                        ),
                        HelpRow(
                            label: "The file’s commands",
                            description:
                                "In the Viewer, Rename, Duplicate, tags, Copy Path, Share and Move to Trash act on every selected item, however many the Viewer shows."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Text and code", guide: "reading.html#code-and-text",
                    rows: [
                        HelpRow(
                            label: "Edit",
                            description:
                                "Switch to Edit in the bar. {saveViewerFile} saves, and Browsey asks before leaving unsaved changes."
                        ),
                        HelpRow(label: "Find", description: "{focusFileSearch} finds text in the file shown."),
                        HelpRow(
                            label: "In your editor",
                            description:
                                "{editSelection} opens the selected file in your text editor, chosen in Settings → Files."
                        ),
                        HelpRow(
                            label: "Follow",
                            description:
                                "{openSelectionInOtherPane} shows the file in the other pane’s Viewer. Turn on Follow in that Viewer’s bar to show whatever this pane selects."
                        ),
                        HelpRow(
                            label: "Markdown",
                            description:
                                "Shows formatted, with links you can click. Return switches to Edit at the line you are reading, and Esc switches back. Pictures on the web aren’t loaded."
                        ),
                    ]
                ),
                HelpSection(
                    title: "PDFs, documents and media", guide: "reading.html#pdfs-office-files-and-media",
                    rows: [
                        HelpRow(
                            label: "Pages",
                            description:
                                "{pageUp}, {pageDown}, ↑ and ↓ go through the pages or slides. {goToPage} goes to a page by its number."
                        ),
                        HelpRow(
                            label: "Zoom a document",
                            description:
                                "{increaseSize}, {decreaseSize} and {resetSize} zoom in, zoom out and show actual size. {zoomToFit} makes a page as wide as the pane. The next file opens at the same zoom."
                        ),
                        HelpRow(
                            label: "Select and copy",
                            description: "Text can be selected and copied from PDFs, Word files and spreadsheets."),
                        HelpRow(
                            label: "Movies and sounds",
                            description:
                                "Space plays and pauses. Option-← and Option-→ go five seconds back and forward."),
                    ]
                ),
                HelpSection(
                    title: "Opening", guide: "reading.html#everything-else",
                    rows: [
                        HelpRow(
                            label: "Double-click a file",
                            description:
                                "Opens the file in its app, or in the Viewer in Preview Grid and Preview Rows. Settings → Files → Opening Files changes this. Option-double-click does the other, once."
                        ),
                        HelpRow(
                            label: "Open With",
                            description:
                                "Right-click an item for the apps that can open it. Hold Option for Always Open With."),
                        HelpRow(
                            label: "Open in Terminal",
                            description:
                                "{openInTerminal} opens a terminal in the selected folder, or the one you are in."),
                    ]
                ),
            ]),
        HelpTopic(
            id: .renaming, title: "Rename and convert",
            intro: "Rename one file or many, convert images, and make and open archives.",
            sections: [
                HelpSection(
                    title: "Renaming", guide: "renaming.html#rename-one-item",
                    rows: [
                        HelpRow(
                            label: "Rename",
                            description:
                                "{renameSelection} renames the selected item, as Return does too. Settings → Files → Opening Files can make Return show it in the Viewer instead."
                        ),
                        HelpRow(
                            label: "Several at once",
                            description:
                                "With several selected, the Rename sheet replaces text, adds numbers or dates, or changes case, showing the new names first."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Converting images", guide: "renaming.html#convert-images",
                    rows: [
                        HelpRow(
                            label: "Convert Images",
                            description:
                                "{convertImages} makes copies in JPEG, HEIC, PNG, TIFF or AVIF, beside the originals or in a folder you choose. The originals stay as they are."
                        ),
                        HelpRow(
                            label: "Size and metadata",
                            description:
                                "Resize by the longest side, a percentage or a size of your own. Pictures are never made larger. Keep the camera’s details, with or without the location."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Archives", guide: "renaming.html#compress-and-extract",
                    rows: [
                        HelpRow(
                            label: "Compress",
                            description: "{compressSelection} makes a zip of the selected items beside them."),
                        HelpRow(
                            label: "Extract",
                            description:
                                "Double-click an archive, or {extractSelection}: zip, tar, 7z, RAR, xar and more are extracted beside it, and nothing is replaced."
                        ),
                        HelpRow(
                            label: "Extract To",
                            description:
                                "{extractSelectionTo} extracts the selected archive into a folder you choose."
                        ),
                        HelpRow(
                            label: "Passwords",
                            description: "An archive with a password opens in Archive Utility instead."),
                    ],
                    note: "Undo moves what was made to the Trash."
                ),
                HelpSection(
                    title: "New files", guide: "renaming.html#new-files-and-templates",
                    rows: [
                        HelpRow(
                            label: "New File",
                            description:
                                "{newTextFile} makes an empty text file. File ▸ New File also lists your templates."),
                        HelpRow(
                            label: "Templates",
                            description:
                                "{saveAsTemplate} adds the selected files to your templates, and {openTemplatesFolder} shows your templates."
                        ),
                        HelpRow(
                            label: "New Folder",
                            description:
                                "{newFolder} makes a folder. {newFolderWithSelection} puts the selected items in a new folder."
                        ),
                    ]
                ),
            ]),
        HelpTopic(
            id: .sizes, title: "Sizes and info",
            intro: "Measure folders, see where the space went, and read everything a file can tell you.",
            sections: [
                HelpSection(
                    title: "Folder sizes", guide: "sizes.html#folder-sizes",
                    rows: [
                        HelpRow(
                            label: "Calculate",
                            description:
                                "{calculateSize}, or Calculate size in the status bar, measures the selected folders and every folder inside them."
                        ),
                        HelpRow(
                            label: "By themselves",
                            description:
                                "With the Info panel open, folders in your home folder are measured when you select them, or the folder you’re in when nothing is selected. Settings → General → Calculate folder sizes automatically can do this always, even with the panel closed, or never."
                        ),
                        HelpRow(
                            label: "Measure again",
                            description:
                                "A measured size has a refresh button, and Stop stops a measurement. The size stays until the new one is ready."
                        ),
                        HelpRow(
                            label: "Free space",
                            description:
                                "The status bar says the room left at a disk’s top folder, or everywhere with Settings → General → Show available space in every folder."
                        ),
                        HelpRow(
                            label: "What takes the space",
                            description: "Sort List view by Size: each row gets a bar for its share."),
                        HelpRow(
                            label: "What’s running",
                            description:
                                "The ring at the end of the toolbar’s title fills while files are copied, moved, deleted or measured. Click it to see each task, with a Stop button."
                        ),
                    ]
                ),
                HelpSection(
                    title: "The Info panel", guide: "sizes.html#the-info-panel",
                    rows: [
                        HelpRow(
                            label: "Info panel",
                            description: "{toggleInfoPanel} shows everything the selection has, in sections that fold."),
                        HelpRow(
                            label: "Photos",
                            description:
                                "Camera, lens, exposure and location. Rating & Keywords shows what Lightroom and other apps saved. All Metadata… lists every field."
                        ),
                        HelpRow(
                            label: "Copy a value", description: "Right-click a row’s title to copy its value whole."),
                        HelpRow(
                            label: "A window of its own",
                            description:
                                "The button beside the panel’s close button puts it in a window of its own."
                        ),
                    ]
                ),
                HelpSection(
                    title: "Permissions", guide: "sizes.html#permissions-locked-and-hidden",
                    rows: [
                        HelpRow(
                            label: "Edit permissions",
                            description:
                                "Edit… beside Sharing & Permissions changes Read, Write and Run, the Mode, Locked and Hidden, for one item or many. One Undo puts it all back."
                        )
                    ]
                ),
            ]),
        HelpTopic(
            id: .shortcuts, title: "Keyboard shortcuts",
            intro:
                "Every shortcut, grouped by what it is for, with the keys each has now. View ▸ Command Palette… runs any command by name. Settings → Shortcuts changes the keys, and its Search by Keys button finds the command that has the keys you press.",
            sections: []),
    ]

    static let shortcutItems: [HelpShortcutItem] = [
        HelpShortcutItem(group: .navigation, .command(.goBack), "Go back to the folder you were in before"),
        HelpShortcutItem(
            group: .navigation, .command(.goForward), "Go forward again, to the folder you went back from"),
        HelpShortcutItem(
            group: .navigation, .command(.goEnclosingFolder), "Open the folder that holds the one you are in"),
        HelpShortcutItem(
            group: .navigation, .command(.openSelectedItem),
            "Open the selected item, or expand or collapse the folder in the tree"),
        HelpShortcutItem(
            group: .navigation, .command(.openLocationSheet),
            "Go to a folder by name, or type a folder or file path"),
        HelpShortcutItem(
            group: .reading, .command(.goToPage), "Go to a page or slide by number in the Viewer"),
        HelpShortcutItem(
            group: .navigation, .command(.goHomeRootTree),
            "Open your home folder and make it the top of the folder tree"),
        HelpShortcutItem(group: .navigation, .command(.goDocuments), "Open your Documents folder"),
        HelpShortcutItem(group: .navigation, .command(.goDesktop), "Open your Desktop folder"),
        HelpShortcutItem(group: .navigation, .command(.goDownloads), "Open your Downloads folder"),
        HelpShortcutItem(group: .navigation, .command(.goLibrary), "Open the Library folder in your home folder"),
        HelpShortcutItem(group: .navigation, .command(.goMacintoshHD), "Open the startup disk"),
        HelpShortcutItem(group: .navigation, .command(.goApplications), "Open the Applications folder"),
        HelpShortcutItem(
            group: .navigation, .command(.goTrash), "Open the Trash, to see what is in it or drag something back out"),
        HelpShortcutItem(
            group: .navigation, .command(.rootTreeAtSelection),
            "Make the selected folder, or the one you are in, the top of the folder tree"),
        HelpShortcutItem(group: .tabs, .command(.newWindow), "Open a new window on the folder you are in"),
        HelpShortcutItem(group: .tabs, .command(.newTab), "Open a new tab on the folder you are in"),
        HelpShortcutItem(group: .tabs, .command(.openSelectionInNewTab), "Open the selected folder in a new tab"),
        HelpShortcutItem(
            group: .tabs, .command(.openSelectionInNewWindow), "Open the selected folder in a new window"),
        HelpShortcutItem(group: .tabs, .command(.moveTabToNewWindow), "Move the tab to a window of its own"),
        HelpShortcutItem(group: .tabs, .command(.mergeAllWindows), "Bring every window’s tabs into this window"),
        HelpShortcutItem(
            group: .tabs, .command(.saveTabView), "Save the parts of this tab you check as a named tab view"),
        HelpShortcutItem(group: .tabs, .command(.applyTabView1), "Apply the first tab view to this tab"),
        HelpShortcutItem(group: .tabs, .command(.applyTabView2), "Apply the second tab view to this tab"),
        HelpShortcutItem(group: .tabs, .command(.applyTabView3), "Apply the third tab view to this tab"),
        HelpShortcutItem(group: .tabs, .command(.applyTabView4), "Apply the fourth tab view to this tab"),
        HelpShortcutItem(group: .tabs, .command(.applyTabView5), "Apply the fifth tab view to this tab"),
        HelpShortcutItem(
            group: .tabs, .command(.saveWindowView),
            "Save this window’s tabs, as they are or with tab views, as a window view"),
        HelpShortcutItem(group: .tabs, .command(.openWindowView1), "Open the first window view in a new window"),
        HelpShortcutItem(group: .tabs, .command(.openWindowView2), "Open the second window view in a new window"),
        HelpShortcutItem(group: .tabs, .command(.openWindowView3), "Open the third window view in a new window"),
        HelpShortcutItem(group: .tabs, .command(.openWindowView4), "Open the fourth window view in a new window"),
        HelpShortcutItem(group: .tabs, .command(.openWindowView5), "Open the fifth window view in a new window"),
        HelpShortcutItem(
            group: .tabs, .command(.openWindowView1InThisWindow), "Open the first window view in this window"),
        HelpShortcutItem(
            group: .tabs, .command(.openWindowView2InThisWindow), "Open the second window view in this window"),
        HelpShortcutItem(
            group: .tabs, .command(.openWindowView3InThisWindow), "Open the third window view in this window"),
        HelpShortcutItem(
            group: .tabs, .command(.openWindowView4InThisWindow), "Open the fourth window view in this window"),
        HelpShortcutItem(
            group: .tabs, .command(.openWindowView5InThisWindow), "Open the fifth window view in this window"),
        HelpShortcutItem(
            group: .tabs, .command(.toggleTwoPanes),
            "Show a second pane beside this one, or close the pane you aren’t in"),
        HelpShortcutItem(
            group: .tabs, .command(.duplicatePane),
            "Show a copy of this pane beside it, in place of the other pane if there is one"),
        HelpShortcutItem(group: .tabs, .command(.switchToOtherPane), "Move the keyboard to the other pane"),
        HelpShortcutItem(
            group: .tabs, .command(.openSelectionInOtherPane),
            "Open the selected folder, or show the selected file, in the other pane"),
        HelpShortcutItem(
            group: .files, .command(.copyToOtherPane), "Copy the selected items into the other pane’s folder"),
        HelpShortcutItem(
            group: .files, .command(.moveToOtherPane), "Move the selected items into the other pane’s folder"),
        HelpShortcutItem(group: .tabs, .command(.swapPanes), "Swap the two panes, left for right"),
        HelpShortcutItem(
            group: .tabs, .command(.closeOtherPane), "Close the pane you aren’t in, keeping the one you are in"),
        HelpShortcutItem(
            group: .tabs, .command(.showFolderInOtherPane), "Show this pane’s folder in the other pane"),
        HelpShortcutItem(
            group: .tabs, .command(.goToOtherPaneFolder), "Open the other pane’s folder in this pane too"),
        HelpShortcutItem(group: .tabs, .command(.equalizePanes), "Make the two panes equally wide"),
        HelpShortcutItem(
            group: .tabs, .command(.closePane),
            "Close the pane you are in, or this tab when it shows only one"),
        HelpShortcutItem(
            group: .tabs, .command(.closeTab),
            "Close this tab with both its panes, or the window when it is the last tab"),
        HelpShortcutItem(group: .tabs, .command(.selectNextTab), "Show the tab to the right of this one"),
        HelpShortcutItem(group: .tabs, .command(.selectPreviousTab), "Show the tab to the left of this one"),
        HelpShortcutItem(group: .tabs, .command(.reopenClosedTab), "Reopen the tab you closed last"),
        HelpShortcutItem(
            group: .tabs, .command(.duplicateTab), "Open another tab like this one, on the same folder"),
        HelpShortcutItem(group: .tabs, .command(.closeWindow), "Close this window and all of its tabs"),
        HelpShortcutItem(group: .navigation, .command(.focusTreePane), "Move the keyboard to the folder tree"),
        HelpShortcutItem(group: .navigation, .command(.focusContentPane), "Move the keyboard to the file list"),
        HelpShortcutItem(
            group: .navigation, .fixed("Tab"),
            "Move between the tree and the list, or with two panes, the tree, the left pane and the right pane"),
        HelpShortcutItem(group: .navigation, .fixed("Shift+Down"), "Extend the selection (⇧↑, the other way)"),
        HelpShortcutItem(group: .navigation, .fixed("Home"), "Select the first item (↘, the last)"),
        HelpShortcutItem(group: .navigation, .command(.halfPageDown), "Move the selection half a page down the list"),
        HelpShortcutItem(group: .navigation, .command(.halfPageUp), "Move the selection half a page up the list"),
        HelpShortcutItem(group: .navigation, .command(.pageDown), "Move the selection one page down the list"),
        HelpShortcutItem(group: .navigation, .command(.pageUp), "Move the selection one page up the list"),
        HelpShortcutItem(
            group: .navigation, .fixed("Shift+PageDown"),
            "Extend the selection by a page (⇧ with any of the page keys above)"),
        HelpShortcutItem(
            group: .navigation, .fixed("Ctrl+Return"),
            "Open the context menu beside the selected items, or the folder's menu when nothing is selected"),
        HelpShortcutItem(group: .navigation, .command(.refreshOrApplySearchSort), "Refresh the current folder"),
        HelpShortcutItem(
            group: .reading, .command(.openSelection), "Open the selected items: a folder here, a file in its app"),
        HelpShortcutItem(
            group: .reading, .command(.editSelection), "Open the selected files in the text editor chosen in Settings"),
        HelpShortcutItem(
            group: .reading, .command(.quickLookSelection), "Preview the selected item without opening it"),
        HelpShortcutItem(
            group: .reading, .command(.viewFile),
            "Show the selected file in the Viewer, over a strip of the folder"),
        HelpShortcutItem(
            group: .reading, .command(.saveViewerFile), "Save the edits to the file the Viewer shows in this pane"),
        HelpShortcutItem(
            group: .reading, .command(.nextViewerFile), "Select the next item of the folder, in the Viewer"),
        HelpShortcutItem(
            group: .reading, .command(.previousViewerFile),
            "Select the previous item of the folder, in the Viewer"),
        HelpShortcutItem(
            group: .reading, .command(.firstViewerFile), "Select the first item of the folder, in the Viewer"),
        HelpShortcutItem(
            group: .reading, .command(.lastViewerFile), "Select the last item of the folder, in the Viewer"),
        HelpShortcutItem(
            group: .reading, .command(.closeViewer), "Leave the Viewer for the view the pane was in before"),
        HelpShortcutItem(
            group: .reading, .command(.viewerEditing), "Switch the text the Viewer shows between Read and Edit"),
        HelpShortcutItem(
            group: .reading, .command(.viewerFollow),
            "Turn Follow on or off: the Viewer shows what the other pane selects"),
        HelpShortcutItem(
            group: .reading, .command(.viewerPreview),
            "Switch Markdown, HTML, SVG, CSV or JSON between its source and its Preview"),
        HelpShortcutItem(
            group: .reading, .command(.viewerRevert), "Put back the text as the file has it, letting go of the edits"),
        HelpShortcutItem(
            group: .reading, .command(.viewerNextAfterTagKey),
            "Turn on or off showing the next item after each tag key in the Viewer"),
        HelpShortcutItem(
            group: .reading, .command(.viewerWrapLines), "Wrap the Viewer’s long lines at its width, or let them run"),
        HelpShortcutItem(
            group: .reading, .command(.viewerLineNumbers), "Show or hide the line numbers beside the Viewer’s text"),
        HelpShortcutItem(
            group: .photos, .command(.viewerRawEmbeddedThenRaw),
            "Show a RAW’s embedded JPEG at once, then the RAW once it is read"),
        HelpShortcutItem(
            group: .photos, .command(.viewerRawEmbeddedOnly), "Show only the JPEG a RAW holds, never the RAW itself"),
        HelpShortcutItem(
            group: .photos, .command(.viewerRawOnly), "Show RAW files as the RAW itself, never their embedded JPEG"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoom),
            "Zoom the picture to the zoom last chosen or the area drawn, or fit it again"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoomActual),
            "Show the picture, PDF or document in the Viewer at 100%, or fit it again"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoom25), "Show the picture or PDF in the Viewer at 25%, or fit it again"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoom50),
            "Show the picture, PDF or document in the Viewer at 50%, or fit it again"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoom200),
            "Show the picture, PDF or document in the Viewer at 200%, or fit it again"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoomToFace),
            "Zoom the picture to its next face’s eyes, or its next subject where it has none"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoomToPreviousFace),
            "Zoom the picture to its previous face’s eyes, or its previous subject"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoomToFocusPoint),
            "Zoom the picture to where its camera focused, at the last zoom chosen"),
        HelpShortcutItem(
            group: .photos, .command(.viewerRawPreview),
            "Show a RAW’s embedded JPEG or the RAW rendered, in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerUseSavedEdits),
            "Show RAWs with the edits saved in Lightroom, Camera Raw or Capture One"),
        HelpShortcutItem(
            group: .photos, .command(.viewerAutoAdjust),
            "Set the exposure and colors of RAWs with no saved edits, in this pane"),
        HelpShortcutItem(
            group: .photos, .command(.viewerMeterFaces),
            "Have Auto-Adjust set exposure from the faces, or the whole frame with none"),
        HelpShortcutItem(
            group: .photos, .command(.viewerMeterWholeFrame), "Have Auto-Adjust set exposure from the whole frame"),
        HelpShortcutItem(
            group: .photos, .command(.viewerNoExposure),
            "Have Auto-Adjust leave the exposure as it is, adjusting color and tone only"),
        HelpShortcutItem(
            group: .photos, .command(.viewerHistogram), "Show or hide the histogram over the picture in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerExposureWarnings),
            "Mark the picture’s blown highlights in red and blocked shadows in blue"),
        HelpShortcutItem(
            group: .photos, .command(.viewerFocusPeaking), "Mark the edges in focus over the picture in green"),
        HelpShortcutItem(
            group: .photos, .command(.viewerFocusPoint), "Show or hide where the camera focused, over the picture"),
        HelpShortcutItem(
            group: .photos, .command(.viewerScores),
            "Show or hide the sharpness, faces, closed eyes and quality of the pictures shown"),
        HelpShortcutItem(
            group: .photos, .command(.viewerInfo),
            "Show or hide the camera, lens, exposure and time over the picture in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerZoomTool),
            "Zoom the picture where you click, to the last zoom chosen, until turned off"),
        HelpShortcutItem(
            group: .photos, .command(.viewerSelectArea),
            "Draw an area on the picture to copy it at the picture’s own pixels"),
        HelpShortcutItem(
            group: .photos, .command(.viewerLiveText),
            "Select and copy the text in the picture shown, and open its links"),
        HelpShortcutItem(
            group: .photos, .command(.viewerNavigator),
            "Show or hide the overview of the picture in the Viewer, to move the part shown"),
        HelpShortcutItem(
            group: .photos, .command(.viewerCompare),
            "Compare the picture shown with the folder’s others, side by side in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerMakeSelect),
            "In Compare, make the Candidate the Select and bring in the next picture"),
        HelpShortcutItem(
            group: .photos, .command(.viewerSwapCompare),
            "Swap the Select and the Candidate in Compare, left for right"),
        HelpShortcutItem(
            group: .photos, .command(.viewerSyncPictures),
            "Zoom and move the pictures shown together as one, or each on its own"),
        HelpShortcutItem(
            group: .photos, .command(.viewerExtendSelectionRight),
            "Extend the selection to the next file, or take back one added to the left"),
        HelpShortcutItem(
            group: .photos, .command(.viewerExtendSelectionLeft),
            "Extend the selection to the file before, or take back one added to the right"),
        HelpShortcutItem(
            group: .photos, .command(.viewerFilmstrip),
            "Show or hide the folder’s files in a strip under the file shown in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerRotateRight),
            "Turn the picture in the Viewer a quarter right, on screen only"),
        HelpShortcutItem(
            group: .photos, .command(.viewerRotateLeft),
            "Turn the picture in the Viewer a quarter left, on screen only"),
        HelpShortcutItem(
            group: .photos, .command(.viewerTagKey1),
            "Add the first tag key’s tag to the items selected in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerTagKey2),
            "Add the second tag key’s tag to the items selected in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerTagKey3),
            "Add the third tag key’s tag to the items selected in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerTagKey4),
            "Add the fourth tag key’s tag to the items selected in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerTagKey5),
            "Add the fifth tag key’s tag to the items selected in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerTagKey6),
            "Add the sixth tag key’s tag to the items selected in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerTagKey7),
            "Add the seventh tag key’s tag to the items selected in the Viewer"),
        HelpShortcutItem(
            group: .photos, .command(.viewerRemoveAllTags), "Take every tag off the items selected in the Viewer"),
        HelpShortcutItem(
            group: .sizes, .command(.calculateSize),
            "Calculate the size of the selected folders, or of the folder on screen"),
        HelpShortcutItem(
            group: .renaming, .command(.renameSelection),
            "Rename the selected item, or several at once in the Rename sheet"),
        HelpShortcutItem(group: .files, .command(.undo), "Undo the last change to files (in a text field, its typing)"),
        HelpShortcutItem(group: .files, .command(.redo), "Redo what was undone"),
        HelpShortcutItem(group: .files, .command(.copy), "Copy the selected items, to paste into another folder"),
        HelpShortcutItem(group: .files, .command(.cut), "Cut the selected items, to move them where you paste"),
        HelpShortcutItem(group: .files, .command(.paste), "Paste the items copied or cut into the folder you are in"),
        HelpShortcutItem(
            group: .files, .command(.pasteAsFile), "Save the image or text copied in another app as a file"),
        HelpShortcutItem(group: .files, .command(.duplicateSelection), "Make a copy of each selected item beside it"),
        HelpShortcutItem(group: .files, .command(.makeAlias), "Make an alias of each selected item beside it"),
        HelpShortcutItem(
            group: .files, .command(.makeAliasIn), "Make an alias of each selected item in a folder you choose"),
        HelpShortcutItem(
            group: .files, .command(.makeSymbolicLink), "Make a symbolic link to each selected item beside it"),
        HelpShortcutItem(
            group: .files, .command(.makeRelativeSymbolicLink),
            "Make a symbolic link beside each item that works when both move together"),
        HelpShortcutItem(
            group: .files, .command(.makeSymbolicLinkIn),
            "Make a symbolic link to each selected item in a folder you choose"),
        HelpShortcutItem(
            group: .files, .command(.makeRelativeSymbolicLinkIn),
            "Make symbolic links in a folder you choose that work when both move together"),
        HelpShortcutItem(
            group: .files, .command(.showOriginal), "Select the original of the selected alias or symbolic link"),
        HelpShortcutItem(
            group: .renaming, .command(.convertImages), "Convert the selected images to another format or size"),
        HelpShortcutItem(group: .renaming, .command(.compressSelection), "Compress the selected items into a zip"),
        HelpShortcutItem(
            group: .renaming, .command(.extractSelection), "Extract each selected archive into the folder it is in"),
        HelpShortcutItem(
            group: .renaming, .command(.extractSelectionTo), "Extract the selected archives to another folder"),
        HelpShortcutItem(
            group: .files, .command(.moveSelection), "Move the selected items to a folder chosen by name or path"),
        HelpShortcutItem(
            group: .files, .command(.newFolder), "Make a new folder in the folder you are in, and name it"),
        HelpShortcutItem(
            group: .renaming, .command(.newTextFile), "Make an empty text file in the folder you are in, and name it"),
        HelpShortcutItem(
            group: .renaming, .command(.openTemplatesFolder),
            "Open the folder of templates, the files New File makes new files from"),
        HelpShortcutItem(
            group: .renaming, .command(.saveAsTemplate),
            "Copy the selected files to the templates New File makes files from"),
        HelpShortcutItem(
            group: .files, .command(.newFolderWithSelection),
            "Put the selected items in a new folder beside them, and name it"),
        HelpShortcutItem(group: .files, .command(.trashSelection), "Move the selected items to the Trash"),
        HelpShortcutItem(
            group: .files, .command(.deleteImmediately), "Delete the items selected in the Trash for good, asking first"
        ),
        HelpShortcutItem(group: .files, .command(.emptyTrash), "Empty the Trash (asks first)"),
        HelpShortcutItem(group: .navigation, .command(.ejectVolume), "Eject the disk selected in the folder tree"),
        HelpShortcutItem(
            group: .files, .command(.selectAll),
            "Select everything in the list, or everything in the file the Viewer shows"),
        HelpShortcutItem(group: .files, .command(.deselectAll), "Select nothing in the list"),
        HelpShortcutItem(
            group: .files, .command(.invertSelection), "Select what isn’t selected in the list, and only that"),
        HelpShortcutItem(group: .files, .command(.copyPath), "Copy the selected items’ paths as text"),
        HelpShortcutItem(
            group: .files, .command(.copyContents), "Copy the selected file’s image or text, to paste in another app"),
        HelpShortcutItem(
            group: .files, .command(.shareSelection),
            "Send the selected items by AirDrop, Mail, Messages or another way macOS offers"),
        HelpShortcutItem(
            group: .files, .command(.addToCopied), "Add the selected items to the clipboard, to be copied with the rest"
        ),
        HelpShortcutItem(
            group: .files, .command(.addToCut), "Add the selected items to the clipboard, to be moved with the rest"),
        HelpShortcutItem(
            group: .files, .command(.moveItemsHere), "Move everything on the clipboard here, copied items too"),
        HelpShortcutItem(
            group: .files, .command(.removeFromClipboard), "Take the selected items off the clipboard, keeping the rest"
        ),
        HelpShortcutItem(group: .files, .command(.showClipboard), "See what is waiting to be pasted"),
        HelpShortcutItem(group: .files, .command(.clearClipboard), "Forget the items waiting to be pasted"),
        HelpShortcutItem(
            group: .reading, .command(.openInTerminal),
            "Open a terminal window in the selected folder, or the one you are in"),
        HelpShortcutItem(group: .files, .command(.showInFinder), "Show the selected items in a Finder window"),
        HelpShortcutItem(
            group: .files, .command(.toggleFavorite), "Add the folder to Favorites, or remove it when it is one already"
        ),
        HelpShortcutItem(
            group: .files, .command(.editTags), "Put tags on the selected items or take them off, from every tag in use"
        ),
        HelpShortcutItem(
            group: .files, .command(.removeAllTags),
            "Take every tag off the selected items"),
        HelpShortcutItem(
            group: .files, .command(.tagKey1), "Add the first tag key’s tag to the selected items"),
        HelpShortcutItem(
            group: .files, .command(.tagKey2), "Add the second tag key’s tag to the selected items"),
        HelpShortcutItem(
            group: .files, .command(.tagKey3), "Add the third tag key’s tag to the selected items"),
        HelpShortcutItem(
            group: .files, .command(.tagKey4), "Add the fourth tag key’s tag to the selected items"),
        HelpShortcutItem(
            group: .files, .command(.tagKey5), "Add the fifth tag key’s tag to the selected items"),
        HelpShortcutItem(
            group: .files, .command(.tagKey6), "Add the sixth tag key’s tag to the selected items"),
        HelpShortcutItem(
            group: .files, .command(.tagKey7), "Add the seventh tag key’s tag to the selected items"),
        HelpShortcutItem(group: .files, .fixed("Esc"), "Cancel a dialog (⌘. also works)"),
        HelpShortcutItem(
            group: .search, .command(.focusFileSearch), "Search the folder you are in, and the folders inside it"),
        HelpShortcutItem(
            group: .search, .fixed("Down"), "Move from the search field into the results (↩ also works)"),
        HelpShortcutItem(group: .search, .command(.showLastSearchResults), "Show the last results again"),
        HelpShortcutItem(
            group: .search, .command(.advancedSearch),
            "Open the search in a larger box that lists every condition to click"),
        HelpShortcutItem(group: .search, .command(.clearSearchConditions), "Take every condition out of the search"),
        HelpShortcutItem(
            group: .search, .command(.revealInFolder),
            "Show the selected search result or viewed file in its folder"),
        HelpShortcutItem(group: .search, .command(.refreshOrApplySearchSort), "Run the search again"),
        HelpShortcutItem(group: .search, .fixed("Esc"), "Close the results"),
        HelpShortcutItem(group: .navigation, .command(.toggleFolderTree), "Show or hide the folder tree"),
        HelpShortcutItem(
            group: .navigation, .command(.toggleTreeFolding),
            "Fold open folders in the tree once you have opened two folders outside them"),
        HelpShortcutItem(
            group: .navigation, .command(.toggleTreeShortening),
            "Show only the subfolders near your path in long folders of the tree"),
        HelpShortcutItem(
            group: .navigation, .command(.toggleTreePinnedParents),
            "Keep the tree’s parent folders at its top while you scroll it"),
        HelpShortcutItem(
            group: .navigation, .command(.toggleTreeBackButton),
            "Show a button back to your folder when the tree is scrolled away from it"),
        HelpShortcutItem(
            group: .navigation, .command(.toggleTreeSingleClickExpand),
            "Open or close a folder’s branch in the tree with the click that opens it"),
        HelpShortcutItem(
            group: .navigation, .command(.toggleTreeFavoritesApart),
            "Show Favorites and Locations in their own list above the tree, or at its top"),
        HelpShortcutItem(
            group: .sizes, .command(.toggleInfoPanel), "Show or hide the details of the selected item, at the right"),
        HelpShortcutItem(
            group: .views, .command(.toggleHiddenFiles),
            "Show or hide files whose names start with a dot, and other hidden items"),
        HelpShortcutItem(
            group: .views, .command(.sidecarsAsFiles), "Show a picture’s sidecar files, such as its XMP, as items"),
        HelpShortcutItem(
            group: .views, .command(.sidecarsFolded),
            "Fold sidecars into their pictures in previews and the Viewer"),
        HelpShortcutItem(
            group: .search, .command(.toggleFilterBar),
            "Show or hide the filter bar: names, tags, rating, category, date, extension"),
        HelpShortcutItem(
            group: .search, .command(.togglePinFilter), "Keep the typed name as a filter in every folder"),
        HelpShortcutItem(group: .search, .command(.clearFilters), "Take every name and value off the filter bar"),
        HelpShortcutItem(
            group: .views, .command(.viewAsIcons), "View as large icons, with previews of photos and documents"),
        HelpShortcutItem(group: .views, .command(.viewAsDetails), "View as a list, with columns"),
        HelpShortcutItem(group: .views, .command(.viewAsList), "View as a compact list of names"),
        HelpShortcutItem(
            group: .views, .command(.viewAsPreviewGrid), "View as large previews in squares of one size"),
        HelpShortcutItem(
            group: .views, .command(.viewAsPreviewRows), "View as large previews in rows, each picture in its own shape"
        ),
        HelpShortcutItem(
            group: .views, .command(.viewAsViewer), "View the selected file large, over a filmstrip of the folder"),
        HelpShortcutItem(
            group: .photos, .command(.compare), "Compare the two pictures selected side by side, or one with the next"),
        HelpShortcutItem(group: .views, .command(.previewCaptionNone), "Show the previews without captions"),
        HelpShortcutItem(group: .views, .command(.previewCaptionName), "Show each preview’s name as its caption"),
        HelpShortcutItem(
            group: .views, .command(.previewCaptionDetails), "Show each preview’s name and its exposure or size"),
        HelpShortcutItem(group: .views, .command(.previewCaptionsUnder), "Put the previews’ captions below them"),
        HelpShortcutItem(
            group: .views, .command(.previewCaptionsOver),
            "Put captions over the foot of each picture, on a dark fade"),
        HelpShortcutItem(
            group: .views, .command(.filmstripCaptionNone), "Show the Viewer’s filmstrip without names"),
        HelpShortcutItem(
            group: .views, .command(.filmstripCaptionsOneLine), "Show each name on a line under the Viewer’s filmstrip"),
        HelpShortcutItem(
            group: .views, .command(.filmstripCaptionsTwoLines),
            "Show each name on up to two lines under the Viewer’s filmstrip"),
        HelpShortcutItem(
            group: .views, .command(.filmstripAtBottom), "Run the Viewer’s filmstrip along the bottom, under the file"),
        HelpShortcutItem(
            group: .views, .command(.filmstripOnRight), "Run the Viewer’s filmstrip down the right side of the file"),
        HelpShortcutItem(
            group: .views, .command(.pictureBackgroundWindow), "Show pictures on the window’s own background"),
        HelpShortcutItem(
            group: .views, .command(.pictureBackgroundNeutralGrey), "Show pictures on 18% gray, to judge them by"),
        HelpShortcutItem(group: .views, .command(.pictureBackgroundBlack), "Show pictures on black"),
        HelpShortcutItem(
            group: .views, .command(.increaseSize),
            "Bigger icons, wider columns, larger previews, or zoom in on a file shown"),
        HelpShortcutItem(
            group: .views, .command(.decreaseSize),
            "Smaller icons, narrower columns, smaller previews, or zoom out of a file"),
        HelpShortcutItem(
            group: .views, .command(.resetSize),
            "Icons, columns or previews at their default size, a file at actual size"),
        HelpShortcutItem(
            group: .reading, .command(.zoomToFit), "Make the page a pane shows as wide as the pane, or fit its picture"),
        HelpShortcutItem(group: .views, .command(.groupByNone), "Show the list without groups"),
        HelpShortcutItem(group: .views, .command(.groupByName), "Group the list by the first letter of each name"),
        HelpShortcutItem(
            group: .views, .command(.groupByModified),
            "Group the list by when each item last changed: Today, Yesterday, earlier"),
        HelpShortcutItem(
            group: .views, .command(.groupByCreated),
            "Group the list by when each item was made: Today, Yesterday, earlier"),
        HelpShortcutItem(
            group: .views, .command(.groupByLastOpened), "Group the list by when each item was last opened"),
        HelpShortcutItem(
            group: .views, .command(.groupByAdded), "Group the list by when each item was put in the folder"),
        HelpShortcutItem(
            group: .views, .command(.groupByDateTaken), "Group the list by the day each photo was taken, with its count"
        ),
        HelpShortcutItem(
            group: .views, .command(.groupBySize), "Group the list by size, from Zero Bytes to Over 10 GB"),
        HelpShortcutItem(
            group: .views, .command(.groupByKind), "Group the list by kind, as the Kind column names it: JPEG image…"),
        HelpShortcutItem(
            group: .views, .command(.groupByCategory), "Group the list by category: Folders, Pictures, Documents…"),
        HelpShortcutItem(group: .views, .command(.groupByTags), "Group the list by each item’s first tag"),
        HelpShortcutItem(group: .views, .command(.groupByFolder), "Group search results by the folder each one is in"),
        HelpShortcutItem(
            group: .views, .command(.reverseGroupOrder),
            "Reverse the order of the groups, keeping the sort inside each group"),
        HelpShortcutItem(group: .views, .command(.sortByName), "Order the list by name, numbers in counting order"),
        HelpShortcutItem(group: .views, .command(.sortByFolder), "Order search results by the folder each one is in"),
        HelpShortcutItem(group: .views, .command(.sortByModified), "Order the list by when each item last changed"),
        HelpShortcutItem(group: .views, .command(.sortByCreated), "Order the list by when each item was made"),
        HelpShortcutItem(
            group: .views, .command(.sortByLastOpened), "Order the list by when each item was last opened"),
        HelpShortcutItem(
            group: .views, .command(.sortByAdded), "Order the list by when each item was put in the folder"),
        HelpShortcutItem(
            group: .views, .command(.sortByDateTaken),
            "Order the list by when each photo was taken, other files by when they were made"),
        HelpShortcutItem(group: .views, .command(.sortBySize), "Order the list by size"),
        HelpShortcutItem(group: .views, .command(.sortByKind), "Order the list by kind, as the Kind column names it"),
        HelpShortcutItem(
            group: .views, .command(.sortByCategory), "Order the list by category: Pictures, Source Code and the rest"),
        HelpShortcutItem(group: .views, .command(.sortByTags), "Order the list by the names of each item’s tags"),
        HelpShortcutItem(
            group: .views, .command(.toggleFoldersFirst), "List the folders before the files, or among them"),
        HelpShortcutItem(
            group: .views, .command(.showFolderColumn), "Show or hide the Folder column of search results in List view"),
        HelpShortcutItem(
            group: .views, .command(.showModifiedColumn), "Show or hide the Date Modified column in List view"),
        HelpShortcutItem(
            group: .views, .command(.showCreatedColumn), "Show or hide the Date Created column in List view"),
        HelpShortcutItem(
            group: .views, .command(.showLastOpenedColumn), "Show or hide the Date Last Opened column in List view"),
        HelpShortcutItem(group: .views, .command(.showAddedColumn), "Show or hide the Date Added column in List view"),
        HelpShortcutItem(
            group: .views, .command(.showDateTakenColumn), "Show or hide the Date Taken column in List view"),
        HelpShortcutItem(group: .views, .command(.showSizeColumn), "Show or hide the Size column in List view"),
        HelpShortcutItem(group: .views, .command(.showKindColumn), "Show or hide the Kind column in List view"),
        HelpShortcutItem(
            group: .views, .command(.showCategoryColumn), "Show or hide the Category column in List view"),
        HelpShortcutItem(group: .views, .command(.showTagsColumn), "Show or hide the Tags column in List view"),
        HelpShortcutItem(
            group: .views, .command(.showPermissionsColumn), "Show or hide the Permissions column in List view"),
        HelpShortcutItem(
            group: .views, .command(.rememberFolderView), "Keep this folder’s view, order, columns and size as they are"
        ),
        HelpShortcutItem(
            group: .views, .command(.updateFolderView), "Save the changes made to the folder’s view on screen"),
        HelpShortcutItem(
            group: .views, .command(.revertFolderView), "Drop the unsaved changes and show the folder’s saved view"),
        HelpShortcutItem(
            group: .views, .command(.folderViewOptions),
            "Choose what this folder’s view keeps, and whether folders inside it use it too"),
        HelpShortcutItem(
            group: .views, .command(.resetFolderView),
            "Forget this folder’s own view, and show the view of a folder above or the pane’s"),
        HelpShortcutItem(
            group: .views, .command(.manageFolderViews),
            "List every folder with a view of its own in the Folder Views window"),
        HelpShortcutItem(group: .navigation, .command(.fullScreen), "Enter or leave full screen"),
        HelpShortcutItem(group: .navigation, .command(.minimize), "Minimize the window into the Dock"),
        HelpShortcutItem(group: .navigation, .command(.hide), "Hide Browsey’s windows until you come back to it"),
        HelpShortcutItem(group: .navigation, .command(.hideOthers), "Hide other apps"),
        HelpShortcutItem(group: .navigation, .command(.customizeToolbar), "Add, remove or move the toolbar’s buttons"),
        HelpShortcutItem(
            group: .navigation, .command(.showCommandPalette), "Find any command by its name, and run it"),
        HelpShortcutItem(
            group: .navigation, .command(.settings), "Change Browsey’s settings and keyboard shortcuts"),
        HelpShortcutItem(group: .navigation, .command(.openHelp), "Open Browsey’s guide on the web, with pictures"),
        HelpShortcutItem(
            group: .navigation, .command(.openKeyboardShortcuts),
            "Open the Quick Reference in the app, with the keys each command has now"),
        HelpShortcutItem(group: .navigation, .command(.quit), "Close every window and quit Browsey"),
        HelpShortcutItem(group: .navigation, .fixed("Esc"), "Clear the search in Quick Reference"),
    ]
}
