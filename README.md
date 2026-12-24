<!-- The README's own: this introduction, "Why switch to Browsey", the FAQ and the footer. Shared with the guide's
     home page (site/pages/index.html), and changed with it in the same commit: "Start here" and "Coming from Finder?",
     each link going to the guide on the web (CLAUDE.md, "The guide on the web and the README"). site/build.ts fails
     when a guide or heading of those sections is missing here, or a link here goes to a page or section the guide
     doesn't have. -->

<p align="center">
  <img src="Resources/AppIcon.svg" alt="" width="96" height="96">
</p>

<h1 align="center">Browsey</h1>

<p align="center"><strong>File &amp; Photo Browser for Mac</strong><br>See everything. Find anything.</p>

<p align="center"><strong>Browsey is a fast, native file browser and professional photo viewer for macOS.</strong> Two panes and a real folder tree, search that's instant and always finds what's there, a true cut and paste, and RAW viewing with zoom, compare and focus peaking. Built in Swift and AppKit, about 15 MB, free, with no telemetry and no network connections of its own.</p>

<p align="center">
  <a href="https://github.com/mdemirhan/browsey/releases/latest/download/Browsey-arm64.dmg"><strong>Download for Mac</strong></a>
  &nbsp;·&nbsp; <a href="https://browsey.app/"><strong>User Guide</strong></a>
  &nbsp;·&nbsp; macOS 26 Tahoe or later &nbsp;·&nbsp; Apple silicon
</p>

<p align="center">Or with <a href="https://brew.sh">Homebrew</a>: <code>brew install --cask mdemirhan/tap/browsey</code></p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/two-panes-dark.webp"><img src="docs/screenshots/two-panes.webp" alt="Browsey with a folder tree on the left and two panes side by side: a photos folder in List view with three photos selected, and a Portfolio folder in Preview Rows where those three have just been copied" width="900"></picture>
</p>

## Why switch to Browsey

- **Search that always finds it.** Results appear as you type, from the folder you're in or the whole disk, with nothing to wait for and nothing quietly left out. Narrow by kind, size, date or tag in the same box. [Finding files →](https://browsey.app/finding-files.html#search)
- **Cut and paste that really moves files.** Cut files with <kbd>⌘X</kbd> and paste them with <kbd>⌘V</kbd> to move them. You can gather files from several folders and paste them all at once. <kbd>⌘Z</kbd> takes back moves, copies, renames, tags and Move to Trash, and what can't be undone, such as a move to another disk, says why in the Undo History. [Copying and moving →](https://browsey.app/copy-and-move.html)
- **Two folders at once, without losing your place.** Split any tab into two panes and copy across with one key, while a real folder tree keeps you oriented in deep projects. [Tabs, panes and windows →](https://browsey.app/tabs.html)
- **Every folder the way you like it.** Your photos as large previews sorted by the date taken, your downloads grouped by date added, your code in a list, remembered for each folder and the folders inside it, with nothing written into your folders. [Views and photos →](https://browsey.app/views.html#a-view-for-each-folder)
- **Cull a shoot right where it is.** Flip through RAW files at full speed, check focus and exposure with one key, compare shots side by side and tag your picks, with no catalog to import into first. Then name the keepers by the date and camera they were taken with. [Viewing and culling photos →](https://browsey.app/photos.html)
- **Native, small and private.** It looks and behaves like the Mac. It's about 15 MB and never sends anything anywhere. It's free.

<h2 align="center">Start here</h2>

<p align="center">A short guide to each part of Browsey, each about five minutes. <a href="https://browsey.app/features.html">All features</a> lists everything, area by area.</p>

<table>
  <tr>
    <td width="33%" valign="top">
      <a href="https://browsey.app/getting-started.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/two-panes-dark.webp"><img src="docs/screenshots/two-panes.webp" alt="Getting started"></picture></a><br>
      <a href="https://browsey.app/getting-started.html"><strong>Getting started</strong></a><br>
      Install, find your way around the window, and learn the handful of keys that make Browsey fast.
    </td>
    <td width="33%" valign="top">
      <a href="https://browsey.app/finding-files.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/filter-dark.webp"><img src="docs/screenshots/filter.webp" alt="Finding files"></picture></a><br>
      <a href="https://browsey.app/finding-files.html"><strong>Finding files</strong></a><br>
      Jump to a folder with Go To, type to filter, narrow with the Filter Bar, and find any file in moments, with results as you type.
    </td>
    <td width="33%" valign="top">
      <a href="https://browsey.app/sidebar.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/folder-tree-dark.webp"><img src="docs/screenshots/folder-tree.webp" alt="Sidebar and folder tree"></picture></a><br>
      <a href="https://browsey.app/sidebar.html"><strong>Sidebar and folder tree</strong></a><br>
      Favorites and your disks, a folder tree you expand in place, and options that fold, shorten and pin it as you go.
    </td>
  </tr>
  <tr>
    <td width="33%" valign="top">
      <a href="https://browsey.app/copy-and-move.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/cut-paste-dark.webp"><img src="docs/screenshots/cut-paste.webp" alt="Copying and moving"></picture></a><br>
      <a href="https://browsey.app/copy-and-move.html"><strong>Copying and moving</strong></a><br>
      Copy between two panes with one key, cut and paste for real, gather files from many folders, and undo anything.
    </td>
    <td width="33%" valign="top">
      <a href="https://browsey.app/tabs.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/tab-view-dark.webp"><img src="docs/screenshots/tab-view.webp" alt="Tabs, panes and windows"></picture></a><br>
      <a href="https://browsey.app/tabs.html"><strong>Tabs, panes and windows</strong></a><br>
      Tabs that keep everything as you left it, two panes in any tab, and layouts you bring back with a key.
    </td>
    <td width="33%" valign="top">
      <a href="https://browsey.app/views.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/preview-grid-dark.webp"><img src="docs/screenshots/preview-grid.webp" alt="Views and photos"></picture></a><br>
      <a href="https://browsey.app/views.html"><strong>Views and photos</strong></a><br>
      Six views, captions and backgrounds for pictures, sidecar files folded away, and a view each folder keeps.
    </td>
  </tr>
  <tr>
    <td width="33%" valign="top">
      <a href="https://browsey.app/photos.html"><img src="docs/screenshots/picture-compare.webp" alt="Viewing and culling photos"></a><br>
      <a href="https://browsey.app/photos.html"><strong>Viewing and culling photos</strong></a><br>
      Check focus and exposure with one key, compare shots side by side, and sort a shoot with tag keys.
    </td>
    <td width="33%" valign="top">
      <a href="https://browsey.app/culling.html"><img src="docs/screenshots/picture-viewer.webp" alt="Culling a shoot"></a><br>
      <a href="https://browsey.app/culling.html"><strong>Culling a shoot</strong></a><br>
      From a full card to the keepers: a first pass with tag keys, focus and sharpness checked, bursts compared, the picks gathered and named.
    </td>
    <td width="33%" valign="top">
      <a href="https://browsey.app/reading.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/markdown-pane-dark.webp"><img src="docs/screenshots/markdown-pane.webp" alt="Reading and editing files"></picture></a><br>
      <a href="https://browsey.app/reading.html"><strong>Reading and editing files</strong></a><br>
      Code, Markdown, PDFs, Office files and media right in the pane, with a quick edit when you need one.
    </td>
  </tr>
  <tr>
    <td width="33%" valign="top">
      <a href="https://browsey.app/renaming.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/batch-rename-dark.webp"><img src="docs/screenshots/batch-rename.webp" alt="Renaming, converting and archives"></picture></a><br>
      <a href="https://browsey.app/renaming.html"><strong>Renaming, converting and archives</strong></a><br>
      Rename one file or a whole shoot by date, camera or lens, convert images, and make and open archives in place.
    </td>
    <td width="33%" valign="top">
      <a href="https://browsey.app/sizes.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/folder-sizes-dark.webp"><img src="docs/screenshots/folder-sizes.webp" alt="Sizes and information"></picture></a><br>
      <a href="https://browsey.app/sizes.html"><strong>Sizes and information</strong></a><br>
      See what takes up the space without changing your view, measure folders, and read everything a file can tell you.
    </td>
    <td width="33%" valign="top">
      <a href="https://browsey.app/keys.html"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/command-palette-dark.webp"><img src="docs/screenshots/command-palette.webp" alt="Keys and settings"></picture></a><br>
      <a href="https://browsey.app/keys.html"><strong>Keys and settings</strong></a><br>
      Run any command by name, give it the keys you want, and make Browsey work your way.
    </td>
  </tr>
</table>

## Coming from Finder?

Finder's keys, Quick Look, tabs, Finder tags, drag and drop and the sidebar all work as in Finder. Three differences are worth knowing on day one:

- <kbd>Space</kbd> opens the file in Browsey's own viewer, right in the pane. Quick Look is on <kbd>⌘Y</kbd>, and you can give it <kbd>Space</kbd> in Settings if you prefer.
- Cut files with <kbd>⌘X</kbd>, then paste them with <kbd>⌘V</kbd> to move them. You can gather files from several folders before you paste. Files you copy in Browsey paste in Finder and other apps, and files copied there paste here.
- Typing in a folder filters it to the names with those letters, rather than jumping to one. <kbd>Esc</kbd> shows everything again.

[More on what's the same and what's different →](https://browsey.app/getting-started.html#coming-from-finder)

## FAQ

**Does copy and paste work between Browsey and other apps?**
Yes. Files you copy or cut in Browsey paste in Finder, Mail, Messages and any other app, and files copied there paste in Browsey with <kbd>⌘V</kbd> (<kbd>⌥⌘V</kbd> moves them, as in Finder). On top of the Mac's clipboard, Browsey knows what was cut and what was copied, lets you gather files from several folders into one paste, follows files you rename or move before pasting, and shows what's waiting on the toolbar's Clipboard button. Finder has no cut for files, so files cut in Browsey and pasted in Finder are copied. Press <kbd>⌥⌘V</kbd> in Finder to move them instead. Copying text or a picture never takes your files off Browsey's clipboard. To save a picture or text from another app as a file, use **Paste as File** (<kbd>⇧⌘V</kbd>). To copy a file's picture or text into another app, use **Copy Contents** (<kbd>⇧⌘C</kbd>).

**Why is there no built-in SFTP or FTP, and no automatic update check?**
Browsey makes no network connections of its own: no analytics, no update checks, and no pictures fetched from the web for a Markdown file. Installed with Homebrew, `brew upgrade` brings each new version. Servers you connect to in macOS (SMB, AFP, WebDAV and others) show in the sidebar under Locations and work like any disk, as do iCloud and other synced folders.

**Why macOS 26 Tahoe and Apple silicon only?**
Supporting only current Macs keeps Browsey small, fast and easy to keep right: it uses today's macOS directly, with no older code paths to carry.

---

<p align="center">
  <img src="Resources/AppIcon.svg" alt="" width="20" height="20">
  Browsey is a fast, native file browser and professional photo viewer for macOS 26 and Apple silicon. Free to use, all rights reserved.
</p>

<p align="center">
  <a href="https://github.com/mdemirhan/browsey/releases/latest/download/Browsey-arm64.dmg">Download</a>
  &nbsp;·&nbsp; <a href="https://github.com/mdemirhan/browsey/issues">Report an issue</a>
  &nbsp;·&nbsp; <a href="docs/privacy.md">Privacy</a>
  &nbsp;·&nbsp; <a href="LICENSE">License</a>
</p>
