# Social preview cards

The picture a link to the repository shows on social sites and in chats: GitHub's social preview, 1280 × 640 and under 1 MB, uploaded by the owner in the repository's Settings ▸ General ▸ Social preview (only the web page can).

| Card | What it shows |
| --- | --- |
| [social-preview-dark.png](social-preview-dark.png) | **The one in use** (the owner, 2026-12-07). Two panes in Dark Mode on a dark card: the List with Name and Date Modified fitted to their content, and the Portfolio folder in Preview Rows taking the rest. |
| [social-preview-light.png](social-preview-light.png) | The same two panes in the light look, on a light card, as `docs/screenshots/two-panes.png` has them. |
| [social-preview-milford.png](social-preview-milford.png) | The first card: the Viewer on Milford Sound, running off the edge, on a light card. |

`tools/capture/social/make-social-preview.swift` makes them; its first lines say how. The light ones come from the README's pictures:

```bash
OUT=social-preview-light.png SHOT=docs/screenshots/two-panes.png FIT=1 swift tools/capture/social/make-social-preview.swift
OUT=social-preview-milford.png SHOT=docs/screenshots/picture-viewer.png swift tools/capture/social/make-social-preview.swift
```

The dark one's screenshot isn't kept: it is `tools/capture/readme/two-panes.json` taken with `"theme": "dark"` in its prefs, `"detailColumns": {"modified": true, "size": false, "kind": false}` and `"detailColumnWidths": {"name": 200, "modified": 120}`, a `{"step": "paneSplit", "share": 0.375}` before its snapshot, and `"setup": ["portfolio"]`, under another name so it doesn't replace the README's; then the card is made with `FIT=1 THEME=dark`.
