# Markdown core

The native renderer of Markdown Preview, written in
[Odin](https://odin-lang.org). It parses a Markdown document, lays it out,
and draws it on the GPU, without a web view. The app starts with
it; **Settings → Advanced → Use the classic renderer** goes back to the web
view.

The core is a static library with a C API. It knows nothing about the app:
a host gives it a surface to draw into, a style, and a document, and sends
it the scroll position and the pointer.

```
markdown-core/
  include/         the C API: mdcore.h, and a module map for Swift
  src/
    mdcore.odin    the C API's implementation: the state of one view
    extensions.odin  the extensions that are built in (the one file that names them)
    base/          types that all packages share: colors, quads, the style
    extension/     the contract between the core and its extensions
    document/      the parser and the document model
    text/          fonts, line breaking, glyph bitmaps, the glyph cache
    formula/       the layout of math formulas, from pkg/ratex
    layout/        places of blocks and lines, the display list, the selection
    source/        the Markdown source as lines of plain text, for the source view
    renderer/      draws the display list on the GPU
  extensions/      plug-ins that the core knows only through the contract:
    mermaid/       diagrams of `mermaid` code blocks, from pkg/diagram
  pkg/md4c/        the Markdown parser (C) with one change, built into the library
  pkg/diagram/     the diagram library (Odin): the text of a diagram in, SVG out
  pkg/ratex/       the layout of math formulas (Rust, built ahead), and its fonts
  build.sh         builds libmdcore.a
  test.sh          runs the unit tests
  bench/           the benchmark programs (the core alone, and the app) and their documents
  BENCHMARKS.md    the main numbers over time, and how to measure them
  AGENTS.md        state, decisions, and rules of all of the core; read it first
  guide/           decisions, rules, and open work, one file for each subject
  TIMELINE.md      the project log, by date
```

## How it works

| Step | Package | What it does |
| --- | --- | --- |
| Parse | `document` | md4c reads the source; the result is the blocks of the document with styled text, with no fonts, colors, or sizes. The blocks are in parts of about 60, each part one piece of memory. The document keeps the source, and each block knows its lines of it |
| Change | `document`, `layout` | a change of the source is a range of it and a text (a full new text is the case where the core finds the range). Only the blocks around the range are parsed, when that gives the document of the new source (only the edited rows of a table, with its header), and they are compared with the old ones block by block, from the two ends; the blocks at the start and at the end that are the same stay where they are, and the parts of what is between them are made and laid out again |
| Lay out again | `layout` | after a change that leaves the number of blocks (a key in a block), only the records of the changed blocks are made again; the other blocks of the part keep theirs and move by what the new text is higher. In a table, only the rows that changed are laid out again, when the widths of its columns stay the same |
| Lay out | `layout` | gives every block, line, and decoration a place on the page, for the part of the page that the view shows. What nobody looked at has a height that is estimated from its text, so the first frame, a new width, and a jump to the end cost the work of one view. A long code block is laid out down to the view, line by line, and a table of many rows row by row; the cells of such a table are measured with no shaping where that gives the width of the shaped text, and a cell of plain text is shaped when it shows. The records are kept for each part of the document by itself, and a height in them counts from the top of that part |
| Keep | `layout` | keeps the shaped text only for the lines near the view, and shapes a line again when the view comes to it, so the largest part of the memory does not grow with the document (the document model and the records of the blocks still do) |
| Show | `layout` | makes the quads (the display list) of the part of the page around the scroll position only |
| Draw | `renderer` | draws rectangles, then the selection, then one quad for each glyph |
| Type | `document`, `mdcore.odin` | the caret of an editor is an offset in the source. The core finds where a piece of the text of a block is in the source, and back, by a parse of the lines around that block when it is asked for (of the caret's row, with the header, in a table). A typed text goes into the source at the caret, as each other change does |
| Move | `document`, `layout`, `mdcore.odin` | a key moves the caret by a character or a word (in the text of the document), by a line or to an end of one (in the layout), or to an end of the document. The caret then goes to the first place from there that the source has room for. With the selection, the caret is the end of it that moves |
| Select | `document`, `layout` | a selection is two addresses in the document; Select All and the copied text read the document, with no layout. The layout finds the address at a point and makes the highlight on the lines that show |

A package uses only the packages before it in the folder list, and `base`
uses none. `mdcore.odin` uses all of them.

### Extensions

A library in `pkg/` knows nothing of Markdown. An extension in
`extensions/<name>/` joins a library to the core: it imports the
contract (`src/extension`), `base`, and its libraries, and no other
package of the core; the core knows it only through the contract.
`src/extensions.odin` lists the ones that are built in. A block extension
draws a fenced code block of its languages as a figure: it gets the
fonts, the size of the text, and the colors of the page (`Look`, with a
measurer of text widths in the fonts of the page), and gives the size of
the figure and its SVG, which the core draws, or why it failed: the core
then shows a message in the words that the host gives (`Messages`), or
the code block. A color extension (`Colors`, a list of its own) gives
the text of a code block of its languages as runs of color roles
(keyword, string, comment, ...): the layout asks for them one time for
a block, the owner of the document keeps them by the number of the
block (`layout/code_colors.odin`), and the display takes the color of
each role from the style (`mdcore_style.code`; alpha 0 is the color of
the text). One color extension is registered (`src/extensions.odin`):
the package `extensions/syntax`, with 38 languages.

### Platform code

Two packages have a part for each platform, in files with the platform in
the name. Everything else is the same on every platform.

| Package | Shared | Apple systems | Linux |
| --- | --- | --- | --- |
| `text` | `text.odin`, `atlas.odin`, `line.odin`, `widths.odin` (widths with no shaping), `spaces.odin`, `shape.odin` (the pixels of a shape from its outline, for formulas) | `coretext_darwin.odin` (CoreText) | `fonts_linux.odin`, `paragraph_linux.odin`, `line_linux.odin`, `glyphs_linux.odin` (HarfBuzz, Fontconfig, Cairo) |
| `renderer` | `renderer.odin` (what a backend must have), `pictures.odin` (which pictures keep their pixels), `frame.odin` (what a frame draws), `paper.odin`, `paper_svg.odin` (print and export) | `metal_darwin.odin`, `shaders/quad.metal` (Metal), `paper_darwin.odin` | `gl_linux.odin`, `shaders/quad.vert`, `shaders/quad.frag` (OpenGL ES 3), `paper_linux.odin` |

`text/shape_darwin.odin`, `svg/draw_darwin.odin`, and `svg/draw_linux.odin`
are of the same kind: they draw the path of a shape, and an SVG.

A formula of math ("$…$", "$$…$$", a fenced block of the language
`math`) is one object of the text of its block, as an image is. Its
layout comes from a library in `pkg/ratex` (the layout of KaTeX in
Rust, built ahead and in the repository: `pkg/ratex/README.md`), which
only the package `formula` calls. The layout gives the formula the room
of its box in the line, and the display list gets its glyphs (the fonts
of KaTeX, which are bytes of the core), its lines, and its shapes in
the atlas of the glyphs. With the caret at a formula in Edit Mode it is
its source. A formula with an error shows as its source in red.

The pictures of images come from the host, which has the files and the
decoders of its platform: on Apple systems
`macos/md-preview/Features/NativeRenderer/NativeImageStore.swift` (ImageIO).

A port to another platform adds one file to each of the two. The text
backend works in UTF-8 byte offsets for the rest of the core, whatever its
own text system counts in.

The host of this app is
`macos/md-preview/Features/NativeRenderer/NativeRendererView.swift`. It owns the
view, its `CAMetalLayer`, the scroll position, and the input events. It
draws the frames on a queue of its own, so the main thread stays free for
events; `include/mdcore.h` says which calls can come from which thread.

## Build

The app target's **Build Markdown Core** phase runs `build.sh` before the
link, for the architectures of the build, and the app links the result. It
needs the Odin compiler and Xcode's C and Metal compilers:

```bash
brew install odin
```

On Linux `build.sh` builds the library for the machine that it runs on;
`guide/linux.md` has what it needs.

To build the library by hand:

```bash
ARCHS="arm64 x86_64" markdown-core/build.sh /tmp/mdcore   # → /tmp/mdcore/libmdcore.a
```

For iOS, `PLATFORM_NAME` (Xcode sets it) is `iphoneos` or
`iphonesimulator`, arm64 only:

```bash
PLATFORM_NAME=iphoneos ARCHS=arm64 markdown-core/build.sh /tmp/mdcore-ios
```

The library has no dependency on the app. The layout of formulas is
inside it (a library that is built ahead, `pkg/ratex`: the build needs
no Rust), and so is the parser, with
its public names changed, so a host that links another Markdown parser has
no symbol conflict.

## Test

```bash
markdown-core/test.sh
```

The tests are next to the code (`*_test.odin`) and need no window: the
parser's are plain data, and the layout's use the text backend. Add a test
with each change to the parser or the layout.

## What it does not do yet

A diagram of a type that the diagram library does not draw (a type
that it does not know shows the message of an error above its code;
one that it knows and has not ported, of which there is none now, shows
as its code),
syntax colors for a language that is not one of the 38 of
`extensions/syntax` and for a code block of more than 256 KB (such code
shows in one color), the
tags of raw HTML that are not in the list below, a new key of front
matter and a change to a value of it that has more than one line and is
no folded text (`>`) or to a sequence with a comment between its items,
and VoiceOver in Quick Look. In Edit
Mode VoiceOver reads the page as a text area of the Markdown source,
with the caret, the selection, and rotors for headings and tables. In
Read mode it reads the blocks of the page (headings, lists, quotes, alerts
that it can open and close, code, tables by cell with their header row,
pictures, formulas, and
diagrams, tasks that it can check) and the links, footnote numbers, and
pictures in a text, with rotors for headings, links, pictures, lists, and
tables; not yet front matter, or the controls that show when the pointer
is on a block. Print and Export as PDF
are native: the core lays out all of the document for paper, cuts it
into pages, and draws each page into a context of CoreGraphics
(`mdcore_paper_*` in `include/mdcore.h`); a saved PDF of all of the
pages or a range of them has links that open and an outline of the
headings (a selection of pages in the panel gets only the title and
authors).

Front matter shows as a panel of keys and values at the top of the page,
in a card in the font of code: the items of a sequence (`tags`) are
each on a token, and the arrow at the right of the first row closes the
panel to that row. The panel is not text of the editor, and a drag
selects whole rows of it, as the cells of a table, in the two modes:
from the row of the press to the row at the pointer, and below the
panel to the last row with the text from its start; a drag from the
text up into the panel selects the rows from the pointer down. A copy
has the lines of the rows before the text, and all of the front matter
for all of its rows; Select All selects the rows too. Not yet: a
selection of a part of a value in Read mode, and a key (Delete, a typed
character) that changes selected rows. In Edit
Mode a click on a value opens it in place, with the caret at the click:
Return and a click out of it keep
the new value, Escape drops it, Tab and the arrows up and down go to the
next value and the one before, and the arrow up in the first line of the
text goes into the last value. In a sequence a comma or Return makes
the text an item, Backspace selects the item before the caret and then
takes it out, and a double click makes an item text again. The value
keeps its form in the source: its quotes, a sequence in brackets or in
lines, a folded text in lines below its key.

The columns of a table have the widths of their widest cells. In a
table that is too wide for the text, the columns that are wider than 24
sizes of the text get narrower, only as much as the table needs to fit
and not below that width, and their cells wrap. A table that is still
too wide with those columns at that width scrolls
sideways, as a code block does, with the scroll bar of the system below
it: it starts where the text starts and shows over all of the width of
the view. A table in a quote, a list, or an alert, and one with a
picture, does not scroll: all of its columns get narrower by the same
part.
The reader gives a column another width with a drag of its right edge,
in each row of the table, in Read mode and in Edit Mode: each column
then keeps the width that it has, the one of the drag follows the
pointer, and a cell that is wider than its column wraps. A double click
on the edge gives the column the width of its name. The widths are of
the view, as on the web page: the file does not change, and they go
with another document. A table that the drag makes wider than the text
scrolls sideways. Not yet: widths that stay after an edit above the
table (they go when the table is laid out again after it), and a scroll
for a table in a quote, a list, or an alert (a column there stops
where the table is as wide as its room).

In Edit Mode the menu of the right button on a cell of a table has a
Row and a Column submenu, for the row and the column of that cell
(`mdcore_table_cell_at`, `mdcore_table_op`): a new row above or below,
a new column at the left or the right, a move by one place, and a
delete. Each is one step of Undo, and the caret goes to the new row or
column, to the one that moved, or to where the one that went was. A
row is a line of the source: an edit of rows changes only its lines. An
edit of columns writes each line of the table again, with one space at
each side of each cell and the line of the alignments in its short form
("---", ":---:", "---:"), so spaces that lined the pipes up in the
source go. The header stays the first row (no row goes above it or changes
places with it; a delete of it makes the next row the header), and a
table keeps one column. Not yet: these edits for more than one selected
row or column, a sort, and a change of the alignment of a column.

The same two menus open from two small controls of the host on the
edges of a table, in Edit Mode: one on the top edge over the column of
the pointer, one on the left edge beside its row. A control shows only
while the pointer is near its edge (8 points from the top, 10 from the
left) or on it. A press selects all of the cells of the column or the
row (`mdcore_table_select`: the selection of cells of the page, which
stays after the menu, for a copy or a delete) and opens the menu. While
a menu is open, the controls of the cell under the pointer show too: a
press on one closes the open menu and opens its own. The places come
from `mdcore_table_cell_near`, which does not wait for a frame and
finds the row only near the left edge of the table: the row of a table
of many rows is a walk of its rows, which is not for each move of the
pointer. Read mode has no edits of a table, by a decision: not the
controls, and not the Row and Column menus. Not yet: the control of a
row of a table whose left edge is scrolled out of the view.

Alerts and callouts are in ("> [!NOTE]", "> [!faq]- Title"), as the web
renderer reads them: GitHub's five kinds and the other kinds of Obsidian
with their other names (a type that is none of them looks like a note),
a title after the tag, and a fold mark. Without an authored title, the app
localizes built-in types and capitalizes the name of custom types.
An alert is a card, the one of code, around all of its blocks, with the
icon and the color of its kind before its title, light and dark. A
callout with a fold mark folds in Read mode: a chevron after its title,
closed first for "-" and open for "+", and a click on the title opens
or closes it, with its body sliding into view and out of it (at once
for a reader who asked for less motion). What a click did stays while
the document is open, and the file keeps its mark. A match of Find, a
heading of the outline, and a footnote in a closed callout open it. In
Edit Mode each callout shows open, and the tag shows at the caret.

Images are in, for the files of the folder of the document, for
addresses of the web (`http`, `https`), and for a picture that is in its
address (`data:`): a picture
stands in the line of its text (between words, in a row, or alone in a
paragraph), at its own size and not wider than the text, with the round
corners of the web page. The core reads no file: it asks the host for
the size of each picture and then for its pixels at the size that the
page shows, and frees the pixels of pictures far from the view
(`include/mdcore.h`, "Images"). The formats are the ones that the system
reads (PNG, JPEG, HEIC, WebP, TIFF, GIF), and SVG,
which is drawn at the size that the page shows. An animation (GIF, and
PNG and WebP with more than one picture) moves, at the speed and for as
many times as its file says, while it is in the view of a window that
shows; with the system's setting for less motion its first picture
stays. The host gives the core each next picture of it
(`mdcore_set_image_frame`); the core knows nothing of the animation. A picture of the web is
loaded with the system's cache for such loads and with no cookie, in
each document: also in one of a received share link, where the web
renderer loads none (a decision of the maintainer). The
pointer over a picture is the arrow. In Read mode a double click on a
picture of a file shows it in the preview panel of the system, larger,
with the button of that panel that opens the file in Preview. In Edit
Mode an image is one thing for the caret and stays a picture, also with
the caret at it: its Markdown never shows. A click on it there opens a
popover with its description (the alternative text), the name of its
file, and three buttons: Replace… (another file, which is copied to the
pictures folder beside the document, as a pasted picture is), Show in
Finder, and Remove. In the app, the native renderer reloads a local
picture and its size when the file changes. For a symbolic link the
app watches both the link and its target. A file missing on first load
has no watch. After a rename or deletion the app checks the original
path once after 200 ms to catch an atomic save. If the file is still
missing or no longer allowed, the watch ends. To leave room for file
reads across windows, the app limits the number of watches. Further
pictures still load without automatic refresh.
Removing the last reference to an image releases its watch and cached
picture. Closing the window stops all its image watches.

The limits: an image with no picture shows as a small box without its
alternative text. The preview panel and Show in Finder are for files
only. No key
opens the popover of a picture or the preview panel, only the mouse;
the popover does not change the title of an image or an address of the
web (a new file keeps the title, in double quotes), and Replace… is off
for an image that takes its address from a definition
(`![text][name]`); and a picture has no menu.

An SVG with an animation in it (a logo that an export tool wrote, which
moves in a browser) is drawn and played by the core itself
(`src/svg`): the system plays no animation of an SVG and draws the
masks of such a file wrong, and no library plays one. The core reads
the file, finds each value at a time (`animate`, `animateTransform`,
with key times and easing), and draws groups, paths, ellipses, circles,
rectangles, gradients, masks of cover, a clip path, and a drop shadow
with CoreGraphics; the frames go to the page as the frames of a GIF
do, 20 a second, with the same rules (in the view, in a window that
shows, not with the setting for less motion). This is a part of SVG:
a file with something else (text, styles, `use`, an arc in a path, a
mask of light) is drawn by the system, as before, with no animation.

Raw HTML is in, in its first form: what the top of a README has. A
block of HTML shows as paragraphs and headings (`<p>`, `<div>`,
`<h1>` to `<h6>`, `<center>`), in the place that `align` says (left,
center, right), also for the Markdown blocks in a `<div>` or a
`<center>` that goes on after an empty line. `<img>` is a picture as
an image of Markdown is, with the `width` and `height` of its tag (in
points, or the width as a part of the text: `50%`). In a `<picture>`,
a `<source>` for `prefers-color-scheme: dark` is the picture of a dark
page and the `<img>` the one of a light page, as GitHub shows a logo
with light letters (a source for a light page works the other way; a
source for another media query, also one with more conditions, is
none; so is a source with an empty line between it and its `<img>`).
`<a href>` is a
link, `<br>` is a line break, and an entity (`&nbsp;`) is its
character. The tags of a style give their text the style that the
marks of Markdown give: `<b>` and `<strong>` bold; `<i>`, `<em>`,
`<cite>`, `<var>`, and `<dfn>` italic; `<s>`, `<del>`, and `<strike>`
struck through; `<code>`, `<samp>`, and `<tt>` code. Other tags give
styles that only HTML has: `<u>` and `<ins>` a line under the text,
`<mark>` a color behind it, `<sub>` and `<sup>` small text below and
above the line, `<small>` smaller text, and `<kbd>` a key of a
keyboard (inline code with a heavier bottom edge). Such a tag with no
end tag styles the rest of its paragraph of Markdown, its cell, or its
block of HTML (where a browser opens it again in the next paragraph),
and no block after it. `samples/raw-html.md` has each of these tags.
These tags, `<img>`, `<a href>`, and `<br>` also work in the text
of a paragraph of Markdown. A comment does not show, and the text of `<script>`,
`<style>`, `<template>`, `<textarea>`, and `<title>` does not show, to
the end tag: also the Markdown blocks between the two tags. Such a tag
with no end tag hides only the block that it is in, not the rest of
the document.
A `<details>` is a part that folds, as a browser shows it: a chevron
before the text of its `<summary>` ("Details" with none), closed until
a click unless the tag has `open`, with the HTML and the Markdown
blocks after it to its end tag (or to the end of the quote, list, or
document that it is in). In Edit Mode each one is open. A
`<blockquote>` is a quote, with the bar and the room of a quote of
Markdown, to its end tag (or to the end of the container that it is
in). An `<hr>` alone on its line is a rule. A `<pre>` that starts its
line and whose end tag ends its line is a code block: its text as it
is, with the language of `lang` or of a `<code class="language-x">` in
it. Next to text on its line, each of these tags is a plain tag.
A `<table>` that starts its line, with its `</table>` at the end of a
line of the same block of HTML (no empty line in it), is a table: a
row for each `<tr>`, a cell for each `<td>` or `<th>`, and the first
row the header, as in a table of Markdown (also with no `<th>`). A cell
has the text, styles, links, pictures, and `<br>` of its tags, and a
`<p>` or a `<div>` in it starts a line; `align` on a cell aligns its
column. `colspan` and `rowspan` give empty cells after and below the
cell, so the text stays in its column, but the cells are not joined. A
`<caption>`, `width` on a cell, and a table in a cell do not show. The
table has no Row and Column edits: in Edit Mode it is edited as its
HTML, and a copy of its cells is their text; Copy of its pill copies
its HTML, and Expand Table opens it. A tag of a block in a cell (`<p>`, `</div>`) starts a line, and a
row with no cells (`<tr></tr>`) is none. A table with an empty line in it (Markdown in its cells) is
plain tags and text, as before. Each other tag does not show and its
text stays (`<span>`, `<abbr>`, and for now the lists `<ul>`, `<ol>`,
`<dl>`: a survey of READMEs found them in about 1 file of 100, so they
wait). An `<img>`
with `#gh-dark-mode-only` shows on both looks. Nothing of raw HTML can
do something: the page runs no script and reads no style, and a link
or a picture of HTML goes the same way as one of Markdown. In Edit
Mode a block of HTML shows as what it says while the caret is out of
it, and as its source while the caret is in it (a click on it, or the
keys): each line of the HTML as it is, in the card and the font of a
code block, and the reader changes it as text. Return there is a line break. The page has
no other way to change raw HTML: the popover of a picture is for an
image of Markdown, not for an `<img>` (a decision of the maintainer:
raw HTML with no handling, as other editors with a live preview do
it). In the text of a paragraph of Markdown a tag of a style or a
link (`<b>`, `<kbd>`, `<a href>`) and its end tag are marks as `**` is:
they show as their source while the caret is between the start of the
tag and the end of its end tag, and an edit that takes one of the two
out keeps the other as text. A tag with no text that shows between it
and its end tag does not show (an item of a list that is only
`<b></b>`). The limits: `<br>`, `<img>`, and the tags that do not
change the text (`<span>`) do not show their source in a paragraph;
the end tag is looked for in the source of the block, also where the
parser reads it as no tag (in inline code); text
of two tags on one line of the source is one block (`<h2>a</h2><p>b</p>`
is a heading with two lines); the blocks below move when a block of
HTML changes to its source, which has other lines; a selection that
starts in the source of a block and ends in another block shows the
block as what it says again, and its end can be at another place; `style` attributes are not
read; lists, tables, and quotes written in HTML show as text.

Diagrams are in, all the types of the diagram library: a fenced code block of the
language `mermaid` shows as its drawing, as the web page shows it (a
frame of the width of the text with a thin line around it, the drawing
in the middle at its own size, smaller when it is wider than the frame
or higher than 720 points and 70 % of the view below the toolbar), in
the colors and the fonts of the theme, light and dark, and larger with
the zoom. The core makes the drawing itself, with the Odin diagram
library (`pkg/diagram`) and its own SVG package, off the main thread; the
host reads no file for it. A diagram with an error shows the message of
the web page above its code in the frame ("The diagram has a syntax
error. Line 2, column 8"), and one with no text "This diagram is empty.",
in the words of the app. The pills of the web
reader show on hover (glass on macOS 26 and later, a material of the
system on macOS 15): Zoom Out, the zoom (a click goes back to 100 %),
Zoom In, Copy (the text of the diagram), and Open in Window. Command or
Control with the wheel and a pinch zoom at the pointer; in Read mode a
drag moves the drawing and a double click zooms in. The drawing is drawn
again at each zoom, sharp. All the types of diagrams that the web page
draws are drawn natively (`pkg/diagram/README.md` has the list). In Edit Mode the block shows as its code while the caret is in it (a
click on the drawing, or the keys), as a block of raw HTML shows its
source. A copy of a selection over all of a drawing gives the Markdown
that makes it, the code between its two fences; a diagram that shows as its code block,
or as a message above its code, copies as code. The limits: the pills
are not reached with the keyboard, the
message of an error is not text that a selection takes, and Find does
not find the text of a drawing. One difference on purpose: a diagram
about 16 times wider than high keeps the height that its width gives it,
where the web page draws it a few points high.

Find is in, in Read mode and in Edit Mode: the search field of the app
finds a text in the text that the page shows, each match has a
highlight, and the view goes to the next one and the one before. The
limits: only small and large ASCII letters are the same letter, a match
is in one block, and the panel of front matter is not searched.

The outline of the sidebar works with the page: a click on a heading
goes to it, and the row of the heading that the reader is in shows as
the active one while the page scrolls (the core gives the headings,
`mdcore_outline`, where each starts, and which one a height is in). The
outline does not follow the pointer, which is an option of the web page.

Links open: a click in Read mode, Command-click in Edit Mode. A link to
another Markdown file opens in a new tab behind the one that shows with
Command-click in Read mode and with the middle button, and a link has
a menu (the right button, or Control and a click): Open Link, Open Link
in New Tab, Open Link in New Window, Copy Link. A link to
an address of the web opens in the browser, one to another Markdown
file opens that document, and one to a heading (`#its-text`) goes to
that heading. While the pointer is on a link, the place that it goes
to shows in the lower left corner of the page: an address of the web
as it is, and a relative link as the file that it names.

Footnotes are in: a number in the text, and the text of each footnote
where its definition is, in Read mode and in Edit Mode (no list at the
end of the page, which the web renderer has). The limits: in Edit Mode
the mark of a definition (`[^label]:`) does not show at the caret,
Return in a definition has no rule of its own, and no key goes from the
caret to the text of a footnote.

Edit Mode has its first form: it starts with a caret at the start of the
first text that shows, a click puts the caret in the text, and the
reader types, deletes the character before the caret, pastes, and
saves. Return starts a new paragraph, a new item in a list, or a new
line in code, and the caret is in the new line at once. A line of the
source with nothing in it shows as an empty line of the page (each but
the last one before a block), in Read mode and in Edit Mode. The arrow keys move the caret
(with Option by a word, with Command to the ends of a line and of the
document), and with Shift they select. Typed text, a paste, and Return
take the place of the text that is selected; Delete and Cut take it out.
The delete keys of the system work: forward (Fn-Delete, Control-D), by
a word (with Option), to the ends of the line (with Command), to the
end of the paragraph (Control-K, with Control-Y to put it back), and
Delete at the start of a block joins it with the block before.
Control-T changes the places of two characters, and Command-Shift-K
takes the line of the source out. Tab makes a list item one level
deeper (each item of a selection that starts in one), but not deeper
than one level below the item above it, nor the first item of a list
(the web editor has no such limit; Markdown reads a deeper item as text
of the item above). At a caret it is a tab character in code and,
after the spaces at the start of the line, in other text; it does
nothing in an empty line of text and in a table (the web editor goes to the
next cell). With text selected it acts only where the first line of
the selection is a list item, as above (also in code, where such a line
is text), and does nothing for other lines.
Shift-Tab takes one level (four columns) from the start of each line.
Undo and Redo (Command-Z and
Shift-Command-Z) take each change back and make it again: characters
that are typed or deleted in a row are one step, and Undo of a change
over a selection selects that text again. The formatting bar shows
with the controls that the core has commands for: the text style of
the block (body text, or a heading of a level), the styles of text,
which are bold, italic, and struck text, a link, the lists, and the
styles of a block (all but the last also in the Format menu, with
code and the block quote). A style command is for the text that is selected, or
for the word of the caret; text that has the style loses it, and the
button of a style shows when the text at the caret has it. The text
style is of the block of the caret: a paragraph gets the "#"s of a
heading (in an empty paragraph too, for the text that is typed next),
and a heading gets another level or is body text again; the command
does nothing when the lines would say another text after it ("abc ###"
as a heading shows no "###"). A style command
and the text style do
nothing for a selection over two blocks or two cells of a table; a
style command does nothing for text in code and for a caret in an
empty paragraph. A list command and the quote command are for each
block that the selection has text of, or for the block of the caret.
A list command gives a paragraph or a heading the mark of a list item
(a bullet, a number, or a check box), gives an item the other mark, or
makes body text of it; the numbers count from 1, or on from an item
of the selection that has a number. A heading with a line under it
gets no mark. The quote command
puts the blocks in one quote, or takes them out of their quote; it
does nothing for blocks that start or end inside a list in a list,
and it puts no quote around one block in a list item that has a check
box or more than one line.
The link command opens a popover for the text and the address of a
link, and puts the link in the place of the selection; in a link, it
is for all of that link, which gets the new text and address (the
popover does not show the address that the link has). It does
nothing for a selection that has only a part of a link.
The popover of the block styles gives the blocks a quote, makes code
in a line of the selection, makes one block of code in a fence of
paragraphs and headings (with a language from a list, or with none;
their lines with their marks are the lines of the code), gives code
in a fence another language, puts a new table of two columns after
the block, and with "None" takes the quote or the code away. Code and
a table are made only where they are a block of the page, not in a
quote or in a list. The bar has the switch to the Markdown source, as
the bar of the web editor has: the source view shows the lines of the
source with their numbers, and has a caret, a selection, typed text,
the delete keys, copy and paste, Undo, the looks of its Markdown
(bold, italic, links, gray marks, the colors of code in a fence that
is not in a list or a quote), the
format commands of the bar, the rules of an editor for its keys
(Return goes on with a list or a quote, Tab makes a level of a list,
a bracket and a fence get the one that closes them), Find in the
source as it is (the marks of Markdown are found there), Writing
Tools, a band behind the line of the caret, the rows of a long item or
quote under its text, and a line of Hebrew or Arabic from the right
edge. A picture that is pasted, or dragged to
the page from another app, goes into the document at the caret (for a
drag, where the pointer lets it go): the pixels of the pasteboard are
saved as a PNG in the pictures folder beside the document, as the web
editor saves them, and image files that were copied or dragged in
Finder are copied there in their own format, each as an image in a
paragraph of its own (in a cell of a table with `<br>` between them, as
each pasted text with line breaks has there: a line break of the source
would end the row). The document is saved at once after that. A
document with no file takes no picture, and the picture of a nearby
device (the Services menu) goes to the web editor only. The native view
does not have a caret in a table cell that the line of its row does
not have (a row with fewer cells than the table). Return in a table
cell puts `<br>` at the caret, a new line in the same cell; Down Arrow from a table that ends the document makes an empty
line below it. Delete in a table goes in steps: Backspace in a cell
with no text selects its row, a delete over selected cells takes
their text out, and one over whole rows with no text takes the rows
out. Some selections have no edit yet, so typed text, a
paste, Return (but in a table), Delete, and Cut do nothing with them: one with an end in code
or in a table and the other end in another block (but when all of the
text of those blocks is selected, as with Select All), and typed text,
a paste and Return do nothing with one over two cells of a table (but
when all of the text of the table is selected: the new text takes the
place of the table). The marks of
bold, italic, and struck text, of code, and of a link (with its
target) show in gray while the caret is in their text or at an end of
it, so the caret has a place on each side of a mark and a delete can
take a mark. They do not show while text is selected (but a selection
of only characters of those marks keeps them) and while the window
does not have the keys. The mark of a block shows in the same way, before its text, while the
caret is in the block: the "#" of a heading and the ">" of a quote. So
a reader changes the level of a heading or makes a paragraph of a quote
with the keys. A list item keeps its bullet, number, or check box at
the caret too, as in other Markdown editors: a mark with nothing after
it ("-", "1.", "- [ ]") is plain text where it is typed, and the space
after it makes the list item. Return in an item with no text ends the
list, and a list that is started after empty lines below another list
gets the other mark ("*" for "-", "1)" for "1."), so it stays a list of
its own. The ">" of the later lines of a quote, a code fence, and the
line under a heading do not show yet. The core draws no name of the
language of code in a fence: the app shows it in
the pill at the top right of the card, while the pointer is on the
block, and a press on it changes it, in Read mode too.

Copy is not the same in the two modes. In Read mode it copies as the
web reader does: a part of one block is the text that the page shows
(an image as its alternative text, bold text with no marks); a block
whose text is all selected is all of its lines; a selection over blocks
is the source from the first to the last, with the page text of a first
or last block that is not all selected. Select All gives all of the
source, the front matter too. Copy as Plain Text of the Edit menu gives
the text that the page shows, and is off in Edit Mode. In Edit Mode,
Copy gives the Markdown source of the
selection, as the web editor does, as one plain-text type: the source
from the first selected character to the last one, with the marks and
the list and quote marks between them. The marks of bold text, a link,
code, a reference to a footnote, or a formula come with it when all of
its text is selected ("**bold**", "[text](address)"), and not for a
part of it ("bo"). A first or last block whose text is all selected
comes with all of its lines ("# " of a heading, "- [ ] " of a task, the
fences of code, all the rows of a table), and Select All gives all of
the source, the front matter too. A selection from one cell of a table
to another selects cells, not text: the rectangle of cells that the two
cells are the corners of, drawn as one box with round corners (the radius of the table
at a corner of the table, a small one at each other corner; a light tint
of the accent color, which the lines of the table show through, and a
line of that color). The table has a frame with round corners too. Copy then gives, in the two modes, a
Markdown table of the cells, with the source of each cell, whose first
row is the first selected row (rows alone are no table, and paste as
text; the header of the table is not in the copy when it is not
selected); Copy as Plain Text gives the
text of the cells, a tab between two cells of a row. A selection that comes into a table from a block
outside it shows whole rows in the box, and copies as before. Cut in Edit Mode puts the source that went out of
the document on the pasteboard; where a delete keeps marks or the kind
of a block, that is less than what Copy gives (Cut of all of the text
of a heading keeps the "#" in the document and puts the text only on
the pasteboard). A selection cannot be dragged out of the page yet.

The right button (or Control and a click) on text gives the menu of a
text view of the system, made of the system's own items. For selected
text: Look Up, Translate, Search With (the search engine of the
system), Share, Writing Tools, Speech, and what the system adds itself
because the page gives it the selected text (Ask Siri, Services). Read
mode has Copy and Copy as Plain Text; Edit Mode has Cut, Copy, and
Paste, and the items of the web editor's menu: Format, the inline
styles, the code blocks, and Insert Table; on a cell of a table also
the Row and the Column submenu. Look Up shows the dictionary
panel at the first selected character (`mdcore_selection_rect`), and
Translate and Writing Tools put their panels at the selected text
(`mdcore_selection_bounds`). Writing Tools shows its results in its
panel; in Edit Mode it gets the source of the selection
(`mdcore_selection_part`), and its Replace is one step of Undo that the
core refuses when that source changed meanwhile (`mdcore_replace_part`).
A press of the right button selects the word under the pointer, as in a
text view, unless the selection has the point (`mdcore_select_word`).
At no word (a space, a sign, after the end of a line) the selection
ends as with a click there, so Read mode has no text menu (a link still
has its menu).

A double click selects a word (or the space or the sign at the point),
a triple click the text of the paragraph, the heading, or the table
cell, and the line of a code block; a drag after either selects by
whole words or lines (`mdcore_mouse`). A word is a word of a move of
the caret with Option and an arrow. In Edit Mode the first click makes
the marks at the caret show and moves the text; the second one selects
the word of the source under the first click, and the marks hide
again.
