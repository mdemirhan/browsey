# Plan: lighter docs, for people and for agents' context

**Status:** under way since 2026-12-16, in the order of "The owner's answers" below; what is done is in the git history.
It replaces Phase 1 of [maintainability.md](maintainability.md) and goes further.
Numbers are from commit `38f234de`.
This file binds nothing; where it touches [decisions.md](../decisions.md), the owner's yes to exact words comes first.

## The owner's answers, 2026-12-16

These are choices for this plan, not decisions.md entries.

- **Order:**
  1. Docs, memory and instructions: D1–D8, the comment rule, and Phase 0 of maintainability.md.
     D1–D3 come first, D8 last.
  2. The comment pass on the 15 heaviest files.
  3. The comment pass on every other file in `Sources/`.
  4. The comment pass on `Tests/`.
  5. The code work in [maintainability.md](maintainability.md).

  Each of the first four ends in its commits; comment rewording goes in one commit per module, as code.md asks.
- **`tccutil`:** agents never run it; they describe the prompt and the owner answers or resets it.
  debugging.md:127 is corrected.
- **Test folders:** the docs name both: `~/zz-test-templates` for the generated large folders, `~/z-tmp` for the hand-made cases.
- **The three memories whose rules aren't in the repository** (checks never wait, fix don't log, macOS oddities as drawn) are dropped, not written into the repository.
- **decisions.md:** each change is shown as its exact before and after, and made only with the owner's yes to it.
- **Owner notes:** "(the owner, date)" goes everywhere, docs, comments and tests, and the text beside it stays word for word.
- **New entry:** "guards against contrived cases are built only so far" (principles.md:38) is proposed as a decisions.md entry, with wording for the owner.
  "Smooth first, then battery" stays where it is, so `state/battery.md` stays in `state/` (trimmed), not in records/.
- **principles.md:22:** a decision kept after a question is recorded in its decisions.md entry rather than "with the date"; the new words go to the owner first.
- **features.md:** trimmed; the owner reviews the whole diff before it lands.
- **D8:** all four parts: mocks deleted, raw data deleted, built plans and records condensed, the two audits deleted once their open items are in tech-debt.
- **D10:** adopted.
- **Comments:** the standard pass.

**In one sentence:** every session and every change reads less, because each rule has one home, history lives in git, mechanics live in the script or test they describe, and a file read only sometimes is a file of its own.

## What a session pays for today

| What | When it loads | Words today | Tokens (≈1.33 a word) |
|---|---|---|---|
| CLAUDE.md, the global CLAUDE.md, MEMORY.md | Every session, automatically | 2,478 | ≈3,300 |
| + change.md, changes.md, principles.md, decisions.md | Before an ordinary `/change` | 11,460 | ≈15,200 |
| + code.md (CLAUDE.md points to it 7 times) | Most changes | 15,400 | ≈20,500 |
| `behavior/views.md`, one file, 6 headings | Any change to a view ("read the part that covers it") | 47,278 | ≈63,000 |
| Process docs read for a task (debugging, reviews, releases, capture, site, development, commands, index) | On demand | ≈15,500 | ≈20,600 |
| Script headers (35 files) | When an agent opens a script | 5,843 | ≈7,800 |
| Comments in `Sources/` | Whenever a source file is read | ≈520,000 (40% of its words) | ≈690,000 |
| plans/ 82k, records/ 104k, mocks/ 34k | Only when followed from a link | ≈220,000 | — |

Three findings shape the plan:

- **The Read tool loads a whole file.**
  Moving a section to the end of a file saves nothing; text read only sometimes must be a separate file.
  `views.md`'s 1,845 lines fit under the default read limit, so opening it loads all 63,000 tokens.
- **Comments are the largest pile, and the fastest-growing.**
  Comment words in `Sources/` went from 156k to 520k between 2026-11-08 and 2026-12-16 (3.3×), while code lines grew 2.2×.
  `ContentPaneController.swift` is 48% comment words, `BrowserPane.swift` 60%.
- **Stale text misleads more than long text.**
  Four plans say "nothing is built" about features that ship.
  `release.sh`'s header says it publishes nothing, but it has `publish`.
  `debugging.md` and `tools/capture/README.md` disagree on `tccutil`.
  Two memories point to rules that are not in the repository.

## Where each kind of text goes

| Kind of text | Its home |
|---|---|
| A rule for the work | One doc; every other mention is a link of a few words |
| A rule every agent needs before its first command | One line in CLAUDE.md, linking to its home |
| What happened, and why a rule exists ("Replaced", "Why: on 2026-…", dates, incidents) | The commit message; a story worth keeping goes to `records/` |
| How a script or test works (flags, thresholds, steps) | Its usage text or its code; the doc names the command only |
| Measurements | `records/`; a doc or comment keeps a one-line pointer |
| An owner's ruling | decisions.md (with the owner's yes) or nowhere; never "(the owner, date)" in a doc or comment |
| Text needed only for some tasks | A file of its own, linked from where the task starts |
| A long reference doc | `###` headings, so `grep -n '^#'` gives a table of contents and a read can take only its part |

No rule is dropped.
Every change in this plan carries, in its report, a table of each rule it moved: the old place, the new home.

## The steps

Each is one `/change`, docs only unless said.
They touch different files and can run in any order.
D1 to D3 come first, as they cost least and every session gains from them.

### D1. Fix what is wrong (small, no risk)

| Where | What is wrong | Fix |
|---|---|---|
| `debugging.md:32` against `code.md:73`, `code.md:79`, `scripts/test-lock-watch.sh:17` | A full run "over about a minute" means trouble; code.md says a little over two minutes; the watch measured 2 to 2.5 minutes | One figure, in code.md, with its date |
| `debugging.md:46` | "Eight causes" before 11 | Fixed when the list moves (D6) |
| `debugging.md:29`, `:75` | Hang limits of 3 minutes and 60 s; the tests use 1, 2 and 3 minutes and `pollUntil` 30 s | Say which applies where |
| `debugging.md:127` against `tools/capture/README.md:105` | Reset with `tccutil`, against leave `tccutil` alone | Agents never run it; they ask the owner |
| `principles.md:55` | Font sizes and row heights "in decisions.md"; none are | Drop the clause |
| `CLAUDE.md:27` | "open the app" and "never open the app" in one line | The owner opens it; agents run background scenarios |
| `changes.md:44`, `reviews.md:90` | "Astra a design", from before Neon became the one default reviewer | One sentence, in reviews.md |
| `changes.md:147` | `~/z-tmp`; the owner's generated folders are in `~/zz-test-templates` | Name both, each with its use |
| `scripts/release.sh:10–11` | "Nothing is published by this script"; its usage has `publish X.Y.Z` | Fix the header |
| `releases.md:4` | Calls code.md "the decisions behind it" | "the rules for the notes" |
| `site/README.md:43` | Three shared README sections; there are two | Fix |
| `commands.md:58` | "the guide's ten areas", listing nine | Fix |
| `plans/photo-culling.md`, `pointer-tools.md`, `viewer-shows-the-selection.md`, `one-path-type.md` | Status lines say "not built" or "not started"; `PointerTool` is in 9 Sources files, Survey was built and removed, `DiskPath` is in 193 files | Correct each status line (they move in D8) |

### D2. The index and the memory (small, low risk)

**`docs/README.md`: 1,513 → about 220 words.**
CLAUDE.md points every agent to it.
Its plans/ and records/ cells are 978 words of per-file blurbs, yet 23 files are missing from them.
It becomes one line per folder, and each plan and record carries its own status in its first lines:

```
- principles.md: the few rules over everything. Read first.
- decisions.md: the owner's decisions; the only file that binds.
- behavior/: how the app works today, by area; kept true by whoever changes it.
- process/: how work is done (changes, code, commands, reviews, releases, debugging).
- state/: known issues, battery, tech debt.
- plans/: planned, under way or set aside; each says its status at the top. Built, it moves to records/.
- records/: finished plans, measurements, reviews; read when a change returns to what one covers.
- releases/: each release's notes, for GitHub and What's New.
- features.md: everything the app does; also the guide's All Features page.
- development.md: building from source.  privacy.md, app-store-listing.md: the policy, the store page.
- screenshots/, social/: pictures named by scripts and site/build.ts; don't move them.
- frame-timings.json: read by scripts/frame-times.sh.
```

**Memory: `MEMORY.md` 428 → about 150 words, 30 files (4,623 words) → about 7.**
`MEMORY.md` loads in every session, and each memory it lists is read when it seems to apply.
- **18 are pure pointers** to a rule the repository already holds, so they are deleted:
  `cleanup-own-worktree-only`, `flaky-ci-instrument-dont-rerun`, `keep-going-between-phases`, `merge-linear-history`, `release-bump-minor-by-default`, `repro-folder-permission-prompts`, `review-findings-in-buckets`, `verify-hand-checks-myself`, `fewer-commits`, `goldens-update-myself`, `ci-one-at-a-time`, `lint-before-ci`, `pane-or-app-setting`, `no-mass-test-data`, `no-tests-that-take-the-keyboard`, `qa-agent-distinct-cases`, `release-notes-for-end-users`, `lock-watch-when-orchestrating`.
  For the last one, "under Monitor; re-arm on exit" goes into debugging.md first.
- **Three point to rules that are not in the repository** and are dropped, as the owner chose: `check-app-never-left-waiting`, `fix-dont-log-ask-before-shortcuts`, `match-macos-no-workarounds`.
- **Three are stale:**
  - `rename-to-browsey`: its instruction to run tests under the old checkout's lock is dead, as that checkout is gone.
    It shrinks to the repository, guide and DNS facts.
  - `read-only-when-needed`: it quotes a decisions.md wording that has since been replaced, so it is deleted.
  - `project-rules-in-docs`: it shrinks to its one-line rule.
- **Four hold facts found nowhere else** and stay, shortened:
  - `agent-worktrees-start-behind`;
  - `kitchen-sink-test-folders`;
  - `keep-changes-proportionate`, or its rule moves to principles.md;
  - `reviews-read-only`, or its rule moves to reviews.md.

**GEMINI.md: 171 → 50 words.**
Its one rule found nowhere else ("read the helper's implementation; check the system's behavior") moves to code.md, "Writing code", so every agent has it.
GEMINI.md then says what AGENTS.md says.
Neither file loads in a Claude session.

### D3. CLAUDE.md: 1,961 → about 650 words (small, low risk)

It keeps:
- the app in one line;
- **Read first**: seven pointers;
- **Before your first command**, one line each with its link:
  - work in a worktree, never commit to `main`, push nothing;
  - a delete covers only this session's worktrees and branches;
  - one test run at a time (`scripts/with-test-lock.sh`), and say so in agent briefs;
  - agents never `open` the app or take the front, and hand checks are background scenarios;
  - no mass test data;
  - goldens are never regenerated;
  - only decisions.md binds;
  - `scripts/lint.sh` and `swift build --build-tests` before `scripts/ci.sh`;
  - reviews by Gemini or ChatGPT only through their scripts;
  - comments on the app's own terms (D9);
  - the commit message's shape;
- **Commands**: the commands themselves; what each lint checks and what each test variable covers move to code.md, "Testing";
- one line: for a long doc, grep its headings, then read its part with an offset.

What leaves goes to its home:
- releases go to releases.md;
- the guide and README rules go to site/README.md;
- speed goes to code.md;
- "decided in one place" goes to code.md, with a link;
- the features.md line goes to changes.md's checklist.

**Pairs with D4:** today code.md's rules for every change (commit shape, one place, goldens, `--affected`) reach a `/change` only through CLAUDE.md's pointers.
So changes.md's checklist must link each at the step where it applies, in the same change as this one.

### D4. The docs read before every change (large, low risk; decisions.md items need the owner)

**One home per rule.**
Each rule copied into several docs keeps its full text in one; the others link to it.

| Rule | In today | Home |
|---|---|---|
| One test run at a time; the shared lock | CLAUDE.md:24, code.md:83–87, debugging.md:33–35, reviews.md:102 | code.md |
| Watching the lock; stopping a run after 2 minutes | CLAUDE.md:25, debugging.md:39–44, the script's header | debugging.md (thresholds in the script) |
| No mass test data | CLAUDE.md:35, changes.md:146–150, tools/capture/README.md:22 | changes.md |
| Hand checks in the background unless `"front": true` | CLAUDE.md:27, code.md:50–55, changes.md:125–136, tools/capture/README.md:26–38 | tools/capture/README.md |
| Landing, and `/change` as the owner's say-so | CLAUDE.md:51, code.md:10–17, changes.md:176–194, decisions.md:241–242, releases.md:39 | changes.md, "Landing" |
| `--affected` while working, a full run before landing | CLAUDE.md:23, code.md:71–75, changes.md:182, development.md:32 | code.md |
| Goldens kept by hand | CLAUDE.md:34, code.md:56–66, decisions.md:245 | `Tests/Golden/README.md` (new; read when touching goldens) |
| Speed measured on demand | CLAUDE.md:58, code.md:91–101, decisions.md:246, changes.md:63–75 | code.md, "Speed" |
| Releases, and the notes' style | CLAUDE.md:11 and 28, code.md:103–157, decisions.md:243–244, releases.md, release.sh's header, development.md:55–83 | releases.md |
| Only decisions.md holds decisions | CLAUDE.md:8, principles.md:5–6 and 13–16, decisions.md:5–37, docs/README.md:10, code.md:6 | decisions.md |
| The safety bar and contrived cases | principles.md:23–46, changes.md:48–58 and 160–163, reviews.md:41–44, scripts/lib/review-rules.md | principles.md (changes.md:51, the file-specific cases, stays) |
| Reviewer models, efforts, flags | changes.md:13–18 and 43–44, reviews.md:90–129, the scripts' headers | the scripts' usage; reviews.md says which reviewer reads what best |
| Pane or app setting | principles.md:56–59, decisions.md:73–75, changes.md:93 | principles.md |
| Keys that differ from Finder | principles.md:50–55, decisions.md:99–102 | decisions.md |
| The README shares the guide's sections | CLAUDE.md:45, code.md:166–174, site/README.md:43 | site/README.md |

The rows that touch decisions.md leave it as it is: its entries are the decisions, and the process docs say how to carry them out.

**changes.md: 3,773 → about 1,400 for an ordinary change.**
A small change that isn't critical has no design review, no QA agent and no checkpoint, yet it reads about 1,700 words about them today.
- The core keeps: the options, the size and risk table, a checklist each for starting, building, checking and landing (with links to code.md's sections), and the report's template.
- `process/reviewed-changes.md` (new, about 1,100 words) takes the design review, the QA agent and its brief, and the review rounds.
  It is read for a large or critical change only.
- `process/away.md` (new, about 380 words) takes "While away", and is read by `/away` and `/change away`.
- What goes: "Why:" stories (lines 150, 173), a repeat of Landing (155), dates, and the examples, which `change.md`'s argument hint already covers.

**code.md: 3,938 → about 1,300.**
- Releases (1,187 words) move to releases.md, which only `/release` reads.
- Goldens move to `Tests/Golden/README.md`.
- The mechanics of `--affected` (147 words) move to `affected-tests.sh`'s usage, and those of the speed scripts to theirs.
- History is deleted: "Replaced", "Widened", "Dropped", dated stories, about 470 words.

**principles.md: 1,335 → about 1,150.**
Its copies of decisions.md's opening and of the keys table become links, and dates are dropped.
It is already tight; more would cut rules.

**decisions.md: 3,808 → about 2,900, all with the owner's yes to exact words.**
- The preamble's "Write it so", "None of these is a decision" and the three questions (lines 53–89, about 410 words) move to a **new file**, `process/proposing-a-decision.md`, read only when proposing an entry.
  Moving them to the end of the same file, as first proposed, would save nothing.
- The test, the six kinds and lines 22–23 stay.
- **Folder sizes** (lines 172–180, 322 words, three entries changed three times in two days) break the file's own "a promise, not a mechanism; one to three lines".
  Proposed, about 65 words:
  > **Folder sizes are best effort and not kept live**: what can't be measured is left out; a size changed outside the app stays until measured again, and asking walks the whole folder; the app measures by itself only what the active pane points at. Watching every folder, or measuring every row, would cost far more than a size now and then out of date.

  Which renames keep sizes, Paste forgetting, and the short walk go to `behavior/file-operations.md`.
- Smaller trims (about 125 words):
  - which views fold sidecars (151–152) goes to behavior/;
  - the guide and What's New entry (156–157) becomes one clause;
  - the rename (94–96) becomes one parenthesis;
  - caches (165–168) becomes about 40 words;
  - a dated parenthetical (174) goes.
- "How the work is done" (237–246) conflicts with line 41's "a rule about Browsey".
  The owner can either reword line 239, or delete the section and let the process docs be its home.
  Proposed wording: from "The owner's rules for the work, each in full, with why, in process/code.md and process/releases.md:" to "The owner's rules for the work. Each is carried out as [process/](../process/) says, with why: landing in changes.md, the rest in code.md and releases.md:".
- Whether the 11 dates in entries stay: the owner's choice.

**After D3 and D4,** an ordinary small `/change` reads about 6,400 words (≈8,500 tokens) before work starts, against 11,460 (≈15,200).
With code.md it is about 7,700 words (≈10,200 tokens), against 15,400 (≈20,500).
A large or critical change adds about 1,100 words.

### D5. Dated owner rulings (small; part of D4 and D7)

decisions.md:22–23 already says a date or "the owner chose" outside the file records history and decides nothing.
So all of them can lose the attribution, with the rule or description kept word for word:
- 43 in process and behavior docs;
- 5 in `state/`;
- 127 in `Sources/` comments and 70 in `Tests/`.

The owner can name any that should become decisions.md entries instead.
Two candidates:
- "Smooth first, then battery", now only in `state/battery.md:3`;
- principles.md:38, that guards against contrived cases are built only so far.

principles.md:22 asks for a kept decision to be written "with the date", which keeps producing more; whether that stays is the owner's call.

### D6. Docs read for a task, and script headers (large, low risk)

| Doc | Words | After | What changes |
|---|---|---|---|
| `process/debugging.md` | 3,612 | ≈950 | The 11 case studies and inline stories go to `records/test-failures.md` (one "look here first" line per cause stays). The watch's thresholds and flags point to the script. Four rules hidden in the stories (live input through a seam, blocking work through `BlockingWork.run`, speed guards for code with no views in `BrowseyFoundationTests`, resource forks by `setxattr`) become lines in code.md, "Testing" |
| `tools/capture/README.md` | 2,368 | ≈1,000, + `tools/capture/measuring.md` ≈650 | One way to launch (the binary). Step descriptions point to `Scenario.swift`, whose `///` already says each. Timing and App Nap go to measuring.md, read for speed work only |
| `process/reviews.md` | 2,065 | ≈1,150 | Its retelling of the scripts' headers (96–118) and of `review-rules.md` (70–88) goes; the commands stay, so no one opens a script to learn its flags. It keeps the four rules found only here |
| `process/releases.md` (+ code.md "Releases") | 1,459 + 1,187 | ≈1,650 | One copy of the steps; the notes' style moves in; `--reuse-checks` and the cask detail point to the script. `/release` reads about 1,750 words, from 2,718 |
| `development.md` | 1,084 | ≈550 | Its third copy of the release steps goes; it stays the README's page on building from source |
| `site/README.md` | 1,214 | ≈880 | The README rule gets its one home here; the GitHub Pages and DNS setup become one line |
| `process/commands.md` | 1,285 | ≈1,100 | What the code already lists (`excludedCommands`, golden mechanics) points to it |
| Script headers: gemini-review, codex-review, release, readme-screenshots | 2,553 | ≈1,150 | The dated "why it is run this way" history (12 dated entries) goes to git; each keeps its usage, its outputs, one line per constraint |

Moving text from a doc into a script header only moves the cost: an agent that opens the script reads it all.
So nothing new goes into headers; what is cut is history.

### D7. Behavior docs (large, low risk)

**`views.md` (47,278 words) becomes `behavior/views/`, eight files of 2,000 to 6,500 words, about 34,000 in all.**

| New file | Covers | Words today → after |
|---|---|---|
| `lists.md` | groups, columns, sizes, selection, rename | 4,050 → 3,200 |
| `folder-views.md` | a folder's own view, `folder-views.json` | 2,490 → 2,000 |
| `previews.md` | Grid and Rows, captions, clicks, status bar, background | 5,730 → 4,300 |
| `sidecars-and-xmp.md` | folding, XMP read, other sidecars | 3,250 → 2,500 |
| `viewer.md` | the Viewer as a view, its options, Follow, Read/Edit, filmstrip, Space | 9,500 → 6,500 |
| `viewer-pictures.md` | zoom, navigator, histogram, RAW, HDR, Compare, faces, focus, Scores, Live Text, pointer tools | 9,800 → 6,500 |
| `viewer-documents.md` | Save, encodings, editing, previews of Markdown to JSON, PDF and Office, find, movies | 8,400 → 6,000 |
| `info-and-status.md` | Quick Look, the Info panel, permissions, disk space, packages | 4,050 → 3,000 |

What goes is the content that isn't behavior:
- **Delete** (git keeps it):
  - attributions and quotes (the HDR quotes are already in `records/hdr-setting-and-badge.md`);
  - notes on migrating old files;
  - "from the plan …" provenance (one plan link per file stays);
  - most type and function names: only those an agent must grep for stay, such as `folder-views.json` and `WindowWriteActions.withSidecars`.
- **Move to `records/`:** benchmark timings, and the long "Not built" essays.
- **Keep:** what is shown, the keys, the defaults, the layout constants that make the look, and each "Not built" as one clause, as that clause stops a rejected design being proposed again.

Every top-level bold item becomes a `###` heading.
Today one item, "A file is shown in its pane", runs 666 lines.
The picture tools sit under the PDF item, the Info panel under Quick Look, and XMP under Previews; each moves to where it belongs.

93 links in 40 files name `views.md`; they are updated in the same change.
A check of 11 numbers and names against the code found all 11 right, so the cut is for cost, not for errors.
Each constant written in prose is a second copy every change must update: 114 of 756 commits since 2026-12-01 touched behavior/.

The other behavior files get the same cuts and `###` headings:
- `file-operations.md`: 16,058 → about 13,000;
- `windows-and-panes.md`: 14,105 → about 11,500;
- `names-and-search.md`: 7,714 → about 6,500.

**state/:**
- `known-issues.md` (4,314 → about 3,000): the Trash investigation and "Why there is no Put Back" go to records/; issues that are about the code go to tech-debt; the Viewer's size limits go to `viewer-documents.md`.
- `tech-debt.md`: "Optimizations weighed and not made" (792 words) goes to records/.
- `battery.md` stays in `state/`, trimmed of its 2026-10-31 measurements (to records/), as its "Smooth first, then battery" stays there.

**`features.md` (10,835 words) is also the guide's All Features page**, so trimming it is the owner's call.
About 25–30% of it is spec detail; most of that is in its 39 lines over 300 characters.
It could shorten to about 7,500, with any detail missing from behavior/ (the 1 GB / 2 GB previews disk cache) moved there first.

### D8. Plans, records and mocks (medium, low risk; deletions are the owner's call)

These load only when followed from a link, so the gain is accuracy and a smaller index more than context.
- **12 built plans move to `records/`**, each condensed to what was decided, what is still relied on, and what was not done and why:
  photo-culling, tab-and-window-views, pointer-tools, viewer-as-a-view, live-text, viewer-shows-the-selection, viewer-focus-and-scores, performance, quick-filters, previews-and-viewer, review-fixes-and-date-menu, text-viewer.
  Their leftover items go to tech-debt.
  Links to update: `scripts/lib/old-name-allowed.txt` (lines 5 and 10, or the old-name lint fails), `DiskPath.swift`, three `Several*.swift`, one test, code.md and about 20 behavior lines.
- **Two finished audits are deleted after their open items move to tech-debt**: `ui-text-audit` (3 rows still open) and `test-suite-audit` (Package 6; maintainability.md takes over the rest).
- **The eight folder-sizes records (20,300 words) become one of about 3,500.**
  decisions.md:175–178 already holds the choice and why the other designs lost.
- **The seven records of single `/change`s (25,200 words) become about 400 words each**: what was asked, what was decided while the owner was away, what was left.
- **`outside-reviews-2026-12-12` (7,356) keeps its "not worth doing" and "disagree" sections (about 1,500)**, which stop the same findings being raised again.
- **`file-operations-review`'s 18 open low findings are tracked nowhere else**: they go to tech-debt before it is condensed.
- **Raw measurement data** (`frames/`, `*.jsonl`, the stalls JSON, `previews-pipeline.diff`) is deleted; the READMEs keep the numbers.
- **All 11 mocks (34,000 words of HTML) are deleted**, as `records/folder-tree.md` already did ("removed once it was built").
  Three behavior lines that link them are updated.

Totals: plans/ 82,294 → about 26,000; records/ about 104,000 → about 68,000 with the moved plans; mocks/ 33,961 → 0.

**Records something else relies on are kept:**
- `plans/archives.md` (decisions.md:233);
- the READMEs that tech-debt.md:58 and :121 cite;
- `records/system-clipboard.md` and `finder-trash-workaround.diff` (known-issues);
- `previews-pipeline.md`, which views.md links 27 times.

### D9. Comments in the code (a rule now; a pass per file)

**The rule** goes in code.md, "Writing code", with one line in CLAUDE.md:

> A comment says what the code can't: why it is so, what must stay true, what breaks if it changes. Present tense. History, measurements and who asked go in the commit message or `records/` (at most a one-line pointer). No comment that restates a name or a signature; a parameter list that needs a paragraph wants a type.

The change reviewer flags new comments that break it.
This matters most: it stops the growth.

**What a pass removes.**
Most comment words are short doc comments on almost every declaration: 68% are in comments of one or two lines, and blocks of eight lines or more hold only 3%.
A sample of 30 short comments in the six largest files found about one in six only restating the name, such as `SidebarModel.swift:91` and `ContentPaneController.swift:871`.
History is rare (under 1%).
Measurements are about 100–150 lines (`FolderSizeCache.swift:9–20`, `PicturePreviewRenderer.swift:16–20`); records/ already holds them, so each becomes a pointer.
A pass saves 15–25% of the comment words in a file.

**How:**
- One commit per file or module, comments only.
- A check strips comments from before and after, and the code that is left must match exactly.
- A second agent reads every deleted sentence against a keep list:
  - threading, order and lifetime;
  - safety (links, descriptors, the Trash);
  - disk facts (HFS+, FAT, exFAT, NFC/NFD);
  - "never" and "must" rules;
  - a bug a line guards against;
  - an alternative rejected and why;
  - pointers to the CI lints.
- Start with the 15 files that hold most of the words (about 105,000, a fifth of the total).
  `ContentPaneController.swift`, `TextViewerController.swift` and `MainWindowController.swift` go just before their splits in [maintainability.md](maintainability.md), never in the same commit: each split's agent then reads about 3,000 fewer tokens per file, and neither diff hides the other.
- **Tests** get a pass of their own after `Sources/` (about 298,000 comment words in about 830 files), one commit per test bundle:
  - the comment above a test or suite that says what it checks stays, and so does a line naming the bug a test guards against;
  - what goes is inline narration that repeats the next `#expect`, history, owner notes, and measurements;
  - the same check proves the code unchanged, and a second reader checks the deletions.

**The bigger lever for code is the splits.**
Opening `ContentPaneController.swift` costs about 62,000 tokens; a comment pass saves about 4,000 of them, while a split makes most tasks read a file a tenth the size.

### D10. Less churn from now on (a way of working, the owner's to accept)

- A new rule is added after a second incident of its kind, or when the owner asks.
- A story goes to `records/`; the rule doc gets at most a clause.
- Reviewer models, efforts and flags are described only in the scripts' usage.
- Process edits are gathered into one commit.

Since 2026-11-16, 14 commits changed review tooling or the default reviewer, which changed three times in three days.
34 of the 41 commits to CLAUDE.md also edited another doc's copy of the same rule.

## What it gives, and what it costs

| Step | Context saved | Size | Risk | Guard |
|---|---|---|---|---|
| D1 | Little; ends wrong answers | Small | None | Each fix checked against the code or script |
| D2 | ≈1,300 words read via the index; ≈280 words loaded in every session (MEMORY.md); 23 memory files | Small | Low | A rule kept only in memory moves to the repo first, or goes to the owner |
| D3 + D4 | ≈5,000 words before every ordinary change (≈6,700 tokens); ≈7,700 with code.md | Large | Low | The table of moved rules; a dry run of `/change` on a known past change, compared with the old docs |
| D5 | Small; stops shadow decisions | Small | Low | Rule text kept word for word |
| D6 | ≈9,000 words over the task docs and headers | Large | Low | The four rules hidden in debugging's stories move to code.md first |
| D7 | A view change reads 5,000–9,000 tokens, not 63,000; ≈27,000 words cut over behavior/ and state/ | Large | Low | `bun site/build.ts`; every link resolves; nothing that is behavior goes |
| D8 | ≈110,000 words out of the piles; mostly accuracy | Medium | Low | What another doc relies on stays; open findings move to tech-debt first |
| D9 | 15–25% of comments in files passed (≈20–25k tokens over the top 15), and growth stopped | Medium per file | Low to medium | Code identical after stripping comments; the keep list; a second reader |
| D10 | Stops the docs growing back | — | — | — |

**What needs the owner:**
- the two picks in D1 (`tccutil`, the test folders);
- the three memory rules not in the repository (D2);
- every decisions.md wording in D4 and D5;
- whether any dated ruling becomes an entry (D5);
- `features.md` (D7);
- the deletions in D8;
- D10.
