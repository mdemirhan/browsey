# Releases

How an agent makes a release, from the owner's "release" to the published release and the guide's What's New.
`/release`, or the owner's "release", starts it.
What `scripts/release.sh` does, and its flags, is in its usage at the top of the script.

The slow part (every test, the tests of real windows, the signed and notarized build) needs only the code, and the notes are needed only for the release's text on GitHub.
So the run starts at once, and the notes and the guide are written and read over while it goes on.
The owner is asked twice: at the start, and before publishing.

## The rules

- **A release goes one minor version up** unless the owner asks for a patch or a major one in words, even when all it holds is fixes.
- **A release runs all the tests that drive real windows**: it is run at the keyboard, and these are the only tests of real windows.
- **A release tags the commit it checked**, the one already on GitHub as `main`, and pushes the tag alone.
  The commit needs no branch: the run goes on in a checkout of main's commit of its own, so main takes the notes meanwhile.
  A release that stops before the push takes the tag back.
  The tag's message is "Browsey X.Y.Z" alone, and a tag pushed to GitHub is never rewritten.
- **A release stays a draft until the owner says to publish it**;
  one run by an agent is published only with the owner's explicit yes.
- **Each release's notes are a file on main**: `docs/releases/X.Y.Z.md`, the one text both the GitHub release and the guide's What's New page are made from.
  `scripts/release.sh notes X.Y.Z` puts the file as GitHub's main has it on the release, and `publish` refuses a draft whose text isn't that file, so the two can't differ.
  A correction is made to the file, never on GitHub's page, then put on again and the guide published again.
  What's New lists only releases with a tag, so notes committed early don't show before their release.
- **What's New groups the releases by their first number, each under a short overview**: `docs/releases/series/N.md`, a few lines on what that series brought, shown only there.
  Each release keeps its own notes, none merged into another.
  A release that changes what its series' overview says updates it, and the first of a new series writes one: the site build fails without it.
- **An earlier release's notes are reworded only when the owner asks**: the facts stay, and the file goes on its release again and the guide is published again, as for a correction.
- **The help is brought up to date by the agent without asking**: the features list, the guide's pages and the Quick Reference for each change the release makes, the Quick Reference before the run starts, since it is in the app the run builds.

## How the notes are written

They are for the people who use the app.

- **One point for each thing someone would notice**, named as they would see it, with what it does for them in a sentence or two: "See what's running", "Folder sizes you can count on".
  Small changes of one kind go into one point, and the rest are left out.
  How it works stays out: not the order things run in, counts or limits, nor a name the app uses in its code.
  Headings by area only where there are enough points to need them.
  Never a list of the commits or of known issues.
- **Plain sentences, as you would tell someone who uses the app**: what they can now do, or what used to go wrong and no longer does.
  No strings of keys joined by slashes and semicolons.
- **Short sentences in everyday words, read in one go.**
  One idea a sentence, and no phrase the reader has to stop and work out.
  The guide's rules in [site/README.md](../../site/README.md) ("Writing") hold for the notes too.
  - The opening is two or three short sentences naming the main changes, never one sentence that lists them all.
  - A heading says plainly what people can now do or what is fixed: "Filter by year, month or day", "Sorting keeps your selection".
    Not a phrase of our own: "A Date filter that fits the folder", "HDR photos, your way", "holds up nothing else".
  - Something new comes with an example of what people see: "A folder of photos from 2022 to 2024 shows those three years".
  - Everyday words: cursor, not caret; "isn't responding", not "stops answering"; "the bottom of the dialog", not "the footer".
  - What changed is said with "now", "no longer" and "before": "Before, they showed the date the file was created."
  - No semicolons, no dash joining two thoughts, and no clause turned around ("Turned off, the next photo is made…").
  - Each sentence is read once as someone new to the app would: one that needs a second reading is split or reworded.
- **A command is named where people find it** (Edit ▸ Add to Copied Items).
  A key goes beside it only where people will press it often, one a point at most.
- **The use, not the mechanics**: an example of what it is for ("your photos always as large icons"), not its buttons and steps.
- **Something new is something people can do, not the new way of things**: "any folder can now remember a view of its own;
  your usual view stays the default", not "views are kept per folder".
- **Fixes get the care the new features get**, under a heading of their own when there are many: what went wrong for people, where they would have met it (a USB stick, a zip from Windows), and that it no longer happens.
  Only faults of what an earlier release had.
- **A change people will trip over** (a key given to another command) is said in the point it belongs to, with where the old thing is now.

## 1. At the start: one message to the owner

A release asked for is the owner's go to push main and start the run.
Before starting, ask these in one message, each with its default, and take "go" for the defaults:

- **The version**: minor, unless the owner said patch or major.
- **Read the notes first, or approve them yourself?** The owner reads them unless they say at the start that the agent approves them.
- **Take the screenshots again?** Say which pictures the commits since the last release could have changed (a screen whose look changed, a feature with a picture in the guide or the README), or that none look changed.
- **Publish when ready?** Publishing needs the owner's yes; it can be given now ("release and publish") or asked for at the end.

## 2. Start the run

1. Make a worktree for the notes (`.claude/worktrees/release-X.Y.Z`, branch `claude/release-X.Y.Z`) from main. If that branch is already there, it holds a draft of the notes written ahead of the release: rebase it onto main and start from that draft, completing it from the commits.
2. Push main if GitHub's is behind it (`git push origin main` in the main checkout). If GitHub's main has commits this one doesn't, stop and ask.
3. **The help inside the app comes first.** The run builds the app from main's commit, so what the app itself carries must be on main before it starts: the Quick Reference (`Sources/BrowseyFoundation/Help/HelpTopics.swift`) has a line for every change since the last release that has keys or a command ([commands.md](commands.md)). What's missing is added in the notes worktree, checked (`scripts/ci.sh --scope HelpContentTests`), landed on main and pushed now, without asking. The guide and `docs/features.md` aren't in the app, and wait for step 3.
4. If the screenshots are to be taken again, take them now, before the run, as both take the screen. From the notes worktree: `scripts/readme-screenshots.sh` for the README's (committed to `docs/screenshots`) and `scripts/readme-screenshots.sh --guide` for the guide's (kept in that worktree's `build/help-shots`). macOS may ask for Screen Recording: tell the owner it is waiting for them to answer Allow.
5. Check out main's commit on its own for the run, so main can take the notes while it goes on: `git worktree add --detach .claude/worktrees/release-run origin/main`.
6. In it, `scripts/release.sh <minor|patch|major> --dry-run`, then the same with `--yes`, in the background, its output to a log. It is the longest step of all.
7. Watch it. A failure or a stall is looked into as [debugging.md](debugging.md) says, never run again to see if it passes. A fix goes through the notes worktree, lands on main, and the run starts again from step 5 with the new commit; tell the owner, since the release is then that commit.
8. A run that stopped after its checks passed (in the tests of real windows, say), once why is found and needs no change to the code, starts again in the same checkout on the same commit with `--reuse-checks` (the script's usage says when it reuses them). A run on a new commit checks it in full.

## 3. Meanwhile: the notes and the guide

What is released is the commit the run checks, so the notes are of that commit's changes, not of anything landed on main since.

1. **Read what changed**: `git log vLAST..<the run's commit>`, the diff of `docs/features.md`, `docs/decisions.md` and `docs/behavior/` in that range. Group by what someone using the app would notice; leave out what they wouldn't (tests, refactors, the build).
2. **Write `docs/releases/X.Y.Z.md`** as "How the notes are written" says. The series' overview too, where "The rules" says. A point with a guide page links to it by its full address (`https://browsey.app/views.html#…`), so the link works on GitHub's release page too; the site build checks it. Each point is checked against the app, as the guide's pages are.
3. **Bring the guide up to date, without asking**: every change someone would notice has its line in `docs/features.md` and a line on its guide page where there is one ([site/README.md](../../site/README.md)), and the README's shared sections still match the home page (the Quick Reference was done before the run). `bun site/build.ts` passes. A new feature that needs a picture gets its `<shot>` on the page and its scene in the screenshot run; pictures found missing here are taken once the run has ended, never while it runs, since both take the screen.
4. **Show the owner, in one message**: the notes, the guide changes, and the address of a preview (`scripts/help-site.sh preview`: What's New shows the new notes as "Not released yet", as they will read on the site). Skip this when the owner said at the start that the agent approves the notes.
5. **When approved**: commit, land on main (fast-forward), push main. The approval is the owner's go for this landing and push.

## 4. The notes on the draft

When the run has made the draft and the notes are on main on GitHub: `scripts/release.sh notes X.Y.Z`.
Read the run's record of the tests it ran (`build/logs/release-X.Y.Z-tests.txt`): every gated suite runs in a release, so a test skipped there is looked into before publishing, but for `FrameTimeGUITests`, skipped on purpose; the report to the owner says what the record shows.
Then check the draft without opening the app (that would take the screen): its version, its text, the disk image and the ZIP attached, and that the app in the downloaded ZIP (`gh release download vX.Y.Z`) is X.Y.Z (`CFBundleShortVersionString`) and passes Gatekeeper (`spctl --assess --type execute`).

## 5. Publish

With the owner's yes (given at the start, or asked for now):

1. `scripts/release.sh publish X.Y.Z --yes`. It also brings the Homebrew cask to the release; if that step fails the release is out all the same, and `scripts/release.sh cask X.Y.Z` does it again.
2. `scripts/help-site.sh publish` from the notes worktree, so What's New has the release (only tagged releases are on it) and the guide has any pictures taken again. Check the live What's New shows it.

## 6. Wrap up

Tell the owner what went out, with the release's and What's New's addresses, and remove the two worktrees this release made (`release-run` and `release-X.Y.Z`, and the branch).
