# Markdown core — agent guide

Read this before you change `markdown-core/` or the native renderer's host
code in `md-preview/Features/NativeRenderer/`. It says where the work
stands, what was decided, and what comes next. `README.md` in this folder
explains the structure. `TIMELINE.md` is the project log: open it only
for the history of a decision.

**Keep it current.** When a session changes the state, a decision, or the
list of open work, it updates this file in the same commit and adds an
entry to `TIMELINE.md`. Do not rewrite the history there.

## Goal

Replace the web view as the reader's renderer with a renderer that draws in
the app process: text on screen with the window, less memory, and one core
that can later build for other platforms and the web. A new install
starts with the native renderer (the web view on a Mac with no Metal
device); an install that used the app before
keeps the web view until the native renderer has every feature. Features
move over one at a time.

## State

| | |
| --- | --- |
| Where | `markdown-core/` (the core), `md-preview/Features/NativeRenderer/` (the host view and the style), a switch in `ContentViewController.display` |
| How a reader gets it | Settings → Advanced → "Use the classic renderer" (on for the web view; `RendererSetting`, key `MarkdownPreview.renderer`, `web` or `native`). The first launch of a new install stores `native` (`web` with no Metal device); an install that used the app before gets `web` (`RendererSetting.chooseForNewInstall`). |
| For one launch | `--args -MarkdownPreview.renderer native` |
| First pull request | #665 |

What works: headings, paragraphs, bold, italic, strikethrough, inline code,
links that open, lists with nesting, task lists with check boxes
that a click checks and saves, quotes, code blocks, tables, rules, emoji,
images from files of the folder of the document,
raw HTML in its first form (paragraphs and headings with `align`,
`<img>` with a size, `<a>`, `<br>`, the tags of styles: bold, italic,
struck text, code, a line under text, a color behind it, text below
and above the line, small text, and keys),
formulas of math (`$…$`, `$$…$$`, a fenced block of `math`),
diagrams of all the types of the diagram library (a `mermaid` code
block, drawn by the core from the Odin diagram library), with the
message of an error, zoom and move in the frame, and the pills of the
web reader on hover,
text of any script that CoreText can shape.
Scrolling with the system scroll bar, selection by drag, Select All, Copy
(as the web reader in Read mode, the Markdown source in Edit Mode).
Edit Mode in its first form: a caret at a click, typed text (also from an
input method), Return, paste, cut, save, the keys that move the caret,
with Shift to select, the delete keys of the system, and the marks of
bold text, code, and a link that show at the caret. Text that is
selected goes out with a delete, and typed text takes its place.
The reader style from the app: font, text size and zoom, line spacing,
bold text, margins, content width, text alignment, strict line
breaks, character and word spacing, theme colors, light and dark.

The colors of code: the display gives each glyph of a code block the
color of its role, from the runs that a color extension gives
(`extension.Colors`) and the 13 colors of code of the style. One color
extension is registered (`src/extensions.odin`: the package
`extensions/syntax`, 38 languages with their other names), and the host
gives the palette of the app in `mdcore_style.code`
(`NativeRendererStyle`). A bold or italic run has that face of the font
of code, and a line that a diff adds or takes out has a tint behind it.

A table of many rows shapes only the cells that it must, and is laid
out down to the view (`layout/tables.odin`; Decisions, "A table shapes
only the cells that it must").

The card of a code block has no header row, and the core draws no
name of its language. The host shows the language of code in a fence
in a pill at the top right of the card and changes it there
(Decisions, "The card of code has no header, and the host shows the
language").

What does not work yet is the list at the end of `README.md`.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **The native renderer is the only renderer while its switch is on.** A
  feature it does not have is a visible gap. There is no automatic fall
  back to the web view for a document that needs one.
- **With the native renderer on, Edit Mode is the native view**
  (2026-11-25). The maintainer chose this over a hidden switch for
  tests: the web editor is for the web renderer only. So Edit Mode has
  fewer features for a reader with the native renderer until they are
  built (the list is at the end of `README.md`), which is the rule
  above: a feature it does not have is a visible gap.
- **The core is built from source in the Xcode build.** No prebuilt binary
  in the repository. Odin is a build requirement (`brew install odin`).
- **Names say what the thing is, not what it is written in.** The folder is
  `markdown-core`, the C prefix is `mdcore_`. The core is meant to build
  for other platforms later.
- **The window comes first, then the document.** The host draws the native
  view right after the window's first frame. Of a new document of 4 MB
  or more, the first part comes first (256 KB), and all of it right
  after, parsed on a thread of its own (2026-11-29, `StagedOpen`): the
  first page of a document of 50 MB is there as fast as the one of a
  short document.
- **The host warms the renderer while the app starts** (2026-11-28,
  `NativeRendererWarmUp`). The first view of a process pays for what
  the system makes one time: Metal and the shaders, each font in each
  size, the image of each glyph. A thread of its own makes a view that
  no window has, with the reader's style and a text of each kind of
  block, draws one frame, and throws it away; the system keeps what it
  made, and the core keeps its Metal device and pipeline for all of its
  views. Two views share nothing else, so there is no lock between the
  two; the start of the runtime and the shared Metal state are made one
  time when two threads ask at one time (`sync.Once`). The glyph images
  of the warm-up view go with it. Not done: one call of the core for
  the warm-up (the text beside the layout that it is for, no drawable,
  and a step of `bench.m` for it), and glyph images that all views of
  the process share.
  The two reference programs do the same kind of thing at their start
  (one finds its fonts, the other makes one slow font and its Metal
  pipelines, each on a thread of its own); neither makes glyphs ahead.
- **The core is a product, not a prototype.** It was rewritten from zero
  into packages for that reason. Keep the package borders and the two
  platform seams (see below) when you add to it.
- **The base carries an editor before the reader gets its missing
  features** (2026-11-24). The editor of the app is to move to this core
  later. So the structure that an editor needs (a change to one block
  that costs the work of one block, text that is laid out where the view
  is and not from the top, addresses that stay true through a change)
  comes first, and links, Find, footnotes, images, and code colors come
  after it. The reason: a base made for a reader only would be made
  again for the editor, and that second time costs speed. See "The base
  for an editor" in Open work.
- **The copy of md4c with its patch stays** (2026-11-25). The other
  ways were looked at and not taken: to find the starts of blocks and
  the definitions of links with a scan of our own (a second parser that
  must agree with md4c each time), and another parser. A pull request
  to md4c for the calls (five now) is a thing to do only when the maintainer
  asks for it.
- **The source of the document is a view of its own package, in the
  same view of the core** (2026-12-15, the maintainer's choice). The
  Markdown source as plain text (`src/source`, the glue in
  `src/plain.odin`) is another editor than the page: it works in lines
  and bytes, and knows no block. So it is a package that uses only
  `base` and `text`, not a second branch in each procedure of `layout`.
  It is not a library or a view of its own: the switch must keep the
  text, the steps of Undo, and the place of the reader, as the web
  editor does, and one `Ctx` with one source, one history, and one
  renderer gives that with no copy. `Ctx.plain_on` says which of the two
  shows. The page has no layout while the source shows
  (`layout_valid` is false, as after a new style), so each call that
  asks the page for a thing (an image, a table, a task) finds none, with
  no guard of its own; `page_begin` asserts that. The parse stays on:
  the outline, the switch back, and (later) the colors need the blocks.
  The look is the one of the source mode of the web editor (the font of
  code at 0.923 of the text, rows of 1.4, the full width, the numbers
  of the lines). The rule that Read mode and Edit Mode show the same
  page is of the page: the source is another view by design. The scope
  is what the web source mode has: no Replace, no check of spelling, no
  second caret.
- **The source view shapes only the lines near the view, and keeps
  them as one range** (2026-12-15, `source.View.kept`). Each line has a
  count of rows: a guess from its length until it is shaped, the count
  of its shaped text after. The height of a line is a sum of counts
  (in groups of 256 lines), with one height for each row, as the web
  editor has. The lines with shaped text are one range with no line
  left out (`kept_first`): a frame adds lines at its ends and lets the
  far ones go, and a jump lets all of them go. A first form kept a bit
  in the count for "shaped" beside the list of kept lines: a line that
  was let go still had the bit, and showed as an empty row when the
  view came back (found by the review before the pull request).
- **The caret of the source is a field of its own, and the page has
  none while the source shows** (2026-12-15, `plain_edit.odin`).
  `ctx.plain_caret` and `ctx.plain_anchor` are offsets of the source,
  as `ctx.caret` is, and `ctx.caret` is -1 while the source shows: each
  call that is of the page (a table command, the marks at the caret)
  finds no caret and does nothing, with no test of the mode in it. The
  format commands are for the two views (the next decision). The switch moves the caret and the selection from one
  to the other. An edit of the source goes through `change_source_held`
  into the same history as an edit of the page, so Undo after a switch
  takes back the edits of the two views in their order. The geometry
  (the row of a caret, the offset at a point, the quads of a selection)
  is in the package (`source/caret.odin`); the steps by a character and
  by a word are the ones of `document`, so the two views agree on what
  a word is.
- **A format command reads a target, not the caret of a view**
  (2026-12-15, `Target` and `format_target` in `mdcore.odin`). The
  target has what a command needs as offsets and blocks of the source:
  the caret, the range, the block, "in an empty line", "a range for a
  style of text", and the blocks of a command for blocks. The page
  makes it from its caret and its addresses, the source from its two
  offsets (`plain_format_target`), and each command (`mdcore_format_*`,
  `mdcore_indent`, `mdcore_format_state`) is written one time. The
  edits were for offsets before this (`document/format.odin`), so only
  the glue changed. The two ways an edit goes in stay apart
  (`format_apply`, `format_type`): the page has the marks at the caret
  and the rules of a typed fence, the source has neither. Rejected: to
  give the page its caret while the source shows, which would run the
  marks at the caret and the scroll of the page for a view that does
  not show. The marks of the block (`format_pairs`) and the word of
  the caret (`format_word`) are made only for the command that reads
  them: the host asks for the state of the bar after each move of the
  caret, and the source parses the block for its marks, so it keeps
  them until the source changes (`ctx.plain_pairs`).
- **The keys of the source view have rules of their own, in
  `document`** (2026-12-15, `document/source_keys.odin`). The page
  hides the marks and makes paragraphs; the source shows the text as
  it is. Return (`source_break`) puts in one line break, with the mark
  of the next item of a list, the marks of a quote, or the indent of a
  line of code; in an item or a line of a quote with no text the mark
  goes. A fence with an empty line or no line after it gets its closing
  fence (the parser reads all text after an open fence as its code, so
  "no code yet" cannot be the test). A bracket or a quote mark
  (`pair_typed`) gets the one that closes it, goes around a selection,
  and steps over one that was put there; Backspace between the two
  takes the two. "Was put there" is a count (`ctx.plain_closers`) that
  each set of the caret and each other change clears, not a look at the
  text: a bracket that the reader typed is not stepped over. Tab is
  `document.tab_edit`, as on the page, and a tab character where that
  has no level of a list to make.
- **Find in the source has its own matches, as ranges of bytes**
  (2026-12-16, `plain_find.odin`, `document.text_find`). The page
  finds in the text of blocks, and a match there is an address in a
  block; the source shows its bytes, so a match is two offsets, and the
  marks of Markdown are found. The text of the search, the flag for a
  match that the reader did not step to, and the bounce are the ones of
  the page (`find_set`, `find_step`, `bounce_show`): one search field
  of the host is for the view that shows. The switch finds the matches
  of the other view (`mdcore_set_source_mode`) and lets the ones of the
  view of before go. After a key, `text_find_update` reads only the
  text around the change: the matches before it stay, and the scan
  stops where it is the scan of before again (a match of before that
  it comes to with no match open); the ones after move by the growth.
  A test compares it with a new search after each of many random
  changes. The quads (`source.find_quads`) are of the rows that show
  only: a line of a thousand rows gives the matches of its rows in the
  view.
- **A row of the source has a start of its own** (2026-12-16,
  `source.row_x`). Each place that has an x of a row (the caret, a
  click, the glyphs, the selection, the matches, the strike line) adds
  `row_x`: the hang of the rows after the first one (`Kept.hang`: under
  the text after the indent and the marks of lists and quotes, measured
  in the shaped first row, so a tab counts as it shows; none when the
  rows would have room for fewer than `HANG_LEAST` characters), and
  for a line from right to left (`Kept.rtl`) the room that its row
  leaves at the left. The band of the line of the caret is a quad of
  the list of the selection; the number of that line has the color of
  the text, and a caret in another line changes the colors of the
  quads of the two numbers in the display list as it is
  (`source.set_active`, `View.numbers`): no text is made into quads
  for a step of the caret.
- **A change of the text reads only its lines again in the source
  view** (2026-12-15, `source.edit`). The starts of the lines after the
  change move by the bytes that came, the lines of the change get their
  starts and their counts of rows again, and with all of them in the
  kept range they get their shaped text at once: a key shapes one line.
- **The looks of the Markdown in the source view come from the parser,
  by piece** (2026-12-15, `src/plain_colors.odin`,
  `document.piece_marks`). The plan was the Markdown grammar of
  `extensions/syntax`; it is not used here, because a second reader of
  the bytes says other things than the parser in the hard cases (a "*"
  that is no mark, a fence in a list), and the source view would then
  not agree with the page. One parse of a piece (a block of no list
  and no quote, or all of a list or a quote: `piece_range`) notes the
  marks of all of its blocks (`Parser.note_all`): the pairs of the
  styles, the marks of the lines, the images, the ranges of raw HTML
  (`Parser.html_ranges`; the lines of a block of it, and each tag in a
  text). The glue makes one look
  for each byte from them, from the kinds of the blocks, and from the
  grammar of the language of a fence (`extension.colors_of`; YAML for
  front matter; HTML for raw HTML), and keeps the result as spans by the place of the
  piece in the source (`ctx.plain_pieces`). The package `source` still
  knows no Markdown: it asks its owner for the spans of a line
  (`View.spans_of`) when it shapes the line, gives the parts their
  fonts (the bold and italic faces of the code font have the width of
  the plain one, so a look changes no row), and colors each glyph in
  `display`. A change drops the pieces that it is in and the pieces in
  the blocks that the document made again (`plain_colors_changed`), and
  `source.edit` asks the kept lines of that range for their looks
  again: a line with the same looks keeps its shaped text, and one with
  other colors only keeps its glyphs. The cost of a piece is the cost
  of its parse, which the page has for a key too; a typed key parses
  its piece two times now (one for the document, one for the marks).
  The sums of the groups are counted again from the group of the change
  only when the count of lines is another one. A change of more than 64
  lines, or one that is partly out of the kept range, lets the kept
  lines go, and the frame shapes what it shows. Left as it is, because
  it is as much work as the move of the line starts that each key has:
  the recount of the sums after a new line (one read for each line
  after it). Not done: a line far from the view that the caret is in is
  shaped for each question about it (three to five times for one key
  there), where one spare shaped line would do.
- **Edit Mode shows what the Edit Mode of the web view shows**
  (2026-11-25): the text as a reader sees it, with the Markdown marks
  only where the caret is, and the source of the document as a view of
  its own. The rules of the web editor are the ones to copy
  (`scripts/editor-bundle/entry-cm.js`, `buildDecorations`): marks show
  only with the keys in the view and nothing selected; the marks of
  bold, italic, strikethrough, inline code, a link (with its target),
  and a backslash show when the caret is in their text or at an end of
  it; the marks of a heading, a list item, a quote, a rule, and a code
  fence show when the caret is in their line; the check box of a task
  stays a check box; a table cell shows its source while it has the
  caret. Not done yet: see Open work.
- **Pictures of the web load in each document** (2026-11-30), also in
  one of a received share link, where the web renderer loads none (its
  block stays: the web renderer is not changed). The maintainer: the
  sender of a link is a person that the reader knows. Animations (GIF)
  are to move, as a step of this work (done, see `TIMELINE.md`); an HTML
  `<img>` comes with raw HTML.
- **A block of HTML shows as its source at the caret** (2026-11-30).
  The maintainer first chose "the same as Read mode, the text typed in
  place, the tags not shown", saw it, and changed it the same day:
  "for html i want that whole row on edit mode to change to code
  instead of specialized handling you did for image and stuff. for
  html i want them to see raw html without any handling", "like how
  obsidian is doing". So in Edit Mode a block of HTML is what it says
  while the caret is out of it and its source, as code, while the
  caret is in it; nothing else changes raw HTML (no popover for an
  `<img>`, no typing in the text that shows). This is a layout rule of
  Edit Mode only, which the maintainer asked for.
- **Which raw HTML the native page shows** (2026-12-17). The target is
  not all of HTML: it is what GitHub shows for the tags that READMEs
  use. A renderer that draws in a browser gets each tag from the
  browser and only chooses what goes through (CommonMark lets raw HTML
  through and leaves the safety to the app; GitHub keeps it and takes
  out unsafe tags and the `style` and `class` attributes; markdown-it
  turns HTML off by default; marked and Python-Markdown let it all
  through). A native renderer draws each tag with its own code, so it
  has a list. This one keeps the rule of `html.odin`: a tag it knows
  shows, a tag it does not know is dropped and its text stays, and
  script, style, and the like are hidden. The order of the work comes
  from use: the maintainer said that the first survey (the files on
  one Mac) "does not explain the real use", so a second one read 8,017
  READMEs of GitHub (4,065 popular ones, more than 2,000 stars, 23
  languages; 3,952 ordinary ones, 10 to 100 stars, 2012 to 2025) and
  counted the share of FILES with a tag, with code blocks taken out.
  Popular / ordinary: `img` 58.9% / 21.1%, `a` 46.9 / 12.0, `p`
  34.8 / 10.4, `br` 27.8 / 9.8, `div` 20.4 / 5.5, comments 15.2 / 5.2,
  `details` 12.3 / 2.1, `picture` 12.0 / 0.5 (462 of 488 a logo for a
  dark page), tables 10.5 / 2.0 (`td align` 5.4, `td width` 5.0,
  `colspan` 0.6), `b` 10.6 / 2.5, `sub` 6.4 / 1.1, `kbd` 2.0 / 0.4,
  lists `ul`/`li` 1.0 / 0.5, `dl` 0.2 / 0.1, `==highlight==` 0.1 / 0.0;
  `#gh-dark-mode-only` on an `<img>` 0.8% of all files. So after
  phases 1–5 of `native-html-tags-plan.md` the maintainer chose
  `<picture>` for a dark page and HTML tables, and NOT lists, `<dl>`,
  or `==highlight==` (phases 6 and 8): do not start those without a
  new reason. The survey reads READMEs only, and shows what people
  write, not what the readers of this app open.
- **An image stays a picture in Edit Mode** (2026-11-30). The first
  form copied the web editor: an image showed as its source
  (`![text](address)`) while the caret was at it. The maintainer tried
  it and said no ("very non user friendly"), and chose: a click on the
  picture opens a popover (description, file name, Replace…, Show in
  Finder, Remove), and Replace… copies the new file to the pictures
  folder beside the document. So an image has no mark that shows and no
  pair of marks (`object_open`), and the host changes it by the range
  of its source (`mdcore_image_at`, `mdcore_replace_text`). This is an
  exception to the rule above that Edit Mode shows what the web editor
  shows. In Read mode a double click opens the picture in the system's
  preview panel, and the pointer over a picture is the arrow (the
  maintainer asked for the two).
- **Read mode and Edit Mode show the same page** (2026-11-25): the
  same layout, heights, and lines. No rule of the layout is of the
  editor only. What an editor needs to show (an empty line for the
  caret) is a thing of the document that the two modes show, or goes
  with the caret itself. Ask before a difference between the two.
- **The bullet of a list item is a small circle in the color of the
  text** (2026-11-25): a quarter of the size of the text across, a third
  of it before the text, as the bullet of a text font is. Not the
  circle of the web preview, which is larger and has the color of a
  link; the maintainer saw that one in a test build and said no. The
  numbers of a numbered list have the color of the text too.
- **A delete of text of more than one block keeps the kind of the
  first block** (2026-11-25): the text of the last block that stays
  goes on in the first one. At the start of a block, a delete by a word
  or to the end of the paragraph takes only the line break. Cut with
  nothing selected does nothing. Told to the maintainer as the plan,
  with no objection.
- **An edit is a change of the source, and what Markdown then reads is
  the result** (2026-11-25). A delete that leaves "# text" at the start
  of a line makes a heading, as the same keys do in the web editor. So
  the core does not check that the text of the document after a delete
  is the text of before with the range out, which the first plan had:
  that check refuses what a reader of Markdown expects. What the core
  keeps right by itself is the styles (`document.range_edit`).
- **List marks act as in other Markdown editors** (2026-11-26, the
  maintainer's tests against Obsidian's Live Preview). A list item keeps
  its bullet, number, or check box also at the caret; the raw "- " does
  not come back (a heading in an item still shows its "#"). A mark with
  nothing after it ("-", "1.") is plain text at the caret
  (`typed_mark`, `Shape.typed`), at the edge where it is typed, and the
  space after it makes the item: the bullet then stands a little in from
  that edge (`BULLET_IN`), as the "-" of a list line does there. "- [ ]"
  with nothing after it is a bullet with the text "[ ]"; the space makes
  the check box. Such a line is another shape with the caret in it, so
  the core parses the blocks around it again when the caret comes or
  goes (`reveal_block` in mdcore.odin, `bare_mark_line`), and its caret
  place is after the mark. Return in an empty item ends the list;
  Return after a typed mark makes no item. A list that the reader starts
  after two empty lines below another list (Return three times) gets the
  other mark in the same step of Undo (`new_list_mark`), since in
  Markdown empty lines do not end a list and another mark does; one
  empty line keeps a loose list. A step of a list is 1.6 body sizes (2.1
  before), and a number is one line, right-aligned to its text.
- **Front matter is no Markdown for the core** (2026-11-26, the
  maintainer's choice). The bytes of a byte order mark and of front matter
  at the top of the source (`document.hidden_start`, the rule of the app's
  web page) are blank lines for the parser (`masked_start`: front matter
  as spaces with its line breaks, the mark as line breaks, since spaces
  would make the first line code): they make no block and do not show,
  and each offset and line after them is as it was. The web page shows
  front matter as a panel of keys and values, and so does the native
  page (2026-11-27, `layout/panel.odin`): the core reads the entries
  with the rules of the app's parser (`document.front_matter`;
  `frontmatter_cases.json` tests the two parsers), and the panel is an
  area of its own above the first part, with its own records
  (`Layout.panel`; `sum_tops` starts the parts below it), so no caret
  and no address of a selection is in it. A drag selects whole rows of
  it, as the cells of a table (2026-12-08, the maintainer's choice):
  `Ctx.front_rows` holds the rows beside `Ctx.selection`, each other
  selection ends them (`front_rows_end`), `front_drag` makes them, and a
  copy has their lines of the source before the text
  (`Front_Entry.lines`, `panel_rows_source`). Open: a key that changes
  selected rows, and a part of a value in Read mode. A reader adds an
  entry (2026-12-17, the maintainer's choice): Return in a value opens
  an empty row below it with a field of the host for the key
  (`Panel_Edit.adding`, `mdcore_front_adding`, `mdcore_front_new_key`),
  and Return or Tab writes "key:" or `key = ""` in a line of its own
  (`document.front_entry_add`, `mdcore_add_front_entry`); a key that the
  front matter has, or one that the parser would not read back, is
  refused. The panel is a card with the fill and the corners of a code
  block (`CODE_RADIUS`), in the font of code: the keys in a column, the values beside
  them, and each item of a sequence on a token (`Style.token`; the one
  below the pointer is darker, `panel_point`). A reader closes it to its
  first row (`Layout.panel_closed`; the host keeps that in its
  settings). In Edit Mode a reader changes a value in place
  (2026-12-08, the maintainer's choice: in the panel, with no card of
  the YAML source, and with no way to add a key). The host puts a text
  view of its own over the value, at the pixels of the page, with the
  numbers that the core gives (`mdcore_front_value_of`,
  `mdcore_front_text_width`); while it is there the panel gives the
  value its room and does not draw it (`Panel_Edit`,
  `mdcore_front_typing`). The value goes into the source with its form
  kept (`document.front_value_edit`, `Front_Form`): quotes stay, a
  sequence stays in brackets or in lines, a folded text (`>`) stays in
  lines below its key. A literal text (`|`), a value that goes on in
  lines with no mark, a folded text with an empty line in it, a
  sequence in lines with a comment or an empty line in it, and a TOML
  text of some lines (`"""`), a value below a key in quotes, an array
  or a table that goes on in lines, a TOML array with an item that is no
  text in quotes, a sequence with an item that has a key, and a folded
  text with a "#" line below it are `Fixed`: the panel shows them and does not change them. The edit is
  one change of the source through the one entry point, so Undo takes
  it back. The owner can ask for the text while the field is open (a
  save, the inspector: `fetchMarkdown`), and the typed value goes into
  the document then; Escape takes those changes back (`mdcore_undo`, one for
  each), and such a value is more than one step of Undo. The host
  draws the frame that hides or shows the value with the field
  (`drawNow`), and the keys go from one field to the next with no stop
  in the text of the document, which would show its caret. The arrows up and down go from value to value, and between
  the first line of the text and the last value. The Go menu has the
  plain arrow keys, and a menu gets a key before the view with the
  keys: the text view turns those items off while it has the keys, as
  the page does with a caret. The document
  keeps where they end (`Document.hidden`, `unclosed`), so an edit in the
  body reads no more of the source for them; an edit that can change
  them is a parse of all (`hidden_changes`). A caret in a document with
  no block starts after them.
- **The outline and the page** (2026-11-29, `layout.heading_top`,
  `layout.heading_at`). A heading is known to the host by its number in
  the order of the document, which is the id of its row in the outline
  (`mdcore_outline` gives them in that order). A click on a row asks
  for the height of that heading, which lays out its part, and the view
  goes there. For the row of the heading that the reader is in, the
  host asks at each step of a scroll which heading a height is in: the
  last one that starts at or above a line a little below the top of the
  view, the line of the web page's rule. That call reads the records
  that are there, lays out nothing, and never waits for the core (a
  frame can have it; the host then asks again a little later). It
  counts the headings of the blocks before the height each time, with
  no list of them kept: 10 000 blocks are some microseconds, and a list
  would be one more thing that each change of the document must keep
  true. The pin of a click (the row stays the clicked one until the
  reader scrolls a third of the view) is the host's, the same one as
  for the web page.
- **Links that open** (2026-11-29, `layout.link_at`, `mdcore_link_at`).
  The core says which link a point of the page is on and gives its
  target as the document has it; it resolves nothing and opens nothing.
  The host opens it: a click in Read mode, Command-click in Edit Mode
  (where a click puts the caret), on the mouse up, the link that the
  button went down on, and only when the pointer did not move 3 points
  from there (a drag that selects text opens nothing; the two
  programs that were read for it do the same). Where a target goes is
  one rule for the web page and the native page
  (`MarkdownLinkTarget` in the app): an address of the web, another
  Markdown document (with a place in it), another file, or a place of
  this document. A place of this document is a heading, by its text as
  GitHub writes it in an address; the app makes that from the outline
  of the core and asks for the height of the heading by its number
  (`mdcore_heading_top`), so the core has no rule for such names. The
  pointer is a hand over a link (in Edit Mode with Command down). The
  link under a point is found on the line that the point is on, between
  the two ends of the text of that line, so a link that goes on in the
  next line is found on each of its lines and a point below a last
  line is on none (a reviewer broke a form that took the nearest place
  of a caret). The open parts: a heading with an image has the
  alternative text of the image in its name here and not in the web
  page, a heading of raw
  HTML is none here, and the ids that the web page gives its elements
  (`#md-heading-3`) are no places here. A link to another Markdown
  document opens in a new tab behind the one that shows with
  Command-click in Read mode and with the middle button, and a link has
  a menu with that and the items of the web page's link menu (a reader
  asked for the tab, issue 631; the web page has no item for it). In
  Edit Mode Command-click is the click that opens a link, so the new
  tab is the middle button and the menu there. The place
  that a link goes to shows in a corner of the view while the pointer
  is on it (a reader asked for it, issue 632; the web page has none):
  the host asks for the target a tenth of a second after the pointer
  came to a link, not at each move, because that call can wait for a
  frame.
- **Find** (2026-11-29, `document/find.odin`, `layout.find_quads`,
  `mdcore_find`). The search is in the text that the page shows (the
  text of each block and of each cell of a table), not in the source: a
  reader finds what is on the page, so the marks of Markdown, the target
  of a link, and the lines of a code fence are not found. It reads the
  document and needs no layout. The matches are one list in the order of
  the document (block, cell, bytes), found on the thread of the call:
  1.4 to 2.1 ms for 1 MB, so there is no thread for it, and a change of
  the text finds all of them again before the next frame (1.3 ms more
  for a key in 1 MB with 6600 matches) and keeps no address of a match
  through the change, but for the one that the reader is at: that one
  keeps its address while no change is in the lines of its block, and
  is known from such a change on by where it is in the source
  (`find_keep`, from the first byte of its first character: a change in
  the marks before it is before it), which a change moves by a known
  number of bytes. A change
  that takes it out leaves the reader at the match after it, and the
  next step stays there (`find_unseen`, which a frame between the
  change and the step does not end). Its address is none through
  a change of its block (marks that show at a caret make its byte
  another one, and the block can be two blocks after it; a reviewer
  broke a form that kept the address, and a second form that kept its
  number among the matches of its block). The search is one pass over
  the text for each needle (`find_table`): a needle of 2000 "a" and a
  "b" in a text of "a" was 0.4 s without it. The frame
  makes quads only for the matches in the lines that show, each found
  in the list by a search in halves; they are drawn with the selection,
  under it. The host has one call for a search, with the form that the search
  of the web page has (and one for the count after a change of the
  text): a new text goes to the first match at or after the first
  line of the view (or stays at the match that the reader is at), the same
  text again goes to the next match. The match that the view goes to has
  the bounce of the find indicator of the system (the maintainer's
  choice, 2026-11-29; the burst of the web page, 1.32 of its size in
  0.25 s, was too slow): 1.25 of its size and back in 0.12 s, with a
  corner of 3 points and a small shadow, the numbers of the open source
  of the system's web view. The core draws it (`bounce_show`): the
  glyphs of the match are copied, dark, onto the color of the match
  over the page in a list of its own, so the letters grow with the
  shape and the display list is as it is, and the render loop of the
  host draws one more frame while it runs (`mdcore_animates`). A
  reader who asked for less motion has no bounce. Two programs were read for it: an
  editor that searches its buffer on a thread in pieces and keeps each
  match as an address that moves with the text, and a terminal that
  searches what it shows, the view first and the history after it on a
  thread. Ours is the text that shows, as the terminal has it, in one
  sorted list for the view, as the editor has it; the two have a thread
  because their text has no upper size that is small.
- **Footnotes** (2026-11-27, `document/footnotes.odin`,
  `layout/notes.odin`). The four forms of a footnote are read: a
  reference `[^label]`, a definition `[^label]: text`, more lines of a
  definition (indented by two columns or more from its mark), and an
  inline footnote `^[text]`. A number is the order of the first
  reference. The parser reads them (`MD_FLAG_FOOTNOTES`, with
  `MD_FLAG_FOOTNOTESINPLACE` of our copy: `pkg/md4c/README.md`): a
  definition is a block where it is in the source, and a reference is
  one span, with where its label is in the input; `footnote_cases.json`
  tests the core and the app's parser with the same cases. A reference shows as a small raised number, and as its
  source where the caret is, as a link does. The text of a footnote is
  where its definition is in the source, in Read mode and in Edit Mode
  (the maintainer's choice, 2026-11-28: the two modes are the same, and
  there is no list of the texts at the end of the page; a first form
  had one for Read mode, as a second document with a layout of its own
  below the last part, and it was taken out). A pointer on a number
  shows the text in a bubble, and a click on a number goes to its text
  and back (Command-click in Edit Mode, where a click puts the caret). The number of a footnote is of each reference before it, so
  the document keeps its footnotes (`Document.notes`), and
  a change of a piece is a parse of the piece only when the piece has
  the footnotes that it had, in their order (`piece_notes`,
  `piece_same`): then no number changes, and only the offsets of the
  footnotes move (`notes_commit`). A change that adds, removes, or
  renames one is a parse of all of the source. In a parse of a piece,
  the parser asks the document if a label has a definition outside the
  piece (`footnote_known`). Which labels are the same is the parser's
  to say there too: the document keeps the definitions in the order of
  the parser's hash of their labels (`Document.note_labels`) and
  compares with the parser's function (`label_same`). A form with a
  rule of its own in the core (small letters of the label as a key)
  did not agree with the parser for letters that are not ASCII, and a
  reviewer broke it. A piece can start at a definition
  (`starts_piece`): a definition is no item of the one before it, so a
  key in one of many definitions is a parse of that one.
  The first form (2026-11-27) had the footnotes from a scan of the
  source before the parse, on the wrong belief that the parser copy had
  none: a definition was masked as a list item, a reference as a run of
  one byte, and one more pass of the parser said which of them were
  text. Each review round found a new case where the scan and the
  parser did not agree (backticks, raw HTML, the target of a link). On
  2026-11-29 the parser reads them: the parse of a source with
  footnotes is 1.4 to 23 % more instructions than with none (it was 61
  to 111 %), and the core is 600 lines smaller. Look in `pkg/md4c/md4c.h` for a flag before a form of
  Markdown is read in the core.
- **The outline of native Edit Mode comes from the core** (2026-11-26):
  `mdcore_outline` reads the heading blocks, with no parse. Its texts are
  the ones the native page shows, so they differ from the web renderer's
  outline where its parser makes typographic quotes and dashes, keeps a
  run of spaces, or keeps the tags of raw HTML;
  `src/document/outline_cases.json` holds the cases that both outlines are
  tested with, and these differences (`native_title`).
- **Undo is a history of the source in the core** (2026-11-25), not the
  undo manager of the window. A step is the bytes that went and came
  at an offset, with the caret and the selection before and after; the
  steps of one exported call are one group, and Undo makes the edit of
  each step back through the one way that the source changes, so the
  layout, the caret, and the marks at the caret work as for each other
  edit. Steps of typed or deleted characters in a row less than 0.3 s
  apart go on in one group, as the forms of the text of an input method
  do; a move of the caret ends a group, and so does a line break that
  is typed. A new text from the host (a file that another app changed)
  ends the history: its steps are of a source that is no more. The
  bytes of the history are kept to 16 MB; the oldest groups go first.
- **A reader at the end of the document is kept by the first line that
  shows, as at each other place** (2026-11-24). With a narrower window the
  end then goes out of view. Browsers and editors do the same; only a
  view of text that grows (a terminal, a log) keeps the end. Do not add a
  rule for the end to a resize.
- **Extensions: libraries, plug-ins, and a contract** (2026-12-01, the
  maintainer's structure for diagrams; later math and syntax colors).
  `pkg/` has libraries that know nothing of Markdown (md4c, the diagram
  library `pkg/diagram`). `extensions/<name>/` has the plug-ins: a
  package that imports only the contract, `base`, and its libraries
  (`extensions/mermaid` is the first). `src/extension` is the contract:
  the types that an extension fills (`Block`: its languages and a
  procedure that makes a `Figure`) and that the core gives it (`Look`:
  a `Measurer` that measures with the fonts of the page through the
  text package, the size of the body text, the names of the font
  families, the colors of the theme). The core packages know only the
  contract; one file of the main package (`src/extensions.odin`) names
  the extensions that are built in and gives them to `extension.use`
  when the runtime starts. A block extension claims a fenced code block
  by its language; its figure is a size in points of a page with no zoom
  (known at once: the layout asks for it while it lays the block out)
  and SVG markup, which the core draws with its own SVG package. So an
  extension has no platform code and draws nothing itself (the first
  plan had a draw procedure in the contract; with SVG as the form of a
  figure the core does that, at each pixel size, off the main thread).
  The contract is for block figures and for syntax colors: those
  through a list of their own of another kind of extension (`Colors`:
  runs of color roles, no figure; see "Syntax colors" below), never
  through `claims`, which says that a block is a figure. The parser asks `claims` one time for each fenced
  code block, and the block keeps the answer (`Shape.figure`); no code
  after the parse asks the extensions. Math is not an extension and
  stays in the core: a formula is an object of the text (one character
  in its line, its source as marks at the caret, in the caret, the
  selection, and the copy), which a picture of a whole block has none
  of, and its layout is a library of its own (`formula`, RaTeX). The
  comments of `src/extension/extension.odin` say the same.
- **A diagram shows as the web page shows it** (2026-12-01; the size
  rule, the message, and the zoom the same day). A
  `mermaid` block whose figure is made (`layout/figures.odin`) is a
  frame of the width of the text with a line of the text color at 12 %
  and no background, corners of 15 points, the space of a table above
  it, and in it the drawing in the middle at its own size, smaller when
  the frame is narrower than the drawing with its padding of 16 points,
  never larger; the frame is as high as the drawing with its padding,
  and no higher than 720 points and than 70 % of the view below the
  strip that the host covers (the web page: `min(70vh, 720px)`, and its
  `vh` is the view below the toolbar: 565.5 points for a window of 860
  with a toolbar of 52, measured). The layout knows that height
  (`Layout.view_height`, from `mdcore_resize` less `mdcore_set_top_inset`),
  and a view of another height lays out again only the figures whose
  frame it changes (`figures_refit`). All of it is that much larger with
  the zoom (`base.Style.zoom`): the figure is made at the sizes of a page
  with no zoom, as the web page makes it. **One difference on purpose**
  (the maintainer agreed): a drawing more than about 16 times wider than
  high gets the room that its width gives it; the web rule (an
  aspect-ratio box less 32 points of padding) leaves it a few points
  high, which no one can read. The colors are the ones of the web page
  (`MarkdownHTML.diagramColorVariables`): the extension writes them into
  the style of the root of the SVG as `--diagram-*` values, as the web
  page writes them, `color-mix(in srgb, text p%, code background)`, and
  the SVG package mixes them as WebKit does (see "Colors of the page"),
  and the link color as the accent. A figure that fails shows what the
  web page shows: an error (or no text) is a frame with the message
  above the code (`Made.Failed`, `place_message`), and a type that the
  library knows but has not ported is a code block (`Made.Code`; the web
  page draws it, so a message would say that the text is wrong). The
  core makes the message from the words that the host gives in the
  language of the reader (`mdcore_set_figure_messages`, the app's
  strings of the web page): no extension and no package of the core has
  words of its own. The message is a text of the layout with no source
  (`Para.src` nil, as the number of a list item), so no caret and no
  selection is in it; the code under it is code of the block. The
  host shows the web reader's own pills (`BlockGlassHUD`) on hover; the zoom of each figure is the core's (`Zoom`, by the number
  of its block, moved through a change of the document), and a figure
  with a zoom is a picture of all of its frame, drawn again from the SVG
  for each zoom and move (`Picture.view`), so it is sharp and clipped to
  the round frame by the shader that draws pictures. In Edit Mode the
  block is code while the caret is in its lines
  (`Shape.as_code`, by the pair that the parser notes for the block, as
  for raw HTML): the rule that the maintainer chose for a block of HTML
  ("A block of HTML shows as its source at the caret"), which a diagram
  follows; it is no other rule of Edit Mode, since the caret makes it.
  A drag that moves the drawing is of Read mode only (in Edit Mode a
  click puts the caret); the pills and the wheel zoom in both modes.
  The SVG package draws the text of a drawing with no smoothing of the
  font (`svg.draw`), as the page text and the web page draw text: each
  SVG that the core draws has that, an SVG image of the host
  (`mdcore_svg_draw`) too.
- **Syntax colors: runs kept beside the text, colors taken in the
  display** (2026-12-03). A color extension (`extension.Colors`) gives
  the text of a code block as runs of roles (`Run`: bytes of the text
  of the block, a `Role`, flags). The layout asks for the runs of a
  block one time, at the start of the records of a block that shows as
  code (`layout.code_colors_want`, on the thread of the layout; the
  parser never calls an extension of colors), and the owner of the
  document keeps them in a list by the number of the block
  (`layout.Code_Colors`, `Ctx.code_colors`). No record of the layout
  holds a color of code, and a block has no array more: the display
  (`display_part`) finds the run of the first glyph of a box that
  shows with a binary search, goes on through the runs for the glyphs
  and the lines after it (the lines of a box come in the order of the
  text; a glyph before the run of the last one is looked for again),
  with no call for a glyph, and takes the color of the role from the
  style (`code_role_color`; `Style.code`, 13 colors in the order of
  `Role` after `Plain`). So a
  new layout (another width, another style, another theme) makes no
  runs again, and the runs are the same for each theme.
  The list is by the number of a block, not by the memory of its text
  or by its text: a block beside an edit can get the same text again in
  other memory with no new records (so the address of the text says
  nothing), and a key of all of the text (as a figure has) is a copy of
  the code for each lookup. The owner tells the list of each change of
  the document (`code_colors_moved`), **before** the layout hears of
  the change. One procedure of the owner has that order, and is the
  only caller of `layout.apply_change` (`change_moved` in
  `mdcore.odin`: the colors, the layout, the matches of Find, the
  zooms, the place of the reader): the runs of
  the blocks in the range of the change go, the ones after it get their
  new numbers, and the layout then asks for the runs of the blocks that
  it makes again. The cost of a change is the count of blocks with
  colors, not the count of blocks. A list that is not told of a change
  shows colors of the text of before; only runs of a text of another
  length are found out and made again.
  The rules of what has colors: only the text in the card of a code
  block (also a block of a figure language that shows as code); not
  the code under the message of a figure that failed, not a block of
  HTML as its source, not a figure. A color of the style with alpha 0,
  and the role `Plain`, are the color that the text has with no
  colors. Code in a quote has its colors, as in the web page, and its
  plain text is the soft text of a quote; the code of a checked task is
  all in the soft color of a checked task, with no colors. A block
  with more than 256 KB of text has no colors (`CODE_COLORS_MOST`): its
  runs are made from all of the text in one step of a layout, and again
  after each key in the block (Open work, "Syntax colors, what is not
  done"). A block whose extension gives no run has an entry with no
  runs, so its text is read one time.
  The flags of a run (`Run_Flags`), as the web page shows them
  (2026-12-03): a bold run is the font of code in semibold (weight
  600), an italic run its italic face, and a run that a diff adds or
  takes out has a tint behind its text, 12 % of the color of its role.
  **The font is chosen in the layout, the tint in the display.** A
  bold or italic face can have other glyphs and other widths, which
  the breaks of a wrapped line, the widest line of a block, and the
  place of a caret come from: so `shape_para` gives the text system
  the fonts of the runs of a line of code (`code_font_runs`, over the
  one font of the line), at the first shape and at each later one of
  a line that was released, from the same runs. The display already
  takes the font of each run of glyphs from the shaped line, so it
  has no step for a font. The tint is a color, so the display makes
  it (`code_tints`) from the runs and the style, for the lines that
  show, with no record: behind the text of the run only (not to the
  edge of the card), on each line of a wrapped run, as high as the
  font of code goes above and below its line (each in whole points,
  as a web page counts the box of inline text; 2 points less than the
  line at the sizes of now, so a gap shows between two lines, as in
  the web page). It is in the quads of the page under the text, so
  the highlight of the selection and of Find are over it and under
  the glyphs, and it is cut at the card as the text is (`clip_x`).
  A block keeps the flags that its runs have (`Code_Runs.flags`): a
  block with no flag costs one test when a line of it is shaped and
  one when its box is shown, and nothing in the loop over the glyphs.
  The code of a checked task has no tint (it has no colors) and keeps
  its bold and italic fonts: the state of a task is read when the
  page is drawn, and a font is of the layout. The web page keeps the
  colors and the tints in a checked task; the core does not, by the
  rule above. A run in a run (a color inside a line of a diff) would
  have the tint of its own color, where the web page has the tint of
  the outer one; no grammar gives such runs now.
- **Colors of the page are sRGB, as the web page's** (2026-12-01). The
  Metal layer says that its values are sRGB (`renderer.init`,
  `setColorspace`), so the system matches them to the display as it
  does for the views of the window and for WebKit; with no color space
  the values went to the display as they were, which on a display of
  wider colors shows each color stronger than the same color in the
  rest of the window. The format stays one of plain values (not
  `_sRGB`): the shader blends in sRGB values, as CoreGraphics and WebKit
  do. The bitmaps of color glyphs (emoji) are sRGB too
  (`rasterizer_set_scale`), so an emoji is matched once, as it is drawn.
  Mixed colors follow WebKit: an experiment with WebKit's own pixels (an
  off-screen web view, 270 rectangles of `color-mix` values and fill
  opacities, `BENCHMARKS.md`) showed that it rounds a mixed color to 8
  bits for a solid fill, and that a fill with an opacity is made from
  the mixed color before that step (`round(c × a) + round(back × (1 −
  a8/255))`). So the SVG gets the `color-mix` expression, not a color of
  8 bits that the extension made (which made a group at half opacity
  one level lighter, 246 for 245).
- **One pull request for one line of work.** Do not stack branches for
  parts of the same change. Since 2026-11-23 the first pull request (#665)
  is the base, and each later line of work is a pull request stacked on
  the one before it.
- **The layout of a formula of math is a library, not code of the
  core** (2026-12-01). The maintainer wanted formulas with no web view
  ("im trying to avoid webview") and has readers who are students
  with many formulas, so coverage counts from the first day. A port of
  the layout of KaTeX to Odin is not the size of the SVG player: KaTeX
  is about 18,000 lines with no data, and a formula has no second path
  as a picture has (the system draws an SVG that the core refuses).
  The library is RaTeX (the layout of KaTeX in Rust) at one commit,
  behind a wrapper of this repository (`pkg/ratex/src/lib.rs`) and one
  package (`formula`); the built library is in the repository, so a
  build needs no Rust. If Rust is a burden later, the inside of
  `formula.layout` can be other code: the rest of the core sees only
  `formula.Formula`. What the web renderer shows not is no gap ("if it
  doesnt hanlde on web version we can sfealy ignore it"): the gaps are
  in `pkg/ratex/README.md`.
- **A formula is an object of the text, and its source at the caret**
  (2026-12-01). As an image, it is one character (`document.OBJECT`)
  with a `Target` (`math`, its LaTeX in `address`, its source in
  `alt`, which a reader copies). Not as an image: its two marks are a
  `Pair` with `whole`, so a caret at it shows the "$" as marks and the
  LaTeX in the style of code, which is what the web editor does and
  what a writer of formulas needs. A fenced block of `math` is a
  paragraph with that object, and the code block that it is while the
  caret is in it (`Block.formula`: two shapes, parsed again as a block
  of HTML is). One "$" with a blank on its inner side is no mark
  (`pkg/md4c/math-flanks.patch`), as in the web renderer.
- **A copy in Edit Mode is the Markdown source of the selection**
  (2026-12-01, the maintainer's choice; `document/copy.odin`,
  `mdcore_selection_source`). Read mode copies as the web reader does
  (the next Decision, "A copy in Read mode"). The web editor (CodeMirror) has
  no copy of its own: its selection is a range of the source, and a
  copy writes the bytes of that range as one plain-text type
  (`text/plain`, nothing else), so a Copy in native Edit Mode writes
  one plain-text type too. The native selection is two addresses of
  the text that shows, so the core says which bytes of the source they
  select:
  1. Each end is at the source of the character beside it: the start
     at the first byte of the first selected character, the end after
     the last byte of the last one. A mark that is not between two
     selected characters is not in the copy ("bo" of "**bold**" is
     "bo"); each mark, list mark, quote mark, and line of a table
     between them is ("a **bo", "oted\n> mo", "b |\n| - | - |\n| 1").
  2. An element whose text is all selected comes with its marks:
     "**bold**", "[docs](http://x.y)", "`make`", "[^a]" for the number
     of a footnote, "$a+b$" for a formula (an image is one character
     with all of its source in any case). Not while its marks show at
     the caret (a selection that Shift made from there): then the
     reader sees the marks that are selected. The web editor's mouse
     selection of a word in bold text has no marks (its two ends are in
     the text node of the word); this rule takes them, because a copy
     of the whole thing that has a style is the copy of the style too,
     and a paste of it in the editor gives the same text.
  3. A block whose text is all selected, at an end of the selection,
     comes with all of its lines: "# Title", "- [ ] task",
     "> quoted\n> more", the fences of code, the line under a heading,
     all the rows of a table, "[^a]: Note.". An end at the start of
     the text of a block selects nothing of it: the copy ends with the
     line breaks before the block (no "- " of it).
  4. A selection of all of the text (Select All) copies all of the
     source: front matter, a rule or HTML before the first text,
     definitions of links and the last line break after the last one
     (not a byte order mark). So Select All copies the file, as in the
     web editor. Not for one end alone: the web reader takes the start
     of the source for a selection from the start of its page, and a
     first form here did too, but then a copy of the first heading in
     Edit Mode had the front matter, which the web editor does not give
     for that line.

  Cut in Edit Mode takes the selection out as Delete does and puts the
  bytes that went on the pasteboard (`mdcore_deleted_text`, the same as
  Control-K), so the pasteboard has what left the document. Where a
  delete takes another range than a copy, the two differ: a delete
  keeps the marks of a style that keeps text ("bo" of "**bold**" cuts
  "bo" and leaves "**ld**", and a paste of "bo" at the caret is then
  outside of the bold text), and it keeps the kind of the first block. Read
  mode has Copy as Plain Text of the Edit menu (the item of the web
  reader), with the text of the page; it is off in Edit Mode, as in the
  web editor.
- **A selection over two cells of a table selects cells** (2026-12-05,
  the maintainer's choice, from a picture of the look). The two ends
  of a selection in two cells of one table select the rectangle of
  cells that the two cells are the corners of, not the text between
  them in reading order (`document.selected_cells`). The page draws
  one box over them: a light tint of the accent color of the system
  (`mdcore_style.selection_edge`), which the lines of the table show
  through, and a line of that color. A corner of the box at a corner
  of the table has the radius of the frame of the table
  (`TABLE_RADIUS`; the table has that frame since the same day), and
  each other corner a small one (`CELLS_RADIUS`): the quad of a
  rectangle has a second radius for some of its corners (`uvsize`).
  The box is one pixel out of the lines of the grid around the cells
  (`CELLS_OUTSET`), and its line is that much wider than a grid line,
  so it is over all of them. A line of the grid that goes on past a
  corner of the box (the frame) goes into its curve, and a corner at
  a corner of the table goes round the frame on the same center.
  First tries, not kept: a box on the grid lines showed the frame line
  as a square corner next to the curve; a square of the page color
  under each corner hid that, but cut the frame line (a gap). No
  highlight of text in the cells
  (`layout.cells_quads`, on the lines of the grid of the table,
  `Decor_Kind.Grid`). A selection that comes into a table from
  outside it shows whole rows in the box (`document.table_selection`).
  A copy of cells, in the two modes: a Markdown table with the source
  of each cell, whose header is the first selected row, with the line
  of the alignments under it (`cells_source`). Rows alone are no table
  (the maintainer saw a pasted row show as text), and the maintainer
  does not want the header of the table in a copy that does not
  select it. Down Arrow from a table that ends the document makes an
  empty paragraph below it, as from code (`code_below`). Return in a
  cell puts "<br>" at the caret, a new line in the same cell (a row is
  one line of the source; the maintainer first asked for a new row,
  then chose a line in the cell). In Edit Mode the tag is the source
  of its line break (`html_inline`), so the caret after a Return is on
  the new line, and a text that ends with a break has an empty line
  after it (`place_para`). A cell with no text has its place
  between its two pipes now (`cell_source`): a click and a caret can
  be in it. The edges of each cell come from the parser (a fourth md4c
  patch, `table-cells.patch`, kept in `Block.edges`): a scan of the
  line in the core split cells where md4c does not (a pipe in a code
  span or in a tag of raw HTML, a run of more than 32 backticks), and
  each new case of the reviews was one more rule of the parser copied.
  Copy as Plain Text: the text of the cells with a tab between two of
  a row (`cells_reader_copy`). Backspace in a table goes in steps, as
  the maintainer asked: in a cell with no text it selects the row, then
  it takes the text out of the selected cells (they stay selected),
  then it takes the rows out (`table_delete`, `cells_clear_edit`,
  `rows_delete_edit`); each step is one step of Undo. A row is never
  joined to the row before it: a delete out of a cell does nothing.
  Without the header row, the next row is the header. The caret of a
  cell with no text is in that cell (`empty_cell_caret`); before, it
  went to the top of the table.
- **A copy in Read mode is the copy of the web reader** (2026-12-02,
  the maintainer's choice; `document.reader_copy`,
  `mdcore_selection_reader_copy`). The web reader's Copy works with
  blocks and lines of the source (`markdownForSelection`, with the
  `data-source-line` of each block), not with marks, and native Read
  mode gives the same, as one plain-text type:
  1. A selection in one block is the text that the page shows, also for
     all of the text of bold text or a link ("bold", not "**bold**"), or
     all of the lines of the block when all of its text is selected
     ("## Title", the fences of code, all the rows of a table).
  2. A selection over two blocks or more is the source from its first
     block to its last one. The first and the last block each give all
     of their lines when all of their text is selected, and the text
     that the page shows of them when not ("ne\n- **two**\nth" for a
     selection from "ne" of "- one" to "th" of "- three"). The source
     between them is all there.
  3. An end that selects no character of its block is in the block next
     to it. The web reader, by the browser's range, takes the block of
     such an end with nothing of its text, so the copy starts or ends
     with an empty part and its line break; this is the one rule that
     is not the same, as the line break was no part of the selection.
  4. An end with no text of the page past it goes on to that end of the
     source (a rule or HTML before the first text, definitions of links
     and the last line break after the last one), as in the web reader.
     Front matter only when all of the text is selected: on the web page
     the front matter panel is text that a selection from the first
     heading does not hold, and the native panel has no selection.

  The web reader also writes HTML with the Markdown; the native page has
  no HTML of a selection, so it writes the plain text only. Copy as Plain
  Text stays the text of the page.
- **The menu of the right button is the system's** (2026-12-05, the
  maintainer asked for the items that a text view of the system has, in
  both modes). Each item is the system's own: Look Up
  (`showDefinition(for:at:)`), Translate (the Translation framework's
  `translationPresentation`, in a view of SwiftUI at the selection),
  Search With (the search service of the system, as WebKit calls it,
  named for the engine of the `NSPreferredWebServices` default), Share
  (`NSSharingServicePicker.standardShareMenuItem`), Writing Tools, Speech
  (the Edit menu's submenu, with `startSpeaking:` / `stopSpeaking:` on
  the view), and the edit and Format items of the main menu. The view is
  an `NSServicesMenuRequestor`: with that the system adds Ask Siri and
  Services by itself; a text protocol alone (`NSTextInputClient`) gives
  no item (tried in a test program), and `NSTextView` makes its Look Up,
  Translate, and Search items in its own code. Edit Mode also has the
  web editor's items (Format, the inline styles, the code blocks, Insert
  Table; `EditorBlockStyleItem` for both editors). Writing Tools needs
  an `NSWritingToolsCoordinator`: with none, AppKit shows its items off.
  The coordinator has the limited behavior (results in the system's
  panel, no animation of the page), plain-text results; Edit Mode gives
  it the source of the selection (`mdcore_selection_part`, the same text
  that Services get) and Replace goes through `mdcore_replace_part`,
  which refuses a source that changed since. The two frameworks that
  this links (AVFAudio for Speech, the Translation part of SwiftUI) add
  41 images and about 0.7 ms to a warm process start (a test program,
  mean of 15 runs).
- **A code block has the fill of a diagram's group box** (2026-12-01,
  both renderers). The maintainer chose it: #F5F5F5 on the light
  default page. It is the text 5% into the code background, at half
  opacity over the page (`MarkdownHTML.codeBlockFillCSS`, the color of
  `--pele-surface-alt`; the numbers are `diagramGroupTextPercent` and
  `codeBlockOpacity`). The card keeps its border, corners, and
  padding; inline code, tables, and alerts keep the code background.
  This is only for a theme with no code block color (the default,
  "Original"). When a preset or the user ("Code block background")
  sets one, the code block shows that color as it is, opaque, in the
  preview, the web editor, and native (`--mdp-code-block-fill` on the
  web); diagrams keep their colors.
  The core takes the fill as its own color of the style (`code_block`),
  opaque: the host makes it from the text, the code background, and
  the page with the steps of the web view (premultiplied bytes, then
  over the page; `MarkdownHTML.codeBlockFill`, which the tests cover).
  Gray pages are the same to the byte (#F5F5F5, #252525 on the dark
  default); on a colored page the web view mixes in the color space of
  the display, so one channel can be one step from the web page. A page
  color with an alpha counts as opaque: what shows through the window
  is not knowable. The fill of code in an alert is mixed over the page
  natively (#F5F5F5) and over the card of the alert on the web (about
  #F3F3F3). EPUB keeps its own code color
  (`EPUBPackage.swift`); it is not part of this rule.
- **A command of the formatting bar is one edit that the core makes
  from the marks of the parser** (2026-12-04). The bar is the bar of
  the app that the web editor has (`DocumentWindowController+FormattingBar`):
  it asks a protocol (`FormattingEditor`: the controls that the editor
  has, `exec`, the state at the caret), which the web editor and the
  native view are, and shows only the groups of controls that the
  editor names. The core has one call for a style
  (`mdcore_format_toggle`) and one for the state
  (`mdcore_format_state`). The edit (`document.format_edit`) reads no
  Markdown: each pair of marks of the block has its style from the
  parser (`Pair.style`), so "the text has the style" is "a pair of the
  style has the range in its text", for a caret anywhere in bold text
  too (the web editor looks only at the characters beside the
  selection). To set a style, the marks of the same style in the range
  go, so one text has one pair. A range that has a part of an element
  of another style is refused, and so is text in code. The change is a
  step of Undo of its own, with the rules of typed text off (as
  `edit_away`), and the text stays selected (`select_to`).
- **The card of code has no header, and the host shows the language**
  (2026-12-04, the maintainer's choice, in place of the header row of
  2026-12-03). The card of a code block has no header row and the core
  draws no label: the first line of code is `CODE_PAD` (16 points)
  below the top of the card, for code in a fence and for code by its
  indent. The padding of the card of a code block and of the card of
  an alert has the zoom of the page (2026-12-14, #827: `code_pad`,
  `alert_pad`), as the page zoom of the web view gives it. The corners
  of the cards, tables, and pictures keep their radius at each text
  size (2026-12-14, the maintainer's choice: not as the web view, which
  makes them larger with its zoom). The bar of a quote keeps its width
  too. The host shows the language of code in a fence in the pill
  of the card, before its Wrap and Copy buttons (one pill, the
  maintainer's choice of the same day over a pill of its own), by the
  name that people know ("JavaScript" for `javascript`,
  `CodeLanguageCatalog.name`). A press on the name shows the popover
  of the formatting bar with a filter and the list of the languages
  (`CodeLanguagePopover`; the list is the catalog of the app with the
  languages that only the native page colors, `CodeLanguageCatalog.
  list(with:)` of the names that `mdcore_code_language_name` gives):
  the reader takes one, or types a name that the list does not have.
  A fence with no word shows as "Plain Text", the language of code
  with no colors, and that row of the list writes `text` (the
  maintainer's choice over a row of no language); the word of the
  fence comes to the host with the card (`mdcore_code_block_at`), so
  a move of the pointer waits for nothing. In Read mode too (the maintainer's choice): the
  change is then saved at once, as a click on a task is
  (`documentChangedInReadMode`, `saveReadModeChange`); in Edit Mode it
  is saved with the other edits. The lines of a fence do not show in
  Edit Mode (the entry of 2026-11-26 in `TIMELINE.md`), so the pill is
  the place where a reader changes the language. The pill is of macOS
  26 and later, and shows while the pointer is on the block: on macOS
  15, and with no pointer on the block, the page shows no name of the
  language.
  For the host: `mdcore_code_block_at` (the card at a point, with the
  number of its block), `mdcore_code_language` (the first word of the
  line of the fence, as the source has it; NULL for code by its
  indent), `mdcore_code_language_name` (the names of the languages
  that have colors, for a list), and `mdcore_code_set_language`.
  The change is one edit of the source through the entry point of
  each change (`change_source_held`), and one step of Undo
  (`mdcore_code_set_language`, `document.language_edit`): only the
  first word of the line of the fence changes. The characters of the
  fence and their number, the indent, the marks of a quote and of a
  list item, and what comes after the word stay. The source keeps the
  name as it is given. The empty name takes the word out (with the
  spaces before it when the line ends there). When more words come
  after it, the first of them is the language then, because that is
  how the parser reads the line. A name with white space or a control
  character is refused, one with "`" after a fence of "`" (the parser
  reads such a line as no fence), and one that starts with the
  character of its fence ("~json" right after "~~~" is a fence of
  four, which the three that close the code do not close): the call
  returns false with no change. The call is not a command
  of the keys (`command`): the caret is not where the text goes, and
  the rules of a fence that was typed (`typed_fence`) are not for a
  fence that was there. It is the change of a control of the host
  away from the caret, as the ones of the popover of an image
  (`edit_away` in `mdcore.odin`, for `mdcore_set_image`,
  `mdcore_remove_image`, and this call): a step of Undo of its own,
  with the caret and the selection kept, and the host puts no
  `mdcore_end_undo_group` around it.
  The block is another one for a layout after it (`layout_equal`
  compares the language), so the change has it in its range,
  `code_colors_moved` takes its runs out, and the layout asks for the
  runs of the new language
  (`test_another_language_of_the_same_code_gives_new_runs`). The block
  keeps its number for the host (its part and its start in the part),
  so the pills hold a number that is still true.
- **The line around a card is made from the card on the pixels**
  (2026-12-01). The card of a code block, the card of the source of a
  block of HTML, and inline code are one record each, with the color
  of their line (`Decor.edge`). The display puts the fill on its whole
  pixels and makes the line as that rectangle with half a point more on
  each side, in whole pixels and one at least (`edged_quads`); the
  corners of the line are the ones of the fill with the line around
  them. Before, the line was a second record half a point larger, and
  each record went to its own pixels: at 1x the two met at one pixel on
  two sides, and the fill hid the line there (the maintainer measured
  a line on the top and the right only, in dark and light). Do not
  draw a line around a box as a second, larger record.
  The frame of a figure is the same record with a clear fill (only the
  ring of the line out of the fill is drawn then, so it does not tint
  a fill that is not all color), and the line is `EDGE` points of the
  page: with a zoom it is that much wider, as on a web page, for the
  card too (2026-12-02, merge of main into the diagrams; before, the
  frame was a `.Ring` record of half a point that the shader drew as a
  half-pixel line at 1x). A decoration stays 32 bytes: the color of
  the line shares its place with `to_baseline` (a mark has no line).
- **The widths of columns that the reader sets are of the view**
  (2026-12-10, `layout/table_columns.odin`). A drag of the right edge
  of a column, in each row of the table (first only in the header; the
  maintainer asked for all rows), gives the column a width
  (`mdcore_table_edge_at`, `mdcore_table_set_column`; a double click:
  `mdcore_table_fit_column`), as on the web page. At the first drag each
  column of the table gets the width that it has, so only the column of
  the drag changes, and `table_widths` reads no cell for such a table.
  The widths are kept in the layout by the key of the table, as parts
  of the size of the text of the body, so a zoom keeps them; the
  document and its file know nothing of them (the web page forgets
  them at each new render, and Markdown has no place for a width). The
  host does the drag: the core says where an edge is and what the
  pointer shows there (`MDCORE_POINTER_COLUMN`), and draws the edge at
  the pointer as a line in the accent color (`mdcore_table_edge_show`;
  the maintainer chose the color and that it shows at a hover too).
- **A table that is too wide scrolls sideways, and is not squeezed**
  (2026-12-10, `layout/table_columns.odin`; the maintainer asked for
  it, with a recording of another app). Before, each column of such a
  table got narrower by the same part, and a column of one short word
  broke in the middle of the word. Now only the columns wider than
  `TABLE_COLUMN_MOST` get narrower, down to that, and what is still too
  wide scrolls. The scroll is the one of code blocks: the box has how
  far the table is left (`Box.code_x`), all of its lines and of the
  records of its frame are that much left (so clicks, the selection,
  the caret, Find, and the edges of columns need nothing more), and the
  host has its scroll view on it (`mdcore_scrolling_codes`,
  `mdcore_code_scroll_to`). Its place for the host is all of the width
  of the view, so nothing is cut, and the scroll bar is below the
  table. Only a table of the page itself: Open work.
- **A table shapes only the cells that it must** (2026-12-04,
  `layout/tables.odin`, `text.Widths` in `text/coretext_darwin.odin`).
  The time of a table is the shaping of its cells by the text system,
  not code of the core, so the way to less time is fewer shaped cells.
  The rules; the comments of the two files have the measures behind
  each number, and the entry of 2026-12-04 has what was tried.
  - A cell is measured with no shaping where that gives the width of
    its shaped text (`text.Widths`; its comment has the measures and
    where each rule failed). Three kinds of numbers, each shaped one
    time for a font: a character and a pair of two; a contextual
    character (one that is another glyph between two others) between
    each two characters; a word that has no sum of these, as a whole
    (`text.Word`). The number of shaped texts of the widths step must
    grow with what differs in the characters and the words, not with
    the rows (`tables_test.odin` counts them, `text.shaped_texts`), up
    to the words that a font keeps: a table with more words of the
    third kind than `WORDS_MOST` shapes a word again after the words
    of the font were cleared.
    Not the sum of the advances of the glyphs, which is another
    number. Shaped as a cell: what `widths_measure` refuses, a cell of
    more than `TABLE_CELL_MOST` bytes, each cell of a table with a
    picture.
  - The width of a column is of shaped text, and the sums are checked
    by a sample: the widest cells of each column that were measured
    (`TABLE_CHECKED`, the ones with the largest sums that differ) are
    shaped, and the width of the column is of their shaped text. A
    shaped cell that is more than `TABLE_TOLERANCE` from its sum takes
    the trust from its fonts (`text.widths_distrust`), and the widths
    are made again with the text of those fonts shaped. The other
    measured cells of a column are not shaped for it: a cell whose sum
    is wrong by more than the point of room of a column, in a font
    that the sample found no fault in, would go into its padding. A
    column that is a hair too narrow gives a cell a second line.
  - A cell of plain text has its line records with no shaping
    (`place_unshaped`): one line when it fits in its column, the lines
    of its words when not and its text is words with one space between
    them (`text.widths_breaks_known`). `shaped_line` shapes such a line
    the first time and puts it where the alignment of its text
    (`Para.align`) has a line of that width.
  - The rows are laid out in steps (`place_table`), and the table is
    the block in progress of its part, as a long code block is
    (`Part.next` is its next row). The part keeps what the next step
    needs (`Part.table`: the widths of the columns, and the cells that
    were shaped for them). The frame of the table is the first records
    of its box and grows with its rows (`table_frame`), as the card of
    a code block does.
  - A table of fewer than `TABLE_FEW` cells measures nothing: it is
    laid out in one step, each cell shaped one time, as each table was
    before. The widths of a font cost more than its cells.
  `Layout.cells` says which tables measure their cells; a test sets it
  to compare the two ways for one table (`tables_test.odin`).
- The background of inline code (user decisions, 2026-12-06): as high
  as its text, not as the line, with the text in its middle
  (`CODE_SPAN_ABOVE`, `CODE_SPAN_BELOW`, from the baseline); the same
  room between the ink of the text and the box at its two sides; a
  border of the color of the lines of a table. The backticks that show
  at the caret are inside the box and stand against the code
  (`code_group`), and the caret in the code is as high as the box
  (`caret_code_box`). The room at the sides is kern in the line
  (`text.Run.after`), so text typed after the code does not go into
  the box; CoreText gives the place of a caret in the middle of that
  kern, and `decorate_line` takes the edges of the box from that.
  `CODE_SPAN_ABOVE` is the cap height of the system monospaced font,
  written in: a theme with another code font has its text a little off
  the middle of the box.
- **An edit in a table touches its rows, not the table** (2026-12-06,
  `layout.remake_rows`, `document.compare_rows`). A table can be one
  block of 20,000 rows, so "a change is a block" made each key in it
  cost the whole table. A change of one table to a table of the same
  shape says how many rows are the same at its start and at its end
  (`Change.rows_head`, `rows_tail`), and the layout keeps the records
  of those rows and lays out the rows between, as the rows of a table
  in progress are laid out; the records below move, as the blocks
  below a changed block do (`cut_work`, `put_below`, shared with
  `remake_blocks`). Only where the result is the records of a new
  layout: the widths of the columns are the same (the frame says
  what they were), the header did not change, and the table measures
  its cells. Each other change lays out the block again. The tests
  compare the records after random edits with a new layout of the
  same text (`tables_test.odin`).
  An edit in the body rows of a table parses only those rows
  (`prepare_rows` in `document/change.odin`, with the helpers of
  `document/rows.odin`): each row of a table is one
  line, and its cells are of that line only, so the header, the line
  of the alignments, and the edited lines parse alone as a table with
  the cells of those rows, which take the place of the old ones in
  the block (`commit_rows`). Only where a line is read the same alone:
  the table is in no list, no quote, and no HTML that a tag before it
  opened (`Block.inside`); each edited line, before and after the
  edit, starts with a bar and has no bracket (a link of a definition or a footnote of the rest
  of the document), no "<" there or in the rows above (raw HTML can
  reach past its line: a link that a row opens is in the rows below),
  and no carriage return; the document has no footnotes, and the table
  with the new rows keeps no more cells than a parse of all of it.
  Each other edit takes the path it took before: a parse of a piece,
  or of all of the source (`prepare`). The tests compare the document after
  random edits with a parse of all of the new source
  (`change_test.odin`).
  The map of the caret in such a table is of its row and the row
  before it (`caret_map`, `cell_map`): an offset at the bar that starts
  a row is the end of the cell before it, in the row before. Where the
  cells of the two rows are empty, the place of the caret is a cell
  further up: a map that has no place at or before the offset gives
  way to the map of all of the table. The map
  says what it covers (`Map_Cover`); the editor makes a new one for a
  caret in another row, and `replace_range` makes a map of all of the
  table for a range from one cell to another (`Held.cover`). A test
  compares the map of each row with the one of all of the table for
  each offset of the row, with the marks shown and not.
- **A block knows its containers, from the outer one in** (2026-12-07,
  with the maintainer's word, before alerts). The quotes and the items
  of lists that a block is in are in its shape: their kinds in order
  (`Shape.nest`, three bits for each level, 21 levels, since
  `<details>` on 2026-12-17; two bits and 32 before), how many of the
  inner ones start at it (`opens`), and how many end at it (`closes`).
  The parser sets them (`nest_push`, `nest_close`, `add_block`). Not a
  list of containers in the document with a number in each block, which
  the open work said: a parse of a piece starts only where no
  container is open or at the first block of one (`starts_piece`), so
  the containers of a piece are whole and its blocks carry all of them;
  a list beside the blocks would need its numbers moved for each edit,
  and the compare of two blocks (`layout_equal`) sees a change of a
  container in the shape. The two counts (`list_depth`, `quote_depth`)
  stay for the code that reads them. A quote has one bar: the bar of a
  block that goes on in a quote reaches up through the space above the
  block (`Layout.gap`), and its corners are round only where the quote
  starts and ends (`Decor_Kind.Bar`); the display draws the bars of
  the first box below the view, which reach into it. Each bar is where
  its quote starts inside the containers around it, so a list in a
  quote has the bar at the left of its items.

- **Alerts are a container with a title block** (2026-12-07). The
  parser copy reads the tag (`alert-tags.patch`): the line of the tag is
  the first block of the alert, a header of level 0 whose text is the
  title, so the tag is the mark of its line, as the "#" of a heading is.
  The core makes it a paragraph with `Marker.Alert` (its kind and fold
  mark in `number`, `alert_of`), and the alert a container of its own
  kind (`Nest_Kind.Alert`) that counts in `quote_depth`, as its marks in
  the source are the marks of a quote. Its look is not the one of a
  quote (`quoted`): a card at the sides of its blocks (`nest_x`), one
  slice for each block (`Decor_Kind.Card`), drawn as the bars of a quote
  are, from `opens` and `closes`, first in its box. The title has the
  icon of its kind (`Decor_Kind.Icon`: GitHub's icons of the web page,
  drawn as shapes of the gray atlas) and its color (`Style.alert`, the
  web page's colors from the host); with no title of its own, the type
  shows (`alert_default_title`), as the number of a list item does.
- **A closed alert is blocks with no height, and a slide is of the
  frame, not of the layout** (2026-12-09, `layout/folds.odin`). An alert
  with a fold mark has a chevron after its title and folds in Read mode
  (`Layout.unfolded` is true in an editor, where each alert is open and
  its tag shows at the caret as the mark of a heading does). What the
  reader did is a map from the title block to open or closed
  (`Layout.folds`), only for what differs from the mark; it follows a
  change of the document (`folds_moved`) and goes with the document.
  A block in the body of a closed alert gets an empty box
  (`block_hidden`), and the title ends the card that the last block of
  the alert ends (`shown_closes`). A change of the document of one
  block covers only that block, so the layout makes the blocks of the
  quote or alert around the change again (`folds_spread`): a title
  whose mark changed hides or shows blocks that the change did not
  reach. Find, the outline, and a footnote open the closed alerts
  around their target (`fold_reveal`).
  The slide after a click (`mdcore_fold_toggle`) makes no layout in its
  frames. The alert is open in the layout and in its state for all of
  the slide, also one that closes: it closes at the last frame
  (`fold_slide_end`), so no layout pass of a frame sees a state that
  the boxes are not of. The renderer draws the same display list in
  three bands with a scissor (`renderer.Slide`): the page above the
  body, the part of the body that shows (its text and pictures by an
  alpha, in the shader), and from the cut on the page with a larger
  scroll offset, so the hidden part of the body is skipped. A click on
  the same title in the slide turns it back from where it is. The
  chevron turns through twelve shapes of the gray atlas
  (`CHEVRON_TURNS`), chosen when the display list is made
  (`fold_turn`). Tried and removed: a title that gets smaller while the
  button is down (no control of the system does that). Each press on a
  title that folds is one on a control: the second click of a fast
  pair toggles and selects no word (`mdcore_fold_at`, the host).

### The page describes itself for accessibility (2026-12-16)

The first step for VoiceOver with the native renderer: calls of the core
that describe the page (`src/describe.odin`, `document/describe.odin`,
`layout/describe.odin`, the header's "The page for a reader who does not
see it"). The host makes its accessibility tree from them; the core
knows no platform. The app's native page uses them in Read mode
(`PageAccessibility.swift`, below).

- The text of a block for these calls is the text that the layout has,
  with U+FFFC for an image and a formula, and the items of
  `mdcore_block_inlines` say what each one is (the alternative text, the
  LaTeX). The core gives no text with those put in: then the offsets of
  the text, of `mdcore_block_range_rects`, and of `mdcore_place_at`
  would be of two texts. A host puts the words in when it makes its
  string, in the same pass that makes the UTF-16 offsets.
- A text is addressed as a caret is (`document.text_at`): cell 0 for a
  block that is no table. Only a frame takes -1, for all of a table.
- The frames never lay out: a block with no records has a frame from
  the estimated heights of its part (`exact` false). A host that needs
  many asks `mdcore_block_frames`, one walk of each part; a call for
  each block adds the estimates before it again (Numbers).
- `mdcore_block_lay_out` lays out the part of a block with the text at
  the reader's view kept where it is: `layout.lay_out_block` takes the
  height of the view as its anchor (`view`). Without it, the block's
  own part stays in place, and the text of the view moved by all that
  a part above it grew (240 points in the test). The figure calls
  (`figure_lay_out`) had the same jump for a figure above the view, and
  take the view too now. It opens no closed alert, as `block_top` does.
- The calls hold the state as each other call does (`hold`). The parse
  of the rest of a large document runs with `source_lock` only, so they
  do not wait for it; they describe the part that is there, and the
  revision goes up when the rest comes.
- `Document.revision` goes up with each change of the blocks or their
  texts (`document.changed`: `commit`, `reveal_block`, `set_task_done`,
  `take_line_breaks`). A host matches its old elements to the new ones
  by kind and source start; the core has no stable block ids for this.
- A figure is `Figure` while its drawing did not fail
  (`layout.figure_shows`, which makes no figure): one that failed shows
  as its code, and is `Code`. A formula that stands alone is one rule
  for the page and for the kind (`document.formula_alone`).
- What an accessibility client of AppKit does with such elements
  (a test program with 10,000 `NSAccessibilityElement`s and a client
  that reads them through `AXUIElement`, 2026-12-16, macOS 27.2): the
  role `AXHeading` gives the role description "heading" and the level
  as the value; `accessibilityCustomRotors` show as `AXCustomRotors`
  (a heading rotor is type 4); custom actions show in the names of the
  actions; `AXScrollToVisible` reaches an element only through
  `accessibilityPerformAction(_:)` (the constant is in the SDK from
  macOS 26); the system search for headings
  (`AXUIElementsForSearchPredicate`) is not there for such a tree. All
  10,000 children came in 10 ms, and role, value, and frame of all of
  them in 450 ms. AppKit asks `accessibilityChildren` again for each
  query: the host keeps the array. On the SDK of macOS 27,
  `NSAccessibilityElement` does not conform to
  `NSAccessibilityElementProtocol` by itself; a subclass declares it and
  gives `accessibilityIdentifier`. What VoiceOver says, and if it sends
  the scroll when its cursor comes to an element, needs a person with
  VoiceOver: not checked.
- `mdcore_block_info` has what the host would otherwise guess: `name`
  is the name that the page shows for a block (the language of code, the
  title of an alert, its own or the type of its tag:
  `document.alert_title`, which the layout's marker uses too), and
  `line` is the source line of a task's "[ ]", which
  `mdcore_set_task_checked` takes.
- `mdcore_document_revision` counts an alert that opens or closes too
  (`Layout.fold_changes`): which blocks are `hidden` is part of what
  `mdcore_blocks` says, and a host makes its tree again for it.
- `mdcore_block_line_starts` gives the lines of a text from the layout's
  line records, and the start after each line break (an empty line of
  code has no record). A host that guesses them from
  `mdcore_block_range_rects` and `mdcore_place_at` gets a text from right
  to left wrong: the left edge of its line is not its start.

The host's tree (`md-preview/Features/NativeRenderer/PageAccessibility.swift`,
2026-12-16):

- The page view is the one element that AppKit knows (role group,
  "Document", with the heading rotor). Its children are made when a
  client first asks, and made again when a client asks after the
  document revision changed. A new layout only posts
  `layoutChanged`, once a run-loop turn and only while VoiceOver is
  on: a key in Edit Mode makes no tree.
- Containers come from `nest`/`depth`/`opens`: a quote is a group
  ("quote"), a list item a group in a list (an item goes into the list
  right before it when that has the same kind), an alert a group named
  by its title (its title block has no element). The links and images
  of the title are the alert's first children; a closed alert has only
  those, as the page shows no body.
- A block is a heading (AXHeading, level as value), text that reads by
  line and word (a paragraph, the lines of code in a group named by its
  language), a table (below), an image (a figure by its
  language, a formula by its LaTeX), or a check box (a task, which a
  press checks through the same path as a click on its box). A rule has
  none.
- The text that a client reads puts the words of an image (its
  alternative text, else its file name) and of a formula (its LaTeX)
  where the core has U+FFFC, and maps the client's UTF-16 offsets to the
  core's bytes (`SpokenText`), for headings and cells too. A range of a
  client that ends in the words of an item has all of the item. The lines
  come from `mdcore_block_line_starts`, kept until the layout revision
  changes (a window of another width wraps the text in another way).
- A list goes on only when the block before is in one of its items: a
  rule between two lists makes two lists, though it has no element.
- A text with items (`has_items`) has children, made when a client asks:
  a link (one for its parts of other styles, named by its text, its
  address as `URL` when it has a scheme; a press is a click in Read
  mode), a footnote number ("Footnote 1", the note's text as help; a
  press goes to the note), a picture (its words). A formula in a text is
  its words in the text. A formula block is an image with the role
  description "math", a diagram one with "diagram".
- A press on an alert that folds opens or closes it at once
  (`mdcore_fold_toggle_block`, the block form of the click's
  `mdcore_fold_toggle`), and the tree is made again in the press, so the
  client reads its new state and blocks right after.
- A table is an `AXTable`: its rows are its children, its columns are
  made when a client asks, its first row is the header, and a row makes
  its cells (each with a text that reads) when a client asks for them,
  so a long table costs one element a row until then. A cell's frame
  follows the table that scrolls sideways (its decor has the scroll),
  and a client that goes to a cell out of the width of the text moves
  the table as a caret does (`mdcore_block_reveal_cell`, the same rule
  as `table_reveal`: `table_reveal_span`). A link in a cell moves the
  table to the link, not to its cell: a cell wider than the text shows
  from its left edge.
- Rotors: headings, links (with footnote numbers), pictures, lists,
  tables. Each
  has the elements of the tree in page order, made on the first search
  after a change; a search goes from the place of the current item
  (block, then byte in its text).
- A block element stays the same object through a change that keeps its
  kind and its source start (so the cursor of a client stays on a task
  that was checked). The elements of links and pictures in a text are
  made again after each change. A press of a task or an alert first
  makes the tree again, and fails for an element that it no longer has.
- `markdown-core/tests/axdump.swift` prints the tree of a running app
  (`swift markdown-core/tests/axdump.swift <pid> [--frames]`). A window
  on another Space is not in `AXWindows`: the tool reads `AXMainWindow`.

Edit Mode (2026-12-17, `SourceAccessibility` in the same file): the page
view is a text area (`AXTextArea`) of the Markdown source, marks and all,
and has no tree. The view's `accessibilityFocusedUIElement` gives it, as
the view, not the page, is the first responder.

- Why the source and not the shown text: the caret and each edit are
  source offsets already, and the shown text changes under the caret
  (marks show and hide), so its offsets move while the reader types. A
  reader who edits Markdown hears the marks, as in a text editor. So the
  two modes differ for a client on purpose.
- The calls: `mdcore_selection_range`, `mdcore_select_range`,
  `mdcore_source_rects`, `mdcore_source_at`, `mdcore_source_revision`.
  The range that a client reads is the range that a copy in Edit Mode
  takes (`document.copy_range`, "A copy in Edit Mode"): part of bold
  text reads with no marks, bold text that is all selected with its
  "**", Select All as all of the source. So a range that a client sets
  can read back larger. `selection_offsets` (where text goes) is not
  used: it puts the "**" before selected bold text in also when only a
  part is selected. Source text that does not show (a fence line, marks
  away from the caret) has the rectangle of a caret at the text nearest
  to it.
- With the view of the source on (`mdcore_set_source_mode`) the text
  area is the same one: the four calls use its caret, its selection
  (raw bytes, no copy rule), and its rows.
- The text is made again only when `mdcore_source_revision` changes
  (an edit, a new text, a task), not with `mdcore_document_revision`,
  which also changes with the marks at the caret and a picture that
  loads. The notices compare the core's byte offsets and that count, so
  a key makes no copy of the text when no client reads it.
- A line is a line of the source, counted in Swift from the source (one
  pass when a client first asks for a line of a new text, in the UTF-16
  offsets that the client counts in). A paragraph that wraps is
  one line: lines of the page would need a layout of every block before
  the caret to be numbered. Up and Down in a wrapped paragraph then
  keep the line number; what VoiceOver says for them is not checked.
- Notices: `valueChanged` after an edit and `selectedTextChanged` after
  a move, once in a run-loop turn, only after a client read the text.
  Entering or leaving Edit Mode posts `focusedUIElementChanged` while
  VoiceOver is on, as the page is another kind of element then.
- Rotors in Edit Mode: headings (by their text) and tables (by their
  header line), as ranges of the source from `line_start` (the first
  block's `source_start` is 0, before front matter) to `source_end`. The
  items are made again when `mdcore_document_revision` changes: raw HTML
  at the caret is one block with the HTML after it, with no change of
  the source. A line ends with LF, CR LF, or a CR alone. Links and pictures have no source range in `mdcore_block_inlines`, so
  they have no rotor here yet.

### Quick Look previews use the native page (2026-12-15)

With the renderer setting on native, the Quick Look extension shows a
preview in `NativeRendererView`, not in a web view. The setting is in
the app group, which the extension reads (`RendererSetting`; the app
moves an older value at its launch). No Metal device, or the setting on
web: the web page, as before, and the web view is made only then.

- The page of a preview only shows. It has no owner that saves, so the
  view gives no table menus and no language list, and a task box is
  off. The view decides this from its callbacks
  (`documentChangedInReadMode`, `taskCheckboxToggled`), not from a flag.
- The parts of the app around the page (items of the menu bar, the
  window of a table, the window of a diagram) are behind
  `NativeRendererAppParts`, which `AppDelegate` gives. The extension has
  none, so Expand Table and the window button of a diagram do not show.
- A window of the extension is in another process and never reports
  that it shows: `windowIsInAnotherProcess`.
- The system gives a Quick Look extension no network, also with the
  entitlement (`deny network-outbound`). The pictures of the web load in
  an XPC service of the extension, `quick-look-web-pictures`, with a
  sandbox of its own: network, no files. The view takes the loader as a
  parameter (`webPictureLoader`); the app loads in its own process. A
  hidden web view for the loads was refused by the maintainer.
- The extension compiles the whole view, with its editor. A split of
  the view into a reader and the editor parts is open work.

### Paper is a layout of all of the document (2026-12-16)

Print and export under the native renderer draw the records of the
layout into a CoreGraphics context, page by page: real text, vector
shapes. Not a hidden web view (refused), and not pictures of Metal
frames (no text to select or find, large files). The plan of the
steps is the stack that starts with `feature/native-print-surface`.

- A renderer with no surface (`mdcore_create(NULL)`) lays out and
  makes no GPU object: the renderer backend does nothing with no layer
  (`renderer.has_surface`), and `mdcore_draw`, the pixels of pictures,
  and the draw of figures do nothing. This is the small form of the
  open-work item "a view cannot exist without a surface"; the `view`
  package stays open.
- Paper is a style (`Style.paper`, the height of the printable area of a
  page): a table never scrolls sideways, code wraps, each alert shows
  open, and a picture or a figure is no higher than a page, down to a
  whole point (`paper_height`), because each page shows whole lines.
  Read mode and paper differ for alerts: a closed alert on paper would
  hide its text with no way to open it (the maintainer can still
  decide that paper keeps the reader's folds).
- A table on paper gets column widths of its own (`paper_table`,
  2026-12-17), as the web path's `ExportTableLayout`: a column gets at
  least the width of its widest word, so no word breaks, and the rest
  of the room goes to the columns for what they need more. When the
  widest words do not fit (16 to 40 columns), the table is laid out at
  those widths and then made smaller as one piece to the width of the
  room (`paper_table_scale`): its records in the layout, so pages and
  the boxes after it have its smaller height, and the steps of its
  lines when they are drawn (`Box.scale`; a `text.Line` keeps the
  size it was shaped at, and the drawer draws it smaller). The text
  around it keeps its size. A word wider than the room alone (an
  address) breaks in its cell, and the table keeps the size of its
  text. The widest word of a cell of plain words comes from the
  numbers of its bytes, at the breaks of `text.widths_break`; of each
  other cell, from the text system's breaks
  (`text.paragraph_least_width`), which shapes it.
- Paper is laid out from the top to the end (`lay_out_all`,
  `mdcore_paper_lay_out`), the one place where the full document is:
  each page needs its final heights. A host does it off the main
  thread, and answers the sizes of pictures until the call says true.
- Pages are slices of the one layout, not a new layout for each page
  (`paper_pages`). Each rule is a band that a cut does not go through,
  in two levels: never through a record that cannot be cut (lines, rows
  of tables, drawings of figures, rows of the panel); and, when the page
  above keeps something, not through a block shorter than a third of a
  page, the top of a block down to its first line, or a heading or a
  rule down to the first of these of the block after it. No rule moves
  the cut again after another. A record that crosses a cut is drawn on
  both pages; the empty space at a cut is on no page. No widows and
  orphans work, and no header row again on the next page of a table
  (the web path has neither).
- Text in a PDF (a test of 2026-12-16 with PDFKit): a CTRun drawn whole
  (`CTRunDraw` with an empty range) or a CTLine drawn gives the right
  text; a part of a run (`CTRunDraw` with a range of glyphs) gives text
  of other places of the string ("Oﬃce afficfiaff"), and glyphs drawn
  with no string (`CTFontDrawGlyphs`) lose letters. So paper draws whole
  runs, and its paragraphs split the runs where the color changes (an
  attribute with the number of the color: the shapes stay the same but
  for a ligature across the change, 0.04 pt in a line of 419 pt).
- The core draws a page (`layout.paper_page_ops`, then
  `renderer.paper_draw`, `mdcore_paper_draw`) into the context that the
  host gives: fills, the shapes of icons and formulas, glyphs, lines of
  text, and figures as vector paths (`svg.draw_into`; one with a mask as
  pixels at three times its size, because a mask of the SVG drawer is a
  bitmap). The host draws the pictures of images (`mdcore_paper_images`)
  and the boxes of tasks (`mdcore_tasks`), as on screen, and the
  background. Traps that the PDF tests found: the text of paper takes
  the fill color of the context (`kCTForegroundColorFromContext`), or
  each run is black; the text matrix and the text position are no part
  of the saved state; the run of an object (a formula, a picture) is not
  drawn, or a PDF has U+FFFC in its text; the text of a line comes
  before the steps of its objects, or PDFKit puts a formula's glyphs at
  the start of the line; a drawing of the SVG package has working memory
  of its own (`Svg.scratch`), because each call frees its working memory
  at its end and once freed the rest of the page; an alert is one fill
  on paper (its pieces in each box are joined, an alert in an alert is a
  card of its own), drawn before all text; a record is drawn on a page
  only when its own rectangle is on it, or the edge of a box that starts
  at the cut, and the text of a figure under the clip, are on the page
  above too.
- Print of a native page (`md-preview/Features/NativeRenderer/Paper`):
  a `NativePaperSession` has a context with no surface, the text of the
  page (unsaved changes too), and the page's store of pictures. Print
  gives the page of "PDF Document" (below), but always in the light
  appearance (a dark page costs a printer much ink; the maintainer's
  choice): the maintainer asked for a print 1:1 with the window, with
  its line breaks, so the panel has no
  Font Size and no Scale (the window's text size and the paper set
  them), and no pane of its own. With no pane to wait for a layout, the
  page view lays the document out again on the main thread when the
  preview asks for the pages of another paper (`layOutNow`: the sizes of
  the pictures are known, and the pictures that it has are drawn
  scaled); the print lays out once more for its paper before it prints,
  with pictures at their size. It answers the sizes
  of pictures until the layout is whole (a picture of the web waits 5 s
  at most, then has none), and reads each picture at four pixels a
  point before the panel shows: `NSView.draw` cannot wait. A check box
  of a task is the system's check box, drawn by its cell, as on screen.
  The panel is the web path's (`PaperPrintSetup`), with no pane.
- Export as PNG and HTML of a native page (2026-12-17): "PNG Image" is
  the page as the window shows it now, as the web path's PNG is: the
  window's width, text size, appearance, and column, on one long page.
  The session lays it out as paper (all of the document, alerts open,
  tables that do not scroll) at the window's width less its padding, in
  slices of 100,000 points that the image puts one below the other at
  their places, with the window's padding around them
  (`Paper(imageWidth:look:)`, `NativePaperSession.png`), at 2 pixels a
  point. "HTML Document" is the web path's pure-Swift HTML of the text
  as the reader has it now. Paper of each format shows the front matter
  as the window does, closed to its first row when the reader closed it
  (`mdcore_set_front_closed`; the plan's D2).
- Export as PDF of a native page: the Export panel of the web path
  (`ExportPanelSetup`) with its two PDF formats. "PDF Document" is
  the page as the window shows it (its appearance, the theme's colors,
  the body at 15 pt, the Margins inset), at the web path's page width
  (900) and side padding, scaled to the width of the paper; the top of
  a page has the native page's room above its first block. Each room
  between blocks is the window's: on paper the page padding is only
  not at the sides, so the room below the panel of front matter is
  there too (a test checks it). With the page's color on all of the
  paper that a print reaches: the print has no margins, and AppKit
  keeps the printer's edges (18 pt for the panel's PDF), so the session
  lays out in the paper's `imageablePageBounds`. "PDF Document (A4
  Serif)" is white A4 at 12 pt in Times New Roman, with Songti SC for
  Chinese (a cascade list), as the web path's serif stack. A PDF that
  the panel saves, from Export or from Print, is written again with
  CoreGraphics, off the main thread, with a link on each link of the
  text (`mdcore_paper_links`, read only then: an address of the web or
  mail opens, a heading of the document goes to its place, a file has
  none), an outline of the headings, and the title and authors of the
  front matter. Not PDFKit: on macOS 27 it writes the page of a target
  as a name that no page has, and drops the outline. All of the pages
  or a From–To range get all of it; a selection of pages in the panel
  gets the title and authors only.

### A book (EPUB) of a native page (2026-12-17)

The web path makes a book from a hidden web page: its DOM is the XHTML,
its pictures are captured from the page, and its formulas are KaTeX's
MathML. The native path has no web page (refused for native work), and
RaTeX gives no MathML. The maintainer's choice (decision D4 of the plan
of print and export):

- The host writes the XHTML from the calls that describe the page
  (`describe.odin`): the blocks and their containers, the text of each
  block and cell, its runs (`mdcore_block_runs`: a run for each span,
  with bits for the styles, a link, the number of a footnote, and an
  object), what a link, a picture, a formula, or a note names
  (`mdcore_block_inlines`), and the alignment of the columns of a
  table (`mdcore_table_aligns`). Not a writer of XHTML in the core:
  the host has the package of a book, the book's details from the front
  matter, the pictures (it loads them), and the rule that finds the
  place of a fragment of an address.
- A formula is a picture of SVG (`mdcore_formula_svg`): the ops that
  paper draws for it (`layout.formula_picture`, the same
  `formula_ops`), which `renderer.ops_svg` writes with the outlines of
  the glyphs (`text.glyph_svg_path`). No text and no font is in the
  file, so a reader shows the formula as the page does. Its size is in
  em of the text around it, so it grows with the reader's text.
- A diagram is a picture of pixels (`mdcore_figure_picture`): the
  drawing of paper (`renderer.figure_draw`) into a context of the host,
  at the size of the page and with the colors of the look of the
  renderer, a light one for paper. Its text is in the pixels: readers
  do not draw the text of an SVG that has no font in it alike.
  Its size is the one the page shows it at (`figure_place`): a drawing
  wider than the column is the width of the column.
- An image of raw HTML gives the size that its tag asks for
  (`mdcore_inline.width`, `height`, `width_part`), so each use of the
  same picture keeps its own size.
- Open: a glyph with no outline (a color emoji in `\text{}`) has an
  empty path in the SVG of a formula, so the book shows no emoji there.
- The app's writer (`NativePaperEPUB.swift`) lays the document out in
  a paper session of its own, with the front matter closed (its keys
  name the book; its panel is no part of the text), and writes all of
  it in one pass. It splits sections and finds the places of links as
  the web path does: a link goes through `PaperLink`, the rule of the
  PDF, so the two exports open the same addresses. Images load after
  the pass, four at a time, and each becomes a file off the main thread
  right after it loads. The book is packed with the web path's `EPUBPackage`.

## Rules for the code

- Platform code goes only in `text/*_darwin.odin`,
  `renderer/*_darwin.odin`, and `svg/*_darwin.odin`
  (`text/shape_darwin.odin` is one of the first). No CoreText,
  CoreGraphics, or Metal type anywhere else, and none in the document
  model.
- Outside the text backend, every text offset is a UTF-8 byte offset.
- A package uses only the packages before it: `base`, `extension`,
  `document`, `text`, `svg` (which uses no package of the core),
  `formula` (which uses only `base`), `layout`, `source` (which uses
  only `base` and `text`), `renderer`. `mdcore.odin` is the C API and uses all of them;
  `extensions.odin` beside it is the only file that names an extension
  (`extensions/<name>`).
- The C API in `include/mdcore.h` is the contract with hosts. A change to
  `mdcore_style` must be made in the header and in `base.Style` together;
  the two have the same fields in the same order.
- `pkg/md4c` is a copy of upstream with one change, which is also there
  as a patch file: the parser says where in the source each block starts,
  where each definition of a link is, and what each use of one counts
  for in its limit (`pkg/md4c/README.md`). Do not add another change, but for something
  that only the parser knows and that the core cannot do without.
- The document keeps its source (`Document.source`), and each block has
  its range of it (`document.block_source`): from the start of its first
  line to the start of the next block's first line, so the ranges of all
  blocks are the source. The first block of a list item or a quote
  starts at the line of their mark. An offset in a block (`Block.source`,
  `Block.task_mark`) counts from the start of its part (`Part.source`),
  and a part has the number of lines before it (`Part.line`): an edit
  then moves all that is after it with two numbers for each part. Read
  an offset through `block_start` and `task_line`, not from the field.
  The source is always
  the text of the blocks: code that changes a block in place changes the
  source too (`set_task_done`). A field of a block that a layout reads
  goes in `document.Shape` (one value) or beside the texts of `Block`
  (and in `layout_equal`); all other fields are below them, and a change
  to one of those needs no new records.
- A change to the parser or the layout comes with a unit test
  (`*_test.odin`), and `markdown-core/test.sh` must pass.
- A text of the document (`document.Text`) does not change after the
  parser made it. Its spans and its bytes are two slices of one piece
  of memory (`text_make`), and the cells of a table are a slice of
  exact size. The parser makes each text in a builder that it uses
  again for the next one (`Builder`). Do not give a block an array that
  grows: a text that changes is a new text.
- Code that reads all of a large text does it 16 bytes in a step
  (`src/document/scan.odin`, with `core:simd`), or with a procedure of
  `core:bytes` that does (`index_byte`), and has a test that compares it
  with the loop over each byte. Do not read a line to its end, or back
  to its start, for an answer that its first or last bytes give: the
  two loops that did (`empty_lines`, `end_spaces_line`) read all of the
  source one more time for a document of long lines.
- The adapter of the parser (`parse.odin`) takes text in the pieces that
  the parser gives, not in words: text goes in up to the next white
  space that becomes one space (`space_run_at`), so text with only
  single spaces is one piece, with one place in the map of a block.
- A part of the document has 59 blocks at most (`PART_BLOCKS`), the
  number that it had with the larger block of before, so that this
  change gives the numbers of the base. It is a number, not what fits
  in a size: a jump lays out a part from its top, and the part before
  it too when the one at the view is short, so another number moves the
  cost of a jump for each document (Open work).
- The source of an edit is made in the memory of the source of before
  the last edit (`Document.spare`, `next_source`), with a copy of only
  the bytes after the place where the two sources start to differ. A
  document that was edited keeps that second piece of memory, of the
  size of its source. What writes the source in place writes the same
  bytes there (`set_task_done`); a build with `-debug` checks it at each
  edit. `prepare` takes that memory from the document: nothing that a
  reader of the document reads.
- The glyphs of a line are columns (`text.Glyph_Buffer`, a `#soa`
  array) that the text system fills a run at a time, and the entry of a
  glyph in the cache is in a small table of its font
  (`Cached_Font.slots`), found with one multiplication and no hash of a
  struct. The loop of a frame over the glyphs that show
  (`display_part`) is the hottest loop of the core: no call for each
  glyph that is not inlined, no array that grows by one in it.
- Every block keeps its small records (place, line ranges and widths,
  decorations) for the full document. Only the lines near the view keep
  their shaped text, the text system's paragraph and line objects
  (`layout/window.odin`). Code that reads glyphs or a caret's x takes its
  line from `shaped_line`, which shapes it again when needed. The line
  of a table cell can be one that was never shaped (`tables.odin`): its
  width and its x are those of its shaped text but for their last
  digits until `shaped_line` gave it them. Compare such a number with a
  small room, not for the same bits.
- The caret of an editor is an offset in the source (`Ctx.caret` in
  `mdcore.odin`), because the source is what an edit changes and what a
  typed character is put into. Its address in the text of a block, for
  its place on the page, is made from the offset after each change
  (`document.address_of`); do not keep the address as the truth, or the
  caret loses its place when the text around it gets other marks. The
  text of a block is not its source (no marks, an entity as its
  character), and the way from one to the other is `src/document/map.odin`:
  made for one block when asked, by a parse of the lines around the
  block that notes where each piece of its text came from. Nothing of
  it is kept in the document. Text goes in at the end of the text
  before the caret (so it is in the marks of the character before it),
  and a character goes out with all that the source has for it. Text
  that the parser makes (the space for a line break, an empty line of
  a code block, the spaces of an indent) has no bytes of its own in the
  source: its place is what is between the pieces of text around it
  (`place_made`), so a line break in a quote is the break and the mark
  of the next line; marks of bold text beside it are no part of it. Do
  not give such a piece a place by a count from the start of what was
  parsed. A character with a backslash before it is the two bytes
  (`place_escapes`). The map is of the text that the document has: when
  the parse of the lines around the block gives another text (the limit
  of the parser for uses of definitions), the map comes from a parse of
  all of the source. A click for a caret also finds text with no line
  (`layout.caret_hit`): an empty line of a code block, an item of a
  list with nothing in it. An address with no room in the source
  for text (a table cell with no text, a block with no text and no
  space after its mark) has no place, and gets no caret.
- The ends of a selection and the place of a view are addresses
  in the document (`document.Address`: block, cell, byte), not in a
  layout. Work on the text of a range (the copied text, Select All,
  Find) reads the document (`document.text_between`) and needs no layout;
  the selection itself is a type of the document (`document.Selection`).
  Only what is drawn (the highlight on the lines that show) reads the
  records.
- The blocks of the document are in parts (`document.Part`), and the
  layout keeps its records for each part by itself (`layout.Part`). A
  height in a record (a line, a box, a decoration, a task) counts from
  the top of its part; only `Part.top` is a height of the page, and it is
  a 64-bit number. Do not put a height of the page in a record: then a
  block that gets another height is a change to each record below it.
  What must stand on a whole point or a whole pixel is put there on the
  page (`page_pixel`, `tasks_between`), not in the part, or it moves by a
  fraction when the part does.
- The layout is made where the view is, and a part that nobody looked at
  has an estimated height and no records. Code that needs records calls
  for them first (`lay_out`, `lay_out_block`) and says
  what must stay in place (the anchor): text at the anchor and below it
  keeps its height on the page, and the top of the page (`origin`) moves
  for a part above it. Do not lay out from the first block down to reach
  something, and do not read a height of the page as if it started at 0.
  Paper is the one exception (`layout.lay_out_all`, Decisions, "Paper is
  a layout of all of the document").
- The source of the document changes in one place, `change_source` in
  `mdcore.odin`: a text takes the place of a range of the source
  (`document.Edit`). A key that an editor types is that call
  (`mdcore_replace_text`), and a full text is the case where the core
  finds the range itself (`mdcore_set_markdown`, `edit_between`). Only a
  task that is set changes the source in place with no edit. Do not add
  a second way in: what comes after an edit (the place, the selection,
  the layout of the parts that changed) is there one time. A call
  that changes the source holds `source_lock` from its edit to its end,
  so an edit is of the source that is there; the parse runs with only
  that lock, which no frame takes.
- A change of the document has two forms, and the layout has one way
  for each (`layout.apply_change`). When the range of the change has
  as many blocks as before, each new block is at the place in memory
  of the block before it, no part is made again, and the layout makes
  only the records of those blocks again: it takes them out of the
  part, lays the blocks out, and moves the records below by what the
  new text is higher (`remake_blocks`). When the number of blocks is
  another one, the parts of the range are made again and have no
  records. The records of a box are next to each other in each array
  (lines, decorations, paragraphs), and a box has its range of each;
  a new kind of record needs its range in `Box` too, or it cannot be
  taken out for one block.
- An edit parses a piece of the source, not all of it (`document.prepare`,
  then `commit`). The result must be the document that a parse of all of
  the new source gives, each time; the tests compare the two for each
  of some thousand random edits, and a change to this code runs them.
  What makes a piece right:
  - It starts at a block that is in no list and no quote (or is the
    first of one): the lines before such a block do not change what it
    is. One such block earlier when the edit is in the first line of
    its block, because that line can become a part of the block before.
    Not at a block right under a definition of a link: it is the rest
    of the paragraph of the definition, and a line with a deep indent is
    a rule or text there and code with no definition before it
    (`under_def`).
  - It ends at a block start after the edit, and has two blocks more
    (`GUARD_BLOCKS`). Those two must come out as they were, at their
    place. If the edit opened something that takes the text after it (a
    code fence, a raw HTML block, a list that the next lines go into),
    they do not, and all of the source is parsed. The two are only
    compared: the document keeps its own blocks there. They show that
    they are as they were, not that the lists around them are: a list
    that the edit makes can go on in the list after it, and then later
    items have other numbers. So a block in a list is compared only
    when it is the first block of its list (`List_Start`).
  - A definition of a link changes text at any distance. The piece is
    parsed with the definitions of the rest of the document that it
    can use (the first word of the name is the first word in a pair of
    brackets of the piece), and its own definitions must come out with
    the text they had: an edit that makes, changes, or takes out a
    definition is a parse of all. The parser takes two names as one by
    rules for all of Unicode; a name with a byte that is not plain
    ASCII counts for each piece, and a piece with such a name gets each
    definition.
  - The parser has a limit for the uses of definitions that is of the
    size of the text it parses (16 times, 1 MB at most). A piece is
    right only when each of its uses had room in the limit of the
    piece, and a parse of all has room for each use of the document
    (`Document.defs_used`, which an edit adds to and takes nothing off,
    so after many edits one of them is a parse of all).
  - What a parse numbers from the start of the document is made right
    for a piece: list items get numbers after the last one of the
    document (`Document.items`), links go to the end of the list of
    links, and the limit for the cells of a table is the one of all of
    the source. That limit is of the size of the source, so an edit
    far from a very large table can give it other rows: a document
    with a table that lost rows, or whose largest table is over the
    limit of the new size, gets a parse of all. Do not end the
  layout for a new text: `document.replace` keeps the blocks at the start
  and at the end of the document that are the same for a layout at their
  address (`adopt`), and `layout.apply_change` keeps the records of each
  part that was not made again. All between the first and the last
  block that changed is made again, also a block there that did not
  change. Code that
  holds an address through a change takes its new one from
  `document.moved` (an address in the blocks that changed goes to the
  start of them; in one block that got other text, an address in the
  text that is the same before the change or after it stays in that
  text). The parse of the new text runs before the core takes
  its lock, and what is left of the two texts is freed after it. What a block says that a layout does not read (the
  line of a task, the number of a link) is not part of "the same".
- The core keeps the reader's place: the first line that the view shows
  below the strip that the host covers (`mdcore_set_top_inset`). The host
  says its scroll offset each time it changes (`mdcore_note_scroll`,
  which never waits). Each core call that ends or changes the layout
  takes the place first, from the layout that is still there
  (`take_place` in `mdcore.odin`), and a new layout of the same document
  puts it at the height of the page that it had (`restore_place`). So a
  host draws at the offset that it has after a new width or style, and
  carries no place. A new call that changes the layout calls
  `take_place` first; the host needs no new call for it. A frame does
  not take the place: the steps of a live resize would add up.
- A host gives its scroll area the top and the height of the page
  (`mdcore_page_area`), and takes the two again when
  `mdcore_layout_revision` changed. A scroll to the top or to the end of
  the document is a scroll to a fixed place (`mdcore_draw_toward`,
  `mdcore_layout_end`); a scroll by a distance is not.
- The layout changes its sums and ranges in place. `layout.check` looks
  at all of them and says what is wrong; a new test of the layout calls it
  after each change, and a build with `-debug` calls it after each `lay_out`.
- A block is reached through its part (`part.blocks[slot]`) in a loop,
  and by its number (`document.block_at`) for one block. The number of a
  block is not an identity: it will change when a block is added above
  it.
- A large new document opens in two steps (`StagedOpen`,
  `NativeRendererView.open`, `loadRest`): the core gets its first part
  and draws, and then all of the text on a thread of its own. The core
  holds its lock for the source for all of that parse, so a call that
  reads or changes the source waits there. `finishLoading` waits for
  that thread; a new entry point of the view calls it first when it
  changes the text, reads text of the document, or needs all of the
  document (the end of the page, Select All, Find, Edit Mode): a change that
  is made to the first part before that thread has the lock is lost
  with the full text, and the first part must never be the text that is
  saved (`fetchMarkdown`). Only a new document opens so; the same
  document again (`keepsScroll`) is one step. The view lets the core go
  after that thread, and nothing of the view but the core is used on
  it. The owner hears of the full document
  (`documentDidLoadRest`) and makes the outline again.
- The Swift host owns the view, the scroll position, and the events. The
  scroll bar is AppKit's: an `NSScrollView` that paints the page color,
  with the Metal layer in its document view, over the part that shows
  (`NativeRendererView.placeCanvas`). The system makes the edge under
  the toolbar and the tab bar from the content and the background of a
  scroll view only: a layer behind the scroll view showed through the
  tab bar, and a scroll view with no background has a plain header with
  no blur of the page when the tab bar shows.
- The host draws one frame for each refresh of the display, never one for
  each event. An event calls `setNeedsDraw()`, which asks the render loop
  (`NativeRenderLoop`) for a frame at the scroll offset; a newer request
  replaces one that is not drawn yet.
- The render loop's clock is a `CVDisplayLink`, and frames are drawn on
  its thread. Do not change it for a display link from AppKit
  (`NSView.displayLink`, and the ones of a window or a screen), for two
  reasons, each measured on a 120 Hz display (see Numbers). On macOS
  27.0.1 those fired 64 times a second whatever rate they were asked
  for, and `CVDisplayLink` 130. On macOS 27.2.1 they fire 120 times, but
  at the start of a refresh, before the app handles the scroll event of
  that refresh, where `CVDisplayLink` calls about 5 ms into it: a step
  of a scroll comes to the screen one refresh later with them (15 ms
  against 6.7; `BENCHMARKS.md`, "The clock of the render loop").
  `CAMetalDisplayLink` has the full rate, but most of its frames did not
  reach the screen for a window that is not in front, and its callbacks
  stopped with a transparent layer. `CVDisplayLink` is deprecated since
  macOS 15, so the build has warnings for it.
- Frames run off the main thread, and the layout that they need runs
  in them. A draw can wait for a
  drawable and can make glyph bitmaps, and on the main thread that held
  scroll events: a scroll took up to twice its time (see Numbers). Only a
  frame that must be there with the window's (the first frame, a new
  size, a new style) is drawn on the main thread itself, and goes to the
  screen with that thread's Core Animation transaction
  (`mdcore_draw_with_window`). A frame that is presented at once shows one
  step before the window's new size and before the views that AppKit
  moves; keep this frame in the transaction.
- The render loop draws nothing while such a frame waits for the end
  of the turn (`NativeRenderLoop.windowFramePending`, cleared by a run
  loop observer after the one of Core Animation), and that frame waits
  for a frame of the loop in progress (`frameLock`). A frame of the loop
  is presented at once: drawn after the main thread's frame, it would
  show first and then be covered by the older one. With two drawables
  the layer kept that order by itself; with three it does not.
- That observer is added in the turn of the frame, which can be in the
  callout of the run loop's observers (the commit of Core Animation ran
  there on older systems; on macOS 27.2 it runs from a source of the
  update cycle, stack of 2026-12-02). The run loop calls only the
  observers that it had when the callout started, and then sleeps: so
  `resumeAfterTransaction` wakes the main run loop after it adds the
  observer. macOS has no commit handler of a transaction
  (`CATransaction.addCommitHandler` is in the iOS SDK only). A refresh
  in that wait returns early only when a frame is wanted (the observer
  starts the link for it); with nothing wanted it counts as idle, so the
  link stops.
- One such frame for each turn of the main thread, at most. The frame
  holds its drawable until the transaction ends, and the layer has
  three, one of them on the screen: a third frame in the same turn
  waits the full second of the drawable timeout. A theme changed the
  colors, the font, the layout settings, and the appearance one at a time, and each switch of a theme took a
  second. So `applyStyle` only marks the style: the first `relayout` of
  the turn (a new size, or else the view's layout pass) gives it to the
  core and draws the frame. Not earlier: a new style empties the core's
  page, and a callback on the main thread before the frame would read
  that empty page and move the scroll offset.
- The layer has three drawables (2026-12-02). With two, each frame of
  a scroll waited until the compositor gave the frame before it back,
  up to one refresh. The
  loop draws one frame for each refresh, so the third drawable adds no
  frame of delay while the compositor keeps up; when it does not, a
  frame can wait behind two others. It costs one image of the view's
  size more (about 15 MB for a window of 1,100 by 820 points at 2x),
  in each view that scrolled: a layer keeps the images that it made.
- A view whose window does not show (a tab that is not in front, a
  covered or minimized window) gives its drawables back
  (`mdcore_release_drawables`, from the occlusion notification). A layer
  has no call for that; a new `drawableSize` lets the old images go, so
  the call sets another size and the old one again at once. With 8
  scrolled tabs this took the surfaces from 311–339 MB to 141–170 MB,
  below main with two drawables (226–240 MB). The next frame makes them
  again.
- A frame of the loop takes a drawable first and the scroll offset
  after it (`mdcore_wait_for_drawable`). The compositor of the system
  sometimes shows no new frame for 50 to 70 ms (see `TIMELINE.md`,
  2026-12-02); a frame that took its offset before that wait showed a
  place of the page that old.
- When no drawable comes in the layer's timeout (one second),
  `mdcore_wait_for_drawable` returns false and the loop draws no frame
  in that refresh; the frame stays wanted for the next one. A draw would
  wait one second more, with the frame lock and the draw lock held, and
  the main thread's frame, a new size and the end of a view wait for
  those. The draw takes a drawable itself when none is kept
  (`drawable_wait`), so `frame_draw` has no wait of its own.
- A keyboard scroll is animated by the render loop, one step for each
  frame, and the scroll view follows on the main thread
  (`frameDidDraw`). The scroll view is not the clock for it.
- The main thread reads the page height from the core itself, after the
  queue's work. Do not send a height from the queue to the main thread: it
  can come after a newer one and make the page shorter for a moment, and
  then the End key stops at the wrong place.
- A block for the render loop must not keep the view alive. The view's
  `deinit` stops the loop and waits for it.
- The core lets one call at a time work on a view's state, from any
  thread (`hold` in `mdcore.odin`), and `mdcore_draw` gives the state free
  before it waits for the display (`renderer.frame_begin` under the lock,
  `frame_draw` after it). A new export calls `hold`. The one exception is
  `mdcore_pointer_shape`, which the main thread calls for each move of the
  pointer: it tries the lock and says "busy" when it does not get it. Code after the block
  that holds the state in `mdcore_draw` must use only the frame.
- The working memory of a call is the view's own (`ctx.temp`), not the
  thread's: a queue's threads come and go, and each would leave its own
  behind. An export sets `context.temp_allocator` from it.

## Writing Odin

Odin changes from release to release, and the build uses the Homebrew
compiler, a monthly `dev-` release. The installed compiler is the source of
truth: syntax from memory or from an online example can be from another
release.

- Read an API where the compiler keeps it, not from memory. `odin root`
  prints the folder that holds `base/`, `core/`, and `vendor/`, and
  `odin doc core:strings -short` lists a package. The Homebrew install has
  no `examples/` folder; the tour of the language is
  <https://odin-lang.org/docs/demo/>, which can be newer than the compiler.
- Write Odin, not C or Swift with Odin's syntax. Before you write a
  helper, a container, or a loop by hand, look for what the language and
  `core` already have, because code carried over from another language
  misses it. The ones that fit this core: `bit_set` for flags, an array
  indexed by an enum (`[Kind]string`), a `union` with a `switch v in`,
  `#partial switch`, `or_return` and `or_else` for results, arithmetic on
  fixed arrays (`[2]f32` adds and scales as a value), `#soa` arrays for
  records that are read one field at a time, an arena
  (`core:mem/virtual`) in place of many single frees, and the packages
  `core:slice`, `core:strings`, `core:unicode/utf8`, and
  `core:container/small_array`. The core has one `#soa` array (the
  glyphs of a line) and vectors of `core:simd` for the scans of the
  source; it has no `union` and no arena of `core:mem/virtual` yet.
  Measure before you move hot code to one. The records of the layout
  (`layout.Line`, `Box`) are not columns, and that was not measured:
  they are read whole, and only for the parts near the view, so a
  profile of a 10 MB document showed no loop over them (`TIMELINE.md`,
  2026-11-29).
- Try a syntax or an API you are not sure of in a small package in the
  temporary folder, never in `src/`. Run `odin check <folder>` on it for a
  question about types, `odin test <folder>` for a question about
  behavior, and delete it after.
- The fast check after an edit is the type check of one package, which
  links nothing: `odin check markdown-core/src/layout -no-entry-point`.
  This works for every package but two. It fails for `renderer` and for
  `src` itself, because `metal_darwin.odin` loads
  `quad.metallib`, a file that only `build.sh` makes, in a copy of the
  source. Those two are checked by the app build.
- Take a new compiler flag from `odin help build` (or `check`, `test`),
  and put it in `build.sh` or `test.sh`, which hold the flags of the
  project.
- For a compiler or linker failure, read the first error first, and note
  `odin version` with it.

## How to check a change

```bash
markdown-core/test.sh                      # unit tests, no window
xcodebuild -project md-preview.xcodeproj -scheme md-preview -configuration Debug build
```

Then look at it in the app in the background (Cua Driver, see the root
`AGENTS.md`), launched with `-MarkdownPreview.renderer native`.
`samples/full.md` covers most block kinds.

Things that cost time before:

- Menu items such as Select All and Zoom In are disabled while the test
  app is not the front app, so a click through Accessibility does nothing.
- A launch argument sets the zoom only as a number of a property list:
  `-MarkdownPreview.pageZoom '<real>1.2</real>'` (a plain `1.2` is a
  string, which the app does not read). The appearance and the colors
  of a theme take launch arguments too, with no change of the settings
  that other builds share: `-MarkdownPreview.appearance dark`,
  `-MarkdownPreview.themeColor.light.textColor '#3d3229'`.
- The appearance setting is shared between development builds. Set it back
  after a dark mode check.
- The first launch after a build can need more than five seconds to show a
  window.
- `tests/test-mode-transitions.py` copies the zoom functions and the zoom
  callback out of `ContentViewController` into a stub class. A new member
  used there needs a stub in that script.
- `MarkdownWebView.swift` is shared with the Quick Look target: no
  app-only type in it.
- No CI job builds the Xcode app or has Odin, so CI does not compile the
  core or run its tests yet.

## Numbers

The main numbers are recorded in `BENCHMARKS.md`, with the two programs
that measure them (`bench/core.py`, `bench/app.py`). Before a pull request
that changes the core or the host view, measure the base and the change
in turns in one run (`core.py --base origin/main`, `app.py <base.app>
<change.app>`), and add a row: `app.py` for each such pull request, and
`core.py` when files of the core changed. Judge the change from that
run, and from the instructions before the times; the rows of other days
are for the direction only. A run of `core.py` for a change with no core
code measures the same program two times; leave it out and say so in the
section. A change to the layout, the text, or the glyphs is measured
with `--documents all`: the two main documents have no long table, no
long paragraph, and no text of another script. For a feature that no
document of `corpus.py` contains (tasks in number), measure a document
that is full of it too, or add one to `corpus.py`.

While a change is made, do not run all of it. Run the case that the
change is in, against the base, which takes a few seconds:

```bash
markdown-core/bench/core.py --base origin/main --case type --documents long
```

The cases are `open`, `scroll`, `end`, `change`, `type`, `select`, and
`layout` (`BENCHMARKS.md`, "How to measure", has the time of each kind
of run). The run of all cases is for the pull request; it is short by
default (four runs, ten launches), and `--careful` is for a record or a
time that is in doubt. Rules for each run:

- A difference of the instructions is a difference of the work. A
  difference of a time with the same instructions is most often the Mac,
  which is in use: measure the case again before you report it.
- Do not build and do not run tests or agents while a benchmark runs.
- `app.py` needs Release builds of the base and of the change, each a
  copy with a bundle identifier of its own.
- The benchmark gives the cost of a frame, not frames a second: the
  display limits those. A change to the render loop, its clock, the
  threads, or the scroll events needs the check on the real screen too
  (the capture of the window in `BENCHMARKS.md`).

The first version of the core, measured on screen on 2026-11-21 with a
Release build and a new document (another method, so do not compare it
with `BENCHMARKS.md`):

| | Web view | Native |
| --- | --- | --- |
| Text on screen, 7 KB file | 573–611 ms | 400–456 ms |
| Text on screen, 152 KB file | 771–836 ms | 427–470 ms |
| Memory, small file, all processes | 139 MB | 89 MB |

Scroll, 2026-11-23, Debug build, 60 Hz display, 600 scroll steps sent
8 ms apart (4.8 s of input) over a document of 18,000 points:

| | Draw in the event | Draw from the display link |
| --- | --- | --- |
| Time to finish the scroll | 10.0 s | 5.7–6.3 s |
| Main thread held by draws | 4.1 s | 0.2–1.5 s |
| Median draw | 6.8 ms | 0.3–3.8 ms |

Render queue, 2026-11-23, Release build on the built-in display, the
same 600 scroll steps (4.8 s of input) over the 1.1 MB document, ten runs
each in two sittings:

| | Frames on the main thread | Frames on the render queue |
| --- | --- | --- |
| Time to finish the scroll | 5.7–10.0 s | 5.5–5.6 s |
| Main thread in the display link callback, total | 0.8–4.5 s | 10–14 ms |
| Longest such call | 7–41 ms | 0.1–0.2 ms |
| Longest gap between two frames | 18–51 ms | 18–30 ms |
| CPU time of the process | 2.5–3.5 s | 2.4–2.9 s |
| Memory after the scroll | 200–212 MB | 202–210 MB |

Launch time and memory at rest (`bench/app.py`) did not change.

Frame rate, 2026-11-23, on the built-in 120 Hz display. Callbacks a
second of each clock, in a small test program: `NSView.displayLink` 64
(also with a request for 120, and also from a window or a screen),
`CVDisplayLink` 130, `CAMetalDisplayLink` 123 to 128. In the app, a
keyboard scroll of 14 pages: with `NSView.displayLink` all 172 frame gaps
were 16.7 ms; with `CVDisplayLink` 314 of 322 are 8.3 ms. A screen
recording of the maintainer's trackpad scroll before the change showed 55
updates a second, one in five late by a refresh.

Frame rate again, 2026-12-18, the same Mac with macOS 27.2.1 (it had
27.0.1 on 2026-11-23): `NSView.displayLink` calls 120 times a second,
also with no frame drawn. It is still not the clock: in a test build
of the app, a step of a scroll came to the screen in 15.0 ms with it
and in 6.7 ms with `CVDisplayLink` (medians; `BENCHMARKS.md`, "The
clock of the render loop").

GPU memory, 2026-11-23: while frames are drawn, the app's footprint has
about 89 MB of GPU driver memory that is not ours (the device reports 14
to 36 MB for our buffers and textures). Five seconds after the last frame
it is gone: 117 MB before a scroll, 215 MB right after it, 123 MB at rest.
So "memory after the scroll" above is the moment of work, not what the
app keeps.

Launch of a long document, 2026-11-23, Release, from the launch
signposts: the step before the window shows took 39 ms for a 9 KB
document and 232 ms for the 1.1 MB one, because the sidebar outline and
the inspector numbers were made there on the main thread. They are now
made off the main thread for a document above 64 KB: that step takes 4 ms,
and launch to first frame went from 889–899 ms to 645–653 ms, the same as
a short document.

The slow frames that stay (10 to 50 ms, a few in the first screens of a
document) are glyphs drawn for the first time and the first growth of the
glyph atlas. Later passes over the same text have none.

## Open work

- Paper does not draw the tints of the lines of a diff in code blocks
  yet (`paper_page_ops`).
- A footnote's number is no link in a PDF. A
  picture prints at a point for each pixel, as on screen; the web path
  prints a pixel at 0.75 point (a CSS pixel).

For a large document (5 to 10 MB), from the profile of 2026-11-29, in
the order of what it costs (`BENCHMARKS.md`, "A large document"):

- The parser copy is about half of the parse (40 ms for 10 MB).
- A typed character copies the source after it (`next_source`). A
  source in pieces takes that away; each reader of `Document.source`
  changes with it.
- A typed character makes the quads of all that the view keeps again,
  and sends them in a new buffer of the GPU (`show`,
  `renderer.replace_quads`). The next step: quads that are kept for
  each line, made again for the lines that changed.
- A document that was edited keeps a second piece of memory of the size
  of its source (`Document.spare`). Nothing gives it back while the
  document is open.
- A jump lays out all of a part from its top, and all of the part
  before it when the last one is short: its cost is where the place
  falls in its part. A jump that lays out only the blocks that the view
  needs, from the place up, makes the number of blocks in a part a
  choice of memory again.
- A slot of the glyph table is 20 bytes; with the color flag of the
  glyph read from its font it is 16.

The formatting bar (2026-12-04):

- The bar has each control of the web editor's bar
  (`formattingControls` of the native view), with the switch to the
  Markdown source since the source has Find (2026-12-16; until then
  the switch was behind a launch argument).
- The popover of the block styles (`mdcore_format_block`): code in a
  fence is made only of paragraphs, headings, and code by its indent
  that are in no quote and no list, and the text of code is made only
  of code that is in none. A new table comes only where it is a block
  of the page (not in a quote, not between items of a list in a list).
  To make them with the marks of the container on each line is open.
  "Plain Text Block" makes a fence with no language, not code by its
  indent as the web editor does: a fence needs no empty line before
  it and is the code that the page shows with a pill. "None" does
  nothing for a table (the web editor makes lines with tabs of it),
  and nothing for code right after the last line of a paragraph with
  no empty line between them (its lines would be lines of that
  paragraph). The two cells of the first row of a new table say
  "Column 1" and "Column 2" in each language.
- The popovers of the bar are checked on the hidden display by the
  accessibility actions of their buttons (`AXPress`), which need no
  pointer.
- The popover of a link in a link shows its text and an empty address:
  the core does not give the target of the link (`mdcore_link_selection`
  gives the text only, as the web editor does), and a link by a
  definition ("[text][id]") becomes a link with its address in it. The
  target and the title of the link for the popover are open.
- The Link command of the Format menu opens the popover at the link
  button of the bar (`linkUsesPopover`); the native view has no link
  command with no popover. A caret in a word gets a link with the
  address as its text at the caret, not a link of the word.
- The quote command has no control in the bar yet: the bar has it in
  the popover of the block styles, which comes with the code block.
  It is in the Format menu.
- A style command and a heading command do nothing for a selection
  over two blocks or two cells of a table. A list command and the
  quote command are for each block of the selection.
- `list_edit` finds the mark of the item of a block with the helpers
  that Return uses (`list_mark_at`, `skip_quote_marks`), in the bytes
  that the parser gives as the marks of the first line; the box of a
  task goes with the mark. It parses each block of the selection for
  its first line (`block_lines`): for a selection of all of a long
  document that is one parse of a block for each block. A note of the
  range of the item mark with the block is the fix for both.
- A list command and the quote command ask the same check as the
  heading command (`edit_keeps_blocks`): no edit when the blocks would
  say another text, or when a block at a side would be another block
  (the text of an item in an item, as body text, is a line of the text
  before it). A list command moves the lines of the later blocks of an
  item with the width of its mark, so they stay in the item; not in a
  quote, where the indent is after the ">" of each line, and the
  command does nothing there for an item with later blocks.
- A new item of a numbered list has the number 1 (or counts on from an
  item of the selection); it does not read the number of the item
  before the selection. A list command does nothing for a code block
  and a table that are not in an item.
- The quote command puts ">" at the start of each line of the blocks,
  so it is for blocks of the page and for whole items of a list of the
  page. For one block in a list item it is only for a paragraph of one
  line with no check box (the ">" goes before its text); blocks that
  start or end in a list in a list have no edit. Out of a quote, a
  line loses its first ">": in a quote in a quote that is the outer
  one. A line of code with an indent that starts with ">" in such a
  selection loses it too.
- The popover of the lists was not opened on the hidden display (it
  needs a click); the lists were set with the keys of the Format menu.
- A heading command for a paragraph of some lines makes a heading of
  the line of the caret, and the lines before and after it stay
  paragraphs, as the web editor does. A heading with a line under it
  and more than one line of text gets its "#"s at the first line only.
- `heading_edit` finds the "#"s of a heading in the bytes that the
  parser gives as the marks of its line (from the start of the line to
  the start of its text), the "#"s that close the line after the end
  of its text, and the line under a heading after its last line of
  text. The parser knows the three ranges; a note of them with
  `Text_Line` (a patch of the line analysis of the parser) takes the
  three scans out.
- A heading command for a later line of a paragraph in a quote does
  nothing when the line has not the ">" of each quote, and it does
  nothing for a later line in a list item: the heading would leave its
  container. To give such a line the marks of its container is open.
- A heading command makes no edit that changes what the lines say, or
  what the block before and the block after are (`edit_keeps_blocks`:
  a parse of the blocks with those two, before and after the edit):
  "abc ###" as a heading loses its "###", body text of "# # abc" is a
  heading again, a style over two lines is cut by a heading of one of
  them, a later line with no ">" leaves its quote, body text right
  after a quote is a line of that quote, and body text with a rule
  under it is a heading again. To make such an edit with an escape of
  the bytes, with the marks of the container for the line, or with an
  empty line at the side, is open. The style commands ask the check too
  (`mdcore_format_toggle`), but for the two marks with nothing between
  them.
- The popover of the text style was not opened on the hidden display
  (it needs a click); the levels were set with the keys of the Format
  menu, and the title of the button was read from the screen.
- A caret in no word at the start of a line gets no marks (the two
  marks alone can be a rule or a fence there). A style that waits for
  the next text that is typed, with no marks in the source before it,
  is the fix: the system's bar of a text view works so.
- The word of a caret is the word of a move by a word, in the text as
  the page shows it (`word_source`, `in_word`: letters, digits, "_").
  Text of a script with no spaces (Chinese, Japanese) is one word up
  to the next mark of punctuation; the word rules of the system are
  not asked.
- A caret in code that is in bold text takes the bold away from all of
  that text (the button shows bold there, and the code is bold on the
  page). To set a style in code is refused.
- The marks of code that go with a style command are found in the
  range of the mark of the parser (`code_mark_range`: the backticks
  and one space), as `note_mark` finds them for the marks that show.
  One place for the two (the end of the backticks in `Pair`) is open.
- The marks are "**", "*", and "~~". Italic text that touches a letter
  on its outer side and the "*" of another style ("*a*bc" with "bc"
  selected) can read as another style; no parse checks the result.
- Not tried in a window: a click on a button of the bar (the hidden
  display sends no pointer; the commands were sent as the keys of the
  Format menu), the bar of macOS 15 (a row of all of the width: the
  native page has no room for it at its top there), and a command in a
  cell of a table.
- Redo of a style command puts the caret after the text; it does not
  select the text again (Undo does).
- The view gives the inspector no text of the selection
  (`formattingDidChange` with nil), as before.

Tab and Shift-Tab (2026-12-06, `document/indent.odin`):

- Tab in a table does nothing: the web editor goes to the next cell
  (and makes a row after the last one), which the native view has no
  command for yet.
- Tab makes an item no deeper than one level below the item above it
  (`can_nest`), unlike the web editor: in the maintainer's test a third
  Tab made the item text of the line above, which Markdown reads so.
  The item above is found by the lines of the source (a line of text
  with no spaces at its start ends the list), not by the parsed list.
- Tab sees a list item by the mark at the start of its line
  (`list_line` on `list_mark_at`), as the web editor does, not by the
  block, and puts its spaces at the start of the line. So an item in a
  quote ("> - a") is not one for Tab (spaces before the ">" would end
  the quote), and a line of code that looks like an item ("- x" in a
  fence) is one for a selection. The parsed block (`list_depth`,
  `marker`) and spaces after the marks of a quote would do both right.
- The check on the screen sends keys to an app that is not in front:
  Command-Z and Command-S do not reach the menu then, and the menu of
  Accessibility (Edit > Undo) reaches no key window. Undo of Tab is
  checked in the caret walk of `bench.m` and in the tests.

Text alignment (2026-12-06, `layout.block_align`):

- A justified line is made when its line is laid out (`text.line_justify`),
  for each full line of a justified paragraph, and again when a released
  line is shaped again: a second CoreText line for each. Made only for
  the lines that show, the decorations of its text (inline code, links)
  would need their places after the justification too.

Strict line breaks (2026-12-06, `Document.line_breaks`):

- The parser makes a soft break "\n" itself, not with md4c's
  `MD_FLAG_HARD_SOFT_BREAKS`: after a line break of HTML (`<br>` at the
  end of a line) the flag would give a second one, which the parser
  leaves out for a soft break (`Html_State.broke`).
- The style (`strict_line_breaks`) and the document (`line_breaks`)
  name the rule from two sides: the style as the setting of the app, the
  document as what its text has.

Character and word spacing (2026-12-06, `Run.letter`, `Run.word`):

- With spacing, each cell of a table is shaped (`table_measured`): the
  widths with no shaping (`text.Widths`) have no spacing. The spacing is
  of the size of body text for each run but code, so the widths could
  add `letter * characters + word * spaces` of the runs that are no
  code, and the lines of a cell with no shaping too; until then a large
  table with spacing costs what it cost before #787.
- Spacing is in the text of paragraphs, headings, lists, quotes, and
  tables, not in the marks of list items, the panel of front matter,
  and the labels of figures.

The language of a code block (2026-12-04):

- The empty name on a line with more words ("```swift title=a") makes
  the next word the language. A rule for such lines (keep them, or take
  all of the info string out) is the maintainer's to choose.
- A name that the line of a fence cannot have (white space in it) is
  refused: `mdcore_code_set_language` returns false and the old
  language stays. What the host shows then is the host's to say.

Copy (2026-12-01):

- Copy (both modes) and Cut were not tried in a window: the menu items
  are off while the app is not in front. A check needs the app in
  front (ask first) or a key of the view itself for them.
- A selection cannot be dragged out of the page (no drag source).
- Cut takes what a delete takes, not the range of a copy: Cut of all of
  the text of a heading leaves "# " and puts only the text on the
  pasteboard.

The columns of a table of the reader (2026-12-10, `table_columns.odin`):

- A table in a quote, a list, or an alert, and one with a picture,
  does not scroll sideways (`table_scrolls`): it would need a cut at
  the card or the bar that it is in (`clip_x`, as code has it), and a
  picture has no width that its column must have. A column of such a
  table stops where the table is as wide as its room.
- A table that scrolls shows over all of the width of the view, with
  no cut: also over the margins of the page. A drag of a selection does
  not move it sideways, the caret is not hidden when its cell is out of
  the view (`code_hides`), and text from right to left starts at the
  left.
- `TABLE_COLUMN_MOST` (24 sizes of the text) and the room for the
  scroll bar (20 points) are first values, not measured against other
  apps.
- The widths are kept by the part and the start of the table
  (`Code_Key`), as the view of a code block is: an edit above the table
  in its part gives it another start, and the widths go when its
  records are made again. A key that follows such an edit (the change
  says how far the blocks after it moved) would keep both.
- A drag lays out the table again at each step (`remake_blocks`), with
  no widths of cells to find: all the rows that had records, so each
  row of a table that was laid out to its end. When the place of the
  reader is in the table (`restore_place`), the step also lays the
  table out to its end, from a table that was in progress too. Not measured on a table
  of many rows; the way out is a table that is left in progress during
  the drag (the rows down to the view), and one width for each frame in
  the host.
- A step of the sideways scroll of a table moves each line and each
  record of its box (`table_move`), as the one of a code block moves
  each line: more records for a table of many rows. The way out is the
  move in the display only (`Box.code_x` taken off where the quads are
  made).
- The names are of code blocks, and tables use them too: `Code_Key`,
  `Code_View`, `Box.code_x`, `code_scroll_to`, `code_reveal`,
  `code_blocks_between`, `mdcore_scrolling_codes`,
  `mdcore_code_scroll_to`, `mdcore_forget_code_views` (which also
  forgets the widths of columns). A rename to names of blocks, with the
  three procedures that both use in a file of their own, is a change of
  its own.
- The text of a table from right to left has its first column at the
  left, as each table here; the edge that a drag moves is the right one.

Tables (2026-12-04, what the work on tables of many rows left; the
numbers are of an M3 Pro):

- Shaped for the width of its column at each layout: text from right
  to left, and a word of more than `WORD_BYTES_MOST` bytes with no
  sum. A table with more words with no sum than `WORDS_MOST` shapes
  them again each time the list of the font starts again: what it
  cost before, and no more memory.
- Shaped when its row is laid out, so a view at the end of a table and
  a typed character there pay for each such row above: a cell with
  inline code or struck text, and a cell of two lines or more whose
  line breaks are not known (`text.widths_breaks_known`).
- A line with no shaping does not end in a word beside a contextual
  character (`Advance.fixed`): the text system gives such a line
  another width than its bytes have in the text, and it is not the
  width of that piece as a text of its own in each case. So a time in
  a column that is narrower than the time is shaped when its row is
  laid out: the table of mixed cells of the corpus, whose column of
  times is 50 points wide in a page of 900, is 35 ms to its end for
  2,000 rows where its first view is 11.
- From the review of 2026-12-05, each with the reviewer's estimate:
  - A cell of two lines or more that is not ASCII could get its lines
    with no shaping for the scripts that break at spaces (Latin with
    accents, Greek, Cyrillic): the rule of `widths_breaks_known` for a
    letter, and the same check against shaped text. About 1 % of the
    cells of the mixed table.
  - A cell with a code span on one line needs only the x-range of the
    span for its background, which the numbers of its bytes have
    (`Cell.each`): no shaped text. One row in eleven of the mixed
    table, most of the 75 ms to the end of 20,000 rows.
  - The heights of the rows of a table could be kept, so an edit does
    not make the records of all rows above the view again: a typed
    character at a caret at the end of 20,000 rows is 113 ms, and
    would be the cost of the rows that show. Done for a table that is
    laid out to its end, 2026-12-06 (`remake_rows`).
  - Each cell is measured two times in a layout (for the width of its
    column, and for its row): a width for each cell kept from the
    first one is 4 bytes for a cell and half of the 0.03 microseconds.
  - Text from right to left is found by a table of ranges of
    characters (`widths_word`); the direction of the runs of the
    shaped word says the same with no table.
  - A wrong width of a word that was shaped as a whole takes the
    trust from all of its font (`widths_distrust`); a flag for the
    list of words alone would keep the sums.
- A caret that goes into a cell with marks to show (bold text) makes
  its block again, and the block is all of the table: a parse of all
  of the table (`reveal_block`); the layout keeps the other rows since
  2026-12-06.
- Left by the edit of rows of a table (2026-12-06, `remake_rows`):
  - Done 2026-12-15: each key measured each cell for the widths of the
    columns (`table_widths`). The layout now keeps the width of each
    cell of the table that the reader types in (`Kept_Cells`), and a
    key measures the cells of its rows.
  - Done 2026-12-15: a key that makes a column wider or narrower laid
    out all of the table again (792 M instructions for a key at the
    top of a table of 20,000 rows, against 46 M for a key that leaves
    the widths). The rows that stay now move sideways to the new
    widths (`columns_move`): 51 M. The move needs each cell to keep
    its lines, so these keys still lay out all of the table
    (`columns_can_move`): a column that is narrower than its widest
    cell and gets another width (a column over `TABLE_COLUMN_MOST` in
    a table wider than its room, each column of a too-wide table in a
    quote or a list; also the one key that takes a column over that
    limit), a narrow column with a word wider than it, the first key
    in a table, a key in the header row, and a table with pictures.
  - A record of a cell that a move takes with its column (the box of
    inline code, a line through text) is one step of an f32 from its
    place in a new layout: a new layout takes it from the shaped text
    at the new place. The tests allow that step (`expect_same`).
  - With the widths kept, what a key in a table of 20,000 rows costs
    is the copies of the records (next item) and `close_part`: about
    45 % of it.
  - A key reads all the kept numbers for the widest cells of each
    column (0.1 to 0.25 ms for 120,000 cells). The widest cells of
    each column, kept too, would make that a read of the changed cells.
  - Each key copies the records of the part two times
    (`open_for_work`, `end_work`), and the records below the changed
    rows go to `below` and back, also when the rows kept their
    height and their number of records: about 17 MB for a key at the
    top of a table of 20,000 rows.
  - `frame_has_widths` reads the widths of the columns back from the
    frame of the table. Where each row starts is a record of the
    layout since 2026-12-12 (`Row`, below).
  - A change of the header row lays out all of the table, as before;
    so does a change of the widths of the columns where a cell can
    get other lines (the item above with `columns_move`).
  - An edit of the header, of a row with a bracket or a "<", or in a
    document with footnotes parses the table as a piece, all of it
    (`prepare_rows`).
  - The rows of an edit find their line from the start of the body:
    a count of the line ends there (`count_lines`, with SIMD), about
    2.5 MB for the last row of 20,000. The layer that commits a row
    could keep its line for the next key.
  - The caret keeps its map, the places and the marks of its block,
    and what they cover in three fields (`Ctx.caret_places`,
    `caret_pairs`, `caret_cover`), and a step of the caret
    (`Stop`) in three more: one type for a map of a block would keep
    them together.
  - Each edit of a row adds the links of its new cells to the end of
    `Document.links` and the old ones stay, as for an edit of a piece:
    a row with a link grows the list at each key, until the next
    parse of all.
  - `Change.rows_head`/`rows_tail`/`rows_was` say for rows what
    `text_head`/`text_tail`/`text_was` say for bytes of one text: one
    field of "what is the same in the one changed block" with a unit
    would be one concept.
- The widths of the columns are made from each cell of the table in
  its first step, at each new width, and at the first typed character
  in the table (each later one reads the kept widths of the cells,
  `Kept_Cells`, 2026-12-15): 0.03 microseconds for a cell of plain text (13 to 17 ms
  for the first view of a table of 100,000 rows of 6 cells). The
  natural widths of the columns (before the table is made narrower)
  do not depend on the width of the page, but for a picture: a new
  width could keep them, and an edit too, when the layout knows which
  cell changed (a change is a block at this level).
- The widths of a font (`Layout.widths`) are kept for one layout. Kept
  for the process, they cost nothing after the first table of the
  app, and `TABLE_FEW` can go: a table of fewer than 256 cells shapes
  each cell, also at each typed character in it (up to 1.8 ms).
- The lines of a cell with no shaping (`text.widths_break`) are
  measured against the text system in the tests, and by a sample when
  the app lays out a table: the first cells of two lines or more
  (`TABLE_WRAPS_CHECKED`) are also shaped, and a difference makes that
  cell and each later wrapped cell use shaped text for the life of
  the layout (`Layout.breaks_shaped`). A wrapped cell after the sample
  is not checked.
- A view at the end of a table and a caret in its last rows
  (`lay_out_block`) give each row above its records (a change in the
  table keeps the records of the rows that it did not change, since
  2026-12-06): 0.2 ms for 2,000 rows of 3 plain cells, 19 to 40 ms and
  about 70 MB for 100,000 rows of 6, and the old cost for the cells
  that are shaped (text that is not plain words and does not fit in
  its column, inline code). Rows with records only around the view
  need a block whose records do not start at its top.
- A cell of more than 4,096 bytes is shaped, for its width and for its
  lines: one cell of 733 KB is 27 seconds, before and after, as one
  paragraph of that size is (the next list). No step of a table has a
  limit for the size of one cell.
- The height of the rows with no records is the mean of the rows
  above: a table whose later rows have more lines gets higher while
  the reader goes down it (the table of the benchmark: 0.6 % below
  its real height after the first view).
- The first frame after a change in a table shapes the lines that
  show (240 cells, 1.7 ms): before, the change itself shaped them
  with all other cells.
- The block in progress has no helpers of its own: `caret_spot`,
  `end_work`, and `check` each ask if it is a table or code. One
  place for "how far is it", "what is left of its height", and "what
  does the part keep for it" would take a third kind with no change
  there.
- The frame of a table is under what its cells have (it was over it):
  the background of inline code that goes out of a column of less
  than 11 points is over the line of the column now.

Known limits, found in review and left on purpose:

- Measured on 2026-11-27 with the documents of `bench/corpus.py`
  (`BENCHMARKS.md`, "The method of the benchmark"): the one-step layout
  of a long paragraph (the next point) costs 127 to 141 ms for
  the first view, for a new width, and for each typed character at a
  caret, for 60 KB of paragraph. (A table of 2,000 rows cost the same
  until 2026-12-04; see "Tables" above.) The estimated
  height of a page of Chinese and Japanese text is 32 % above the real
  one, and its first scroll has one frame in 100 above 48 ms of CPU.
  The frames of a draw wait for the display also in the benchmark
  (about 8 ms each on the clock, with a layer that no display shows), so
  the scroll passes are two thirds of the time of a run.

- One very long paragraph is laid out in one step. Code blocks stop
  between lines, and tables between rows.
- A selection that Shift and Up makes from before a "-" that is being
  typed, below a list and empty lines, takes the "-" with it when text is
  typed over it ("- a", two empty lines, "-": the result is "- ax" with
  no "-"); on the commit before the list marks the "-" stayed. The end of
  the selection at the "-" line is after the mark once the line is a list
  item again.
- With "**b**", an empty line, and "-": End and four steps to the left
  put the caret in the first "**", and typed text goes between the two
  "*".
- Return after a mark that is being typed ("-" and Return) makes no item:
  the "-" stays text in the source. With the caret on another line,
  Markdown reads it as an empty list item, which can join the list above.
- With the inspector open, each refresh of native Edit Mode still gets
  all of the text and counts it (`DocumentMetadata.make`). The core can
  give those numbers as it gives the outline.
- The panel of front matter is laid out all at one time and keeps the
  shaped text of each row (`layout/panel.odin`). That is right for the
  few rows of a usual file. Front matter of thousands of rows costs its
  layout at the first frame and keeps that memory while the document is
  open. Form, when a file needs it: rows that are laid out and released
  with the view, as the lines of a part are.
- A line break of Unicode (U+2028, U+0085) in front matter is a line for
  the app's parser and none for the core: the lines of the headings after
  it differ by that many.
- A change in a run of many link definitions parses all of them again:
  with the 2,200 definitions of the 1 MB fixture (all that a delete of
  all of its text leaves) one change costs tens of ms, and the walk of
  `bench.m` with its Undo check runs for many minutes on that file.
- The time from a key to its frame has no program in `bench/`: it was
  measured with a build that has time stamps in the view and in the render
  loop (`BENCHMARKS.md`, "The frame for a key does not wait for the
  refresh"). A program for it needs a way to put a caret in a window that
  is not in front, and signposts for the key and for its frame.
- After each key the render loop sees another layout revision (the edit
  made it on the main thread) and reports the frame to the main thread,
  which then finds nothing to do. The hop stays: a layout that a frame
  makes is found the same way.
- The glyph atlas and a pinch. Each step of a pinch is a new text size
  (about 30 in one pinch), so the glyphs and the fonts of old sizes
  pile up. A new style with another size or other fonts, or a new
  scale, marks the cache (`text.cache_new_sizes`), and the next display
  empties it when an atlas is half full or the cache has more than 64
  fonts (`text.cache_prepare`): a pinch then never finds a full atlas
  (a test: 30 sizes of Chinese text), and the CTFonts of old sizes go
  (`font_id` looks through them one by one). An atlas keeps the height
  that it grew to when it is emptied. A display whose glyphs are more
  than an atlas of 1024 × 16384 px holds (Chinese text, or many emoji
  in headings, at 300 to 400 % on Retina) still finds it full
  (`Atlas.full`): `text.cache_retry_full` empties it and the quads are
  made again, one time for each set of sizes and one time more for a
  display of a part of the page that the one that emptied it did not
  show (a scroll of about 6 screens). Other displays of that part (an
  edit, a short scroll) keep the missing glyphs missing (`w == 0`)
  and do not empty it again: before 2026-12-02 each display did, 30 to
  65 ms each. Measured on the hidden display (emoji headings, 400 % to
  300 %): one full display, 2 empties; three scrolls of 6000 pt, one
  empty each; `mdcore_glyph_cache_empties` gives the count. Not done:
  more atlas pages, or emptying only the sizes that no display uses,
  which would remove the frame that empties (30 to 65 ms) and the
  missing glyphs of a display larger than the atlas.
- The first growth of the glyph atlas costs one frame of 40 to 50 ms,
  because the whole texture is made again. A larger first size or atlas
  pages would remove it.
- The parser reads a heading right after a table as a table row, and
  accepts a header row with more cells than the delimiter row. Both are
  upstream behavior.
- The document model of a 1 MB source takes about 20 MB of heap, and the
  app process holds about 45 MB more for the long document than for the
  short one outside the core. Neither was looked at yet.
- A part with one very long block (a code block of thousands of lines) is
  laid out from its first line. A view that comes into it from below, or
  a jump into its middle, lays out all of it down to the view in one
  frame. Code lines in parts of their own would remove it.
- The height of a part that is not laid out is estimated from the size of
  its text and a mean width of a character (`estimate_block`). For five
  documents the page height was within 1.3% of the real one
  (`BENCHMARKS.md`); text of wide characters and a narrow column are
  farther off. The scroll bar moves by that difference when the reader
  comes to such a part.
- The core has no way to call the host yet. It needs a callback struct
  given at creation. A link needs none: the host asks the core which
  link a click is on (`mdcore_link_at`). An image needs none either:
  the host asks which pictures the core wants (`mdcore_image_wanted`)
  after a layout and after a frame.

Found by a quality review of the full core on 2026-11-23 and not done
yet. The first group changes the design, so each needs the maintainer's
word; the second group is speed and memory with a measured or estimated
gain.

Design, before the features that need it:

- **Containers**: done in its first form (Decisions, "A block knows its
  containers"). Open: the x of the text is still the two counts
  (`list_x` and `quote_depth`), and the bars walk `nest`; the two agree
  (`nest_x` is that helper now: the card of an alert has its padding
  at the two sides). A block keeps the kinds of 32
  levels; past them, a level counts as a quote until the block has a
  bar for each of its quotes (`quote_depth`), so the bars of such a
  block can stand in other places than its quotes.
- **Layout records hold resolved colors**, and `mdcore_style` is mirrored
  field by field in three places. A change of colors alone (light, dark, a
  theme) throws the layout away. Form: color roles in the records,
  resolved in `display`; the style compares its geometry and clears only
  the display list for a color change. The colors of code did not wait
  for this: no record holds one, the display takes them from the runs
  of the block and the style (Decisions, "Syntax colors"). It stays
  open for the decorations and the colors of the other text.
- **Syntax colors, what is not done** (2026-12-03). The colors show:
  37 languages are registered (`src/extensions.odin`), the host fills
  `mdcore_style.code`, and the flags of a run are drawn (Decisions,
  "Syntax colors"). A font of code of the host that is not the font of
  the system has its bold face for a bold run when its family has no
  semibold (`text.font_semibold`), and a family with no italic face
  stays upright (no slant is made by hand).
  **A key in a block colors all of the block again, in the step of the
  key.** The runs of a block are made from all of its text at the first
  line of it that is laid out, also for a block that is many views
  long, and an edit in a block makes all of its runs again
  (`code_colors_moved` takes them out, `code_colors_want` makes them
  in the layout of the change). Measured: 10 to 40 ns for a byte, by
  the grammar; a usual block of 1.5 to 3.5 KB is 12 to 69 µs; a block of
  2 MB was about 87 ms for each key, so the limit of a block with
  colors went from 2 MB to 256 KB (`CODE_COLORS_MOST`, 3 to 10 ms at
  the limit, which is still a part of a frame at 120 Hz and more than
  one for some grammars). A grammar is built at the first text of its
  language, 27 to 402 µs each, and keeps 51 to 507 KB of memory for
  the life of the process; a document with all 37 pays each one time.
  The real fix, one of two: keep the runs of before for the frame of
  the key (moved by the bytes of the edit) and make the new ones off
  the path of the key, with a frame when they are there; or keep the
  stack of the modes of the grammar at the start of some lines, and
  start again from the last one before the edit, to the first line
  whose stack is the one of before. The limit can go up again then.
  The call that looks for the extension of a language makes its name
  small letters, and the package makes them again (`colors_of`): one
  of the two can go when the contract says who does it. The two flags
  of a diff (`Run_Flag.Added`, `Deleted`) are one thing for the core
  (one tint of the color of the role); they stay two because the
  expected runs of the package have them as two bits
  (`oracle/lib.mjs`). The frame loop has one branch more for each
  glyph: a frame of a page of code with its glyphs ready has the same
  instructions in `bench.m` (+0.8 %; `BENCHMARKS.md`, "The colors of
  code, and the header of a code card"). Not measured: a scroll on the
  real screen (the fps harness).
  `bench.m` gives no style, so its code has the color of the text: the
  style of the core with no host has no palette of code.
- **The host must call `mdcore_resize` after a new style or document**, or
  the next draw shows nothing. Form: one private `ensure_layout` in the
  core that every entry calls.
- **The source view, the open parts** (2026-12-15; the plan is a stack
  of pull requests, each with its benchmark, and the page path must
  measure the same as `main` after each one). Done: the display and the
  switch (`mdcore_set_source_mode`); and the caret, the selection (keys, a drag, a double and a triple
  click), typed text, the input method, the delete keys, cut, copy,
  paste, and Undo, with a change of the text that reads only its lines
  again (Decisions, "A change of the text reads only its lines again").
  The launch argument that the switch was behind
  (`-MarkdownPreview.nativeSourceView YES`) went with Find
  (2026-12-16): the switch is in the bar of each native editor. Also
  done: the rules of the keys (Return, Tab,
  brackets that close), the format commands, and the bar (Decisions,
  "A format command reads a target, not the caret of a view" and "The
  keys of the source view have rules of their own"). A picture that is
  pasted went in as text from the second part on. Their open parts:
  Return with text selected makes two changes of the source in one
  step of Undo; a typed key parses the block of the caret one more
  time when the host asks for the state of the bar (the piece of the
  looks is parsed for the same key: one parse could give the two); the
  highlight command of the web editor ("==") has no native form in
  either view; code and a table from the bar are made only where they
  are a block of the page. Next, in this order:
  Also done: the looks of the Markdown (Decisions, "The looks of the
  Markdown in the source view come from the parser, by piece"). Their
  open parts: the address and the title in the second mark of a link
  are split at the first space, from the bytes (the parser knows the
  two ranges and does not give them yet), so "(<a b> "t")" is wrong;
  a definition of a link, an escape, and an entity have no look; raw
  HTML in a list or a quote takes the marks of those at the start of
  its later lines into its grammar (they are not gray), and a tag in a
  text that goes over two lines there is two ranges, so its second line
  has no colors of a tag (the grammar must read the tag without the
  marks, and its runs go back to the offsets of the source); code in a fence that is in a list or a quote has no colors of
  its language (its lines start with the marks of those); the line under the
  names of the columns of a table is gray only out of a list and a
  quote; a typed key parses
  its piece two times (the document could note the marks in the parse
  that it does for the change); a document with many definitions of
  one name (the document `long` of the benchmark: 3,200) parses each
  of them with each piece that uses the name, as the page does.
  Also done (2026-12-16): Find, the rows of an item or a quote under
  its text, the direction of a line, the band of the line of the caret,
  and Writing Tools (Decisions, "Find in the source has its own
  matches, as ranges of bytes" and "A row of the source has a start of
  its own"). Their open parts: the direction of a line is read from its
  first letter with a table of scripts, and the shaper has its own
  rule for the order of the glyphs (the two say the same for Hebrew
  and Arabic text; a line that starts with a digit of those scripts or
  a direction mark can differ: `text` should give the direction of
  the shaped paragraph); the selection of the page across text of two
  directions has no width where a match has one now
  (`text.line_x_span` is used by the matches of the two views and by
  the selection and the strike line of the source); a selection or a
  match that ends in the middle of a run of the other direction is one
  rectangle between its two ends in the two views, so it can cover
  letters that are not in it (a rectangle for each visual run is the
  full answer); a key while the
  matches show moves each match after it (8 bytes each: a search for
  one letter in 10 MB is a million of them); the prefix of a line is
  read from its bytes in `source` (`hang_prefix`), with the rule of
  the web editor, and not with `document.list_mark_at`; Writing Tools
  in the source was not run on a screen (the panel needs the pointer);
  the guess for the rows of a line that is not shaped does not count
  the hang, so a long item has a row more than its guess now and then
  (a guess with the hang read the prefix of each line of the document
  at each new width: +27 % of the instructions of that step in 10 MB).
  (6) The numbers of the source view as a whole are in
  `BENCHMARKS.md` (2026-12-16): the page as on `main` (±1.3 % of the
  instructions, the same heap), a key in the app 12 to 24 % below a
  key in the page, 9 to 11 MB more memory. Open from those numbers: a
  key in the app is about three times its cost in the core (13.1
  against 4.09 million instructions at the top of `real`; the two
  steps are near, not the same); the host does the rest, a part of it
  the refresh of the inspector and the outline of all of the document,
  the same open part as for the page. The cost of a key in the web
  editor was not measured (a key in the background does not reach it).
  Known gaps of the display: a tab has the width that the text system
  gives it, not four characters; a very long line (a picture as
  base64) is shaped whole, where only its rows in the view are needed;
  a line that ends with a carriage return alone is no line end here
  and is one in `document` (the outline counts it).
- **`mdcore.odin` holds the view's state** (the shown and kept window and
  its rules), which can be tested only through a real Metal layer. A
  renderer with no surface exists now (`mdcore_create(NULL)`, for
  paper), and lays out with no GPU; the state of a view (the window,
  the frames) is still in `mdcore.odin`. Form: a `view` package.
- **The host pairs the native view with the web view in about ten
  places**, and the zoom lives in the web view when a window has one (a
  native window makes none until something needs it, and its native view
  has the zoom until then). Form: one reader protocol
  for both, with the first feature that needs a second branch.
- **Pictures of the web, the open parts** (from the review of the first
  form): a load that fails (no network, a timeout) is "no picture" for
  the core until the document is opened again, the same as an address
  with no picture; a call that forgets one address
  (`mdcore_forget_image`) would let the host try again when the network
  is back, and would serve a file that changes on the disk too. The
  store reads a picture of the web with a loop of its own, beside the
  one of Share as Link (`ShareLinkAssets.fetchWebImage`), which has
  another limit and no cache: one function with the session and the
  limit as its inputs would serve the two. An SVG has the size that the
  system reads from it; one with no size of its own was not tried.
- **Images, the open parts** (`README.md` has the list for a reader):
  the alternative
  text in the box of an image with no picture, a file that changes on
  the disk, a click and
  a menu on a picture, a pasted picture for a document with no file,
  the picture of a nearby device (Services). In Edit Mode: no
  key opens the popover of an image (the maintainer chose the click;
  a reviewer asked for a key for readers who use no mouse). Not measured: the
  memory of a document that is full of pictures after a scroll through
  all of it, and how much of its memory is the decoder's
  (`BENCHMARKS.md`, "Images"). In the core, from the review of the
  first form: the answers of the host
  (`mdcore_set_image_sizes`) find the blocks with their pictures by a
  pass of all blocks of the document, one pass for a call; an answer
  and its ask go together by the address, and the host counts the
  folders so that an answer for the folder before is dropped (a number
  that the core gives with each ask would take that from each host,
  and an address that is no valid UTF-8 comes back as another one and
  stays a box); the address and the alternative text of an image are
  in the list of the links of the document, which keeps the ones of
  each edit until a parse of all, and a comparison of two blocks needs
  the two lists (`layout_equal`) where the text itself could have
  them; the decorations of the text of a line with a picture (the box
  of code, the line through text) are placed from the font of the
  paragraph, not from the fonts of the line (`place_para`); a frame
  with pictures has a small piece of memory of its own for their list
  and a reference to each texture (`frame_begin`), where one counted
  list for each display list would do; `pictures_trim` goes through
  all textures for each display list; the render loop asks the core
  after each frame if it wants pictures (`mdcore_wants_images`), one
  more take of its lock; the pictures that the core knows
  (`layout.Pictures`) stay for the life of the view, a few bytes for
  each address.
- **Alerts, the open parts**: while the body of an alert slides, the
  pills of a code block and the selection of a drag are at the places
  of the layout, not of the frame (the check boxes, the scroll views of
  code, the pointer, and a click on a link, a footnote, a picture, or a
  diagram go through the slide: `fold_shown`, `fold_page_y`), and the height of the page changes at the last frame
  of a close. Copy and Select All in Read mode were not checked against
  the body of a closed alert. An alert with more than 256 blocks or 64 KB
  of source opens and closes with no slide (`FOLD_SLIDE_MOST`,
  `FOLD_SLIDE_BYTES`). What the reader did to an alert stays for a file
  that takes the place of another in the same view, when the title
  block is one that the two have the same (as the zoom of a diagram). The space above and below the
  card of an alert is the one of a large block of the native page, as
  above and below a table; the web page has about 4.5 points more at the
  two sides, as it has below a table. Under a fill of the card with an
  alpha (a theme), the line of the card is two lines at its sides, with
  none at its top and bottom (`append_card`). The toolbar says that a
  caret in an alert is in a quote (`quote_depth`), as the source has it.
- A drag of a picture over the page moves the caret, which shows
  only while the view has the keys: with the keys in another view (a
  search field) or in another app (a drag from Finder to a window
  behind), nothing shows where the picture goes in. A mark for the
  drag that does not need the keys would show it.
- A paste of text with line breaks into a cell of a table puts
  `<br>` for them (`document.cell_text`), also with the caret in inline
  code of the cell, where the tag shows as text of the code. Return
  there has the rule for code (`cell_break`: the break goes out of the
  marks); the paste could split its text the same way.
- **Footnotes, the open parts**: a definition whose first line starts a
  list (`[^a]: - item`) shows no number, since the item has the place
  of its mark; the mark `[^label]: ` of a definition does not show at the
  caret in Edit Mode, and Return in a definition has no rule; no key or
  menu command goes from a caret to the footnote text; the first line of
  a definition is text of a paragraph (a fence of code or a heading
  that starts there is no block); the web renderer does not read the
  inline form, and it shows the texts in a list at the end of the page,
  where the native page has them in place. And
  the way back from the text of a footnote is a scroll offset that the
  host kept: when the jump gave a part above it its real height, the
  way back is off by the change (form: the place of the reference, kept
  as the core keeps the place of a reader).
- The bullet of a list item is a record of the box (`Decor`) and not a
  character: the bullet of the system font is a fifth of the size of
  the text, and each font has its own. It and the check box of a task
  have their middle where a font has the middle of its bullet, a
  little above the middle of the small letters (`marker_middle`); the
  middle of the line box is near the middle of the capital letters and
  looks too high. The bullet knows the line that its text stands on
  (`Decor.to_baseline`) and is drawn from the whole pixel of that line
  with a size in whole pixels (`mark_quad`): each edge to its own
  pixel made it 8 or 9 pixels high and a pixel higher or lower beside
  its text from line to line. Not done: the check box is a view of the
  system that the host places in points, with no such rule; and a
  line through text and the background of inline code are placed edge
  by edge too, and could take the same rule. The pixel is of the line
  of the text as it is drawn (`mark_baseline`: the first line of text
  of the box, with the heights of its shaped line), not of a line that
  the bullet keeps for itself: the two got a move down the page with
  an addition each, and a first line with an emoji stands lower than
  the font says.
- The marker of a list item has its place from a switch on the block kind
  with each kind's padding repeated, and the first-line height of a block
  is written in two or three places for each kind.
- `layout.Font_Kind` is a middle step between a span's style and a font;
  `text.Font_Kind` is another enum with the same name.
- The page padding formula is copied from `ReaderLayoutSetting` (the web
  path cuts it to an integer, the native one does not), and the fall-back
  colors of `NativeRendererStyle` repeat the stylesheet's.

Speed and memory (the 1.1 MB document):

- `decorate_line` asks CoreText for the x of each inline code and strike
  span at layout time, for all lines. The first such call on a line costs
  more than shaping the line: 24 % of the layout's CPU (measured). Take
  the x from the glyph runs, or make these decorations in `display`.
- The document model is about 9.6 MB (measured, before the cut of the
  growth slack in this change). A block is 240 bytes and carries the
  table fields; a text is two heap blocks. One byte buffer and one span
  array for the document, and small integers, would bring it to about
  2 MB (estimated).
- The frame that makes new quads shapes the lines that came into view:
  2 ms before the window, 4 to 6 ms with it. Shape one view ahead in the
  time-boxed step between frames.
- All quads of five view heights are made again when the view moves one
  and a half, with a new GPU buffer each time. Strips of one view height
  would keep 70 % of them.
- Each number of a list item and each code line makes a paragraph
  object that is released at once outside the window. (A table cell was
  shaped two times, for its natural width and then for its lines; since
  2026-12-03 the width comes from the typesetter of the paragraph.)
- Layout records are 64 bytes for a paragraph and for a line; 40 would do.

The window around the page, left on purpose:

- The line under the find bar over the native page (macOS 27) is the
  system's, from a private view (`NSScrollPocket`, the edge view of a
  scroll view; the maintainer's choice, 2026-11-29, over a line that
  the app draws). The system's own edge is soft below the title bar;
  the hard edge style of the bar and the window's separator style were
  tried, and none changes it. The scroll view's own edge view is found
  by name and gets the hard style while the bar shows
  (`NativeRendererView.updateTopEdgePocket`): on a system with none of
  it, the bar has the soft edge. A second view of that class over the
  scroll view is not the way: its blur of the page is darker than the
  edge under the title bar, so the find bar did not match the tab bar
  above it.
- Find, the open parts: only small and large ASCII letters are the same
  letter ("É" does not find "é", which the web page does); a match is in
  one block; the panel of front matter is not searched; the count in
  the find bar follows a change of the text, and not a caret that goes
  to another block (the marks that show there are text that is
  searched, so a match can come or go); such a step of the caret finds
  all of the matches again, as each typed character does, where the
  blocks that changed would do (1.3 to 1.9 ms for 1 MB); with the caret in a block, the marks that show
  there are text that is searched; the text on a match keeps its color,
  so a dark page has darker highlights than the web page (not looked at
  on a dark page yet).
- Not checked on macOS 26.1 to 26.x, where the find bar is an accessory of
  the split view, and on macOS 15, where the view starts below the
  toolbar and a find bar lies over its first lines.

Task check boxes, left on purpose:

- The core keeps the reader's place across a new width or style, and
  across a change of the text. A place in the blocks that changed goes
  to the start of them.
- "The same for a layout" compares the number of an ordered list item,
  because the marker is drawn from it. So one item more near the top of
  a long numbered list makes all items after it again. `layout_equal` is
  a list of fields kept by hand: a `Block` in two parts (what a layout
  reads, and what is read when the page is drawn) would make it one
  comparison, and gives the source range of a block its place.
- A place is an address in the document: block, cell, byte. Find and a
  jump to a footnote use it; a jump to a heading and the way back from
  Edit mode can, and do not yet.
- After a click on a task the app makes the sidebar outline and the
  inspector numbers again for the full document, off the main thread
  (0.3 s of CPU for 725 KB). Neither changes with a task mark. This is in
  the app, for the two renderers.
- A scroll through a document that is all tasks costs 13 to 27 ms of
  main-thread time more for each Page Down (`BENCHMARKS.md`). The cost is
  in the system's check box. A lighter control, or boxes that are placed
  some at a time between frames, would lower it.
- The check box has no accessibility label (a new string that must go
  through translation), and the keyboard cannot reach it.
- The system moves the check boxes with the scroll view; the text is drawn
  by the render thread. A box can be one frame ahead of its text. Not
  measured.
- `Block.done` is on each block of an item, and
  `Block.item` says which item that is (a number from the parser). The
  two belong to the item of a list in `Shape.nest`, which has no record
  of its own yet.
- `ContentViewController` keeps the scroll place when the same file opens
  again (`isSameFile`). That is a guess of the caller's intent, and a third
  scroll channel beside the two that the web view has. One scroll intent
  on `display` (top, keep, anchor, target) for the two renderers would
  replace it.
- The task is known by its source line in the C API, because the app's
  toggle takes a line. The model has only the byte offset
  (`Block.task_mark`) and counts the line from its part when asked. A
  byte offset in the C API would follow the rule for text offsets.
- The heap depends on the size of a block in a way that is not
  explained: with a block of 280 bytes (58 in a part) the benchmark
  shows 1.6 MB less heap for 1 MB of text than with one of 264 bytes (61
  in a part), on the base and on this change. The two parts are in the
  same size class of the system (16 KB), and a part with 58 blocks of 264
  bytes does not show it. Not found: the block has 176 bytes since
  2026-11-29 and a part is in the 12 KB size class, with the heap 5 to
  10 % lower for each document (`BENCHMARKS.md`, "A large document"),
  so the numbers above are of sizes that are no more.
- The parse of 1 MB leaves about 9 MB of memory that is free but still
  counts for the process (footprint +16 MB, in use +7 MB): what md4c
  and the growing arrays needed for a moment.
- A block has the lines after it that are no block (raw HTML, the
  definitions of links, empty lines) in its range of the source, and the
  first block also the ones before it. An editor needs a rule for a
  caret in those lines.
- The buttons of one view above and below are made before the first frame
  shows. Not measurable at launch so far (`BENCHMARKS.md`).
- The core draws no box of its own. A host without a control (the
  benchmark program, another platform) shows a task with no box.

The base for an editor (the maintainer's direction of 2026-11-24, see
Decisions). Four things an editor needs that a reader does not, with
what is there and what is next:

1. **Where the text lives.** Done: the document keeps the source, and a
   block knows its range of it (the start of its first line; the parser
   copy says it). A block still has a copy of its text, because that
   text is not the source: marks are gone, spaces are one space, an
   entity is its character. Not done: the source is one piece of memory
   that each change copies (0.05 ms for 1 MB; not the cost that counts
   while the parse is full).
2. **What a block is.** Done: the blocks are in parts of one piece of
   memory each, so a later change moves the blocks of one part. Not done:
   an identity of a block that stays through a change (a place, a
   selection, and a task still use the number of the block), and the
   procedures that add and remove blocks.
3. **How the layout knows its work.** Done: records for each part by
   itself, with heights from the top of the part; a part for each part
   of the document from the start, with an estimated height while it has
   no records; a layout that is made where the view is (`lay_out`), with
   the top of the page as the thing that moves when a part above the view
   gets its real height; a block that got other text at its place
   gets its records again and the other blocks of the part keep theirs.
   Not done: the same for a block that comes in or goes out.
4. **How a change comes in.** Done: one entry for the text of the
   document (`mdcore_set_markdown`, `document.replace`). It compares the
   blocks of the old and the new text, keeps the ones that are the same
   at the two ends where they are, and makes only the parts of the
   others again; the layout keeps the records of the rest. A new
   document is the case with no block in common. Not done: the new text
   is still parsed in full (24 ms for 1 MB), because md4c reads full
   documents only; for a new document of 4 MB or more that parse is on
   a thread of its own, after the first part shows (`StagedOpen`). How to parse only what changed is not decided and
   must be measured first. And the blocks that are the same must be at
   the two ends: a text with two changes far from each other makes all
   between them again.

The order of the next steps, from the review of the second step:

- Done: the selection as a document address, with the copied text
  taken from the document.
- Done: the core keeps the reader's place (`Reader_Place`, taken from a
  frame after a scroll, put back by a new layout). Not done: the layout
  calls of a frame still take their anchor as a part (`lay_out`), so a
  change in the part of the reader, above the first line that shows,
  needs the place there too.
- Done: a changed text makes only its parts again (4).
- Done: the source text is kept and a block knows its range of it.
- Done: a change comes as a range of the source (`document.Edit`,
  `mdcore_replace_text`). No host calls it yet; the benchmark types
  through it. It still parses all of the new source: one typed
  character costs 9 to 10 ms of CPU in 1 MB, with no layout in it.
- In 9 KB a typed character costs 5 ms. That is not the parse: a
  change to one block
  lays out all blocks of its part again (58 blocks at most, with their
  text shaped again).
  A layout that makes only the changed block again is as much needed
  for a key under 1 ms as the parse of what changed. For it, the
  records of a part must let one block's records be put in the place
  of the old ones.
- Done: an edit parses only the blocks around it, and the offsets of
  the blocks count from their part. A typed character in 1 MB: the
  parse side is 0.5 ms (10 ms before).
- Done: an edit that leaves the number of blocks (a key in a block)
  changes the blocks at their place in memory, and the layout makes
  only their records again (`remake_blocks`). A typed character in
  9 KB: 1.3 ms (5 ms before).
- Not done: an edit that makes a block more or a block fewer (Enter in
  a paragraph, a paragraph joined with the next one) still makes the
  part of the change again, in the document and in the layout: 3 to
  4 ms when the view shows it. For it, the blocks below the change
  must move in their part and the records must follow; the layout has
  the address of a text (`Para.src`), which is then another one.
- The records below a changed block move by the difference of two
  heights, and a new layout adds the heights in another order. The two
  can be a last bit of a 32-bit number apart, and that adds up over
  many keys in one part, until the part is laid out again. Far below a
  pixel; the tests compare with 0.01 points.
- One procedure for each change in a part (take the records of some
  blocks out, put the ones of other blocks in, move the numbers of the
  blocks below) would do the two forms of a change that are there now,
  and the document would make parts again only when a part is full.
- Done: the first step of the editor in the core. A caret at a clicked
  place, text put in at it, the character before it taken out, its
  place for the host, and the source for a save (`mdcore_caret_set`,
  `mdcore_insert`, `mdcore_delete_backward` (now `mdcore_delete`), `mdcore_caret_rect`,
  `mdcore_source`). No part of the app calls these yet; the benchmark
  does. A key at the caret: 1.8 ms of CPU.
- Done: the host side. With the native renderer on, Edit Mode makes
  the native view take the keys (`NativeRendererView.isEditable`): no
  second view comes in and nothing is swapped, so the reader stays at
  their place. The view and the web editor are one thing for the edit
  session (`DocumentEditor`: the text changed, cancel, give the text,
  take another text), so a save, an automatic save, a conflict with
  the file on disk, and a document with no file go the ways that were
  there. Keys come through the system's text input (`NSTextInputClient`),
  so an input method and dead keys work; the text of an input method
  that is not final is in the document with no line under it, and each
  new form of it takes its place in one change of the source
  (`mdcore_caret_offset`, `mdcore_replace_text`). The caret that the
  reader sees is the system's own (`NSTextInsertionIndicator`) at the
  place that the core gives; the host tells the core to draw none, as
  it draws no check box. A path of the app that needs the web editor
  (the formatting bar and its menu, the source
  mode) asks for `editorViewController`, which is nil in the native
  view's Edit Mode; a path that needs the text or the session asks for
  `documentEditor`.
- A new document with no file (File > New) opens in the native view
  too: a window with no file is not rendered when it opens, so
  `enterEditMode` renders its text first, and the native view is there
  for Edit Mode. A change of the renderer setting during Edit Mode in
  the native view leaves Edit Mode, with the edits kept as the draft.
- Done: the keys that move the caret (`mdcore_caret_move`). A step of
  a character or a word is in the document (`document/move.odin`): a
  character is one as a reader sees it (the grapheme iterator of
  `core:unicode/utf8`, from the last ASCII byte before the place; a
  step in plain text reads two bytes), and at an end of a text the
  step goes to the text beside it (`text_beside`). A line up or down,
  and the two ends of a line, are in the layout (`caret_line_step`,
  `caret_line_end`): the line above is found with a point above the
  caret's line at the x where the keys started (`Ctx.caret_goal`), in
  steps of less than a line, until `caret_hit` gives a place of another
  line. So a click and the keys have one meaning of "the text at this
  point", a table goes up in its column, and an empty line of code and
  a block with no text are lines.
  - **A stop** (`Stop`, `stop_at`, `stop_from` in `mdcore.odin`) is a
    place that a caret can have: an address that the source has room
    for, with its offset. A move goes to an address one time
    (`move_from`), and then to the first stop from there, with no
    limit of tries. A step to the left or right goes on until the stop
    is another one in its direction, and each move but up and down
    must end before or after where it started, or the caret stays.
  - **The caret has a side** (`Ctx.caret_upstream`): the byte where a
    line of a paragraph ends and the next one starts is one address and
    two places on the page. The end of a line, and a click right of a
    line, give the address with the side "the line before"
    (`caret_place` and `caret_line` take it). An edit and each other
    move end it. It is not in `document.Address`: a selection and the
    place of the view do not need it.
  - **One writer** (`set_caret`) puts the caret at a stop and makes it
    the end of the selection. A click, a drag, a move, and Select All
    with a caret go through it; an edit goes through `caret_changed`.
  - `mdcore.odin` has no unit tests, so `bench/core.py` first walks the
    caret through two documents (`mdcore-bench <file> --caret-walk`):
    the short fixture, and one that it writes with the hard places
    (many table cells and headings with no text in a row, blocks with
    no text at the two ends, text with no spaces). A step with its
    frame: 0.5 ms of CPU (`BENCHMARKS.md`).
- Done: Return that knows its block, and the line that it makes.
  Markdown has no paragraph with no text, so the line that Return
  makes after a paragraph had no place on the page, and the caret
  stayed at the end of the text before it until a character came.
  - **An empty paragraph** (`document/empties.odin`) is a line of the
    source with nothing in it right after the lines of a block: each
    such line, also the one before the next block, as an editor of the
    lines of the source shows them (the maintainer chose that on
    2026-12-17, in place of "each but the last" of 2026-11-25, after
    the caret skipped the one empty line between a heading and a
    paragraph). The line break at the end of the source is no line.
    Each block has their
    number (`Shape.empties`, so a change of the empty lines after a
    block is a change of that block for a layout), and each is an
    address of the text of its block: the end of its last text, with
    the number of the empty paragraph in a field of its own
    (`Address.empty`; `empty_address`, `empty_of`, `empty_offset`).
    `place_of`, `address_for`, `step`, and the caret places of the
    layout know them, so a caret and the keys that move it need no
    other kind of place. Text that is typed in one goes in that line of
    the source, as in an editor of lines: right under a paragraph it is
    the next line of that paragraph (it shows as a line of its own,
    because a line break of the source shows as one unless the strict
    line breaks setting is on), after an empty line it is a paragraph
    of its own. A rule has them too (2026-12-17): it has no text, so
    only its empty paragraphs have addresses (`{block, empty = n}`,
    cell 0, byte 0), and a step goes from the line above it to its
    first empty line (`text_beside`). Backspace in its first empty line
    takes the rule out with the line, as no place of the rule is there
    to join it to. A block has none after raw HTML or a definition of a
    link (their lines are of no block), and in code with no end mark
    (the lines are code).
  - **The page shows them**, in Read mode and in Edit Mode the same
    (Decisions): the box of a block has a line of body text at its
    bottom for each (`layout.empty_height`), and those lines are the
    space above the next block, which then has no space of its own
    (`layout.space_above`); only blocks with no empty line between keep
    the space between two blocks. So the space above a block is of the
    block before it, and a change that gives that block empty lines or
    takes all of them away lays out the next block again
    (`layout.remake_after`). The empty lines after the last block of a
    closed alert show below its card: a line with nothing in it ends a
    quote, so they are lines after the alert, and the body that a fold
    hides and shows (`fold_body`) ends above them. A first form showed
    them only in Edit
    Mode, with a switch; the maintainer saw the page change between the
    two modes and said no.
  - **Return** (`document.line_break`, `mdcore_insert_break`) is of the
    block and not of the byte of the caret: in fenced code a line
    break; at the end of the text of a list item a new item of its
    kind after the lists in it (the next number, a task that is not
    done); at the end of each other text an empty line after the lines
    of the block (after the line under a heading, after the marks that
    end bold text); in an empty line one more; in an item with no
    text, that item becomes an empty line, so Return two times ends a
    list; in the text, the spaces at the caret become one line break,
    so the rest is the next line (of the same paragraph, in a
    paragraph; under a heading, a paragraph). One line break each time,
    as an editor of lines; two only where the source ends with no line
    break. The line breaks are of the kind that the source has.
  - **A delete** (`document.delete_back`) takes out an empty line and
    an item with no text; with all of the text of a paragraph, the line
    of that paragraph stays as an empty line. Return and then a delete,
    and a typed character and then a delete, give the source of before:
    the two are tested as pairs.
- Done: a caret after a space at the end of a text. Markdown leaves the
  spaces at the end of a paragraph out of its text, so the caret did
  not move for a space until a character came after it, and a delete
  took the last letter and not the space. Each paragraph and heading
  knows how many spaces its source has after the end of its text
  (`Block.end_spaces`, counted with the empty paragraphs, on the line
  where the text ends), and an address has a field for how many of
  them are before it (`Address.spaces`; order: the text, then the
  spaces, then the empty paragraphs). So each space is a place of its
  own for each user of addresses: `place_of`/`address_for` map it both
  ways, `step` goes through the spaces one at a time (a step of a word
  over all of them), the end of a line is after them, a selection with
  Shift can end in them, and `layout.caret_place` shows the caret
  after them (`caret_spaces`, not out of the column). A first form
  kept the count beside the caret (`Ctx.caret_spaces`); review found
  that a step to the right and Shift with a step to the left did not
  know it, so the count became a part of the address. A delete takes
  one of them. The page is as a reader has it. A selection of only
  spaces shows no highlight and copies no text. Not done: a space at the
  start of a text, a second space in a text (a run of spaces shows as
  one), a space before a line break in a paragraph (the caret goes to
  the start of the next line), a space before the "#" that ends a
  heading. After two spaces and then a character, the character shows
  one space after the text, so the caret goes back by one space.
- Done: text goes out as a range of the source between two places of
  a caret (`document.replace_range`, `range_edit`), for a selection
  and for each delete key. A delete key is a move of the caret with the
  selection and then that edit (`mdcore_delete` with a `Move`), so a
  delete takes what the same move goes over, with no rules of its own.
  The parser says where the two marks of each style are
  (`mark_offset` in the parser copy, `document.Pair`, with the map of
  a block when it is asked for): a mark in the range stays when its
  other mark is not in it, the two go when all of their text goes,
  spaces and a line break that would be on the inner side of a mark go
  to its outer side, and a mark that ends a style right before the same
  mark for the start of one goes with it ("`a` `b`" with the space out
  is "`ab`"). The definitions of links in the range stay, before the
  first block of the edit: they are no text. Typed text over a
  selection is the same edit with the text in it. The marks of the
  block of the caret are kept with its places (`Ctx.caret_pairs`), so
  a delete in one block is two parses, as it was: the one of the edit
  and the one of the new map.
- To do for the edit that takes a range out (`replace_range_kept`): it
  is four steps that each write the edit again (`range_edit`, the
  paragraph with no text, the line under a heading, the definitions
  that stay), each made for a review finding. A second review after
  those found two more faults in the step of the heading, of the kind
  that comes from a step that looks at the edit of the step before and
  not at the range. One list of the pieces of the source in order
  (goes, stays, stays at another place) and the new text, from which
  the edit, the caret, and the bytes that went are made one time, is
  the form to move to; the cases of `remove_test.odin` are its check.
- Not done for a delete: a range with one end in code or in a table
  and the other end in another block (nothing happens, but when the
  range has all of the text of its blocks: Select All and Delete give
  an empty document); a range over two cells of a table; a delete at
  the start of the first item of a list (the web editor makes a
  paragraph of it); a mark that stays right after a letter and before
  another mark ("a**_b_**") is text for Markdown, so the marks show
  (about 3 of 100 ranges of the test text); raw HTML that is not a
  block of the document (a comment) between two blocks goes with the
  range; an address in "<" and ">" with a part of it out is what
  Markdown reads of the rest ("<h>" is raw HTML); a delete that joins
  two blocks parses the two blocks again (five parses; the map of the
  block that the caret came from is thrown away one step before);
  a definition of a link in a quote that has more than one line
  comes out with the mark of the quote in it when it is kept; spaces
  at the start or the end of new text right beside a mark of a style
  stay inside of it ("**bX **" is no bold text), because the new text
  must stay one piece with the caret right after it for the text of an
  input method; Control-K
  keeps one text and does not add to it for some presses in a row.
  The text that Control-K takes is the bytes of the source that went,
  which the core says (`mdcore_deleted_text`): with the marks that
  went with their text, and no mark that stayed.
- Cut, Paste, and Select All are menu commands, which a test on the
  hidden display cannot send (a menu needs the app in front). Each is
  two calls that the keys check (a copy and a delete, an insert).
- Done: the marks of the inline styles show at the caret
  (Decisions). The mechanism is in the document, not in the layout:
  `Document.reveal` is an offset of the source, and a parse makes the
  two marks of each element that has that offset in it or at an end of
  it text of its block, with the style `.Mark` (gray). So a block with
  marks is a block with another text, and all that works on the text
  of a block works on it with no change: the layout, the caret and
  its steps, the selection, the map of the text to the source (a mark
  is a piece of text that is its bytes of the source), and each edit.
  The parser gives the element of each mark with the mark
  (`mark_offset`), so one parse is enough. The core sets the offset to
  the caret (`reveal_update` in `mdcore.odin`) when the caret has no
  text selected and the view takes the keys (`mdcore_set_focused`).
  It parses the block again only when the set of elements changes: a
  step in the same element changes nothing. The parse of an edit gets
  the offset of the caret after it, so a typed character in bold text
  is one parse. The caret and the ends of the selection are offsets of
  the source through such a change, and get their addresses again.
  One block gets or loses its marks by a parse of its lines from the
  same source (`document.reveal_block`), not by an edit of nothing:
  no copy of the source, no block beside it, and the links that the
  text had. Marks that show are text for a delete too: one that is
  selected goes (`replace_between` gives the edit the elements with no
  marks in the text only). Shift with a step over a mark selects the
  mark and the marks stay; and the caret comes back to the offset
  where a selection started when it is empty again (`select_from`),
  because the text with no marks has one place for some offsets.
- Done: the "#" of a heading shows for a caret in its line, by the
  same mechanism. The parser says where the text of each line of a
  heading starts (`line_offset` in the parser copy; the first form
  looked for the "#" back from the first text, which a character with
  a backslash at the start broke, and which no other kind of line
  could use), and the "#"s before it are noted (`on_line_offset`) as a
  mark with no second mark
  (`Pair.line`, `close` is -1), so the edit that takes a range out does
  not keep it and does not take it for the text. The core needed one
  line for it (`pair_has`).
- Done (the list item part was changed on 2026-11-26, see the decision
  on list marks): the mark of a list item and of a quote, by the rule
  that the second review gave. The parser gives the lines of a paragraph too,
  and what the first line of a block has before its text, from its
  first byte that is no space, is its mark (`on_line_offset`): "#",
  "-", "12.", ">", "> - ". It shows for a caret in the block, not in
  the line only: a block that the page wraps has no lines of the
  source to show marks at. The block says that its mark is in its
  text (`Shape.mark_shown`), and the layout then draws no bullet and
  no number (`place_marker`). A task keeps its check box: its mark
  ends before the "[". The mark is in the column of the text, so the
  text of the item goes to the right while it shows.
- Not done for the marks of a line: the ">" of the later lines of a
  quote, the fence lines of code, the line under a heading, a rule,
  an item of a list with no text, and a table cell that shows its
  source.
- For the other marks of a line, from a second review: the parser
  call for the lines of a heading (`line_offset`) is to become one
  call for each line of text of each block, and the rule one rule for
  each kind: the marks of a line are from its first byte that is no
  space to the start of its text (the ">" of each line of a quote
  comes with it). Lines with no text (a fence, the line under a
  heading) need a call of their own. The bullet that the layout draws
  must not draw while the mark of its item shows. The count of the
  spaces at the end of a text (`Block.end_spaces`) is to come from the
  end of the text of the line, which the same call gives: now it is
  made from a look at the source that takes the marks of a line off by
  a guess, and it counts the space of "# " when that shows as text
  (`place_of` keeps the place in the line for that). And the ends of
  the selection as offsets of the source in the core, beside the
  caret, take `select_from` and the step that gives the selection its
  addresses again out of `reveal_update`.
- Not done for the marks: the other marks of a line (the mark of a
  list item and of a quote, a code fence, the line under a heading,
  the "#"s at the end of a heading), a backslash
  before a character, an entity, and a table cell that shows its
  source (Decisions has the rules); the "<" and ">" of an address do
  not show; a move to an end of a line that makes marks show goes on
  one time to the end of the new text, so End is two moves there;
  the marks of an element go with the last text between them also
  while they show, as with no marks in the text (an edit knows each
  element but the ones with a mark that the range has a byte of).
- Next for the editor, in the order that a reader misses them: the
  fence lines of code and the line under a heading.
- Done: where the lines of a block end comes from the parser
  (`block_offset` gives the end too, `Block.lines`), as its start does.
  Before, `empties.lines_end` and `fence_line` read the lines a second
  time and guessed: a fence in a quote or an item, raw HTML right after
  a paragraph (its lines were read as lines of the paragraph, so the
  spaces at the end of the paragraph were not counted), and more, each
  a review finding. The parser knows: the closing fence and the line
  under a heading are lines of the block, the blank lines after code by
  its indent are not, an item with no text has the line of its mark.
- A selection over the spaces at the end of a text draws nothing on
  them, and a copy leaves out those spaces and the empty paragraphs
  (`text_between` and `selected_part` read bytes of the text). Over an
  empty paragraph a selection draws a narrow mark at its caret place
  (`empties_selected`, 2026-12-17, as Obsidian). The pointer is not
  the text pointer over an empty paragraph. They are places of their
  own in `Address` now (`empty`, `spaces`), so this is for the
  selection work. The lines with only ">" in a quote are no places
  yet.
- Not as the web preview for empty lines: the web preview gives lines
  with nothing in them no room, and this renderer shows each as a line,
  in Read mode too (Decisions). So the space between two blocks here is
  a line, and a document with more empty lines is longer.
- Not as the web editor for empty lines: none shows after raw HTML or
  a definition of a link (see above for the reason).
- Not done for Return: in a table; in a quote the
  new paragraph is after the quote and not in it, and a quote that
  goes on below is cut in two; in the text, the rest can become
  another kind of block when it starts with a mark ("a - b" cut before
  the "-" gives a list item), and bold text that is cut keeps one mark
  in each half; the items after a new numbered item keep their numbers
  in the source (they show right, because the first number counts); a
  source with no line break at its end has one after Return and a
  delete, and a paragraph with a block right after it has one empty
  line there after the two; a document of only empty lines has no
  block and no caret.
- Not done for the caret: a caret in a table cell with no text.
- Done: a delete of the only character between two marks takes the
  marks too ("**a**" was "****" after it, which is a rule). The Delete
  key is the range edit of one step to the left, as each other delete.
  A space that is typed at the end of bold text is still on the inner
  side of its mark until the next character comes ("**ab **" shows its
  marks for that time).
- The places of the text of the caret's block are made by a parse of
  the lines around the block after each key (one parse; kept until
  the next change for the next key). The parse of the edit read the
  same lines just before; one parse could give the two. In a list of
  some thousand items each parse is of all of the list.
- An identity of a block that stays through a change (2), and a store
  of the source that an edit changes in place, have no user yet: each
  address that the core holds is moved with each change, and the copy
  of the source is 0.2 ms for 1 MB. They wait for a thing that needs
  them (many addresses that live long, as the results of a search).
- What is left of a key that the view shows is the frame: about 1 ms,
  most of it the quads of the view, which are all made again after
  each change of the layout.
- The source is one piece of memory, and each edit makes a copy of it
  with the change (about 0.2 ms for 1 MB, the largest part of what is
  left of the parse side). A store of the text that an edit changes in
  place (a gap, or pieces) removes it.
- A piece starts at a block that is in no list and no quote. An edit
  far down a list of some thousand items parses the list from its
  start.
- A document with many definitions of one name (the long benchmark
  document has each of its 25 definitions 128 times) gives a piece all
  of them, when the piece has the first word of the name. The first one
  with a name is the one that counts; the others could stay out.
- The list of links (`Document.links`) gets the links of the blocks of
  each edit and loses none, until the next parse of all. When it is two
  times as long as the last parse of all made it, the next edit is a
  parse of all. Links that belong to their block would need no list.
- An edit that the piece is not right for costs the parse of the piece
  and then the parse of all.
- The first block of a list is `List_Start` only when no other list
  starts in its first item: for "1. - b" the list inside takes the
  mark, and the block gets the space of a later item. A layout fault
  that was there before; and an edit before such a list is a parse of
  all.
- The searches for a place in an ordered list are written out in five
  procedures of `document.odin` now. One helper is not made.

Left on purpose in the first step:

- `document.locate` and `first_part_below` search all parts (a binary
  search). Fine for the 250 parts of 1 MB.
- The search for a place in an ordered list is written out in seven
  procedures (parts, boxes, lines, spans, blocks, the matches of Find). One helper for all is
  not made.
- An address has the number of its block, which is not an identity yet
  (see 2). It is the one type that the identity changes: a selection, a
  place, and a caret all use it.
- All tops are summed again after each part that got another height
  (`sum_tops`): 250 additions for 1 MB.
- The estimate of a code block reads each of its bytes two times: at
  each new layout (each step of a live resize), and when the block gets
  its box. A line count and a longest line from the parser would make it
  one division. Not measured on a document that is mostly code.
- A view that scrolls through text with no records lays out a piece each
  half view height, and then makes its quads again and asks for the
  check boxes again. The check boxes are asked for after each layout
  change, also one that moved none of them.

Diagrams (2026-12-01), left in the first form:

- All the types of the upstream are ported (2026-12-02;
  `pkg/diagram/registry.odin`). A block of a type that the library knows
  but has not ported (none now: a type that a later upstream adds) is a
  code block, where the web page draws it. A message ("not supported
  yet") would say that the text is wrong, so there is none. A drawing
  whose markup the SVG package does not read is a code block too, for
  the same reason.
- The pills of a diagram are the web reader's view of macOS 26
  (`BlockGlassHUD`). On macOS 15 the web page has pills of HTML, and
  the native page has the same view with a material of the system for
  the glass (2026-12-07). The keyboard does not reach them (the web
  page: they show with the focus on the figure).
- Hover, click, drag, the wheel, and a pinch on a diagram were not tried
  on the hidden display (it sends no pointer to the app): the zoom and
  the pills were checked through a launch argument of Debug builds
  (`-MarkdownPreview.debugFigureControls "block,act,..."`) and the tests
  of the core. The maintainer tries them by hand.
- A drag or a step of zoom draws the pixels of the frame again on the
  queue of figures (2 to 5 ms, more for a large frame). Until then the
  frame shows the pixels that there are, moved and scaled by the shader
  to the view of now (`zoom_pixels`, `Shown_Picture.view`): the pixels
  of a view before (a late draw is kept, with the view it was drawn
  for, and the newest view is drawn next), or before the first ones the
  pixels of the figure itself. The quad is the frame, which cuts them.
- The zoom of a figure goes when its block changes, and with a caret in
  the block in Edit Mode (its code shows), as a figure of the web page
  that is drawn again.
- The message of an error is a text of the layout (`Para.src` nil): a
  selection does not take it, and the line of a bullet beside a figure
  with a message stands at its code.
- The web page wraps the lines of a message with `text-wrap: pretty`
  (all of its body text has it); the native page breaks lines where the
  next word does not fit, so a long message can break one word earlier
  or later there.
- Mixed colors of a theme with color: the SVG package gives the colors
  that WebKit gives in an off-screen view (rounded to 8 bits), and the
  same as the web window on the gray themes; with a colored theme
  (text `#3d3229` on `#f3ead9`) the web window showed 237 229 211 where
  WebKit off screen and the native page give 238 228 212, one level in
  each channel. Not found why; the web window may draw that layer with
  more than 8 bits.
- With a zoom that puts the frame between pixels (120 %), its line of
  half a point covers two rows of pixels, where the web page puts it on
  one.
- Find finds text in the code of a diagram, which shows no highlight on
  the drawing (the view goes to the frame, `layout.figure_y`), and
  finds nothing of the text that the drawing shows.
- A figure is kept by its language and its text. After a change of the
  document, the figures that no block has go with their pixels
  (`figures_sweep`), but only when a figure was made since the last
  change: the figure of a block that an edit took out, with no new
  figure after it, stays until the next one is made. A new style makes
  each again when its fonts or colors are others (`figure_look_same`);
  a new zoom alone does not. The picture of a zoom of the reader
  (`Zoom`) goes with that sweep when no figure has the zoom now; it is
  found by its key (`zoom_key`), so a zoom outlives the pictures being
  forgotten (`pictures_clear`).
- The pixels are made on one queue of the host for all views, all that
  wait in one call; a large diagram is 2 to 5 ms. A view that goes
  stops the draw after the figure that it draws (`mdcore_stop_figures`).
  A drawing has 8 M pixels at most (`FIGURE_PIXELS_MOST`): a larger one
  on a large display with a zoom is less sharp.
  `bench.m` makes none (the benchmark has no host thread for it): the
  numbers of `BENCHMARKS.md` are of the layout with figures, and the
  draw was measured by itself.
- The height of a figure block that is not laid out is the estimate of
  its code; the scroll bar moves by the difference when the view comes
  to it.
- The change of Edit Mode was checked with tests of the document and
  the layout and with the caret walk, not in the app with the keys (the
  hidden display gives the app no key focus, and a window with no keys
  shows the figure).
- A copy of all of a figure is its fenced code, and a copy of an image
  is its alternative text, as the web page gives it: the two are not
  the same rule. A copy that gives the Markdown of each selection (an
  image as `![...](...)`, bold text with its marks), at least in Edit
  Mode as the web editor does, is the maintainer's to decide.
- A move up or down out of a block that shows its source at the caret
  moves the lines below that block when it gets its other height: the
  line that the caret goes to can be higher on the screen than the line
  it left (the reader's place, the first line of the view, stays where
  it is). The other way, the line of the caret staying where it is on
  the screen and the lines above it moving, is a change of where the
  page is kept, for the maintainer to decide.
- The text of a paragraph stands about 4 points higher in its line than
  in the web page (measured above and below a figure, and above a code
  block): the gaps around a figure are the same numbers as the web
  page's, from a line that is placed another way. Not of diagrams.

The menu of the right button (2026-12-05):

- Writing Tools has the limited behavior: no change of the text in the
  page with an animation (that needs previews of ranges of text from the
  renderer), no Writing Tools for all of the document with no selection.
- Look Up draws its highlight in a system font of the height of the
  line, not in the page's font.

VoiceOver: the core describes the page, and Read mode has a tree of
elements for its blocks (Decisions, "The page describes itself for
accessibility"), and in Edit Mode the page is a text area of the
source. Open: front matter (the core has no call for its keys and
values yet), rotors of links and pictures in Edit Mode (they need source
ranges of the items of a text), `NSTextInputClient` on the source
offsets (it gives an input method only the text that is not final),
custom actions for the controls that show on hover, and the same in
Quick Look. Each needs a check by a person with VoiceOver.

Next features after that, in the order that seems best (not agreed with
the maintainer): print and export (alerts are in). Code colors are
in (Decisions, "Syntax colors"); what is open of them is above
("Syntax colors, what is not done").
