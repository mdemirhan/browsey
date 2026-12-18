# Browsey

A native macOS file browser and professional photo viewer in Swift and AppKit. It's a Swift package with no Xcode project.

## Read first

- `docs/principles.md`: the few rules over everything else.
- `docs/decisions.md`: the owner's decisions, each with its reason. **Only this file holds decisions**; everything else describes or records, and binds nothing. A change that goes against an entry waits for the owner's yes, and no entry is added, changed or removed without the owner's yes to its exact words.
- `docs/behavior/`: how the app works today, by area. Read the part that covers what is being changed before changing it, and keep it true.
- `docs/process/changes.md`: how a change is made, from `/change` to landing, and what `/away` changes.
- `docs/process/code.md`: the rules for code, tests, commits and docs.
- `docs/process/paths.md`: how code that touches a path holds it. Read it before writing any.
- `docs/process/commands.md`: what a new command needs. Follow it for every command added.
- `docs/process/releases.md`: how a release is made. Follow it for every release.

When the task needs them: `docs/process/reviews.md` (give it to any reviewer), `docs/process/debugging.md` (a stalled or failing test run, a permission question), `docs/state/` (known issues, battery, tech debt). `docs/README.md` says what is where.

## Before your first command

- Work in a worktree of its own (`.claude/worktrees/<name>`, branch `claude/<name>`), never in the main checkout. Nothing is committed to `main` until the owner says so (`/change` says so unless given `no-land`), and nothing is pushed unless the owner asks (`docs/process/changes.md`, "Landing").
- A request to delete worktrees or branches covers the ones this session made, however it is worded: others may be another session's work. List them and ask.
- One test run at a time on this Mac: a `swift test` goes behind the shared lock (`scripts/with-test-lock.sh swift test --filter …`), never bare. Say so in the brief of any agent that may run tests (`docs/process/code.md`, "Testing"). A session that runs agents side by side keeps `scripts/test-lock-watch.sh` going (`docs/process/debugging.md`).
- An agent never `open`s the app or takes the front: the owner opens it, and a hand check is a scenario in the background (`tools/capture/README.md`).
- No agent makes tens of thousands of folders or files: a few thousand at most, in the session's scratch folder outside the home folder, deleted at the end. Say so in the brief of every agent that runs checks (`docs/process/changes.md`, "Checking").
- Goldens are kept by hand, never regenerated from the code's output (`Tests/Golden/README.md`).
- Before a `scripts/ci.sh` run: `scripts/lint.sh` and `swift build --build-tests` (`docs/process/code.md`, "Testing").
- A run that stalls or fails now and then is looked into, not run again (`docs/process/debugging.md`).
- A review by Gemini runs through `scripts/gemini-review.sh`, and one by ChatGPT through `scripts/codex-review.sh`, never `agy` or `codex` by hand (`docs/process/reviews.md`).
- A comment says what the code can't, on the app's own terms (`docs/principles.md`; `docs/process/code.md`, "Writing code").
- A change lands as one commit, its review fixes folded in, never as the checkpoints made on the way (`docs/decisions.md`; how, `docs/process/changes.md`, "Landing").
- A commit message is a short subject (about 72 characters at most) saying what is now true, a blank line, then the detail in the body (`docs/process/code.md`, "Commits").
- For a long doc, list its headings first (`grep -n '^#' <file>`), then read only its part with an offset.

## Paths

- A whole path is a `DiskPath`, never a `String`, and is respelled as its disk has it once, where it enters: the rule is the comment on `DiskPath` (`Sources/BrowseyFoundation/DiskPath.swift`).
- How to follow it, what to use for what, and how to test it: `docs/process/paths.md`.
- `scripts/ci.sh` checks it (`docs/process/paths.md`, "The guards"); a line is allowed only with its reason.

## Commands

- Check: `scripts/ci.sh --affected` while working, `scripts/ci.sh --scope <filter>`, and `scripts/ci.sh` for everything before a branch lands; `--full` also builds from clean and builds the release app. Logs are in `build/logs/`. What each run checks is in `docs/process/code.md`, "Testing".
- Lint and build: `scripts/lint.sh` (`--fix`, `--base HEAD`) and `swift build --build-tests`.
- Tests that run only when asked: `BROWSEY_GUI_TESTS=1 scripts/with-test-lock.sh swift test --no-parallel --filter GUITests` (real windows), `BROWSEY_LARGE_FILE_TESTS=1`, `BROWSEY_RELEASE_TESTS=1`.
- A run meant to be long or quiet: `scripts/with-test-lock.sh --expect <minutes> --why <text>`, or `--may-idle <why>`.
- Fixtures: `bun tools/fixtures/generate.ts` (it needs [Bun](https://bun.sh)) into `~/Library/Caches/browsey-dev`. The tests that read them are skipped without them; `scripts/release.sh` refuses to start.
- App: `scripts/build-app.sh`; `scripts/build-app.sh debug` for a hand check.
- Release: `/release` (`docs/process/releases.md`).
- README screenshots: `scripts/readme-screenshots.sh`, and the guide's own pictures with `--guide`: either takes the screen for minutes, so the owner starts it, or a release when the owner says yes to new pictures (`site/README.md`).
- The guide on the web: `scripts/help-site.sh preview`; `publish` only by the owner or with the owner's yes. Run `bun site/build.ts` after changing the README or the guide (`site/README.md`).
- Speed, on demand only: `scripts/frame-times.sh`, `scripts/stalls.sh` (`docs/process/code.md`, "Speed").
