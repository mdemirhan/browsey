# Files on the system's clipboard

Built (2026-12-08), from this plan (2026-12-07); what changed while building it is in its sections, each with the owner's word where it was theirs.
It replaced the standing decision "File Copy, Cut and Paste use the app's own clipboard" in [decisions.md](../decisions.md) (kept on 2026-11-21 "with no bridge to the system's clipboard"), and took away "Copy, Cut and Paste of files stay inside Browsey" from [state/known-issues.md](../state/known-issues.md).

## The problem

Reviews of Browsey named one friction more than any other: files copied in Browsey can't be pasted in Finder or any other app, and files copied in Finder can't be pasted in Browsey.
Today the only way across is a drag.

Browsey keeps a clipboard of its own for files because the system's clipboard can't do what Browsey's does: it has no cut, it can't be added to from several folders, it doesn't follow a file that is renamed, and it can't hold some items to copy and others to move.
None of that should be given up.
The aim is that people stop noticing there are two clipboards at all.

## The promise

Everything below follows from three sentences.
Someone who knows only these should never be surprised.

1. **Copy files in any app and paste them in any other.**
   Copy in Browsey and paste in Finder, Mail, Messages or a Save dialog; copy in Finder and paste in Browsey.
2. **The clipboard button always shows what ⌘V will paste.**
   Inside, Browsey keeps two clipboards, its own and the system's; on screen there is one.
3. **Copying text or a picture never takes your files off the clipboard.**
   Text and pictures stay with Paste as File (⇧⌘V), as today.

## Why this direction

Four directions were weighed.

- **Keep the two clipboards apart (today).**
  Simple, and the reviews show it is the biggest thing people trip on.
  Not kept.
- **Make Browsey's clipboard a plain mirror of the system's.**
  One rule ("whatever was copied last") and nothing to explain, but any copy of text would empty Browsey's file clipboard.
  You cut 20 files, rename one of them, select part of its name and press ⌘C to copy the text: the 20 cut files are gone.
  Copying a link in Safari halfway through gathering files from several folders would do the same.
  Not chosen: it punishes the ordinary use of ⌘C on text.
- **Send Browsey's files out, but never take files in.**
  Half the friction stays (copy in Finder, paste in Browsey still does nothing), and the button would disagree with what Finder pastes.
  Not chosen.
- **One file clipboard, kept in step with the system's, where only files replace files (chosen).**
  Files cross in both directions.
  Text and pictures copied anywhere leave Browsey's files alone, because in Browsey text is never "the files on the clipboard": it becomes a file only through Paste as File.
  All of Browsey's own clipboard (cut, gathering with Add, mixed copy and move, following renames, Put Back) keeps working.

## Going out: Browsey to other apps

What Browsey puts on the system's clipboard is what Finder puts there for a copy: the files' addresses, and their names as text.
So Finder, Mail and Save dialogs get the files, and a text field gets the names, as after a copy in Finder.
Every item on Browsey's list is written, the sidecars Copy and Cut carried with their pictures among them, so Finder's ⌘V pastes a picture with its edits.
A sidecar shared by a cut picture and one that stays is on the list to be copied; Finder's ⌥⌘V would move it, as Finder can't copy one item and move another, where a drag out leaves such a sidecar off ("A drag out of the app (to Finder, the Dock's Trash, any app) carries them too" in [decisions/file-operations.md](../decisions/file-operations.md)). Leaving it off the system's clipboard too is left for the owner's choice: it would also leave it out of Finder's ⌘V.

| You do in Browsey | What other apps then see |
|---|---|
| ⌘C, Copy | The files. |
| ⌘X, Cut | The same files. Finder pastes them as copies with ⌘V and moves them with ⌥⌘V (see "Cut and Finder" below). |
| ⌃⌘C or ⌃⌘X, the Adds | The whole list, cut and copied items together. |
| Put Back | The list put back. |
| Copy Again for Other Apps, in the clipboard list | The list, in place of the text or picture copied since (see "When other apps would paste something else"). |
| Remove an item, a file on the list renamed or moved in Browsey | The list as it is now, if the system's clipboard still holds Browsey's list. |
| Clear Clipboard, or a paste that uses the list up | What is left, or nothing, so Finder's Paste goes dim rather than pointing at files that have moved. Again only if the system's clipboard still holds Browsey's list. |
| Switch an item between copy and cut | Nothing changes: the files are the same. |
| Copy Path, Copy Contents, text copied in a field | Text or an image, as today. Browsey's own list stays as it is. |
| Quit | The system's clipboard is left alone, as Finder leaves it: the files can still be pasted elsewhere. |

### The rule for writing

- **What you do to put files on the clipboard always writes**: Copy, Cut, the two Adds, Put Back and Copy Again for Other Apps.
  They are deliberate, like a Copy in any app.
- **What only tidies the list writes only while the system's clipboard still holds Browsey's list**: Remove, a followed rename or move, Clear, and a paste that uses the list up.
  "Holds Browsey's list" means nothing has been copied anywhere since Browsey last wrote the list or last took in files from another app.
  Browsey knows by the system clipboard's change count, which goes up with every copy in any app.
- **Once something else has been copied, Browsey never writes over it** with a tidy-up.
  Removing a row from the list must never wipe the link you just copied in Safari.

### Cut and Finder

Finder has no way to be told that files were cut: it has no cut for files of its own.
So a Cut in Browsey followed by ⌘V in Finder copies the files, and ⌥⌘V there (Finder's Move Item Here, which is how Finder users move) moves them.
If Finder moves them, they leave Browsey's list with a toast, under the rule that is already there for a cut item moved outside the app.

The other choices were worse.
Leaving the system's clipboard as it was would make ⌘V in Finder paste something older; clearing it would dim Finder's Paste with no reason given.
A copy keeps the original, which is the safest way this can go wrong ([principles.md](../principles.md): "keep the original").

## Coming in: other apps to Browsey

**Files copied in another app take the place of Browsey's list, as a ⌘C in Browsey would.**
They come in as items to copy: ⌘V copies them and ⌥⌘V moves them, as in Finder.
Paste's title counts them ("Paste 3 Items"), the button shows them, they are marked on their rows, and the list shows them by folder.
The Adds work on top of them, so you can copy a file in Finder and add files from Browsey to it.

**Text or pictures copied in another app change nothing in Browsey's list** (the third promise).
⌘V still pastes the files the button shows, and ⇧⌘V writes the text or picture as a file.

**A list you gathered is not lost.**
When files from another app replace a list built with Add, the Put Back there today keeps it: a toast with Put Back, then the list's footer, until the next Copy or Cut or a quit.
The same rule as a ⌘C in Browsey: a list never added to is replaced without it, whichever app the new copy came from.
A plain Cut replaced loses nothing (the files haven't moved) and is redone with one ⌘X.

**Taking files in is quiet.**

- No flash on the row marks: the flash says "you just did this", and you didn't, here.
- No toast, except the one that offers Put Back.
- Two items of one name (copied from Finder's search results, say) are taken in as Keep Both, the default answer an Add gives, with no question when you switch to Browsey; the list's Use This One Instead is there to change it.
- A folder and an item inside it: the item comes off, as on Browsey's own Copy.
- The source app isn't named ("from Finder"): the system doesn't say which app copied.

**After a relaunch** Browsey's own list is empty, but the system's clipboard may still hold files Browsey copied before quitting.
They are taken in as files from another app: as copies, never as a cut, so a cut from yesterday never becomes a move today.
The button then shows what ⌘V pastes, as always.

**With files on the system's clipboard, ⇧⌘V says "Use ⌘V to paste copied files"** where today it refuses them as files from another app.

## The button says when a list can be put back

The toast that offers Put Back is gone in a few seconds, and is easily missed; the list's footer offers it after that, but only to someone who opens the list.
Now that a copy in Finder can replace a list gathered in Browsey, the button itself says so (the owner, 2026-12-08).
This holds whatever replaced the list: a ⌘C or ⌘X in Browsey as well as a copy in another app.

- **The system's badge, its dot, sits on the clipboard button while Put Back is there** (`NSToolbarItem.badge`, `.indicator`).
  macOS draws it outside the toolbar's glass, in its own red, and places it right beside other buttons in one glass group and in any order of the toolbar.
  It goes at Put Back (the owner, 2026-12-08: the batch came back, though the list it replaced can be put back in turn from the list's footer, with no dot), and at the next Copy or Cut, a Clear, or a quit.
- **The button's tooltip names it**, under what the clipboard holds: "Put back the 7 items before from the list".
- **Nothing on the button moves.** The counts change as they always did.
- A click on the button opens the list, whose footer has Put Back, **with the same red dot at the end of its row** (the owner, 2026-12-08), so the dot on the button is found there; on the row's highlight a ring of the title's color keeps it apart from the accent.

Not chosen, each tried in the built app:

- **A mark of the app's own on the button's corner** (a circle with the return arrow): the toolbar's glass (`NSGlassEffectView`) clips everything inside the button to its shape, so a mark on the edge was cut off, and one moved inside the curve looked out of place; drawing it outside the glass would mean adding views to AppKit's own toolbar views. Its arrow was also Undo's icon, which can sit beside the button.
- **The counts swapping**, the old dropping away as the new drop in, and the mark popping in: slow and odd (the owner: no animation).
- **The system's badge holding text** ("↩", "↶"): the same red badge, and the arrow reads as Undo.
- **Another icon for the button**: the icon already says copy, cut or both side by side, and would need a version of each; it would be the toolbar's one icon not from the system's symbols; and a changed glyph at toolbar size is easily missed, which is what the badge is for.

## When other apps would paste something else

After you copy text or a picture anywhere (a link in Safari, a screenshot, Copy Path in Browsey), Browsey's list stays and ⌘V in Browsey still pastes it, by the third promise; Finder and other apps paste what you copied last.
That is how every Mac app behaves, but it leaves a list gathered from several folders with no way into Mail: it can't be selected again, and only an Add or a Put Back would write it out.
So the clipboard list says so, and offers to copy it again (the owner, 2026-12-07, from a mock).

- **Only in that state**: when what Browsey last wrote, or last took in from another app, is no longer on the clipboard, and something other than files took its place.
  Files copied in another app never bring it: they replace Browsey's list, and the two agree again.
  Never seen by someone who copies nothing else.
- **A note under the header: "Pastes in Browsey only"**, with the reason in its tooltip: "You copied something after these."
  It says what is true of the items, not what happened; the header's "Paste with ⌘V" already says how.
- **A row above Clear Clipboard: "Copy Again for Other Apps"** (the owner's wording), an ordinary row of the list, reached with the arrows as the others are; Put Back the 7 Items Before sits below it when there is one.
  Its tooltip: "Finder and other apps will paste these items."
  It writes the list as a Copy does, in place of what was copied since; the note and the row then go, and nothing else is said.
- **Only in the clipboard list**, as Put Back is: not in the menus or the command palette, and no badge on the button, which keeps its badge for one meaning (Put Back).

Its words are short, as a row's are, and name what someone sees, not how it works.
Not chosen: "Copy to System Pasteboard" (the developer's name, never shown in macOS, and it tells people there are two clipboards, which the design hides); "Copy the 7 Items Again" with "Other apps will paste the text you copied after these" (too long for a row and a note); "Copy Again" alone (it doesn't say what for); "Only in Browsey: you copied something else since" (unclear).

## When Browsey looks at the system's clipboard

Browsey looks when it becomes the active app (launch included), when the menu bar or a right-click menu opens, before the clipboard button opens its list, when you paste, Add or Clear (Clear quietly, and not over a Copy made while it looked), and once its own writes are done while it is the active app; a command waits for a look under way, and the menus offer Paste for files a look would take in, from the clipboard's kinds, before it ends.
It never watches the clipboard in the background ("nothing keeps running in the background with no window showing it" in [decisions.md](../decisions.md)).
Looking first costs one number, the change count; only when it has changed does Browsey look further.

### macOS may ask before Browsey reads

Apple announced in 2025 that macOS would ask before an app reads the clipboard without the user pasting ("Allow Browsey to paste from …?"), and offered a preview of it behind a developer switch.
**On macOS 27.2.1 it doesn't ask** (measured 2026-12-07 with a small app made for the test, never run before on that Mac): the system says the app is always allowed (`accessBehavior` is `.alwaysAllow`), and reading the files' kinds, the items and the text itself on launch, with no paste, showed no question.
The developer switch (`EnablePasteboardPrivacyDeveloperPreview`) no longer changes that.
Apple may still turn it on in a later macOS, or give people a setting for it, so the design keeps to this: Browsey never causes the question unless you did something that reads the clipboard.
One read doesn't keep to it yet: Paste as File's menus reading the text beside a picture (below, under "What is built").
The system tells Browsey which case it is in (`accessBehavior`), so the same code is right in both.

What Apple says brings the question, if it is on: reading the clipboard's contents in code.
What doesn't: a read that comes from your input on something the system takes for a paste (Paste in the Edit menu, ⌘V), and the "detect" calls, which say what kinds of things are there without reading them.
Whether reading the kinds (`types`) or the change count ever asks, Apple doesn't say; the detect calls are the ones it promises never ask.
The question reportedly offers only Allow (this once) and Don't Allow; always allowing is in System Settings.
So each read outside a paste could ask again, every time, and the design keeps those reads to what you deliberately do.

**What is built** (the owner, 2026-12-08: the safe fallback now, the rest once such a macOS can be tried):

- **Looking never asks.**
  The change count and the kinds of things on the clipboard (files, text, a picture) are read without the system asking.
  Paste as File's menus work this way for files, text alone and a picture alone, but not yet for **a picture with text beside it** (a browser's Copy Image, which puts the picture's address beside it, or a copy from a document, which carries a picture of it): the text itself is read (`SystemClipboard.choice`), as it decides which of the two ⇧⌘V would write (an address alone or blank space leaves it the picture's; other text wins), and so whether the menus say "Paste Image as File" or "Paste Text as File".
  It is read once for each copy in each tab, the first time after the copy that the tab works out which commands can run, which its toolbar, its menu bar and its keys do whenever its window changes (a selection, a folder opened, a tab coming to the front), not only when a menu opens (while a text field has the keyboard they leave it unread; a right-click menu reads it as it opens).
  Where macOS would ask, it reads all the same, so the question could come before anything was done in Browsey that reads the clipboard: [known-issues.md](../state/known-issues.md).
- **Files another app copied are read only where the system lets Browsey read without asking** (`accessBehavior` is `.alwaysAllow`, as on macOS 27.2.1).
  Where it would ask, or refuses, they are left as copied text is: Browsey's list stays, so the button still shows what ⌘V pastes, and the list says it pastes in Browsey only.
  Going out works either way: writing to the clipboard needs no permission.
- Only the files' addresses are read; files another app only promises (Photos, Mail) are not asked for.
  Their pictures still go through Paste as File.
  They are read off the main thread with each path respelled as its disk has it and each item looked at, as drops do: reading 150,000 took more than 2 s.

**Left for a macOS that asks**, to be built and tried on it, with Gemini's points that apply:

- Files copied elsewhere shown on the button before their names are read (the button with no count, Paste titled "Paste Items" with "Copied in another app" under it), and read when you paste, open the list or Add to them, so a question from macOS comes only after something you did.
- ⌘C and ⌘X never reading them, as they replace them; the Adds reading them first; a gathered list kept for Put Back as soon as they are seen.
- "Don't Allow" said in a toast, the button then following what macOS will do next: the files staying while it would ask again, and files from other apps no longer replacing the list once it never will.
- Edit ▸ Paste and Move Items Here sent through the standard paste action (`paste:`), which they aren't while a Browsey window has the keyboard (`MenuCommandRouter`), and the addresses read inside that action rather than in a task after it, in case the system recognizes a paste only so.

## What stays the same

- Cut, the Adds, mixed copy and move, Move Items Here, following renames, the list and its marks, Put Back, the paste review and Undo.
- Paste as File and Copy Contents, and their keys.
- Drags, in and out.
- The setting that marks clipboard items on their rows.

## No new setting

A setting would be justified only if leaving it out caused inconsistencies or trouble.
It doesn't: every case above follows the same three promises, a tidy-up never writes over another app's copy, and only files ever replace files.
A switch to keep the clipboards apart would bring back the friction this removes, and double what Help, the guide and the tests must cover.

A setting on by default, to turn off if a later macOS asks before every read, was weighed and turned down (the owner, 2026-12-07).
Any question from macOS comes only after something deliberately done, and macOS's own Allow in System Settings ends it for good, where turning the switch off would take the whole feature away.
Its cost would be both ways kept working for good, for a macOS that can't be tried yet.
It is asked about again only if a macOS that asks shows a question in a common action that can't be avoided.

## Left out on purpose

- **A cut that Finder understands**: Finder has no cut for files, so there is nothing to tell it.
- **Naming the app the files came from**: the system doesn't say reliably.
- **Putting Browsey's files back on the system's clipboard after you copied text**: that would throw away what you just copied.
- **A private marker type on what Browsey writes**: both first drafts had one, to tell Browsey's own writes apart. Nothing in the final rules needs it: the change count says whether the clipboard still holds Browsey's list, and after a relaunch Browsey's earlier write is taken in as any other app's would be.
- **Accepted cost**: clipboard history apps (Raycast, Maccy) record each write, so an Add or a followed rename makes a new entry there. That is what any app writing to the clipboard looks like.

## How this was reached

Two designs were drafted on 2026-12-07, one by Claude and one by Gemini, compared, and merged.

**They agreed from the start on** one file clipboard kept in step with the system's; text and pictures never replacing files; cut items written out so Finder copies them and moves them with ⌥⌘V; the change count to tell whether Browsey's write is still there; files from other apps coming in as copies; Put Back to protect a gathered list; no new setting.

**Where they differed, and what was chosen:**

| Question | Chosen | Why |
|---|---|---|
| When to read the files' names | Only when the system allows it without asking, or when you act (Claude's) | Reading on every switch to Browsey, as Gemini's draft did, would show macOS's paste question for doing nothing but switching apps, on a macOS that asks (27.2.1 doesn't). Gemini's extra moments to look (before menus and the button) were kept, for the change count and the kinds only. |
| Browsey's own files after a relaunch | Taken in as copies (Claude's) | Gemini's draft ignored files carrying Browsey's marker, so after a relaunch the button showed nothing while Finder could still paste them. |
| Which replaced lists Put Back keeps | Only lists built with Add, from any app (Claude's) | Gemini's draft kept a plain Cut too, but only when the new copy came from another app. One rule whatever the source; a plain Cut loses nothing. |
| When list changes are written out | Merged | Gemini's draft wrote on Remove even after another app had copied, which would wipe that copy; Claude's draft rewrote on a switch between copy and cut, where the files don't change. Gemini was right that Put Back always writes. |
| What goes on the clipboard | Addresses and names as text, as Finder writes (Claude's) | Pasting into a text field gives the names, as after a copy in Finder. |
| Quiet taking in, ⇧⌘V's message | Gemini's | Keep Both and the folder rule applied without a question, no flash, and ⇧⌘V pointing to ⌘V. |
| Files another app only promises | Not asked for; addresses read at once inside the paste, the rest off the main thread (merged) | Gemini's first draft said reading each item's address avoids waiting on a promise; both ways of reading can wait. Its later note that a paste may count only while it runs moved the reading of the addresses into the paste: they are small and written at once, so the main thread barely waits. |
| The unread files, "Don't Allow", the Adds | Gemini's, from its second answer, for a macOS that asks | The Adds read first, Copy and Cut don't; Put Back is kept when the files are first seen; a refusal is said in a toast. Left until such a macOS can be tried (the owner, 2026-12-08). |

**What was still open after Gemini's second answer, and how it is settled here:**

- Gemini had a refused read end with a toast.
  Here the button then follows what macOS will do next: the files stay while macOS would ask again, and files from other apps stop replacing Browsey's list if it never will.
  Otherwise the button would show files ⌘V can never paste, against the second promise.
- Both drafts had a private marker type; it is left out, as nothing in the final rules reads it.

## To check while building

- If a macOS that asks comes out: whether counting the clipboard's file items (`pasteboardItems` and their types, with no data read) asks, and whether Move Items Here (⌥⌘V) and Paste run from the command palette count as a paste for the system or ask. On macOS 27.2.1 nothing asks, so this can't be tried there.
- For a macOS that asks: where System Settings lets someone allow Browsey to paste, for the "Don't Allow" toast.
- How long writing a very large list takes: measured 2026-12-08 on a clipboard of its own, an item per file, written on the main thread: 2 ms for 10 files, 54 ms for 1,000, 318 ms for 10,000, 4.5 s for 150,000; reading 150,000 back took 2.4 s.
  So writes run off the main thread, one after another on a queue of their own, the clipboard opened by its name there as Paste as File reads it, and so does reading another app's files: the main thread only works out what to write: 0.6 ms for 10,000 files, under 10 ms for 150,000, in a debug build.
  Addresses handed out only when asked (an item's data from a provider) took 51 ms for 10,000 and 1 s for 150,000 on the main thread, would each be asked for when another app pastes and again at quit, and would be lost if Browsey crashed: not taken.
  While a write waits its turn, the clipboard counts as holding the list (⌘V after ⌘C doesn't wait for it), and a write another app's copy came ahead of leaves that copy as it is, as what was copied last.
- Reading reuses what drops already do (`DragPasteboard.read` and `draggedIn`): Finder's `file:///.file/id=` addresses, a link taken as the link, and each path respelled as its disk has it ("Byte-exact path comparison" in [decisions/must-stay.md](../decisions/must-stay.md)).
- Tests use a clipboard of their own (`SystemClipboard.pasteboard`) and never this Mac's.
- In the built app, by a scratch `--automation` scenario: copy and cut in Browsey and paste in Finder; copy in Finder and paste and Add in Browsey; gather, copy in Finder, Put Back, with the button's badge; copy text between, and Copy Again for Other Apps from the list.

## What changes in the docs when it is built

- [decisions.md](../decisions.md): the standing decision on the app's own clipboard, replaced, saying what it replaced and why.
- [decisions/file-operations.md](../decisions/file-operations.md): a section for the system's clipboard; Paste as File's "files copied in another app are refused" and "It is the only command that reads the system's clipboard".
- [state/known-issues.md](../state/known-issues.md): "Copy, Cut and Paste of files stay inside Browsey" taken away.
- Help's Copying and moving topic, [features.md](../features.md), the guide's page for it, and the README where it says what differs from Finder.
