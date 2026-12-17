# The viewer as a view

Built, all five phases, on the branch `claude/viewer-as-a-view` (2026-12-04 and 2026-12-05); condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan, with its menu-by-menu and kind-by-kind tables, is in git history at commit 38f234de, as `docs/plans/viewer-as-a-view.md`.
How the Viewer works today is in [behavior/views/viewer.md](../behavior/views/viewer.md) ("The Viewer is a sixth view of the folder" and those after it).
Survey, and Compare and Survey acting on their active picture, were replaced the next day by [viewer-shows-the-selection.md](viewer-shows-the-selection.md).

## Why

The viewer shown in place of the folder covered a live list, so commands had to choose between the file shown and a selection out of sight (`CommandAvailability.waitsWhileAFileShows`, `actsOnFileShown`, the clipboard's own rules, Paste going into the hidden folder), and Space on several items, Compare and Survey each kept their pictures their own way.
It became a way of showing the folder, as Icons and List are: one file large, the folder's files in the filmstrip under it, and one selection, the pane's.

Precedents: Finder's Gallery view, a large preview over a strip that is the folder's list; Lightroom's Loupe over its filmstrip.

## The model

1. **A view.** "Viewer" is a sixth way to show a folder or search results, beside Icons, List, Compact List, Preview Grid and Preview Rows.
2. **One selection.** The pane has one selection in every view, kept when views switch. The file shown is the selection's lead; other selected items are ringed in the strip.
3. **The strip is the list**: the same items, order, filters, hidden files and folded sidecars; clicks select as in any list.
4. **Commands act on what the view points at**, as in the list; the file's kind changes only what the large area does.

What the Viewer doesn't do that the other views do is type-to-filter: its letters are the viewer's tools.

## Decided (the owner, 2026-12-04, every recommendation taken)

1. **A sixth view, View ▸ as Viewer (⌘6)**, in the toolbar's view control and View As, saved like any view; Space, Return and double-click still enter it. ⌘4, Finder's Gallery key, stays Preview Grid. The other way, a view underneath with no ⌘6 and never saved, was cheaper but meant a folder could never open in it.
2. **Esc's last step and ✕ go back to the view before**; with none, the pane's last other view, or List.
3. **Back and Forward are folder steps only**; looking at files is selecting.
4. **Going to another folder keeps the Viewer view.** A folder's own saved view still wins over it.
5. **Folders are in the strip**, as their icons; selected, a folder card; Return or a double-click goes in, staying in the Viewer.
6. **The one-file layout acts on the selection, as a list**; the strip follows the list's rules in every layout. (Compare and Survey acting on the active picture was replaced by [viewer-shows-the-selection.md](viewer-shows-the-selection.md).)
7. **Compare's select has a small "S" badge in the strip**, the candidate the accent ring.
8. **N is Survey inside the Viewer** (gone with Survey).
9. **The viewer beside the list became the Viewer view of the other pane**, which can follow this pane's selection: one kind of viewer, not two with their own rules.
10. **New Folder and New File in the Viewer are named in the Rename dialog**, as there is no row to edit.
11. **Reveal in Folder switches to the view before, the item selected.**
12. **The Viewer has its own Background Behind Pictures.**
13. **Group By is dimmed in the Viewer**, as the strip has no groups.
14. **Add Name to Filters works in the Viewer** on a name typed in the list.
15. **A text's own right-click items are trimmed in Read** to what a text being read can do.
16. **Return over a picture does nothing.**
17. **Files dropped on the Viewer go into the folder shown**; on a folder card, into that folder.

**Filters in the Viewer** (the owner, 2026-12-04): a filtered Viewer says so. The filter bar shows whenever the Viewer is filtered, a name typed in the list as a read-only item with an ✕. The typed name stays a typed name, ending with its folder ("The name typed is for its folder"), not added to the bar's filters. ⇧⌘F and every filter but typing work there.

**Decided while building** (the owner, 2026-12-05):

- **Space, Return and double-click are a passing look**: entering by them saves nothing, neither the view for search results nor a folder's view. ⌘6, the menu and the toolbar choose the Viewer as any view is chosen.
- **⌘↑ and ⌘↓ in a text being read scroll it** to its top and end, before Enclosing Folder and Open take them.
- **A Markdown link to a file in the same folder selects it**, and Back stays a folder step.
- **⌘W in the Viewer view leaves it** for the view before, before it closes a pane or the tab.

## What it replaced

- A file shown in place being a step of Back and Forward, with what acts on the folder dimmed or waiting.
- The viewer on several items stepping through them as a set, its filmstrip showing the selection alone (2026-11-30).
- A folder change closing the viewer.
- The viewer's short right-click menu of its own: it is the list's item menu, with the viewer's and the content's own items above it.
- In the code: `waitsWhileAFileShows` for most commands, `actsOnFileShown`, `fileShownToChange`, `ViewerSelectionSet`, the clipboard's viewer exceptions, `performOnFileShown`'s routing.
- A pane saved with the viewer open (`opensViewer`) opens in the Viewer view on that file.
