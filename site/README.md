# The help site

Browsey's guide on the web, published with GitHub Pages at <https://browsey.app/>.
The app's Help ▸ Browsey Help opens it, and the window shown at the first launch points to it.
It is kept out of the app so the download stays small; the app keeps its own Help window for the keys and commands, which knows the keys each person has given them.

- `pages/*.html`: one file a page, HTML with a header comment (`title`, `description`, `nav` for its place in the bar, `navTitle`, `layout: home` for the home page).
- `template.html`, `assets/style.css`, `assets/site.js`: the frame around every page, its look (light and dark) and what moves.
- `build.ts`: puts it together into `build/site`.

## Building and looking

```bash
scripts/help-site.sh preview
```

It builds and serves the site at <http://localhost:8765>; `scripts/help-site.sh build` only builds.
It needs [Bun](https://bun.sh) and `cwebp` (`brew install webp`).
A page that shows a screenshot no scene makes, links to a page that isn't there, or to an anchor no page has, fails the build by name.

## Screenshots

Every picture is taken from the real app by `scripts/readme-screenshots.sh`, never by hand; the build makes a WebP of each one a page shows, at most 2000 pixels wide.

- **The README's**, in `docs/screenshots`, committed, from the scenes in `tools/capture/readme/`.
- **The guide's own**, in `build/help-shots`, from the scenes in `tools/capture/help/`, taken by `scripts/readme-screenshots.sh --guide`.
  They are not committed: there are dozens, compared option by option and played as clips, and only the published site on `gh-pages` keeps them, so `main`'s history stays small.
  A scene here may take several pictures, each `windowShot` by its own name, so pictures to compare are of one window with one thing changed.

Taking them runs the real app in front for a few minutes and needs Screen Recording: the Mac can't be used meanwhile, so it is run by the owner, or with the owner's yes.
`scripts/help-site.sh preview` shows a picture not taken yet as a box naming it; `build` and `publish` refuse until it is taken.

The elements of the site's own keep pages short (`build.ts` says how each is written):

- `<shot>`: a screenshot that opens larger when clicked.
- `<switcher>`: screenshots behind tabs, to compare one way of doing something with another.
- `<tour>`: numbered places on a screenshot, each explained beside it.
- `<beforeafter>`: two screenshots, one over the other, and a divider dragged across them: an option off and on.
- `<clip>`: screenshots played in turn with a caption each, like a short movie, paused by a button or a step chosen; still where the reader asked for less motion.

## The README

`README.md` shares two sections with the home page (`pages/index.html`), in the same words and order: "Start here", a card for every guide and the one tour of the app, and "Coming from Finder?".
Every link in them goes to the guide at <https://browsey.app/>.
A change to them is made in both in the same commit: a guide added, renamed or removed, a heading or a line reworded, a picture changed.
GitHub shows the README without styles or scripts, so its cards are a table, and its pictures are the README's own from `docs/screenshots` where the home page shows the guide's.
Its introduction, "Why switch to Browsey", FAQ and footer (the license, the issues, privacy, building from source) are its own, for people deciding whether to try the app, as the home page's hero is the guide's.
They say what the app does for people, not how it does it ("search that's instant and always finds what's there", not that it walks the disk).
`bun site/build.ts` fails when a guide or heading of the shared sections is missing from the README, or when a link of the README goes to a page or section the site doesn't have: run it after changing either.

## The rest of the site

- **All Features** (`features.html`) is `docs/features.md`, made into a page by the build: one text, edited in `docs/`, read on GitHub and on the site.
- **What's New** (`whats-new.html`) is `docs/releases`, one file a release, newest first: the same text as each GitHub release (`docs/process/releases.md`). Only releases with a tag are on it, grouped by their first number under an overview of each (`docs/releases/series/N.md`, only on this page), every release from 3.0 on whole, and those before it folded; `--allow-missing` (the preview) shows notes not released yet, to read them over. A link to the guide in the notes is written in full, so it works on GitHub too, and is checked here.
- **The guide's own pictures** are in `build/help-shots` of the checkout that took them. A checkout without them (a release's, the main one) builds with the pictures as last published, read from the `gh-pages` branch, so publishing from anywhere keeps them.
- **Search** in the header looks through every page's sections, from `search.json`, which the build writes; nothing typed leaves the page.
- **`app-links.json`** lists the pages the app's Help topics open (`HelpSite.topicPages`): the build fails if one is gone, and `HelpSiteTests` fails if the app links to another.
- Each guide page has the list of guides beside it, with its own sections under its name.

## Publishing

```bash
scripts/help-site.sh publish
```

It builds the site from what is committed, with the guide's pictures from `build/help-shots`, and pushes it to the `gh-pages` branch, which holds only the built site, so the pictures never enter `main`'s history.
It pushes to GitHub, so it is run by the owner or with the owner's yes, as a release is.
The site is served at `browsey.app` from GitHub Pages (the `gh-pages` branch, HTTPS enforced): the build writes `CNAME` from `siteURL` in `site/build.ts`, and the domain's DNS points at GitHub Pages.

## Writing

The pages are for the people who use the app, as the release notes are: what they can do and how, in plain words, with the keys.
Each fact is checked against the app or `docs/features.md`; where a page and the app differ, the app is right and the page is changed.

Clear and precise over short or clever. This holds for the pages, `docs/features.md` (the All Features page) and the README alike:

- **Say what happens, not what it is like.** No comparison that adds nothing: not "as for text", "as you'd expect", "as usual", "as in a list", "as in every view", "like Photos". Comparing with Finder is kept only where it tells a Finder user something that differs, as in the "Coming from Finder" tables.
- **Name the thing.** Each "it" and "its" has one clear referent; a command is called by its name in the menus (Add to Copied Items, not "the Adds"), and no shorthand of our own ("the lead", "a place", "the select" without saying what it is, "Selecting is looking").
- **Name the key and the result.** "Cut files with ⌘X, then paste them with ⌘V to move them", not "⌘X cuts and ⌘V moves".
- **One thing per sentence.** No chains of clauses joined by semicolons or dashes, and no clauses turned around ("folded, each picture found takes its sidecars").
- **No words from the code.** Not Vision, stack, mode or unassigned; say what the person sees.
- **Defaults as they are.** Where a setting changes the behavior, say what happens out of the box and name the setting by its label in Settings.
