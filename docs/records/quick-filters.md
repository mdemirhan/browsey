# Quick filters and tag keys

Built 2026-11-29; condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan is in git history at commit 38f234de, as `docs/plans/quick-filters.md`.
One bar at the top of a pane, for the typed name filter and filters chosen from menus (Tags, Kind, Date, Extension), and keys that put the user's own tags on and off.
It replaced the filter bar at the foot of the list and Pin Filter.
It came out of making Browsey a good picture browser without a mode for it: culling is tag keys plus these filters, and both serve any folder.
How it works today is in [behavior/names-and-search.md](../behavior/names-and-search.md) ("The filter") and, for tags, [behavior/file-operations.md](../behavior/file-operations.md).

## Decided

- **One bar across the top of the pane's list, one line**, giving way a step at a time where the pane is narrow; View ▸ Show Filters is ⇧⌘F, so Show Last Search Results gave up ⇧⌘F and has no default key.
- **It is the pane's**: its own bar and choices, carried with the pane, saved at quit and kept by a tab view.
- **The typed name is for this folder only**: leaving the folder ends it, and Esc clears it. It can't be kept by default, as typing to find a folder and go into it would then filter that folder by what was typed. Esc never clears the chosen filters.
- **Add to Filters replaces Pin Filter**, keeping its row in the shortcut table so a key set for it keeps working. A name chip filters exactly as the typed name did, folders included; the pinned filter's "folders always show" and its locked typing went. Doesn't Match is new.
- **Each menu lists what the folder on screen has**, not every tag on the Mac, each value with a count of what choosing it would leave. A chosen value missing here stays listed under "Not in this folder", so a filter carried from another folder can be seen and taken off.
- **Values in a menu are OR; menus, chips and the typed name are AND.**
- **Nothing opens a file** to fill the menus: they come from the folder read and its read-ahead.
- **Only the name and Kind hide folders** (the owner, 2026-11-29), so the tree can still be walked while culling; Kind ▸ Folders filters folders by Tags and Date too.
- **Shown, the choices apply in every folder the pane goes to; hidden, nothing filters and the choices are kept.** Only Clear empties them; the filters never switch themselves off.
- **Tag keys: nine slots in Settings → Shortcuts → Tags**, set there only (the owner, 2026-11-29: setting them from the main window is unexpected). A key needs ⌥, ⌃ or ⌘, as plain letters start the filter. A key toggles by the color row's rule, one Undo. A slot keeps its tag's name and color, so a tag no item has any more is still one a key may put on ("Not in use"; an exception to "Tags aren't made here").
- **"Show Next File After a Tag Key"** is in the viewer's ⋯ menu, off at first.
- Every slot was empty at first, as Finder has no tag keys; since 2026-12-03 slots 1 to 5 start as ⌥1 to ⌥5 on Finder's first five colors ([photo-culling.md](photo-culling.md)).

## The questions, answered

- **Search results keep their own filter field**: the bar is not used over search results, and its choices don't apply to them.
- The bar replaced two dropped items, "kind chips in the filter" (Previews) and "no chip row" (Search), as a control of its own, not the typed filter or the search field.

## Measured (2026-11-29)

5,000 files, a third tagged Green, in the List, the optimized app: a key typed with Green and an extension chosen holds the main thread as long as without the bar (64–79 ms, the list's own redraw), and a value chosen 61–76 ms.
Working out only the groups something is chosen in took a choice from 85–110 ms, and the bar's typed keys from 78–90 ms.

## Not done

- **Camera and Lens menus** were left for the EXIF work and not built. If they come: shown only where the folder has pictures or one is chosen, read when their menu first opens, skipping files kept only in iCloud.
