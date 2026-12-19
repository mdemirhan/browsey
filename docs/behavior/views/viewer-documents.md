# The viewer's documents: text, PDFs, Office files, movies and previews

How the viewer shows and edits text, and shows PDFs, Office and iWork documents, movies and sounds, and the Preview of Markdown, HTML, SVG, CSV and JSON.
The viewer as a view, its bar and its keys are in [viewer.md](viewer.md); pictures are in [viewer-pictures.md](viewer-pictures.md).

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../../decisions.md).

## Text

### The source's selection and the caret's line

The source's selection is the theme's color, not the accent.
In Edit, the caret's line is marked: shaded in the theme's color of the current line, from where the text starts (not the margin before it) to the right edge, and its number drawn in the theme's text color, lighter than the other numbers in a dark theme and darker in a light one.
A selection within one line marks its line;
one over several lines marks none.
Read marks no line.

### A text's encoding is told from its bytes

A byte-order mark names it;
without one, UTF-8;
a file UTF-8 can't read anywhere, with no zero byte, is Windows Latin 1, written back so on Save.
The whole file is looked at, so a file with a byte UTF-8 can't read far into it opens as text, to read and edit, not in Quick Look.

### Typing in Edit keeps the line's indent and carries a list on

There is no setting, as editors that do this rarely have one.
Return keeps the indent before the caret;
on a line of only its indent it leaves that line empty, as Xcode and VS Code do, rather than with spaces at its end.

**Each language says how it is edited, apart from how it is colored**: as prose, as code or keeping only the indent, its colors choosing only where it says nothing, so a `.log`, colored as code, carries lists on as a `.txt` does.

- Prose: Plain Text, Log, Markdown, reStructuredText, AsciiDoc, Org and Typst.
- Code: the programming languages, CSS, YAML and TOML.
- Only the indent: CSV, an ignore list (`.gitignore` and the like, whose `{` opens nothing), HTML, XML, INI and the other settings files, and diffs.

In prose it carries a list on: `-`, `*`, `+`, `•`, `1.` and `1)` counting up (`01.` going on as `02.`), AsciiDoc's `**` and `.`, and a task's `[x]` going on as `[ ]`.
In Markdown, Plain Text and Log a `>` quote goes on too, and a list inside it.
Return on an item with nothing in it ends the list, the marker taken away, or takes a nested item a level out;
on an empty quote it takes a level of the quote away.
A `-`, `*` or a number with no space after it, a Markdown rule (`* * *`), an Org heading (a `*` at the line's start) and anything in a fenced code block or a comment are text.
A CSV keeps only the indent, though it is shown without colors as Plain Text is: a row may start with `-` or `1.`, and its tab parts fields, so Tab always types one.

In code, Return after `{`, `[` or `(`, or `:` in Python and YAML, ending the line before the caret (a comment after it passed over) goes a level deeper.
Between a bracket and its closer it puts the closer on a line of its own at the opener's indent.
A closing bracket typed with only the indent before it on its line goes back to the indent of the line above where that line opened the block, else a level less than that line's, never further right than it was;
so a closer typed after Backspace has taken the indent back already stays where it is.
A bracket in a string or a comment opens nothing, by the coloring's own lexing;
nor does one ending a line too long to color (a minified file's), which isn't lexed.

Tab with a selection over more than one line, or on a list item not in a quote, indents those lines a level, and Shift-Tab takes the selected lines, or the caret's, a level out, each one step of Undo;
lines selected with nothing in them are left as they are.
Otherwise Tab types the file's indent: spaces to the next stop in a file indented with spaces, a tab elsewhere.
Backspace in an indent of spaces takes back to the stop before;
with the caret right after a list's marker it takes the marker away, the item's text kept, and right after a quote's `>` that `>`.
A level is the file's own indent as the status bar names it, else two spaces in YAML, four in Python, a tab elsewhere.
⌥Return and ⌥Tab type a plain line break and tab.

### Highlighting is the app's own lexer

It colors a line at a time, with a state carried between lines;
no dependency.
**A line longer than 20,000 UTF-16 units (its line break, a CR of CRLF included, not counted) is shown without colors**, the state going through it as it came in, as VS Code does past 20,000 characters, as no line written by hand is that long ([behavior-measurements.md](../../records/behavior-measurements.md) has what it cost).
A character outside the Basic Multilingual Plane (most emoji) is two units, so a line of 10,001 such characters is past it.
Typing in such a line costs the coloring next to nothing.
The editing rules don't lex it either, for the block an opener at its end would start: Return in it keeps its indent and never goes deeper, and a closing bracket typed on the line after it stays where it is typed;
a list in it goes on as in any line.

### Code inside other text is colored as its own language

A `<script>` is colored as JavaScript and a `<style>` as CSS, or as their `lang` or `type` names (`lang="ts"`, `type="application/ld+json"`), in HTML, Vue and Svelte;
a Markdown fence, a reST code block, an AsciiDoc `[source,…]` block, an Org `#+BEGIN_SRC` block and a Typst raw block as the language they name.
Only one level: code inside that code is its text.
A script ends at its first `</script`, in a string or not, as in a browser.

### A file's language is found by its whole name, its extension, then its `#!` line

A name with no extension goes by its `#!` line first, so a script called `build` stays a script while a `BUILD` file is Bazel's.
The `#!` line is read past `env`, its options and a runner to the program it runs (`env -S uv run --script` is Python).

## PDFs, Office documents and Quick Look's preview

### A PDF, a Word document, a presentation or a spreadsheet takes the keyboard and the page keys

A PDF is drawn by the viewer with PDFKit, as Preview draws one, so it can zoom and step its pages;
one locked with a password stays Quick Look's, which asks for it.
Every other file whose content the viewer shows (a document, a font) is Quick Look's preview;
what isn't content has its card ("The card" in [viewer.md](viewer.md)).
As the file opens the keyboard goes into it, a PDF at once and Quick Look's preview once it has loaded, so the arrows and Space move it with no click;
only when the viewer had the keyboard, so a Viewer view following the other pane never takes it from that pane.
The app's page and half-page keys move it, ↑ and ↓ step a presentation's slides, ⌥→ and ⌥← move a page wider than the pane sideways, Tab goes on to the next pane and Esc goes back a level, all taken before the view with the keyboard sees them.

### The View menu's size commands zoom the file a pane shows

Make Bigger, Make Smaller and Default Size are Zoom In, Zoom Out and Actual Size, with ⌘+, ⌘- and ⌘0 (⌘= too, which the viewer takes before the view with the keyboard keeps it), and View ▸ Zoom to Fit (⌘9) fits it.
They are in the viewer's ⋯ menu too, with their keys.
A PDF opens at the pane's width, as Quick Look showed it;
the bottom bar gives its page, of how many, and its scale.
A Word document, a spreadsheet or a Pages document, Quick Look's web view, zooms from 50% to 500%: its page keeps its layout and grows, as wide as the pane allows and sideways past it, rather than being magnified inside the page's width Quick Look gave it, which would crop it.
A presentation's slides, drawn by Quick Look's own pages, don't zoom: the commands are dimmed.

### A PDF or a Word document opens as wide as the pane, and Zoom to Fit takes it back there

Zoom to Fit is the default, the same for both kinds.
It stays as wide as the pane as the pane is resized, until it is zoomed.
A PDF's pages fit the width that shows: beside scroll bars that always show (System Settings ▸ Appearance ▸ Show scroll bars), they fit beside the bar rather than under it, so nothing of them is covered, they don't move sideways, and ← and → still turn them; and they are fitted again when that setting changes while the PDF shows.
A PDF short enough to show whole, which needs no scroll bar, fits the whole width.
A PDF opens at the top of its first page, at whatever zoom it opens, not where PDFKit would keep it while it sets the scale, a sixth of a page down with the top cut off.
There is no setting for it;
Actual Size, chosen once, goes on to the next document as any zoom does.
A spreadsheet or a Pages document fills the pane already;
a picture opens shrunk to fit and never enlarged, as Preview opens one, and Zoom to Fit fits it whole.

### ↑ and ↓ glide a PDF, a picture and text in Read

They glide as a web page's arrows do, rather than a line for each key repeat, jumping a few times a second.
In Edit they move the caret.
The speeds are about two thirds of a web view's: a press moves about 30 points, a key held reaches about 665 points a second within a sixth of a second, and letting go stops it within about 25 points;
⌥→ and ⌥← too where the page or picture is wider than the pane.
Quick Look's web view does this itself.

### In text the size commands are Bigger Text, Smaller Text and Default Text Size

They set the text's size in the pane, which the ⋯ menu's Bigger Text and Smaller Text set too, each pane's own ("The text's size, Wrap Lines and Line Numbers are each pane's", below);
Zoom to Fit is dimmed.

### The text's size, Wrap Lines and Line Numbers are each pane's

They are each pane's as the Viewer's picture tools are ("The tools are each pane's, as Read or Edit is" in [viewer.md](viewer.md)): at first 13 pt, lines wrapped and numbered.
Bigger Text, Smaller Text and Default Text Size (in the View menu, ⋯, the bar's Smaller and Bigger Text and the command palette), Wrap Lines and Line Numbers change the active pane's text, the other pane's staying as it was;
a pane that never chose starts with the last choice made in any pane, which is the app's, kept with the preferences, each part on its own (a size chosen in one pane and Wrap Lines turned in the other both become the app's).
They are kept with the pane in a saved tab and at quit, a pane opened from it takes them, and a tab or a workspace saved before panes had their own gives its panes the app's.
A tab view keeps them on a Text line of its own under the Viewer's, the size and both switches together, as the pane's and the app's from then on, a viewer open in the pane showing them at once ("Tab views" in [windows-and-panes.md](../windows-and-panes.md));
a folder's view doesn't keep them.

### ⌘F finds in what the viewer shows, in its own bar

It finds in a PDF, Markdown's Preview (where the system's find bar would leave for the source), and a document Quick Look shows: a Word document, a spreadsheet, a web archive, OpenDocument text, RTF and RTFD.
Every match is marked, without regard to case or accents, Return and Shift-Return go to the next and the one before, and Done or Esc closes it;
it stays open, and looks again, from one file to the next.
The source has the system's find bar, with Replace while editing.
A document Quick Look shows in a web view is found in by the app's own script, in its page and in the frames in it, a spreadsheet's sheet coming in a frame of its own;
it marks the matches with the page's highlights and leaves the text as it is.
A match doesn't run from one paragraph to the next, and a spreadsheet is found in on the sheet shown.
Quick Look shows Keynote, Pages and Numbers documents as pictures, and draws a PowerPoint presentation's slides itself, so these have no find.

### ⌘C copies what is selected in the file shown, and the file where nothing is

It copies as it copies a picture's area: text in the source, Markdown's Preview, an HTML page, a PDF, a Quick Look document or Live Text, and a table's or a tree's rows.
Select All selects inside the file shown ("⌘A selects what is in front" in [viewer.md](viewer.md)).

### The text of a Word document or HTML can be selected, as a PDF's can

Quick Look shows them in a web view it gives a style sheet of its own, which turns selecting off and keeps the arrow pointer;
the viewer takes that style sheet out as each loads, so the pointer is the I-beam over text.
Finder's Quick Look keeps it off.
A presentation's slides are pictures Quick Look draws, with no text to select.

### A spreadsheet is shown to look at, its text not selectable

As a Keynote document's slides are: Quick Look's style sheet stays, ⌘C copies the file, Select All beeps, and the right-click is the file's menu;
find still marks its matches.
Its sheet comes in a frame loaded before the app's script can be put in it ([behavior-not-built.md](../../records/behavior-not-built.md) says why that rules out selecting).

### Go ▸ Go to Page… (⌥⌘G)

It asks for a page of a PDF, or a slide of a presentation, by its number;
one the file doesn't have is refused under the field.
The bottom bar says "Page 3 of 12", or "Slide 3 of 40", as the page changes.

### Keynote's slides and Pages' pages step as a presentation's do

Quick Look shows them as pictures one below another in a web view;
the viewer reads them as pages, so ↑ and ↓ step a slide or a page, Go to Page goes to one, and the bottom bar says "Slide 2 of 3" or "Page 2 of 3" as the page scrolls.

### RTF is shown as the document it is, by Quick Look

Not as its markup: the system calls it text, but its text is RTF's codes.
Edit in Text Editor opens it in the app that edits it.
RTF, RTFD and OpenDocument text stay Quick Look's, their text not selectable.

### What Quick Look's preview answers to beyond its headers is used, asked first

These are the part of the preview it gives the keyboard to, its pages and the moment it has loaded, the calls Finder's own Quick Look uses.
Each is asked whether it is there before it is called, so a macOS without one shows the preview without what it gave.
Not built: Quick Look's own setting to give the keyboard on as it loads, as it takes the keyboard from the other pane, whose selection a Viewer view following it shows.

## Movies and sounds

### A movie or a sound plays in the pane, with AVKit's player

It is paused as it opens: Space plays and pauses, and ⌥→ and ⌥← go five seconds forward and back.
It stops when the viewer shows another file or leaves the window, so nothing plays out of sight.
Muted with its controls, the next movie or sound opens muted too, past pictures between them, and sound turned back on carries the same way, so a camera's clips aren't unmuted one after another.
Leaving the Viewer forgets it (the pane keeps its viewer for its next Viewer view, so putting it away unmutes it), so it is no setting.
A kind the system can't play (an AVI, an MKV) is Quick Look's.

## Markdown, HTML, SVG, CSV and JSON previews

### Markdown's Preview shows the pictures on the disk, never one on the web

A relative path is read from the file's folder;
the picture is drawn at its pixels as points, as a browser shows it, shrunk to fit the pane and never enlarged.
An HTML `<img>` is drawn the same way at its `width` and `height`, centered by `align="center"` or `<center>`, with the tags around it left out;
a `width` or `height` past any screen (`1e308`, `infinity`) is taken as no larger than a picture is read.
A picture that starts a list item, an HTML `<img>` and one after a task's box too, has the bullet at its top.
The same picture twice in a row is shown twice when anything comes between them, a `<br>` too.
One on the web shows as its description: fetching it tells whoever serves it that the file was read (a tracking pixel), and the viewer reads nothing from the network.
The text shows first and the pictures once they are read, the Preview keeping its place, so a file of a hundred photos never shows nothing for seconds;
they are read again when the file changes on disk, those shown staying until then.
The pictures of one file are drawn at a limited size and a limited total, so a file of many photos can't take gigabytes;
one past that is told by its size in pixels and not drawn ([the previews' pipeline](../../records/previews-pipeline.md) has the limits).
A picture that is a symbolic link is read as its original.

### HTML in Markdown shows as a browser shows it, for what a README writes

The tags of HTML's elements are left out.
`<b>` and `<strong>`, `<i>` and `<em>`, `<code>` and `<kbd>`, `<sup>`, `<sub>`, `<s>` and `<del>`, `<u>` and `<ins>`, and `<mark>` style the text they hold;
`<h1>` to `<h6>` make it a heading, `<summary>` makes it bold, and `<a href>` makes it a link, followed as a Markdown link is.
`<br>` breaks the line, in a table's cell too, and a space after it doesn't start the next line;
a Markdown line break (two spaces or `\` at a line's end) breaks the line in the same way, in the same paragraph.
A block element (`<p>`, `<div>`, `<details>`, a table's row) starts a paragraph.
`<code>` in `<b>` or `<i>` is bold or italic too.
`<pre>` keeps its spaces and its lines, in the code's font, but for the blank line before its end (`</code>` on a line of its own too).
A block element's `align="center"` (`<p>`, `<div>`, `<h1>`…) and `<center>` center a block of HTML; a cell's (`<th align="center">`), or one in a comment, centers nothing more.
Comments, and `<script>` and `<style>` with what they hold, show nothing, and take no place, nor do tags written in their code style anything.
Entities show as their characters: by number (`&#8212;`, `&#x2014;`), and by the names READMEs write (`&mdash;`, `&copy;`, `&rarr;`…); one not known shows as written.
A tag of no HTML element, as `Vec<String>` written outside code, shows as written: it is more likely text than a tag, and in a `<pre>` with its spaces and lines.
A tag left open styles the rest of its paragraph and no further.
`<details>` shows open.

### A task in a Markdown list shows its box

`- [ ]` and `- [x]` show ☐ and ☑ in the bullet's place, and after the number in a numbered list, as GitHub shows them.
Only `[ ]` or `[x]` in plain text right at the start of the item is a task: `- **[x] done**`, and one in a quote or a heading in the item, are text.
The box is ticked in the source, not in the Preview, which is for reading.

### A Markdown list's bullet is the item's

A bullet, a number and a task's box are never styled as the item's first word (a link, code, bold).
A list in a quote is inside the quote's indent, and an item's next paragraph, or its code, lines up with its text.

### Markdown's source and Preview keep the place between them

Going from the source to the Preview (Source or Preview, or Edit to Read), the line at the top of the source is at the top of the Preview, and the other way;
a line inside a block the Preview draws as one (a block of HTML, a table's row, a code block) is the block's start.
Switched back with nothing scrolled or changed since, each is where it was.

### Markdown's Preview is made off the main thread

The window never waits on a long file's parse when a file is shown, a picture lands or the theme or size changes ([the previews' pipeline](../../records/previews-pipeline.md) has the timings).
Made again from the same file (its pictures read, its theme or size changed, edits let go or read back), the Preview it showed stays until the new one replaces it, never empty.
The Viewer view coming up on a Markdown file shown as its Preview waits for the Preview as it waits for a picture ("It comes up in one go" in [viewer.md](viewer.md)): it is made while the view before stays, and comes up drawn, the viewer showing that one rather than making it again;
past the wait it comes up, and the Preview shows once made.
Stepped to from another file's Preview, that one shows while the next is made, for as long as that wait at most, then nothing, so another file's Preview never stays over it.
A Preview made for text asked for before another is let go;
the find bar finds in the one made.

### A link in Markdown's Preview opens what it names, in the app where it can

A relative path is read from the file's folder, as a picture's is.
`#name` goes to that heading of the file, by the name GitHub gives it (its text in lowercase, spaces as hyphens, punctuation left out; of its HTML only the text it shows, so `## <img src="icon.png"> Setup` is `-setup`; a second heading of the same text `-1`), or else to an HTML tag with that `name` or `id`, the value whole (`<a name="setup"></a>`, in the file's HTML, not in its code), with no step of Back;
one the file doesn't have beeps.
**A file in the same folder is selected**, and shown at the heading the link names, if any;
Back stays a folder step, and the selection is how to go back.
A file in another folder opens its folder first, a step of Back, the pane staying in the Viewer view there, and is selected.
A Viewer view following the other pane stops following it.
A folder opens in the pane as a step of Back, and a package (an app, a bundle) is selected in its folder, never opened or launched.
One that isn't there says so in an alert, and so does one the folder doesn't show, hidden or a sidecar folded into its picture.
A web page or an email address opens in the app the system has for it, which is a click's choice, not the viewer reading the network.
**A link of any other kind is asked about first** ("Open This Link in “System Settings”?", the link under it, Cancel the default), as it has another app do something (`x-apple-systempreferences:`, `ssh://`, an app's own), which a file from anywhere could otherwise have it do with a click;
one no app opens beeps.
A file with edits not saved is asked about first.

### HTML, SVG, CSV and JSON have a Preview, as Markdown does

Which files have one is the text's language and its name: HTML named `.html`, `.htm`, `.xhtml` or `.shtml`, not a template (Vue, Svelte, Handlebars, Jinja), which is no page a browser shows;
XML named `.svg`;
CSV, TSV and the other separated values;
JSON in every name the JSON language has, JSON Lines (`.jsonl`, `.ndjson`) as a list of its lines.
A language chosen by hand goes by the same rule.
Each is made from the text as typed, so Esc from Edit shows the edits before they are saved, as Markdown's does.

### An HTML page reads nothing from the network and runs none of its scripts

A picture or a style sheet on the web would tell whoever serves it that the file was read.
The page is shown by a web view, the system's WebKit, given the page by the app: the text from the viewer, and what it names beside it (style sheets, pictures, fonts, frames) from the disk, at most 64 MB each.
A rule list blocks every other load, and each page says so again in its content security policy with DNS prefetching off ([behavior-measurements.md](../../records/behavior-measurements.md) has how it was checked).
The page's scripts are off (WebKit's own switch), which the app's find still runs beside.
Nothing is kept between pages: no cookies, storage or cache.
A link clicked is followed as in Markdown's Preview (a file in the app, a web page in its browser, a place in the page in the page);
nothing else leaves the page: a form, a page sending itself elsewhere, a force click's preview.
What a page names is read from anywhere on the disk, as a browser reads a page opened from the disk: nothing read leaves the page.
The text's size zooms the page, as it sizes Markdown's.

### An SVG drawing is shown as a picture

It is shown in the app's page around it, as a browser shows one in a page: fitted to the room, enlarged too, as a drawing loses nothing by it, on the background behind pictures;
zoomed by the zoom commands as a picture is, from a tenth of its fitted size, to its own size (its `width` and `height`, or its `viewBox`), and back to fit;
the middle of the room stays where it was.
As a picture it loads nothing beside it.
No find: its text is a picture's.

### A CSV or TSV file is a table

Its first row is the columns' titles, as GitHub shows one;
each row has its number in a column of its own, in the color of line numbers, and a column whose values are mostly numbers is aligned right.
The separator is the name's (a tab for `.tsv`), else the one a file's first lines hold most of among a comma, a tab, a semicolon (a spreadsheet's CSV where the comma is the decimal mark) and a bar.
A field's line breaks show as spaces.
Copy copies the rows selected as tab-separated text.
The columns' titles are drawn on the theme's background over the table, not as the system's see-through header, which shows the rows through it;
the JSON tree's the same.
The first row is always the titles, the rest data in the file's order;
⌥→ and ⌥← scroll the table a column sideways.
A table of hundreds of columns scrolls as smoothly as a narrow one.
Not built, to keep the table simple: telling whether the first row is titles, sorting by a column, Edit opening the source at a row.

### JSON is a tree in the file's order

The app's own reader keeps an object's names in the order written, as the system's doesn't, and reads what JSONC and JSON5 add (comments, a comma after the last item, single quotes, names without quotes);
nested more than 256 deep is an error.
A file of up to a thousand values opens whole;
a larger one with its first level open.
⌥→ and ⌥← open and close the items selected, as ← and → are the viewer's next and previous file in Read;
⌘→ and ⌘← are Back and Forward.
Copy copies a value as JSON, a string as its text;
several rows as JSON with their names, a row within one also selected left out, as its JSON holds it, wrapped in the braces or the brackets of the object or the array they are all in so they read as JSON again, and from different ones one after another, a comma between them.
JSON that can't be read says the line and column where it goes wrong, in place of the tree.

### The previews take the keys of text in Read

Return is Edit in the source, Space a page, Esc and Tab the viewer's;
the app's page and half-page keys (⌃D, ⌃U, Page Up, Page Down) and Home and End move a row selected, alone, as in the file list, the rows moving as far where it lands out of view, so it keeps its place on screen;
with none selected they move the rows, as text being read, and Space and ⇧Space always do;
find finds in the page, the table's cells or the tree's names and values, off the main thread for a table or a tree.

### Each preview's view is made the first time a file needs it, and kept

The web view has a process of its own once made;
what a file showed is let go when another file is shown.
A table and a tree are read off the main thread, the source a click away meanwhile.

## Limits

What the text viewer doesn't do.
The size limits are also among the open issues in [state/known-issues.md](../../state/known-issues.md).

- **Over 50 MB a file isn't shown**, and over 10 MB its text has no colors.
  Reading a large file a page at a time is for later.
- **Line endings are made one kind on Save**: a file that mixes them is written with the kind most of its lines have.
- **Markdown, HTML, SVG, CSV and JSON show Source or Preview, not both side by side.**
- **An SVG drawing's Preview loads nothing beside it**: shown as a picture, as a browser shows one in a page, a drawing's own links to other pictures or style sheets are left out.
  An HTML page's pictures and style sheets beside it do load.
- **A CSV file's first row is always the columns' titles**, as GitHub shows one: a file without titles has its first row of data there. The table doesn't sort by a column.
- **A JSON file is read in full before its tree shows**: a 50 MB file takes a few seconds, off the main thread, with the source a click away meanwhile.
- **Markdown's Preview shows pictures on the Mac only**: one on the web shows as its description, by choice ("Markdown's Preview shows the pictures on the disk, never one on the web", above).
  An animation shows its first frame, and past 256 MB of pictures in one file the rest show as their descriptions.
- **No find in Keynote, Pages, Numbers or PowerPoint files**: Quick Look shows Keynote's slides, Pages' pages and Numbers' sheets as pictures, with no text in them, and draws a PowerPoint presentation's slides itself.
  Their text is reachable only through Quick Look's calls beyond its headers, deeper than the ones the viewer uses, and the first try at them stopped the app.
- **Markdown's HTML is what READMEs use**: a table written in HTML shows a paragraph a row, `<details>` is always open, and `<picture>` shows its `<img>` rather than the picture for the light or dark look.
  Markdown inside a block of HTML stays as written, as CommonMark reads it, and a tag doesn't reach the Markdown blocks it wraps (a `<div align="center">` around a heading).
  A link to an anchor below a block of HTML's first line (`<summary id="faq">` inside `<details>`) goes to what follows the block.
- **The colors come from the app's own lexer**, which knows keywords, strings, comments and numbers, not the grammar: a regular expression in JavaScript or a here-document in a shell script is colored as the code around it.
  It reads a line at a time, so a reST section's title isn't colored, only the line under it, and Typst's code in brackets over several lines is told only by the brackets, not by its statements.
