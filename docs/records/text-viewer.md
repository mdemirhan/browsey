# Text viewer and editor

Built 2026-11-20 to 2026-11-22; condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan is in git history at commit 38f234de, as `docs/plans/text-viewer.md`.

Reading text and code files with syntax colors, and editing them in place, inside a pane, from the design canvas "Browsey Text Viewer".
How it works today is in [behavior/views/viewer-documents.md](../behavior/views/viewer-documents.md), and the Viewer around it in [behavior/views/viewer.md](../behavior/views/viewer.md).

Since: the file shown in place of a pane's folder, Open in Viewer (⌘E) as a step of Back and Forward, and the viewer beside the list became the Viewer view, a way of showing the folder ([viewer-as-a-view.md](viewer-as-a-view.md), 2026-12-04);
what the plan said of them, of workspaces and of the pane's saved `viewer` record is history.

## What was decided, and why

- **Highlighting is the app's own lexer, not tree-sitter** (built where no answer was given yet; still so).
  Tree-sitter's generated parsers are one to fifteen MB of C each, so 30 languages are tens of MB of source and a longer build; the lexer colors about 60 languages with no dependency.
  It reads a line at a time, with a state carried from line to line, so an edit re-lexes only until the states agree again.
  Tree-sitter can come later behind the same interface, with the owner's yes once its size is measured.
- **Limits: shown and editable up to 50 MB, colored up to 10 MB.**
  Colors are layout-manager temporary attributes for the lines on screen only, so a large file colors only what is shown.
- **Six built-in themes** (Paper, Mist, Sand; Graphite, Midnight, Ink), and Match App, Light or Dark, one setting for the whole app; no imported themes, and no Settings page for it, as General keeps to the app's own theme and accent.
- **Text is told by what is in the file, not its name**: a byte order mark, else valid UTF-8, else Windows Latin 1 for bytes with few control characters; a zero byte with no byte order mark is not text.
- **Save writes in place**, so the file keeps its identity, tags and permissions, in its own encoding, byte order mark and line endings.
- **Changed on disk with edits**: a bar with Keep My Edits and Use Their Version, rather than either silently winning.
- **The language is the file's name, its extension, then a `#!` line**, and can be changed for that file.
- **Unsaved edits are not kept** with a saved tab or at quit.

## Not done

- **Source and preview side by side** for Markdown (and now HTML, SVG, CSV and JSON): one or the other ("Limits" in [behavior/views/viewer-documents.md](../behavior/views/viewer-documents.md)).
- **Reading a file over 50 MB a page at a time**: in [state/known-issues.md](../state/known-issues.md).
- **Tree-sitter**, only if the owner wants it (above).

Built since, of what this plan left for later: the HTML, CSV and SVG previews, and Space showing the file in the Viewer in place of Quick Look.
