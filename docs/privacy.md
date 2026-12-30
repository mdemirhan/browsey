# Browsey Privacy Policy

*Last updated: 29 December 2026*

Browsey does not collect, store, share or sell any information about you.

## What Browsey does not do

- **No data collection.**
  Browsey has no analytics, no usage tracking, no advertising and no crash-reporting service of its own.
- **No account.**
  There is nothing to sign up for or sign in to.
- **No network connections but for its own updates.**
  The section below says what they are.
  Browsey fetches nothing else from the web, including pictures that a Markdown file links to on the internet.
  Live Text reads the text in a picture on your Mac; it never asks for Visual Look Up, whose results come from Apple's servers, and its menus have no Look Up or Translate.

## Checking for updates

Once a day at most, while you use it, Browsey reads a small file on its own site, browsey.app, that names the newest version and where to download it.
It first does so a day after you first open a version of Browsey that checks.
A check that fails, as with no internet, is tried again an hour later at the earliest.
When you click Update and Relaunch, it downloads that version from GitHub, where the releases are.

Each request names the app, "Browsey", and nothing else: not its version, your macOS version, your language, or anything about you or your files.
GitHub hosts browsey.app as well as the releases, and as any website does, it sees the internet address a request comes from; what GitHub does with it is in [GitHub's privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).
Browsey's developer gets nothing but the number of downloads GitHub counts.

To turn the daily check off, open Settings, choose General, and turn off "Check for updates automatically".
Browsey then connects only when you choose Check for Updates….

## What stays on your Mac

To work the way you set it up, Browsey keeps a few things on your Mac, in its own files in your Library:

- your settings, shortcuts, favorites and saved views;
- the folders you have visited, so Go To can suggest them;
- the record of the file operations under way, which a paste interrupted by a crash or a power cut relies on (what Undo can take back is kept only while Browsey runs);
- small pictures of your files and what was read of them (their size, date taken, flag, rating and color), so a folder seen before shows at once.
  They stay after a disk is ejected, except those of an encrypted disk other than the one Browsey's caches are on (your startup disk, unless your home folder is elsewhere), which are never kept.
  The pictures are in your Caches folder, which macOS may empty when space is short;
- if you choose it, the windows and tabs to restore at the next launch;
- a log of what it did, with the names of the files it worked on, kept to trace a problem.

None of this leaves your Mac, and removing those files removes it.

## When you use other parts of macOS

When you share a file, open it in another app, connect to a server or use Quick Look, macOS and the app you chose handle it, under their own privacy policies.
If you have turned on sharing crash reports with app developers in System Settings, Apple may pass Browsey's crash reports on to its developer;
they describe the crash, not your files.

## Questions

Questions about this policy can be asked on [Browsey's issue tracker](https://github.com/mdemirhan/browsey/issues).
If this policy changes, the new version is posted here with a new date.
