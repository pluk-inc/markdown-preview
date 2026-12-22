# Markdown core — agent guide

Read this before you change `markdown-core/` or the native renderer's host
code in `md-preview/Features/NativeRenderer/`. It says where the work
stands, what was decided, and what comes next. `README.md` in this folder
explains the structure; this file is the project log.

**Keep it current.** When a session changes the state, a decision, or the
list of open work, it updates this file in the same commit. Add to the
timeline; do not rewrite its history.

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
  are to move, as a step of this work (done, see the timeline); an HTML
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
  Edit Mode (the entry of 2026-11-26 in the Timeline), so the pill is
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
  sometimes shows no new frame for 50 to 70 ms (see the timeline,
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
  profile of a 10 MB document showed no loop over them (Timeline,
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
  is back. The
  store reads a picture of the web with a loop of its own, beside the
  one of Share as Link (`ShareLinkAssets.fetchWebImage`), which has
  another limit and no cache: one function with the session and the
  limit as its inputs would serve the two. An SVG has the size that the
  system reads from it; one with no size of its own was not tried.
- **Images, the open parts** (`README.md` has the list for a reader):
  the alternative text in the box of an image with no picture, a click and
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

## Timeline

- **2026-11-21** — Tests of the idea: an in-process renderer removes the
  wait for WebKit's helper processes. A first Odin version drew the reader
  in the real app and gave the numbers above.
- **2026-11-21** — The maintainer decided to build it for real, beside the
  web view, behind a setting. First version of the core as one flat
  package that parsed with the app's own parser copy. Pull request #665
  opened: the core, the build phase, the setting, the host view.
- **2026-11-21 to 22** — Review rounds on #665: old text after a reload,
  tables that ask for millions of cells, a full glyph atlas, code fences
  in the table scanner, a document with no text.
- **2026-11-22** — Reader style from the app: fonts, zoom, colors, dark
  mode, through `mdcore_set_style`.
- **2026-11-22** — The maintainer asked for a structure that lasts, then
  for a rewrite from zero. The core became packages with md4c inside,
  CoreText and Metal behind one file each, a document model without
  platform types, quads only for the visible part, and unit tests. The C
  API stayed the same, so the host did not change. All of it went into
  #665.
- **2026-11-22** — More review fixes: the Margins slider (`column_inset`
  in the style), blank lines in copied code, markers of empty items and of
  items that start with code. System scroll bar added. This guide added.
- **2026-11-23** — The maintainer found the scroll slower and less smooth
  than the web view's. Measured: each draw in a scroll event held the main
  thread about 7 ms. Drawing moved to a display link, the keyboard scroll
  is animated, and the display list looks up a font one time for each run.
- **2026-11-23** — The maintainer asked for main numbers that are kept
  over time. `bench/core.py` (the core, no window) and `bench/app.py` (the
  app, cold launch, from a new `nativePaint` signpost) added, with the
  first record in `BENCHMARKS.md`.
- **2026-11-23** — The first record showed 133 MB of heap for a 1 MB
  document. The cause: every paragraph and line of the document kept its
  text system objects. A terminal's scrollback gave the model: all
  content stays in a compact form, and the costly work (shaping, GPU
  cells) is done only for the rows in view. The same split here: records for all blocks, shaped text
  only near the view. Heap 133 MB to 28 MB. First stacked pull request.
- **2026-11-23** — Frames moved to a render queue, after a test that the
  maintainer asked for before the change ("we need to test with memory,
  CPU and everything else"): the main thread is free during a scroll, and
  CPU and memory do not change. Second stacked pull request.
- **2026-11-23** — A trackpad scroll of a long document was rough. A
  recording of the maintainer's scroll and a sample of the main thread
  showed the cause outside the renderer: the toolbar's share item counted
  the words of the document at each validation. Lesson for tests: a
  scroll made by code sends no events and does not show such a stop.
- **2026-11-23** — The 250 ms that a long document added to the launch
  was the sidebar outline and the inspector numbers, made before the
  window shows. Moved off the main thread for large documents.
- **2026-11-23** — The maintainer decided to keep the render thread. His
  screen recording showed the page at 60 frames a second on a 120 Hz
  display. The cause was the clock: AppKit's display links fire at 60
  there. The frames now come from a `CVDisplayLink`, on its thread.
- **2026-11-23** — The maintainer asked for the quality review on every
  pull request of the stack. The one on the first pull request read the
  full core as it stands. Its safe cleanups went into one pull request on
  top of the stack (the later ones had changed the same files); its design
  and speed findings are in Open work.
- **2026-11-23** — The maintainer saw the text run ahead of the window
  edge in a live resize. The frame for a new size went to the screen at
  once, one step before the window's own change. It is now drawn on the
  main thread and presented with its transaction.
- **2026-11-23** — Task check boxes. A first version drew the box in the
  core, a second one placed a picture of the system's box. The maintainer
  wanted the real control: the core now leaves the place empty and gives
  the host the tasks near the view (`mdcore_tasks`), and the view puts an
  `NSButton` on each. A copy of the web view's box drawing was tried and
  dropped the same day: the system's own look stays. The core's own box
  drawing went away with it.
- **2026-11-24** — The maintainer saw that the toolbar no longer showed
  the page through it. The native view started below the toolbar, so
  nothing was under it. On macOS 26 the view now goes up to the top of the
  window, and its owner gives it the height of the strip that the toolbar
  covers (`topInset`), the same value that the web view gets.
- **2026-11-24** — The maintainer saw the scroll bar jump and come back
  after a click on a task. A first fix kept the height of the page while
  the document was laid out again, which hid the effect. The maintainer
  asked for the cause to be fixed: a click was a new document for the
  renderer. The core now changes the one task in place
  (`mdcore_set_task_checked`), and the view does nothing for the text
  that it shows already. Rule from this: fix the cause, not what shows.
- **2026-11-24** — A check of all review threads of the stack found a
  late review round on the lower pull requests that nobody had answered.
  Its findings went into one pull request on top: the page beside a
  scroll bar that takes room (`mdcore_set_page_width`), the scroll
  actions of the Go menu, a forced layout for a view with no size, and
  the outline's remembered heading after a live edit. The benchmark rule
  above was made exact at the same time.
- **2026-11-24** — The maintainer saw the text cursor around the check
  boxes and in the margin. The cursor is now the text one only on a line
  of text. As in the terminal that the window technique came from, the
  core decides the shape of the pointer and the scroll view shows it as
  the cursor of its document; a link that opens will add a shape. The
  question does not wait for the core's lock.
- **2026-11-24** — The maintainer saw the page through the find bar. The
  web view never had this, because WebKit backs all of its covered strip.
  A first fix put a view of the page color behind the bar; the maintainer
  wanted the translucent look that the toolbar has, and pointed to the
  earlier fixes for the web view. Those use the system's own backing of a
  scroll view's covered edge, and the native scroll view has the same
  one, sized from its safe area. The rest of the covered strip is now
  added to that safe area. Rule from this: before something is built for
  the area around the toolbar, look at how the web view got it, and test
  with the find bar, the tab bar, and Edit mode.
- **2026-11-24** — First step of the base that later features need: a
  place in the document in place of an offset in points. A new width or
  text size showed other text, far down a document many paragraphs away.
  From the terminal that the window technique came from: a position is an
  address in the data, the view keeps one such address until the reader
  scrolls, and the top of the document is its own case. The view now asks
  the core for the place of the first text that shows and for the height
  that this place has in the new layout.
- **2026-11-24** — The maintainer set the order of the work: the base
  must carry an editor first, then the reader gets its missing features.
  First step: the blocks of the document are in parts of 16 KB, and the
  layout keeps the records of each part in one piece of memory, with
  heights from the top of the part. Nothing changes on screen. From the
  terminal that the window technique came from: data in pages of one
  allocation, sums that are changed in place with a full check of them in
  debug builds, and a warning it gives about itself (a walk from the
  first page to find a position). Two things were found by measurement,
  not by thought: the system's allocator gives 20 KB for a part of
  16.9 KB, and it does not give back the spare room of an array that
  shrinks. So a part is a little under 16 KB, and a finished part's
  records are copied once into memory of their exact size.
- **2026-11-24** — Second step of the base: the layout is made where the
  view is. A part that nobody looked at has a height that is estimated
  from its text; the maintainer agreed to a scroll bar that is a little
  less exact for that. Nothing lays out the rest in the background any
  more. A part above the reader that gets its real height moves the top
  of the page, not the text on screen, so the host's scroll offset needs
  no correction at the right moment; the page area of the scroll view
  just gets another range. A selection position got the number of its
  block, so it says the same in a layout that started at another place.
  For 1 MB: the first frame 52 ms (75 before), the End key 8 ms (0.3 s of
  layout before), a new width at the end 10 ms (0.37 s before).
- **2026-11-24** — Third step of the base: a caret and the ends of a
  selection are addresses in the document (block, cell, byte), the same
  type as the place of a view. The copied text and Select All read the
  document, so they need no layout: a copy of all of 1 MB takes 2 ms
  (0.34 s with the layout that it needed after the second step). The
  numbers in reading order that the layout kept for the selection are
  gone.
- **2026-11-24** — Fourth step of the base: the core keeps the reader's
  place. The view had carried it across each new layout with five calls
  and three values of its own; now a new layout puts the first line that
  the reader sees at the height it had, and the view draws at the offset
  that it has. The two place calls of the API are gone. This is the
  form that a change of the text needs: the core must hold the line that
  stays, because only the core sees a change before the view does.
- **2026-11-24** — Fifth step of the base: a changed text changes the
  document in place. Until now each new text was a new document and a
  new layout, also when another app saved one more line. Now the core
  compares the blocks, keeps what is the same where it is, and makes
  one part again for a change in one block. A reader far down a long
  document sees no move when the file gets text near its top. This is
  the entry that an editor types through later; it still parses all of
  the text for each change.
- **2026-11-24** — Sixth step of the base: the document keeps its source
  and each block knows its lines of it. md4c knows the lines of a block
  and gives them to no callback, so its copy here got one change, kept
  as a patch file: a callback with the start of each block. The other
  ways were worse: a guess from the places of the text (wrong for a
  block with no text of its own: an image with no words, an empty item,
  a rule, a fence) or a block parser of our own. A task click now
  changes its mark in the kept source too. `Block` has its fields in
  two groups, what a layout reads and what it does not, so the test for
  "the same for a layout" compares the first group as one value. A text
  that the document has already (the host's own save that comes back)
  is known by a comparison with the kept source and is not parsed. The
  arrays of a text are copied to their exact size, because the system
  keeps the room of an array that is made smaller in place. Cost: 1.1 MB
  of heap for 1.1 MB of source, less 0.5 MB from the exact arrays; no
  time.
- **2026-11-24** — Seventh step of the base: a change of the source is
  a range and a text. One procedure makes each change of the source,
  and the two calls of the API (a full text, a range) are cases of it.
  The parse is still full. Tests make 300 random edits of a document
  and 80 with a layout, and compare each result with a new parse and a
  new layout of the same source: the check that the parse of only what
  changed needs before it is written. The benchmark has the number
  that this work is for: one typed character, 9 to 10 ms of CPU in
  1.1 MB (the parse of all), and 5 ms in 9 KB, where it is the layout
  of the full part for one changed block, not the parse. Two
  threads that change the source at one time are in order by a lock
  for such calls, which a frame does not take.
- **2026-11-24** — Eighth step of the base: an edit parses only the
  blocks around it. The piece starts at a block in no list and no
  quote, and ends two blocks after the edit; when those two do not come
  out as they were, all of the source is parsed, as before. The first
  form sent each document with a definition of a link to the parse of
  all, and the benchmark document, which has definitions as many real
  documents do, had no gain. So the parser copy says where each
  definition is (the second callback of its one change), and a piece
  is parsed with the definitions that its words can use. Offsets in
  the blocks count from their part, so a block after an edit is not
  touched. The random edits of the step before found three faults
  while this was written, and a review that looked for a piece that is
  not the document of its source found three more (a list that goes on
  in the next list, names with letters that are not ASCII, the limit
  of the parser for uses of definitions); each is a rule and a test
  now. A typed character in the middle of 1.1 MB: 1.5 ms of CPU (10.4
  before).
- **2026-11-24** — Ninth step of the base: a key makes the records of
  one block again, not of its part. An edit that leaves the number of
  blocks changes them at their place in memory; the layout takes the
  records of those blocks out of the part, lays the blocks out, and
  moves what is below by the height that changed. An address in a
  block that a key changed (the reader's place, an end of the
  selection) stays in its text when the key was after it, and moves
  with its text when the key was before it. A typed character
  that the view shows: 1.3 ms of CPU in 9 KB (5.0 before), 3.1 ms at
  the end of 1.1 MB (6.1 before).
- **2026-11-25** — First step of the editor, in the core: a caret. The
  caret is an offset in the source; a click gives it the place of the
  text under the point, a typed text goes into the source there, and
  the character before it goes out with all that the source has for
  it. For this, the core can say where a piece of the text of a block
  is in the source and back, by a parse of the lines around the block
  that is made when it is asked for; nothing is kept. An identity for
  blocks and a store for the text were next in the plan and have no
  user yet, so they wait. A key at the caret: 1.8 ms of CPU in 9 KB,
  2.0 ms in 1.1 MB.
- **2026-11-25** — Edit Mode in the native view. The maintainer chose
  Edit Mode itself, not a hidden switch, as the place where typing is
  on. The native view takes the keys through the system's text input,
  shows the system's caret, keeps the caret in view, and is the editor
  of the edit session beside the web editor, so a save goes the way
  that was there. Checked on the hidden display: a caret, typed text,
  delete, Return, leave Edit Mode and enter it again, an automatic
  save to the file.
- **2026-11-25** — The keys that move the caret. The maintainer said
  yes to the md4c copy with its patch, and that Edit Mode shows what
  the web Edit Mode shows (Decisions). The step itself is over the text
  of the blocks, as the caret was already, so it is not made again when
  the marks show at the caret: the text of the caret's block is then
  another text, and the steps are the same. Checked on the hidden
  display with a log of the caret after each key: each arrow key with
  and without Option, Command, and Shift, through a heading, a
  paragraph of two lines, a list, a code block with an empty line, and
  a table with an empty cell; and that the view goes with the caret in
  a long document. That check found two faults that the unit tests of
  the two packages could not, and a reviewer with the task to break the
  moves found five more (a limit of tries that many cells with no text
  in a row used up; up and down that went the wrong way at a first or
  last block with no text; two at the end of a line). The answer to all
  of them was structure, not a case for each: a stop, a side for the
  caret, and one writer (Open work). `mdcore.odin` has no unit tests,
  so the benchmark script now walks the caret through two documents
  and stops when a move is wrong.
- **2026-11-25** — Return. The maintainer saw in a test build that the
  caret did not move after Return until a character was typed. Two
  causes, each of the structure: the line that Return makes was no
  place in the document, and Return put its line breaks at the byte of
  the caret, which is inside the lines of the block at the end of a
  heading with a line under it and at the end of bold text. So the
  document got empty paragraphs as places of the text of a block, and
  Return became a call that knows the block. The maintainer then chose
  the rule of the web editor for which lines show (each but the last),
  and that Read mode shows them as Edit Mode does. Checked on the hidden
  display with a log of the caret: Return after a list item, a
  paragraph, and a heading; typing and delete in the new line; Return
  two times and delete in a list; up and down through the new lines.
- **2026-11-25** — The bullet. The maintainer compared the list of a
  test build with the reference editor: the bullet was small and gray
  (the character of the system font), then too large and too far from
  the text (the circle of the web preview), and one pixel higher in one
  line than in the next. The sizes come from a measure of the bullet
  character of two text fonts (0.24 of the size across, its middle 0.30
  above the line of the text), and the pixel came from a measure of a
  screenshot: after the change each bullet is 8 by 8 pixels and 11
  above the bottom of its text, at each depth of a list.
- **2026-11-25** — A selection that goes, and the delete keys. The
  plan had four steps of structure first; two were done and two were
  not needed. Done: the parser says where the marks of the styles are,
  and one edit takes a range of the source out with the styles of the
  rest kept. Not needed: a start-side place of an address (a range
  between two places of a caret, which are end-side, has the marks
  that it must look at inside of it or right beside it), and the check
  by a parse (Decisions: what Markdown reads after an edit is the
  result). The field of its own in `Address` for an empty paragraph
  is not a part of this step: the edit works with offsets of the
  source, which have a place for an empty line and for the spaces at
  the end of a text. A delete key is a move with the selection and then
  the edit, so the core got one call for all of them and
  `mdcore_delete_backward` went. A test takes each range of a text
  with styles out and compares the text; the benchmark script does
  each kind of delete from places through its two documents. Checked
  on the hidden display with a log of the source after each key. A
  reviewer with the task to break the edit ran each pair of places of
  89 sources through it: no edit was out of the source, and four
  faults of what Markdown read after it came out (a definition of a
  link in the range was lost, a mark was left before a line break, two
  code spans became one with backticks in it, and the "<" and ">" of
  an address were kept as the marks of a style). Each has a case in
  the tests now.
- **2026-11-25** — The marks at the caret. The maintainer saw in a
  test build that the "#" of a heading does not show in Edit Mode, and
  asked for the marks as the next step. The study of the reference
  editor had a map of hidden runs between the source and what shows;
  the core did not get that map. A block with marks is made by the
  parser as a block with another text, and the document says which
  offset has its marks shown: all that reads the text of a block
  (the layout, the caret, the selection, the map to the source, the
  edits) is as it was, and no second set of coordinates came in. The
  inline marks are this step; the marks of a line are the next one.
  The walk of the caret in the benchmark script found that End went
  to the place before the marks that it made show, and later that a
  mark that was selected did not go with a delete. A reviewer with
  the task to break it compared the document with a parse of all of
  the source after each key of random runs, with 33 hard sources at
  each offset: no difference, and one fault of the caret (Shift and a
  step over a mark left the caret in a mark that did not show), which
  the walk now has a check for. The first form made a block again by
  an edit of nothing, which copied the source and added to the list of
  links each time; the efficiency review found that. Checked on the
  hidden display with screenshots: the marks of italic text, bold
  text, and a link with its target in gray at the caret, and none
  with text selected.
- **2026-11-25** — The frame for a key. The maintainer asked how our typing
  compares with an editor that states less than 10 ms. Measured from the
  key event to the frame handed to the display system (hidden 60 Hz
  display, time stamps in a test build): 11.9 ms median, 18.2 ms at worst,
  because a key waited for the next refresh. The frame for a key is now
  drawn at once on the queue of the render loop, at most one such frame
  for each refresh and none during a scroll: 3.4 ms median (4.0 ms in the
  1 MB fixture). A first form drew that frame on the main thread and
  waited there for a drawable; it was dropped. Four reviewers found that
  the new function had the name of the one that draws the first frame
  and a new size (so those no longer drew at once), and two frames that
  could draw in the wrong order; the bots found a second early frame in
  the queue and a note about a lock that was wrong. The CPU for each key
  in the app process is 5.6 ms (short) and 6.5 ms (long).
- **2026-11-25** — Undo and Redo. The maintainer asked for undo as the
  next editor task, before footnotes. The history is a package of its
  own (`src/history`), with no document in it; the core records each
  change of `change_source_held` in a command of the reader and makes
  the changes of a group again through the same entry point. The
  reference editor was read for its grouping (a time gap and an end at
  a caret move) only after the first form was written; the maintainer
  pointed that out, and the gap went from 0.6 to 0.3 s and the
  selection came into the group after it. A reviewer with the task to
  break the round trip found four faults before the PR opened: a task
  that was set with no caret was no step (a later Redo then worked on
  another text), an input method that was let go in an empty line was
  two groups, the caret after a command was taken before its last move
  (Return in a quote), and a change to the same bytes was a step. The
  bots then found a history that went on into another document with the
  same text, the forms of an input method over a selection in two
  groups, a paste that joined the typing around it, and a limit that
  did not count the records. A timing on the 1 MB fixture found Undo of
  40 typed characters at 15 ms (one parse for each character); the
  characters of a run are one step now, 0.33 ms. Undo of a delete of
  all of that document is 13 to 15 ms, a parse of what comes back.
- **2026-11-26** — Control-T and spaces. The walk of `bench.m` stopped on
  `empty-lines.md`: Control-T at the start of "A paragraph" put the
  space first, where the page does not show it, and a second Control-T
  had nothing to change. The first fix looked only at the two ends of
  the text; a reviewer with the task to break it found six more ways
  to lose a space (beside another space, at an end of a line, inside
  the mark of bold text). A space now changes places only with a
  character that is no space on each side after it, next to it in the
  source; code keeps each change. The walk passes on each test
  document.
- **2026-11-26** — List marks as in other Markdown editors. The
  maintainer tested the marks at the caret: "-" became a bullet at once,
  a task showed "- " after its check box, an empty line and a new "-"
  joined the list above, and the line jumped while it was typed. Their
  rule, checked against the values of Obsidian's Live Preview: no style
  until the space, a bullet that stays a bullet, Return two times out of
  a list, and nothing that moves while a mark is typed. A first form put
  the bullet at the edge with no step in; the maintainer chose the
  Obsidian form. The list step went from 2.1 to 1.6 body sizes, which
  broke numbers of two digits into two lines (the maintainer saw "23"
  with its "." under it); a number is one line now. Also found: a click
  under the text of a short document hit no view (the page was the
  height of its text), so an empty document could not get a caret.
- **2026-11-26** — The outline from the core. With the outline open,
  native Edit Mode got all of the text after each key and parsed it for
  the outline: about 92 ms of CPU in the 1 MB fixture. The editor now
  gives the core's headings (`mdcore_outline`, 0.24 ms there), and with
  only the outline open no text is fetched; the web editor keeps its
  path. Over 31 documents (7,473 lines of outline) the two outlines were
  the same but for three headings with typographic quotes. A reviewer
  with the task to break it found more: a byte order mark made the first
  heading a paragraph, and front matter was parsed as Markdown, so a fence
  or HTML in it could take the rest of the file. The maintainer chose to
  hide front matter for now; the core now reads it and the mark as blank
  lines, which also fixes the native page. The test copy of
  `MarkdownTOC.swift` was a copy, not a link like the others, so its
  tests did not run the app's file; it is a link now.
- **2026-11-26** — The caret after the shape of a mark line changes. Up
  from a "-" that was being typed, below a list and empty lines, put the
  caret into an empty line above it; leaving the "-" made it a list item,
  the empty lines were none in the list, and the caret kept an offset
  that no place had: it showed at the end of the item above, and typed
  text went into a new line that joined that item. After the parse
  around such a line, the caret is at the place of its address. The walk
  of `bench.m` has this sequence (`list_caret_check`).
- **2026-11-26** — A caret when Edit Mode starts. The maintainer asked
  that Edit Mode needs no click before the first key. The core puts the
  caret at the start of the first text whose line is all in a range of
  the page (`mdcore_caret_set_in`), and the host gives it the view less
  the room that a caret keeps to the edges
  (`NativeRendererView.placeCaretInView`), so the first key does not
  move the page. The first form was a loop of `mdcore_caret_set` in the
  host; each of its looks moved the caret and could show marks, which
  changed the layout under the next look. Checked on the hidden display
  with a typed key right after Command-E: a short document, an empty one,
  and the 1 MB fixture two pages down.
- **2026-11-26** — The height of the caret. The maintainer saw that the
  caret was higher than in the text views of the system and showed how
  the editor of the developer tools draws it: as high as the text of its
  line, larger in a heading. Ours was as high as the line (1.6 times the
  text with the default line spacing), as the reference editor draws it
  for code. The bar is now as high as the font of its line (ascent and
  descent), in the middle of the line: 17 pt in body text of 15 pt (24
  before), 35 and 29 pt in the two largest headings. `caret_place` still
  gives the line, for the moves of the caret; `caret_spot` gives the bar
  with it (`caret_bar`), on the baseline of the shaped line where the
  line has one, so the bar and the glyphs come from the same numbers. The walk of `bench.m` found that an empty line after a heading
  took the font of the heading; it is a line of body text.
- **2026-11-26** — A code block that is typed. The maintainer typed a
  fence at the end of a document and could not type code: Return did
  nothing, and the next characters went into the line of the fence,
  where they do not show; a second block typed after a closing fence
  joined that fence. The maintainer chose that the lines of a fence stay
  hidden in Edit Mode (not text at the caret), so a caret has no place
  in them, and the rules for the keys of a reader are in
  `document/code.odin`:
  - Code in a fence with no line of code has a place (`code_place`).
    Text there is a line of its own, with the indent of a list item and
    the ">" of a quote from the line of the fence (`code_first_line`).
  - A fence that is typed gets its closing fence at once, so the code
    takes no text after it and no fence of other code is its end, and
    the caret goes into the code (`typed_fence`, `.Opened`): text that
    is typed next is code. The rule runs at the end of each command of
    the reader (`command_end`).
  - Return in code with no line starts its first line, where the caret
    shows before (`line_break`), so a reader who types the fence and
    Return, and one who types the fence and the code, get the same.
  - Text that makes a closing fence takes the caret to an empty
    paragraph after the code (`code_exit`); with a closing fence there
    before, the typed one goes (`.Closed_Twice`). Where no empty
    paragraph can be (the next block is in a list or in a quote with
    the code), the caret goes back to the end of the code. A fence in
    the middle of closed code is no end of it: the next character makes
    its line a line of code again, as before.
  - Down from the last line of code that ends the document makes an
    empty paragraph after the code and goes there (`code_below`;
    `mdcore_paragraph_below`, which the host calls when a move down did
    not move the caret): with the line of the closing fence hidden, a
    reader had no other way to text after such code.
  A first form kept the caret in the fence lines with special cases in
  `mdcore.odin`; reviewers broke it in lists, in quotes, and after a
  typed closing fence. A second form took each typed closing fence for
  an end of the code and read a fence from the bytes of each line; a
  reviewer broke it in the middle of code and before one empty line.
  If a line is a closing fence, only the parser knows (its indent, the
  marks of the quotes that it is in): the parser records it
  (`Block.closed`, from the lines of the block that are no lines of its
  code), and no rule reads it from the bytes of a line. Three forms
  that did were each wrong in a case that a review bot found.
  A form before this one kept the caret in the line of a typed fence
  until Return, for the word after the fence (the language): the
  maintainer typed code with no Return, and it went into that line,
  where it does not show. Open: a reader cannot give or change the
  language of code (it needs a control of its own, with the lines of
  the fence hidden); a fence of more than three characters cannot be
  typed; a delete at the start of code that has text does nothing (in
  code with no text it takes the code out, `code_delete`);
  a document that is only a fence with no line break has no caret. The walk of
  `bench.m` types these (`typed_code_check`).
- **2026-11-27** — The first outline from the core. In native mode the
  sidebar's outline of a document that opens came from the app's parser
  (a second parse of all of the text, off the main thread for a large
  one), and each later one from the core: where the two differ (the
  typographic quotes and dashes of the app's parser), the first edit
  changed the titles. The host now takes the first outline from the
  native view when it has the document open
  (`ContentViewController.nativeDocumentDidOpen`,
  `MainSplitViewController.showOutlineOfNativeRenderer`): at once for a
  window that shows, and after the first frame for a document that
  waited for it. The content view says if the last `display` gave its
  document to the native renderer (`displayedInNativeRenderer`): a
  received share waits for its rules, and a native renderer that is
  there then has the document before, as a reviewer found. A rename
  gives the outline its new name, and a change of the renderer setting
  makes the outline of the other renderer. The numbers of the inspector
  still come from the text. The web renderer keeps its path.
- **2026-11-27** — The corners of the card of a code block. The
  maintainer asked that the card is as the one of the web renderer. The
  background and the border were (the same two colors, a border of half
  a point); the corners were 8 pt, and the web card (`.md-code-wrap`)
  has 16 (`CODE_RADIUS`). Compared on screenshots of one document in
  the two renderers. Not the same yet: the web card has a row with the
  language at its top and colors for the syntax.
- **2026-11-27** — The maintainer asked if the benchmark was flawed and
  how a terminal that is known for its benchmarks does it. It was: the
  spread between two runs was larger than most changes that it judged,
  the first-frame signpost came before the commit of the frame, and the
  long document was the short one many times. The method is a new one
  (`BENCHMARKS.md`, "How to measure"): two builds in turns in one run,
  instructions beside each time, cases that run alone, five documents
  more from a fixed seed, and frame percentiles. The maintainer then
  said that a wait of 15 minutes is too long while a change is made: a
  run of one case on one document against the base takes six seconds
  (`core.py --case …`), and the full run is for the pull
  request. The new documents gave numbers for two known limits (one long
  paragraph or table: 130 ms for each typed character) and one that was
  not known (the estimated height of a page of Chinese and Japanese text
  is 32 % off); the three are in Open work.
- **2026-11-27** — The panel of front matter. The native page hid front
  matter; it now shows the panel of the web page: the keys soft in a
  column of a quarter of the width, the values beside them, the items
  of a sequence as pills in the color of a link, a dash for no value,
  and a hairline below. The reference editor has blocks that are no
  text of the buffer, with a height and a place above a position, which
  its map of rows counts and no caret is in; the panel is that for the
  top of the page. A first form put its records into the first part,
  before the ones of the first block: that needed a case of its own in
  the check of the records, in the drawing, in the estimate, and in the
  layout of the first block, the panel was measured and then laid out
  again, and its texts were slices of the source, which is other memory
  after each change (a reviewer found both). The panel is now an area
  of the layout above the first part, laid out one time from a copy of
  its bytes, and a document with front matter and no block has it too.
  Not yet: text of the panel that can be selected or copied, and a way
  to change front matter in native Edit Mode. The two parsers differ
  where the app's one works on characters and line breaks of Unicode
  (U+2028, U+0085, a combining mark after a quote or a "#"); the spaces
  of Unicode at the ends of a key or a value are the same in the two.
- **2026-11-27** — Footnotes. The native page showed the source of a
  footnote; it now reads the four forms, numbers them, and shows a small
  raised number in the text. The first form put the list of texts at the
  end of the page in both modes; the maintainer said that the end of the
  file is no easy place while a reader edits, so Edit Mode keeps each
  definition where it is in the source and shows the text of a number
  in a bubble under the pointer. Read mode then had the list at the
  end, gray and smaller, with an arrow back to the number, as a second
  document with a layout of its own below the last part. On 2026-11-28
  the maintainer took that list out: the two modes show the text of a
  footnote in its place, with the same bubble and the same click. A
  reference is raw at
  the caret through a pair of marks around its label, the same way as a
  link. The open parts are in Open work.
- **2026-11-29** — Footnotes from the parser. The scan of the source
  before the parse is out: the parser copy had footnotes all the time
  (`MD_FLAG_FOOTNOTES`), with the definitions at the end and no inline
  form, so it has a second change (`MD_FLAG_FOOTNOTESINPLACE`). Two
  things are not as they were: a definition in a quote is a definition,
  and `^[^]` is an inline footnote.
- **2026-11-28** — The warm-up of the renderer at the start of the app.
  The first frame of a document with front matter was 16 % more
  instructions with two font sizes of the panel's own, and the question
  was if a font size must cost that. It must, in each renderer that has
  an atlas of glyphs, the two reference programs too: the size is in
  the key of a glyph, and a glyph is made in the frame that first shows
  it. But the benchmark of the core has the first view two times, and
  the later one is a quarter of the first: the difference is work that
  the system does one time in a process, with no need of the document.
  That work is on a thread of its own now, at the first code of the
  app. The time of all of a launch did not show the gain (it differs by
  7 to 11 % from run to run), so `bench/launch_parts.py` measures the
  parts of a launch between two signposts.
- **2026-11-29** — Find in the native page. The search field and the
  find bar did nothing there: the search ran in the web view, which has
  no page then. The core finds the text now, in the text that the page
  shows, and the view goes to each match. The maintainer chose: the
  first match at or after the top of the view, ASCII letters first, and
  Read mode and Edit Mode in one step.
- **2026-11-29** — Links that open. A click on a link of the native page
  did nothing. The core gives the link under a point, and the app opens
  it with the rule that the web page has.
- **2026-11-29** — The outline and the native page. A click on a row of
  the outline did nothing with the native page (the app asked the web
  view, which has no page then), and no row showed where the reader
  was. The two work now, in Read mode and in Edit Mode.
- **2026-11-29** — A large document. The maintainer read an article
  about the columns and the vectors of the language (`#soa`,
  `core:simd`) and asked if they give a gain for a file of 5 or 10 MB,
  with leave to change any part of the core. The first answer of the
  agent was that a Markdown file is too small for them; the maintainer
  said no to that, and was right. A profile of a 10 MB document showed
  where the time was, and most of it was not a place for a vector: the
  adapter of the parser took text a word at a time and made each text
  in arrays that grew, two loops read all of the source again, an edit
  copied all of the source into new memory, and a frame looked each
  glyph up in a hash map. The parse of 10 MB went from 83 to 38 ms, a
  typed character there from 0.72 to 0.40 ms, and the heap from 102 to
  92 MB (`BENCHMARKS.md`, "A large document"). What the article gave:
  the count of the lines and the check for runs of spaces read 16 bytes
  in a step (`scan.odin`), and the glyphs of a line are a `#soa` array
  that the text system fills. Lessons: a profile before a guess, also
  for "this is too small to count"; a table with a page for each 64
  glyphs was 0.4 to 1.8 MB more memory, because a font gives the
  glyphs of a text numbers far from each other, so the cache is a
  small table with a key; and the number of blocks in a part changes
  the cost of a jump (a first form with 63 looked like a jump to the
  end that was 81 % slower).
- **2026-11-29** — An edit before the definition of a footnote stopped
  the core. A program of random edits found it in the review of the
  large document work, in the base too. Made small, it is 39 bytes: an
  edit whose piece ends with the definition of a footnote, in a source
  with one more definition. The definitions of the rest of the source
  are parsed after the piece and make blocks, so the lines of the last
  block of the piece reach the line break between the two, one byte
  past the text that `count_empties` reads; `empty_lines` now ends the
  lines of a block at the end of that text. The same run of the program
  showed a test that did not free the places that `reveal_block` gives
  (five leaks in each run of the tests). Its third report was no fault:
  a document after an edit "is not the one of a new parse" in one of
  eight steps, because the program compared the numbers of the list
  items, which are other ones after an edit by design. The tests now
  have random edits of sources with footnotes
  (`test_random_edits_of_a_source_with_footnotes`); the test of random
  edits that was there has no footnote in its texts.
- **2026-11-29** — A large document opens in two steps. A profile of a
  document of 50 MB had shown the parse (0.3 to 0.4 s) on the main
  thread before the first page. The maintainer asked to move the parse
  off the main thread. A parse of all of the text on another thread
  alone gives no page sooner (the page needs the parse), so the view
  gives the core the first 256 KB, draws, and gives it all of the text
  on a thread of its own; the core changes the document in place, so
  the page that shows stays. Launch to the frame on screen for 50 MB:
  3.8 s to 0.7 s (the outline held the commit of the frame before), and
  to the drawn frame 1.1 s to 0.68 s; for 10 MB 0.88 to 0.68 s on
  screen; a short document the same (`BENCHMARKS.md`). The first form had a wait at 14
  entry points of the view; two reviewers found what it missed (the Go
  menu's end of the document, Edit Mode that starts in the load and
  keeps the outline of the first part, the view let go on the other
  thread) and that the core's lock for the source already makes each
  read and each change of the source wait, so the wait in the view is
  for the moment before that thread has the lock. Not tested in the
  running app: a window that closes in the load, and a save by the
  keyboard in the load (a background window takes no menu key); the
  code for the two was read by a reviewer with the task to break it.
- **2026-11-30** — A scroll key that repeats. The maintainer held Page
  Down and saw the text go back and forth at the end of a document; one
  press at a time did not show it. Each frame of a key scroll is drawn
  by the render loop, and the scroll view takes its offset after it, on
  the main thread. A key that came in a scroll ended it and started the
  next one from the offset of the scroll view, one frame behind the page
  on the screen: a step back for each repeat, which the motion hides in
  the middle of a document and which is all of the motion near its end.
  The loop now gives the offset of the newest frame of a scroll when
  the scroll ends early, and the scroll view goes there
  (`NativeRenderLoop.cancelScrollAnimation`,
  `NativeRendererView.endScrollAnimation`): for a key that repeats, and
  for each other end of a key scroll (the wheel, a jump to a heading, a
  new size). A first form gave only the next key scroll the offset of
  the loop; a reviewer saw that each other end kept the step. Measured on the
  hidden display with a temporary log of the offset of each frame, 24
  presses a second through a document of 223 KB: 13 frames behind the
  one before (8 in the last page, and up to 328 pt in the middle), and
  none after. The steps of the frames are more even too (about 290 pt
  each, where they were 90 and 380 in turns).
- **2026-11-30** — Images. The maintainer chose them as the next large
  step. The plan: the place and the size first, then the pixels of
  files (these two are done), then the web and SVG, then what Edit
  Mode needs more. Not decided by the maintainer yet: if pictures of
  the web load with no question (the web page does that, but for a
  received share), and if an HTML `<img>` is part of this or of raw
  HTML. An image is
  one character of the text of its block (`document.OBJECT`) with its
  address and its alternative text in the list of the links
  (`document.Target`, `Span.image`), as the number of a footnote is one
  thing for all of its source: so the caret, a selection, a delete, and
  Undo had nothing new to learn, and an image with no text has a place
  (the note above this said that it had none). In the first form an
  image showed as its source with the caret at it, the rule of the web
  editor; the maintainer changed that the same day (Decisions, "An
  image stays a picture in Edit Mode"). The
  text system gives the character the room of the picture (a run
  delegate, `text.Object`), so an image stands between words and a row
  of badges is one line; a line has a height of its own for it
  (`layout.Line.height`, in the room that the number of its paragraph
  had: a line is no larger). The layout keeps no record of an image:
  its place is the place of its character, and the display list makes
  its quad from that. The host reads the sizes from the headers of the
  files and gives them in one call; the core makes the blocks with
  them again in one pass, and the reader's place stays. The pixels are a texture for each picture, at the size that
  the page shows (a screenshot of 3024 px in a column of 520 points is
  decoded at 1040 px), drawn by one draw for each with the quad shader
  (`Quad_Kind.Picture`); the textures of pictures that the display list
  does not have go over 64 MB, the oldest first, and the host is
  asked again. Which picture has pixels is known in one place, the
  renderer: the layout gives each picture of the display list with
  the pixels that its place shows, and the owner draws a box for one
  with none and asks the host (`show_pictures`). The copy of pixels to
  the GPU is made before the view's state is taken, so a frame does
  not wait for it. Read in the two reference sources first: one texture for
  each picture and a state for each, a load off the main thread with
  one entry for each address, and no layout that jumps when a picture
  comes (one of them has that). The benchmark is in `BENCHMARKS.md`
  ("Images"), with a new document that is full of images
  (`pictures`): the first frame comes at the same time, a document
  with no image costs nothing more, and the pictures of that document
  cost 64 MB six seconds after its frame. The caret walk of `bench.m` goes
  through a document with images; with an image at the end of the
  first paragraph it stops at the check of a typed space, where the
  source of the image goes back to its picture and the caret is more
  to the left (a link at that place stops the walk of the commit
  before too).
- **2026-11-30** — The core writes the Markdown of an image. In the
  step before this one the host put a new description or a new address
  into the Markdown of an image with a scan of its own for the end of
  the alternative text. Three rounds of review each found a text that
  the scan read in another way than the parser (a bracket in code, a
  backtick in an HTML tag, a "<" that starts no tag, a title with a
  ">"), and one of them could take the address out of an image. The
  parser now notes the parts of each image of the block that is
  mapped, from its own marks (`Image_Source`, `image_parts`), and the
  core makes the edit (`image_edit`, `mdcore_set_image`,
  `mdcore_remove_image`): the text that stays is copied as it is, the
  new text is written with a backslash before each mark, and a new
  address comes with the title that the parser read. No scan of
  Markdown is left on this path, in the core or in the host. The host
  gives only the offset where the image starts; with no image there
  (the text changed under the popover) the call changes nothing.
- **2026-11-30** — Pictures of the web, and SVG. All of it is in the
  host (`NativeImageStore`): the core asks by the address as before.
  A view has a store for the pictures of its document, and a new one
  for each other document. An address of the web is loaded with a
  session of its own, with the system's cache on the disk and no
  cookie, and an address with no TLS as one with it (the system loads
  no other). One load goes on for an address at a time, and a load
  stops when it gets larger than 64 MB. For the size of a picture of
  the web the store reads its first 64 KB (a request for a part): a
  document with many pictures of the web loads in full only the ones
  near the view, when the core asks for their pixels. A server that
  gives no part gives all of the picture, which the store keeps. The
  sizes of the files of a document still come in one call; the ones of
  pictures of the web come as their reads end, and the answers of one
  turn of the main thread go to the core in one call.
  SVG is read and drawn by the system's image class (the decoder for
  pixels reads none): it has no pixels of its own, so its size goes to
  the core with 0 for the pixels of its file, and it is drawn again at
  each size that the page asks for. Checked on the hidden display:
  badges of the web in a row, a file of SVG, a picture of the web with
  a clear background, a picture in a `data:` address, and an address
  with no picture.
- **2026-11-30** — Pictures that move (animated GIF, PNG, WebP). The
  maintainer asked for them in this work. The animation is all in the
  host: the core got two calls and no state. `mdcore_set_image_frame`
  is `mdcore_set_image_pixels`, but the pixels take the place of the
  ones before at each size (the other call keeps the sharper ones):
  one entry of the renderer for the two (`picture_put`, `sharper_stays`).
  No new display list for other pixels of a picture that shows: the
  draw list of the renderer has the number of each picture, and a
  frame takes the texture of that number when it starts (`frame_begin`).
  A first form had the texture in the draw list, and pixels that came
  with no new display list left a freed texture there: the app stopped
  in the first run. A second form gave an animation two textures that
  took the pictures in turns; a new texture for each picture costs the
  same (16 % and 16 %, the two builds in turns), so the simple form
  stayed. `mdcore_image_shown` says if the picture of an address is in
  the view, with the pixels of its place. In the app,
  `NativeImageAnimator.swift` has the state: one timer for the next
  picture that is due. The store gives each picture complete, with its
  time and the number of plays (`NativeImageStore.Animation`), reads
  the times of a file one time, and keeps the decoder of an animated
  file, because a new decoder makes picture N from picture 0 (38 % of
  a processor before, in a Debug build). The rules: an animation moves
  only in the view (no timer runs with none there; a draw starts it
  again), only in a window that shows (not minimized, not all covered),
  and not with the system's setting for less motion; a file that says a
  number of plays stops on its last picture; a time of a hundredth of a
  second or less is a tenth, as in a browser; an animation with more
  than 4096 by 4096 pixels does not move (each of its pictures is
  decoded at the size of the file). The number of plays is the one that
  the system gives: one for a GIF that says nothing, and one more than
  the number of a GIF that says how many times it starts again. The
  timer runs for the earliest picture that is due: a first form kept a
  timer that ran, so a fast animation waited for the time of a slow one
  beside it (a reviewer found it). `NativeImageStoreAnimationTests`
  checks what the store gives; the timer is checked in the app (a fast
  and a slow GIF in one line). The reference editor
  moves pictures only in the active window; this one moves them in each
  window that shows, as a browser, so a document beside another app
  still moves. The maintainer did not decide this: ask if it is a
  problem. Measured on the hidden display, Release, from the CPU time
  of the process: a GIF of 800 by 600 at 20 pictures a second with a
  small one beside it costs 15 to 16 % of one processor (the copies of
  the pixels, the decoder, and a frame of all the view for each
  picture); 0 % with no animation in the view and in a minimized
  window. Not done: a frame draws all of the view for one new picture;
  the pixels of a picture are copied on the way to the texture (the
  decoder, the form of the core, the GPU); a still picture of a file is
  opened again for each ask and an animated one is kept, so the two
  differ when the file changes on the disk; the preview panel shows an
  animation as the system does. Not tried: an animated HEIC, and the
  setting for less motion (it changes the reader's system; the code is
  one condition).
- **2026-11-30** — Raw HTML, the first step. The maintainer chose it as
  the next large part after images (from: code colors, raw HTML,
  alerts, math or diagrams). Of 935 Markdown files on the maintainer's
  Mac 128 have HTML; the most used: `kbd`, `p align`, `img` with a
  width or a height, comments, `div align`, `a`, `strong`/`em`,
  `details`/`summary`, `center`, `br`. The order of the steps: the top
  of a README (this step), then the styles of text (`kbd`, `sub`,
  `sup`, `u`, `mark`, `b`, `i`, `code`), then `details`, then lists,
  tables, and quotes written in HTML.
  The parser finds raw HTML already (a block of HTML, and each tag in
  the text of a paragraph as a piece of its own): only the Odin side
  did not show it. `html.odin` reads tags, comments, and attributes
  (no parser of a browser: what it does not know is text or nothing);
  `html_parse.odin` makes text of them. A block of HTML is no block of
  the document, but each run of its text is a paragraph or a heading
  (`html_block_end`), with the lines of the block of HTML: the first
  run from its start, a later one from its own line, and a run on the
  line of the run before it goes on in that block after a line break,
  because a block has lines of its own (`block_source`). A `<div>` or
  a `<center>` stays open after its block of HTML (`Html_State.open`),
  for the Markdown blocks to its end tag; a `<p>` and a heading end
  with their block of HTML, as in a browser. What a tag says of a
  block is in its shape (`Shape.align`, and `Shape.inside` for a block
  whose lines do not have the tag). A parse of a piece does not start
  at a block that is `inside` (`starts_piece`, as for a block in a
  list): the piece is all of the tag, and the two guard blocks after a
  piece catch a tag that an edit opens or closes. So an edit gives
  what a parse of all the source gives (`test_an_edit_in_a_tag_of_html`
  types at each offset of three sources). An `<img>` is the object of
  an image with the size of its tag in its target (`Target.width`,
  `height`, `width_part`; `image_size` in the layout), and the parser
  notes it as an image for the popover (`Image_Source.html`), whose
  edit writes the attributes of the tag (`html_tag_with`). In Edit
  Mode the text of a tag is typed in place: the spaces after its last
  word on the line of the word are one space of the text, so the
  caret has a place after a typed space (the count of
  `Block.end_spaces` is of the end of a line, not of the place before
  an end tag). The reference editor reads each block of HTML with a
  full parser of HTML and does almost nothing for a tag in the text of
  a paragraph; here the two go the same way. Open: see the limits in
  `README.md`; the caret walk (`mdcore-bench --caret-walk`) stops at
  "two spaces" for a first block of HTML and at the delete after
  Return for a `<br>` and for two blocks of HTML on lines next to each
  other (the delete leaves an empty line between them).
- **2026-11-30** — Raw HTML, from the first review. The text of a tag
  that does not show (`<template>`, a `<script>` in a `<div>`) is
  hidden to its end tag also after an empty line, where the parser
  ends the block of HTML and reads Markdown again: the tag stays in
  the state of the parser (`Html_State.hidden`), text is not taken
  while it is set, and a block that started and ended in it is no
  block (`add_block`). The range of an `<img>` on more than one line
  is from the map of the lines of its block of HTML, not from the
  length of the tag as the parser gave it (line breaks of two bytes,
  the marks of a quote). An image with a width as a part of the text
  and a height has its place before its picture is there.
  From the later rounds: the text of a hidden tag is not read as tags
  (a script has "<" that starts none; the reader looks for the end tag
  of the name, `html_hidden_end`); a block that starts in a hidden tag
  and goes on after it is `inside`; a tag in the text of a paragraph
  that goes on in the next line is joined from its lines
  (`Html_State.pending`). And a hidden tag knows where it ends in the
  source when it starts (`html_hide`, `hidden_end`): at its end tag,
  or with none at the end of its own block, and what starts there or
  later shows (`html_hidden_to`). Before that, a `<template>` with no
  end tag, or with its end tag in the lines of a code block, hid the
  rest of the document.
  A document with such a tag (`Document.hides`) is parsed in all after
  each edit, and a piece that gets one with the edit is no piece: the
  end tag can be far from the start tag, so an edit there changes what
  shows at the start tag, which no piece around the edit has. A search
  for an end tag that finds none is not made again for that kind of
  tag from a later offset (`Html_State.no_end`).
- **2026-11-30** — A slow SVG held all pictures (found by the
  maintainer with the README of this repository in the first test of
  raw HTML: no picture came for many seconds, and they came after a
  change to Edit Mode). The logo of the README is an `<img>` of raw
  HTML, so it showed for the first time. It is an SVG that a tool
  exported, with nine masks that each say a region of 20000 by 20000
  units around a picture of 1272 by 1283. The system draws a mask as a
  bitmap of all of its region: 16.5 seconds for this file at each size
  (also for 32 pixels, also with no filters and no animations; 8 ms
  with no masks, but then the picture is wrong). Two changes in the
  app. `NativeSVGMasks.limited` makes the region of a very large mask
  (`maskUnits="userSpaceOnUse"`, more than 16 times the area of the
  view box) the picture and one picture more on each side: 125 ms to
  623 ms for this file, with the same pixels as the slow picture
  (compared byte by byte). And the store makes the pixels of a picture
  outside its own turn (`Task.detached` in `NativeImageStore.pixels`,
  a lock in each picture), so a picture that is slow for another
  reason does not hold the sizes and the pixels of the others: the
  actor ran each draw in its turn before, and the sizes of the web
  pictures waited behind the logo. After the two, all pictures of the
  README are there in the first capture after launch. Open: the logo
  shows as a white tile with no glass on it. The file is an animation
  (SMIL: 279 `animateTransform` and 80 `animate`, most with
  `repeatCount="indefinite"`, and `display` that changes with time),
  and the system draws the drawing with no animation. A static picture
  of it needs the values of each animation at a time (a small reader
  of SMIL), or a browser view that draws it; the end values alone give
  the same white tile (tried).
- **2026-11-30** — A block of HTML as its source at the caret (the
  decision above). The mechanism is the one of the marks at the caret:
  the parser notes a pair for each block of text of a block of HTML
  (`html_note_block`: `from` and `to` are the lines of the block of
  HTML, `line` and `whole`), so the core asks for the marks of a caret
  in it (`pair_has`, `reveal_update`), and a parse with that offset
  (`Parser.reveal` in the range of the block of HTML) makes one block
  with each line of the source as it is, in the code style
  (`html_source_block`, `Block.html_source`). The tags of the block
  are still read for what they say of the blocks after it. The source
  is other blocks than what it says (one for all of the HTML), so the
  core parses the blocks again with the same source, as for a mark of
  a list that is being typed (`reveal_block`, `Block.html`). Return in
  the source is one line break (`line_break`). `whole` keeps the
  source for a selection in it. Out with it: the edit of an `<img>`
  by the popover (`html_tag_with`), and the rule that kept a space
  before an end tag as text. The image of a point says that it is of
  raw HTML (`mdcore_image.html`), and the app opens no popover for it:
  the click puts the caret in the block. Checked with tests of the
  document (`test_a_block_of_html_shows_as_its_source_at_the_caret`)
  and the caret walk, NOT in the app with the keys: the hidden display
  gives no key focus. The caret walk passes for a document with a
  `<div>` around Markdown, with a link, and with an image in the text
  of a paragraph, and stops in others at rules that hold for Markdown
  and not for a block that changes its lines at the caret: "a line
  down that is higher" (the lines below move when the source shows),
  the caret after Return and a delete at the end of a source (it goes
  to the end of the text that shows, then the source shows again),
  and a step with the selection from the end of a source into the next
  block. Look at these with the maintainer's test.
- **2026-11-30** — The core draws and plays an animated SVG. The logo
  of the README showed as a white tile: the system draws an SVG with
  no animation (the parts of this one are hidden at time zero and show
  11 % into a loop of 4 seconds), and it draws the masked parts wrong
  also with the end values set by hand (tried). The maintainer asked
  for a way with no web view. No package plays the animation of an SVG
  (checked: the one of the reference editor draws still pictures and
  says so, two C++ ones the same, one of them plays another format;
  none in Odin): only the engines of browsers do. So `src/svg` is our
  own, for the part of SVG that export tools write, by the same method
  as raw HTML: read what real files have, and draw it with what is
  there. The XML reader of Odin reads the file. `animated` gives the
  value of an animation element at a time (values, key times, the
  easing curves of `keySplines`, `discrete` for `display`, each number
  of a path moved to the same number of the next path); `live` gives
  an attribute of an element with it. CoreGraphics draws: a mask of
  cover is the mask's content drawn into a bitmap of cover only and
  given to `CGContextClipToMask`; a drop shadow and an opacity are a
  transparency layer; a gradient is drawn in the clip of its path.
  `open` refuses a file with an element or an attribute that the code
  does not read (`known`, `check`), so the host draws that file with
  the system and nothing shows wrong: a badge of the web is refused
  (it has text). The app: `NativeSVGDrawing` (the calls
  `mdcore_svg_*`), which the store gets as a closure
  (`NativeVectorDrawings.open`), because the store is also in the
  test package, which has no core. The frames go the way of a GIF
  (`Animation`), 20 a second. `state` gives a number for all that the
  animation says at a time, and the same number draws no new picture
  (a wait in the animation); the animator gives the core no picture
  with the same pixels as the one before. Numbers, the README logo at
  256 px: one frame 2.5 ms in a loop of the core alone; in the app
  with 30 frames a second 30 to 35 % of one processor, with 20 frames
  13 to 19 %, and 0 % with the logo out of the view. 93 of the 121
  frames of its loop differ from the frame before, so the wait saves
  little for this file. Open: each new frame draws all of the view
  (the same open point as for a GIF), which is most of the cost that
  is left; the frames of a loop could be kept (about 25 MB for this
  logo); objectBoundingBox units and `use` are not read. The first
  proof is in the maintainer's test folder (`svg-proof`).
  **2026-12-01**: it also draws the SVG of the diagram library
  (`pkg/diagram`), with no system renderer: all 360 flowchart outputs
  of `oracle/expected` open (a test checks it). `style.odin` finds the
  look of each element one time in `open` (`cascade`): `style`
  declarations over attributes, custom properties down the tree
  (made when a value needs them, from all of the declarations of their
  element, with a limit of bytes and of depth for the drawing:
  `EXPANSION_MOST`; over it `open` refuses the file),
  `var()` with fallbacks, `currentColor` (a word that goes down the
  tree, the color of each element), the `font` shorthand, colors
  of CSS (`rgb()`, names, `#rgba`, `color-mix(in srgb)`, at most
  `COLOR_DEPTH` deep and `COLOR_WORK_MOST` bytes read; over it `open`
  refuses the file), a paint with a fallback (`url(#id) #f58518`, the
  fallback when the file has no gradient of that id), a stop color with
  a var(), and `min()`/`max()` of lengths. A declaration of a style
  that is no valid CSS for its property ("fill:dashed red",
  "stroke-width:2 px") is left out, as a browser does, so an earlier one
  or the attribute says the property (`valid_declaration`); one that is
  valid but not drawn here (`hsl()`, `stroke-linejoin:arcs`) still
  refuses the file. Paths have
  all commands, arcs too (`arc_segments`, with the radius that grows);
  dashes, caps, joins, opacities of fill and stroke, polygons, nested
  `svg`, `a` as a group. `image` draws nothing: a figure keeps its
  place empty (`empty_images`), and `open` refuses another file with
  one, which the system then draws. Text: `text_runs` and
  `place_runs` (no platform) make the runs of a `<text>` and place each
  chunk by its anchor; `draw_darwin.odin` measures and draws them with
  CoreText ("sans-serif" is the system font), with sub and super moved
  by half the height of the font, as browsers do. The XML reader drops
  the spaces at the ends of a text, so `open` marks them first
  (`keep_end_spaces`), and pads its copy of the file so the reader
  does not lose memory on a long value. Compared with WebKit at 2x
  with the same font (Arial) in both: median difference 0, worst 15.6
  of 255 (an `image` from the web). With the system font, text is
  about 8 % wider than WebKit's system-ui, which picks another optical
  size; CoreText's width is near the Arial widths that the layout
  uses. Open and draw at 2x: 0.13 ms median, 2.4 ms for the largest.
  The source shows in the card of a code block, not as inline code on
  each line (the maintainer asked for it after the first look:
  "can i show code in codeblock not inline code?"). It stays a
  paragraph for the keys (`Shape.card`: the layout puts the card of a
  code block around its lines and uses the font of code), because a
  code block has rules of its own for the keys (fences, the indent of
  code) that are wrong for HTML.
- **2026-12-01** — Formulas of math. The maintainer chose them after
  raw HTML ("i have lots of students who uses markdown rendere they
  uses lots of fornmualas"). The decisions are above ("The layout of a
  formula of math is a library", "A formula is an object of the
  text"). In: `$…$` and `$$…$$` in each text (lists, tables, quotes,
  headings, links), a fenced block of `math`, the color and the size of
  the text around, a formula alone in the middle of its lines (since
  2026-12-17 beside the marker in the first block of a list item, a
  task, a note or an alert title, as the maintainer asked), one
  that is too wide drawn smaller (to half at the least), an error as
  the source in red. Of the 915 examples of KaTeX's list of functions
  911 have a layout (`formula_test.odin`). Glyphs are glyphs of the
  atlas (a font of the bytes of a file at each size that is asked
  for), lines are rectangles, and a path is a shape of the gray atlas
  (`text.cache_shape`), drawn one time for a size, in pieces of half
  the width of the atlas when it is wider. The marks are the marks of
  the web renderer: what is on the outer side of a "$" does not count
  ("a$x$b" has a formula), and the line breaks of a formula stay in
  its LaTeX (a comment ends at one).
  Not done: a formula keeps its place in a line and does not break at
  the end of one; the source of a formula with lines shows in one line
  at the caret (a line break of a paragraph is a space); a dashed line
  (`\hdashline`) is solid; a character that the fonts of KaTeX have
  not is of the body font, or of the font that the system has for it,
  with the width that the library gave it;
  `\\(…\\)` and `\\[…\\]`, which the web renderer reads as formulas
  too, are text;
  Find does not look in a formula; a selection shows the room of a
  formula, not its glyphs in another color; the layouts that are kept
  (4096 at the most) are dropped all at one time; the three commands
  of `pkg/ratex/README.md`. The caret walk of `mdcore-bench` allows
  one point for the line of a formula that shows as its source, and it
  still stops in a document where the source of a formula has more
  lines than its box ("a line down that is higher": the block above
  the caret got lower, which also a long address of a link does).
- **2026-12-01** — Code blocks have the buttons of the web page (Copy,
  Wrap) on the code block under the pointer: the same glass pill
  (`BlockGlassHUD`). A line of code is one line, as wide as its text,
  as on the web page; the maintainer chose that as the default. Wrap
  wraps one block. The sideways scroll is the system's (the
  maintainer: "use native things always"): a small scroll view over
  the card (`CodeScrollView`, placed as the task boxes are,
  `mdcore_scrolling_codes`) takes the scroll over the card and gives
  the wheel steps, the momentum, the bounce and the scroller; the core
  moves the text to where it is
  (`mdcore_code_scroll_to`, also past the ends for the bounce). A first
  version with its own scroll code had no wheel steps and no bounce.
  A scroll view keeps a scroll that goes up and down and does not give
  it to the page around it (the maintainer found that the page did not
  scroll with the pointer on a code block). The window's local monitor
  looks at the first event of each gesture (it has a move: measured)
  and marks the scroll view of a block for a sideways one; its hit test
  takes the scroll only then, and the window gives each other scroll to
  the page. Measured with a frame log and the maintainer's trackpad:
  with a `scrollWheel` of its own in the scroll view (a first form)
  AppKit turned off responsive scrolling for it and the block moved with
  the events, at about 60 a second; a monitor that called `scrollWheel`
  itself was still uneven. With the hit test, a step and a frame each
  8.3 ms while the block moves, as for the page. Each block has a number
  for the host (`id`: its part and its start in the part).
  A caret that goes past the edge moves its block too. The lines of a
  block that moved start that much left (`Line.x`), so clicks, the
  selection, the caret and Find need nothing more; the display cuts
  each quad of the block at its card (`clip_x`, on the CPU, no
  scissor). The box has the state that shows (`Box.code_x`, `widest` -1
  for wrapped): an edit above a block gives it another key (its part
  and its start in the part, `Code_Key`) and keeps its records, so the
  box and not the key is what is true then. The map by key is for when
  the records are made again (a new width, an edit in the block); after
  an edit above it, that gives the block its first state. Another
  document forgets the map and lays out each changed block again
  (`mdcore_forget_code_views`). Find and the caret move a block
  sideways to show their place; a move up or down keeps its column
  when its block moves; the host hides its caret out of the card
  (`mdcore_caret_hidden`). `code_blocks.odin`.
- **2026-12-01** — Frames of 40 to 60 ms in a scroll of the page of a
  long document (200 KB, about 30 in one scroll from top to end), on
  `main` too: the render thread waits in `CAMetalLayer.nextDrawable`,
  not for work of the core. Open; measured with the page's scroll bar
  moved through Accessibility on the hidden display.
- **2026-12-01** — Copy in Edit Mode gives the Markdown source of the
  selection (the maintainer's decision; the rules are in Decisions, "A
  copy in Edit Mode"). `document/copy.odin` maps the two addresses of a
  selection to a range of the source (`copy_range`), with a map of the
  two end blocks only, so it needs no layout; `mdcore_selection_source`
  is the call of the host, and Cut puts `mdcore_deleted_text` on the
  pasteboard in place of the text of the page. Read mode has Copy as
  Plain Text of the Edit menu now (before, the item was off with the
  native page). Checked: unit tests for each rule (`copy_test.odin`),
  and a program on the C API with the keys of Edit Mode (Shift and an
  arrow, Select All, a cut and a paste). Not checked in the window:
  Copy and Cut are items of the Edit menu, which are off while the app
  is not in front, so the hidden display cannot send them (Open work).
  Found on the way: the web reader's Copy is not the text of its page.
  It writes the Markdown source for a selection over whole blocks (its
  lines from `data-source-line`, with the text and HTML of a part of a
  first or last block) and the text for a selection in one block, and
  Copy as Plain Text is its item for the text. The decision of this
  day kept Read mode as it was, on the belief that the web reader copies
  text: a question for the maintainer (Open work).
- **2026-12-02** — Copy in Read mode is the copy of the web reader (the
  maintainer's answer to the question of 2026-12-01; the rules are in
  Decisions, "A copy in Read mode"): `document.reader_copy` takes the
  first and the last block of the selection, their lines or their page
  text, and the source between them; `mdcore_selection_reader_copy` is
  the call of the host. It needs no layout and no map of the marks.
  Checked: unit tests for each rule (`copy_test.odin`), with the outputs
  of the web reader's rule on the same documents.
- **2026-12-02** — The long drawable waits of a fast scroll (the entry
  above). They are the compositor of the system, not the app: a small
  program with a bare Metal layer in a window, drawn from a
  `CVDisplayLink` with no work in its frames, had the same pauses of
  50 to 67 ms, about 1.6 a second, with two and with three drawables,
  on the hidden display, on the built-in 120 Hz display, and on an
  external one, in one pattern that came again every 5 seconds. In the
  app, a frame's wait ended when the frame before it reached the screen
  (its presented handler, within 1 ms), and the GPU time of a frame was
  below 1 ms. The same waits came with a driver that asked the render
  loop for frames and did not move the scroll view, so the main
  thread's transactions are not the cause either. On the Mac of the
  measurement `colorsync.useragent` and `colorsyncd` used 60 % and 40 %
  of a core for hours, parsing property lists; that can be the cause
  of the pauses, and was not proved. The hidden display at "120 Hz"
  shows frames at 60 a second only, so it cannot test 120 Hz pacing.
  What the app changed: three drawables, a drawable before the scroll
  offset (`mdcore_wait_for_drawable`), and no frame of the loop while
  a frame of the main thread waits for its transaction (see Rules).
  The reference programs: the terminal draws into three surfaces of
  its own and waits only for its GPU work, the editor has three
  drawables, gets the drawable of a frame before the frame from its
  display link, and presents with the transaction only for a frame
  that must go with the window. A frame after a pause now shows the
  page where it is (the offset was up to 60 ms old at the 99th
  percentile, now 2 ms); the pauses stay. Numbers in `BENCHMARKS.md`,
  "Drawable waits in a fast scroll". Not measured: the real 120 Hz
  screen with the maintainer's trackpad.
- **2026-12-01** — Diagrams in the native page, through the first
  extension. The structure that the maintainer asked for (Decisions,
  "Extensions"): the diagram library in `pkg/diagram` (the port of the
  renderer of the web page, flowcharts only so far), the extension in
  `extensions/mermaid`, the contract in `src/extension`, and one file
  that lists the extensions (`src/extensions.odin`). `build.sh` copies
  `extensions/` and `pkg/diagram` beside `src/` in its work folder (the
  imports are relative, and copies give each package one path) and has
  them in its check for a new build; `test.sh` runs the tests of the
  contract, of the extension, and of the packages of the library with
  its oracle test. The document knows which code blocks an extension
  draws only for the caret (`figure_code` in the parser: the pair of the
  lines of the block, and `Shape.as_code` with the caret in them, as for
  a block of raw HTML); the layout makes the figure while it lays out
  the block (`layout/figures.odin`), keeps it in the pictures of the
  owner by its language and its text, and gives it two records: the
  drawing (`Decor.picture`, a picture of the display list as for an
  image) and the frame (a box with an edge and a clear fill,
  `Decor.edge`, drawn as the line around a code card is). The owner makes the pixels and not
  the host: a picture of a figure in the display list that has too few
  pixels, or pixels of a theme before, waits in `Ctx.figure_jobs`, and
  the host calls `mdcore_draw_figures` on a queue of its own when
  `mdcore_wants_figures` says so (`NativeFigureDrawer`), which takes
  the markup under the lock of the state and draws it with none: a key
  and a frame never wait for a draw (2 to 5 ms each). A new style makes
  each figure again (fonts, colors, zoom: `figures_forget`), and its
  pixels show until the new ones are there. The style has the zoom now
  (`mdcore_style.zoom`), so a figure is made at the sizes of a page with
  no zoom and drawn larger, as the web page does. Checked on the hidden
  display, light and dark, wide and narrow windows: small, wide, and
  grouped flowcharts, shapes and styles, an invalid one and a sequence
  diagram as code blocks (screenshots in the session's folder); Edit
  Mode not with the keys (the window has no key focus there: it shows
  the figure). The benchmark: `BENCHMARKS.md`, "Diagrams". Open: see
  "Diagrams" in Open work.
- **2026-12-01** — The two faults that the first form of diagrams left.
  The caret walk stopped at "a line down that is not lower" in the
  document of diagrams, and on `main` too: not at a diagram, but at a
  paragraph with code at the start of a line. The marks of the code
  show at a caret there and push the last word of the line into the
  next line; one line down was found in those lines, so the caret went
  to that word, and with the caret out of the code the marks went and
  the word was at the end of the line that the caret left. The same
  root moved the caret down into the second line of the source of a
  block of HTML (its first line had no place in the lines with the
  HTML shown), and up into a diagram at the end of its code and not at
  the x of the caret. Now a move up or down whose step changes the
  marks finds the line again from the place that the caret left, in
  the lines that show after the move, until the lines stay the same
  (`line_again` in `mdcore.odin`; `test_a_line_down_from_marks_that_go`,
  `test_a_line_up_into_a_figure`). With that, the walk stopped at "a
  line down that is higher": out of the source of a diagram or of HTML
  that is lower than its source, the paragraph below moves up with the
  page. That is the page, not the move: the walk now takes the move of
  the end of the page out (`page_moved` in `bench.m`), and its document
  for the caret (`caret_document` in `core.py`) has the three cases.
  The check of Up from a list mark now wants the caret at the start of
  the item above (the left edge where the mark was), not at its end,
  which came from an empty line that went away. The walk passes for
  the document of diagrams, a document of 60 blocks of raw HTML
  between paragraphs (it stopped at "a line down that is higher" on
  `main`), `short.md`, and `samples/full.md`. A copy of all of a
  diagram is now the Markdown that makes it, its code between its two
  fences (`append_figure` in `document/address.odin`; the first fence
  as the source has it, with no marks of a list or a quote), and with
  the caret in it its code, as for a code block
  (`test_a_copy_of_a_figure_has_its_fences`).
- **2026-12-01** — The diagrams with the reviewed diagram library and
  with `main` (math, code blocks with Copy, Wrap and a sideways scroll).
  The library keeps an arena for each thread that renders
  (`render_into`, no lock); the core makes a figure on the threads of
  the host (the main thread, and the queue of the frames, whose threads
  the system ends when they are idle), so the extension frees the arena
  after each figure (`render_free`) and frees an error with
  `error_free`. The measurer of the core runs with the arena of the
  render as `context.allocator`: it puts the allocator of the layout
  back (`Figure_Measurer`), as a new size of a font goes into the list
  of fonts of the layout. A block that shows as its figure has no
  buttons of code (`code_block_at` finds none on it); with the caret in
  it, it is a code block with them (`test_a_figure_beside_code_and_math`,
  with a formula between two figures). The SVG package draws a path up
  to an error in it, as a browser does, and no longer refuses the
  drawing: the library writes "NaN" where its original does (an edge
  whose route has one point).
- **2026-12-01** — Diagrams as the web page has them (the maintainer's
  list of five). The colors of the page: the Metal layer says that it
  is sRGB, and so do the bitmaps of emoji (Decisions, "Colors of the
  page"). The tones of a diagram are the `color-mix()` of the web page,
  which the SVG package mixes; an experiment with WebKit's own pixels
  found its rule (rounded to 8 bits for a solid fill, the mix before that
  step for a fill with an opacity), and a group at half opacity is 245
  as in the web page (246 before). The size: no higher than 70 % of the
  view below the toolbar (`Layout.view_height`, `figures_refit`;
  measured: the web page's `vh` is the view below the toolbar), with the
  one difference that the maintainer agreed for a very wide diagram.
  The message of an error and of no text, in the words of the app
  (`mdcore_set_figure_messages`, `place_message`). Zoom and move in the
  frame, with the web reader's pills on macOS 26 (`Zoom`, `zoom_show`,
  `mdcore_figure_*`, `BlockGlassHUD` in the native view). The contract
  of extensions has `Made` (drawn, code, failed) and `Failure`. Checked
  on the hidden displays against the web page at the same window size:
  colors, light, dark, a colored theme, zoom 120 %, frame heights and
  corners (corners within 6 levels at their soft edge), the message
  figures; the pills and the zoom through a launch argument of a Debug
  build (`-MarkdownPreview.debugFigureControls "block,in,in,pan:30:-20"`:
  156 % and 64 % with the pills at the frame). Not tried: a pointer on
  the hidden display (hover, a drag, the wheel, a pinch, Copy, Open in
  Window), which the maintainer tries by hand. Numbers: `BENCHMARKS.md`,
  "Diagrams as the web page has them". Open: "Diagrams" in Open work.
  With the code blocks of `main`: the message of a figure that failed
  has no buttons of code either (`is_message`), and its code wraps in
  its frame, as on the web page, with no state of the reader
  (`place_code` with `card` false); the hover pills of a figure and the
  buttons of a code block are never on the same block.
- **2026-12-01** — A review of the diagrams. A byte of the code of a
  diagram had the place of the end of its frame while the drawing
  showed, so Up from the first line of the code (not from its start)
  went up, then back to the start of the figure, then up again: right
  only because `line_again` runs four times. A figure is one thing, and
  only its two ends have a place (`figure_caret`;
  `test_up_out_of_the_first_line_of_a_figure` fails for an odd number
  of steps without it); a match of Find in the code goes to the frame.
  The parser asks the extensions one time for a block (`Shape.figure`,
  the number of the extension), and the range for the caret is
  `note_source_range`, as for math and HTML. The layout opens the SVG
  of a figure when it makes it: one that the SVG package does not read
  is a code block, not an empty frame. The pixels of a drawing are 8 M
  at most. A copy of a diagram with no closing fence gets one. The
  memory: the figures that no block has go after a change of the
  document (their numbers are places for new pictures), and the number
  of a make of a figure is one count of the view that only grows, so a
  draw for a figure of before that ends after the pictures were
  forgotten puts nothing into a new one. A view that goes stops the
  draw of figures after one figure, and frames put one draw on the
  queue at a time. A new zoom alone makes no figure again. A
  decoration is 32 bytes again (`Decor_Kind`, two unions; heap of the
  benchmark -0.1 %). The settings caption no longer says that the
  native renderer has no math.
- **2026-12-01** — Review fixes of the diagrams. A draw of a figure
  that gives no pixels (no memory for its texture) is asked for again:
  `figure_draw_failed` clears the ask of that make and size only, and
  `figure_ask` waits 0.25 s, then twice as long after each failure, to
  8 s, so a drawing that never gives pixels costs no draw at each
  frame (`test_a_failed_figure_draw_is_asked_again`). The SVG package
  keeps the spaces at the ends of a text as character references
  (`&#32;`), not as the byte 1: the newer XML reader of Odin (after
  dev-2026-11) rejects a byte below 0x20 but tab and line feed, and no
  longer takes the spaces off a text (`Trim_Whitespace` is an option
  now). The installed reader (dev-2026-11) and the newer one keep a
  reference at an end of a text. `open` no longer gives the reader
  leave to change its input: with that leave the newer reader borrows
  the buffer and does not free it, and the installed one frees it in
  `xml.destroy`, so only a copy that the reader makes is owned the same
  in both. The svg tests passed against a copy of the newest reader
  (no leak, all flowchart drawings open); the code before failed two
  tests and leaked each copy there. `test_custom_properties_that_grow`
  made its drawings in the temporary allocator, which `open` frees: the
  second drawing was freed memory when it opened.
- **2026-12-01** — Review fixes of the diagrams, round two. A figure
  whose draw gave no pixels was asked for again only by a frame that
  showed the page again, and on a page that stays no frame comes: the
  figure stayed blank. The core now gives the time of the next ask
  (`layout.figures_retry_at`, `mdcore_figures_retry_in`), the host asks
  for one frame at that time after each draw of figures
  (`scheduleFigureRetry`, one wait at a time, the earliest), and a frame
  at or after that time shows the page again (`draw`,
  `Ctx.figure_retry_at`), which asks for the figure
  (`test_the_time_of_the_next_figure_retry`; the frame itself was not
  checked in the app: a draw with no memory is not easy to make). The
  custom properties of a drawing in a loop are all invalid, as in CSS,
  also one with a fallback in the loop: a var() of one takes its own
  fallback (`var_value` gives the start of the loop back up to it;
  `test_custom_properties_in_a_loop`). A CR LF or a CR alone at an end
  of a text is one LF reference, as XML reads a literal line end, not
  `&#13;&#10;` (two spaces in a text that keeps its spaces).
- **2026-12-02** — Review fixes of the diagrams, round three. A copy of
  a whole diagram block gives the fences only when it shows as a
  drawing: the core copies with `layout.selection_text`, which asks the
  layout for each claimed block (`document.Figure_Shown`, the answer of
  `block_figure`, which makes a figure of a block that was not laid out
  yet), so a type the library does not have and a failed figure copy as
  code (`test_a_copy_of_a_figure_is_what_shows`). The SVG package now
  refuses `clip-path`, `mask`, and `filter` on a `tspan`, which
  `draw_text` draws with its text and not as an element: the system
  draws such a file. The frame of a figure is a box with an edge with a
  clear fill (see "The line around a card", above).
- **2026-12-02** — The diagrams as the web page has them (the branch
  of the size, the colors, the message, and the zoom) merged with the
  review of the diagrams and the sequence type. How the two fit: a
  figure that fails in the library is a message (`Made.Failed`); a type
  that is not ported, and markup that the SVG package does not read
  (the check of the review, at the make), are code blocks
  (`Made.Code`): the text has no error there. The frame of a message is
  the frame of a figure, a box with an edge and a clear fill
  (`Decor.edge`, `edged_quads`); `is_message` knows it by its flag
  (`Decor.message`), not by its colors. The pictures of
  zooms are figures for the draw and the retry of the review (a number
  of a make from `Pictures.made`, the pixel limit, `figure_ask`), found
  by their key (`zoom_key`) and freed by `figures_sweep` when no zoom
  has them; a zoom whose figure is made again is drawn again, not
  forgotten (`figures_forget`). The sweep runs after the zooms move to
  the new numbers of their blocks. A copy takes a figure with a
  message as its code, as one that shows as a code block.
- **2026-12-02** — Review fixes of the diagrams, round four. A copy
  needs no layout: `layout.selection_text` takes the core's document and
  the style, and with no layout of the page (before the first one, after
  a new style) it makes a figure with the style that the next layout
  takes, which keeps it (`test_a_copy_with_no_layout`; copying before a
  layout crashed). The SVG package refuses a clip, a mask, or a filter
  on any element in a `<text>` (an `<a>` too). A retry of a figure stops
  while the view has no size, and the look after the frame of a retry
  waits 0.1 s for that frame: it was a loop of waits of zero. A new
  height of the view refits only the figures that have records
  (`test_a_new_view_height_makes_no_unseen_figure`). A drawing has no
  scale floor of a hundredth (`FIGURE_SCALE_LEAST` is a point), so a very
  high one stays in a frame that the view limits
  (`test_a_very_high_figure_stays_in_its_frame`). `figures_forget` gives
  each zoom picture a new number of its make, so a draw with the markup
  of the look before is dropped. In the host: a drag of a diagram counts
  in window coordinates, ends with `endDrag`, and makes the page the
  first responder; a new text hides the pills; Copy and Open in Window
  of a diagram wait for a staged load (`finishLoading`).
- **2026-12-02** — Review fixes of the diagrams, round four. The SVG
  package also refuses a `transform` on an element in a `<text>` (a
  `tspan`, an `<a>`) and an `animateTransform` of one: `draw_text`
  draws the runs with no transform of their own. The transform of the
  `<text>` itself is drawn (`draw_element`).
- **2026-12-02** — The code under the message of a long failed figure
  is laid out in steps with the figure it started with (`Layout.figure`,
  `Part.figure`, beside `code_offset`): a step no longer makes the key
  of the figure, a copy of all of the code
  (`test_a_long_message_goes_on_with_no_copy_of_its_code`).
- **2026-12-02** — The review of #757 (`/simplify`). The page had a
  `scrollWheel` of its own for Command and the wheel on a diagram: that
  turned off responsive scrolling for all of the page (measured with a
  probe: a class with that override is not
  `isCompatibleWithResponsiveScrolling`; one with `magnify` is). The
  window's scroll monitor zooms now and takes that event. The picture of
  a zoom is one record for the zoom of a block, with one number of a
  make: a view change marks it stale and does not throw away the pixels
  that a draw gives late (`figure_drawn` keeps them with their view,
  `Picture.drawn`). The draw keeps the parsed markup of the last zoomed
  figures (`figure_parsed`, by the number of the make of the markup), so
  a step does not copy and parse the SVG. A reset, and a wheel that
  rounds to 100 %, frees the picture of the zoom at once
  (`picture_free`, `Pictures.gone`, which the owner empties with the
  pixels: `free_gone`). The display culls the picture of a figure by its
  frame. `mdcore_figure_at` never waits (-1 busy). One view of pills
  for code blocks and diagrams; it keeps its block's frame in the page
  and only converts it at a scroll (`PillTarget`). The bitmap of an SVG
  is sRGB (same bytes as the device RGB before, measured).
- **2026-12-02** — A trackpad pinch zooms the native page, with the
  rule of the web view: the zoom at the start times 1 plus the sum of
  the magnifications, the limits of ⌘+ and ⌘−, saved once at the end of
  the gesture (`NativeRendererView.pinchPage`, then
  `ContentViewController.pinchZoom`). The core keeps the reader's line
  in its place (`restore_place`). A new zoom costs about 2 ms of layout
  and 10 ms of frame on `samples/full.md`, more than the time between
  two events at 120 Hz, so the events of one refresh give one zoom (a
  display link). `PageArea.magnify` is the only override: no
  `scrollWheel`, so responsive scrolling stays on. A pinch that starts
  over a diagram zooms the diagram; one that started on the page stays
  on the page. Check with no trackpad:
  `-MarkdownPreview.pinchCheck YES` (Debug,
  `NativeRendererView+PinchCheck.swift`).
- **2026-12-02** — Review fixes of the pinch. The glyph cache is
  emptied at a change of the text sizes when it is half full, and a
  full atlas is emptied once for each set of sizes and part of the page,
  not at each display (the atlas item under the open work). A pinch
  whose end went to another view (the pills, which now send a pinch to
  the page as they send the wheel) or that is under way when the view
  leaves its window is ended by the next pinch that begins, or by the
  view (`endPinch`): its zoom is saved, and the next pinch over a
  diagram zooms the diagram.
- **2026-12-02** — The owner of a pinch gesture (one diagram, or the
  page) is decided once, at its begin, and kept to its end, a cancel,
  or `endPinch` (`NativeRendererView.pinch`): a gesture that begins on
  a diagram and moves off it zooms only the diagram (at the pointer,
  kept in its frame), and one of the page never zooms a diagram. The
  web view gives the rest of a gesture to what is under the pointer;
  the native page does not. A lookup while the core is busy
  (`mdcore_figure_at` −1) is not "no diagram": the diagram whose pills
  show takes the gesture when it holds the point, else the next event
  of the gesture decides. The pinch check has the two gestures that
  cross the edge of a diagram (`runPinchCheckOwners`, with a document
  that has one, such as `samples/mermaid-heavy.md`).
- **2026-12-02** — The figures that the SVG package refused, which then
  showed as code, now draw as a browser draws them: the corners of a
  small treemap cell (`rx:min(var(--_r),0.5px)`, `min()`/`max()` in
  `length_of`), a sankey with an `idPrefix` (`fill="url(#…) var(…)"`,
  a paint with a fallback, and `stop-color="var(…)"`, read in `cascade`
  with the custom properties of the elements the stop is in), and a
  venn style with a color that is no color (left out, as CSS does). The
  only figures of the oracle that it still refuses are math as HTML
  (`<foreignObject>`), which the app does not make
  (`test_the_drawings_of_diagrams_open` counts them for each file).
- **2026-12-03** — The core side of syntax colors. The style has 13
  colors of code (`mdcore_style.code`, `base.Style.code`, after
  `find_active` and before `zoom`; the light palette of the app in
  `default_style`). The runs of a code block come from a color
  extension one time and are kept by the owner by the number of the
  block (`layout/code_colors.odin`: `Code_Colors`, `code_colors_want`
  in the layout of a code card, `code_colors_moved` at each change of
  the document before `apply_change`, `code_colors_destroy`); the
  display gives each glyph the color of its run (`display_part`,
  `code_run_after`). A first form kept the address of the text with the
  runs to know a text that changed; the tests showed that a block
  beside an edit gets its text in other memory with no change for a
  layout, so its colors went. The list is by the number of the block
  only (Decisions, "Syntax colors"). Tests: `code_colors_test.odin`
  (a test extension: digits are numbers, "let" a keyword), and one in
  `figures_test.odin` for the message of a figure. Nothing shows in the
  app yet: no color extension is registered, and the host gives no
  colors of code (Open work).
- **2026-12-03** — The header of a code card. Code in a fence has the
  row of the web page at the top of its card, with its language as the
  label ("code" for none): `place_label`, `shape_label`, `code_head`
  in `layout/code_blocks.odin`, the numbers in `layout.odin`
  (Decisions, "The header of a code card"). The first line of code is
  44 points below the top of its card, not 16. Two places that count
  the lines of code with no record from the top of the card
  (`caret_spot`, the hit test of a point in empty lines) take the
  header from the same procedure (`code_head_of`). Tests:
  `code_header_test.odin`, one in `figures_test.odin`; the tests of the
  colors leave the glyphs of the labels out (`shown_colors`).
- **2026-12-03** — Less work for the colors. A pattern of a grammar
  can say what its expression asks of the place before a match
  (`Pattern.before`: `.Line` for `^`, `.Word` for `\b`) and of its
  second byte (`Pattern.second`); the engine then does not call it
  where the answer is no (`multi_exec`, `Mode.line_rules`,
  `word_rules`, `second`). A mark is right only when the procedure of
  the pattern gives "no" for each such place: give one to a pattern
  whose first statement is that test, and to no other. A test asks the procedure of each
  marked pattern at each such place of each text of the oracle
  (`test_a_pattern_does_not_match_where_its_marks_say_so`), and the
  test that tries each rule at each place (`all_rules`) goes around
  the marks. The table of first bytes of a mode is
  memory of its own (`Mode.table`), and `text.paragraph_natural_width`
  takes its line from the typesetter of the paragraph (one shaping for
  the measure and the lines: the cells of a table, the label of a code
  card). Numbers: BENCHMARKS.md, the section of that name.
- **2026-12-03** — The language of a code block is changed in the
  label of its card (Decisions, the entry of that name; the maintainer
  asked for it the same day, in place of "later"). Core:
  `document.language_range`, `language_fits`, `language_edit`
  (`document/code.odin`, `language_test.odin`), `layout.code_label_at`,
  and the exports `mdcore_code_label_at`, `mdcore_code_label_of`,
  `mdcore_code_language`, `mdcore_code_set_language`, with the pointer
  shape `MDCORE_POINTER_LABEL`. Host: the field and its delegate in
  `NativeRendererView.swift` ("The label of a code card"). A first
  form selected the text of the field after it took the keys; the
  field then said that an editing ended, and the host took that for
  Return: the block of the field is known only after the field has the
  keys. Checked on the hidden display with the launch argument of
  Open work: the field over the label with "Swift" selected, "go" and
  Return (the label and the source change), Escape (no change), an
  empty field (the word goes), a change to "json" (the code gets the
  colors of JSON), Undo (the label and the colors of before), Redo.
- **2026-12-03** — The flags of a run of code are drawn: bold
  (semibold), italic, and the tint behind a line that a diff adds or
  takes out (Decisions, "Syntax colors"). The fonts:
  `text.font_sized` has a semibold (`font_semibold`: the weight 0.3 of
  the family, or its bold face), three kinds of font of code in the
  layout (`Font_Kind.Mono_Semibold`, `Mono_Italic`,
  `Mono_Semibold_Italic`), `code_font_runs` in `shape_para`; a line of
  code in a card knows its block (`Para.block`, from `place_code`).
  The tint: `code_tints` in `display_part`, `CODE_TINT`. The loop over
  the glyphs has no change. Tests: `code_colors_test.odin` (the fonts
  of the glyphs of a line, also after a release and after typing in a
  run; the place and the size of a tint, wrapped, moved sideways, in a
  quote, in a checked task), `text/font_test.odin`. Checked on the
  hidden display beside the web page of the same build, light and
  dark: the same faces, and the tints on the same pixels; Find and the
  selection over a tint; typing in a bold run and at the end of an
  added line in Edit Mode. Not checked on the screen: a wrapped block
  (its button needs the pointer). Not measured: the time of a frame.
- **2026-12-03** — The review of the colors of code and the header of a
  code card (`/simplify`), the owner's side, with no change of what
  shows. One owner of the order of a change in `mdcore.odin`
  (`change_moved`, the only caller of `layout.apply_change`). One
  procedure for a change of the host away from the caret (`edit_away`:
  the language of a label, the image of the popover; the host's
  `mdcore_end_undo_group` around them went, and the rules of typed
  text are not asked for an image any more). `default_style` has no
  third copy of the palette of code. Host: the style that the core has
  is kept (`coreStyle`) for the field of a label, and
  `didEditAwayFromCaret` is the one function after such a change.
- **2026-12-03** — The same review, the layout's side, with no change
  of what shows. The limit of a block with colors is 256 KB (Open work
  has the numbers and the real fix). A block with no runs keeps an
  empty entry. The label of a card is typeset one time when it fits
  (`shape_label`, `code_label_cut`), and `code_label` copies no name
  that is in small letters. The display keeps its place in the runs
  for all of the lines of a box, takes the height of a tint one time
  for a box (`code_tint_height`), and asks the text system for no
  offset for a run of all of a line with no white space at its end.
  One rule from a role to a color (`code_role_color`);
  `code_colors_of` has the test for no colors; the three kinds of a
  text of no source are one enum (`Unsourced`) with `Text_Look.soft`
  for the color. The tests of the two files of code blocks share a
  fixture (`Code_Fixture`).
- **2026-12-03** — Faults that a review of the colors of code and the
  header found. The cut of a label that is too wide is found in halves
  (`code_label_cut`): a step for each character made a copy of the
  label for each one, about 5 GB for a name of 100 KB in the line of a
  fence. A name that starts with the character of its fence is refused
  (`language_fits`): "~json" after "~~~" made a fence of four, and the
  rest of the document was code. A change away from the caret keeps the
  selection (`edit_away`), as the text here said and the code did not:
  the other end moves with the text as the caret does. Host: the block
  of the field of a label keeps showing as code while the field has
  the keys (the core is told that the page has the keys while the
  field shows), so the label of a formula or a diagram can be changed;
  the text of the field is the language before a save and before Read
  mode (`commitPendingEdits` of `DocumentEditor`). `font_test.odin`
  names no CoreText type (`text.font_named`). Not checked on the
  screen: the selection after a change of a label (the hidden display
  sends no pointer for a selection).
- **2026-12-04** — The header row and the label of a code card are
  gone (Decisions, "The card of code has no header, and the host shows
  the language"; the maintainer's choice). The first line of code in a
  fence is 16 points below the top of its card again, not 44. Out of
  the layout: the numbers `CODE_HEAD_*` and `CODE_LABEL_*`,
  `code_head`, `code_head_of`, `code_label`, `code_label_cut`,
  `shape_label`, `place_label`, `Code_Label`, `code_label_place`,
  `code_label_at`, the kind `Unsourced.Label` and `Text_Look.soft`
  (a text of no source is a marker or a message). Out of the exports:
  `mdcore_code_label_at`, `mdcore_code_label_of`, the struct
  `mdcore_code_label`, and the pointer shape `MDCORE_POINTER_LABEL`.
  `mdcore_code_language`, `mdcore_code_set_language`, and
  `mdcore_code_language_name` stay: the host shows the language in a
  pill and changes it with them. `code_header_test.odin` is gone, and
  the tests of the layout count the lines of a code card with no label
  again. The click of the caret walk of `bench.m` is at 96 points
  again (`typed_code_check`). The entries of 2026-12-03 above name
  what was there then. Not measured again: the numbers of
  `BENCHMARKS.md` for 2026-12-03 have the header rows in them.
- **2026-12-04** — The formatting bar in the native view's Edit Mode,
  its first step: bold, italic, and struck text in the bar, and code
  too in the Format menu (Decisions, "A command of the formatting bar
  is one edit"; Open work, "The formatting bar"). `Pair.style` from the
  parser, `document/format.odin` (`format_edit`, `formats_at`),
  `mdcore_format_toggle`, `mdcore_format_state`, `select_to` (the end
  of `edit_away`, now shared). Host: `FormattingEditor` and
  `FormattingControls` (`DocumentEditor.swift`), `formattingEditor` of
  the split view, `canFormatMarkdown(_:)` for each item of the Format
  menu, `noteFormatting` in the view (after each change of the caret,
  only when the state is another one). Checked on the hidden display
  with the keys of the Format menu: a word at a caret, a selection, a
  style that goes, the state of the buttons, Undo and Redo (by the
  launch argument of the label of a code card), and the bar that goes
  with Edit Mode.
- **2026-12-04** — The text style of the block in the formatting bar
  of the native view: body text or a heading of a level
  (`mdcore_format_heading`, `document.heading_edit`). The parser gives
  the lines of the text of one block for it (`block_lines`,
  `Text_Line`, from the `line_offset` callback that was there for the
  first line): the "#"s of a heading are what the line has right
  before its text, after the marks of a quote or a list item, so no
  code reads those marks. In an empty paragraph the "#"s come as text
  that is typed there (`typed`). Host: `fetchHeadingLevel` is of
  `FormattingEditor`, and the popover of the text style asks it.
  Checked on the hidden display with the keys of the Format menu: a
  paragraph to a heading and back, another level, and an empty
  paragraph with text typed after the command.
- **2026-12-04** — The link of the formatting bar in the native view
  (`mdcore_link_selection`, `mdcore_format_link`, `document.link_edit`,
  `link_source`). A pair of the parser says that it is a link
  (`Pair_Style.Link`), so the command finds the link of the caret with
  no read of Markdown. The host gives the range back that it got, and
  the core takes it only for the block of the caret and with all of
  the selection in it. Host: `fetchLinkSelection` and `insertLink` are
  of `FormattingEditor`, and the popover is on each macOS for the
  native view. Checked on the hidden display with Command-K: a link
  of a selected word, and the popover for a caret in that link.
- **2026-12-04** — The block styles of the formatting bar in the
  native view (`mdcore_format_block`, `document.code_edit`,
  `uncode_edit`, `table_edit`): a quote, code in a line,
  code in a fence with a language or with none, a new table, and no
  style. The check of an edit by a parse of its blocks is in parts now
  (`edit_parse`, `sides_same`): a command that makes another block
  asks that the blocks at the sides stay and that the result is the
  block that it wants (`edit_makes`), and `edit_keeps_blocks` is the
  check of text that stays. Code in an empty paragraph is a fence that
  the command types (`format_type`, which ends as a command of the
  keys does now, with the rules of a typed fence). `mdcore_formatting.block` is the style of
  the block for the check mark of the popover. Host: `fetchBlockStyle`
  and `setBlockStyle` are of `FormattingEditor`. Checked on the hidden
  display with the accessibility actions of the popover: code with no
  language and back, a language, a table after a block and in an empty
  paragraph (its first cell selected, then typed over), a quote of the
  table, and code in an empty paragraph with text typed in it.
- **2026-12-04** — The lists of the formatting bar and the block quote
  of the Format menu in the native view (`mdcore_format_list`,
  `mdcore_format_quote`, `document.list_edit`, `document.quote_edit`).
  The two are the first commands for each block of a selection
  (`format_blocks`: a block that the selection only touches at its
  start is not one of them). `mdcore_format_state` gives one structure
  (`mdcore_formatting`) with the list and the quote of the block too.
  The mark of a command in an empty paragraph is typed there by one
  function for the three commands (`format_type`). Host:
  `fetchListStyle` and `setListStyle` are of `FormattingEditor`.
  Checked on the hidden display with the keys of the Format menu: a
  bullet, a number, a check box, and no list for a paragraph; a quote
  on and off; a numbered list and a quote of three selected blocks.

- **2026-12-04** — A table of many rows (the maintainer's task: the
  table of 2,000 rows of the benchmark took 88 ms for its first view,
  and the same for a new width, a change, and each typed character,
  where each other document takes 7 to 12). A profile showed the time
  in the shaping of the text system (about 110,000 instructions for a
  cell), so the plan was to shape fewer cells: widths from the
  advances of the glyphs with a margin, and rows in steps. What the
  measures said, in their order:
  - The sum of the advances is up to 14 points from the shaped width
    of one cell (0.4 for a character): too far for a margin. The sum
    of the characters and the pairs, each shaped one time, is the
    shaped width (`text.Widths`: below 0.001 points for each of the
    857,375 texts of three ASCII characters in three faces of the font
    of the system, and for 23,375 random texts in each of 25 fonts,
    where a text has a sum). It is a measure and no proof, so the
    widest cells are shaped and compared.
  - Where it failed: "V:V" in the font of the system was 1.8 points
    wider than its pairs (the ":" is another glyph between capital
    letters and digits). Each character is now shaped between others
    one time, and has no number when it is another glyph there. A
    text of 20,000 characters is 0.8 % wider than its sum (the text
    system shapes it in another way), one of 10,000 is not: a cell of
    more than 4,096 bytes is shaped.
  - Rows in steps alone did not reach the goal. The table of the
    benchmark is wider than its page, a third of its cells have two
    lines, and a view at its end (a new width there, a typed
    character) needs each row above it. So a cell of plain text has
    its records with no shaping, also with two lines, and is shaped
    when it shows. The text system breaks a text of words after its
    spaces only; with "-", "/", "%", "$", "+", "|", and with a mark
    that closes at the start of a word, it breaks at other places, so
    those are not in the set (`text.widths_breaks_known`).
  - A first run of all documents showed the price for small tables:
    the pairs of a font cost more than the shaping of some cells
    (5.5 microseconds for a pair), and a cell was shaped for its width
    and again for its lines. The first view of the document of prose
    was 2 ms longer (instructions 31 to 91 % up). So a table of fewer
    than 256 cells is laid out as before, and the step that makes the
    widths keeps the shaped text of its first cells for their rows.
  - A review (`/simplify`) then: the alignment of a text is on its
    record, the frame of a table is the first records of its box, and
    the cells that were shaped for their widths are a list that the
    part keeps, so a later step does not shape such a cell again for
    its records when it is one line that fits its column (a table of
    Cyrillic text to its end: 20 ms to 0.4). Its line is shaped when
    the page shows it, and a cell of two lines or more is shaped for
    its lines.
  The table of the benchmark, before and after: first view 86 to 13 ms
  (a later view of the process 78 to 7), a new width at the end 76 to
  9, a change 79 to 10, a typed character at a caret 79 to 11; the
  instructions 86 to 91 % down; heap at the first frame 13.0 to 7.6
  MB. No other document has a row that counts. The parse row of the
  table shows 14 to 21 % more instructions with the same time: work
  of another thread that was in the long first view before (with a
  pause of 200 ms before the parse, the maintainer measured 23.3
  million, less than before). The C API did not change. Tests:
  `tables_test.odin`, `widths_test.odin`.
- **2026-12-04** — The first load of a real table (the maintainer
  opened a table of 20,000 rows in the app and waited some seconds;
  the documents: six columns, words such as "12:30", "To:", "(note)",
  "file-name.md", bold rows, rows with code, rows with Cyrillic words).
  The table of the benchmark has only words of small letters, and hid
  three things:
  - A fifth of the cells had no sum: each cell with a ":", which had
    no number at all, and the cells that are not ASCII, 26,800 of
    120,000, shaped in the widths step at each layout. A word with no
    sum was then shaped one time and kept (`text.Word`; measured for
    words of 14 scripts in 17 fonts, and wrong by 0.2 to 1.9 points
    for Hebrew and Arabic, where the space beside a word stands at its
    other side).
  - The list of the shaped cells grew by one element each time
    (`inject_at`), a copy of all of it into new working memory for
    each cell: 2.8 GB for that table, 17 % of the step in memmove, and
    a process of 5 GB (228 MB now). This came in with the list, on
    this branch.
  - The widths step does not run four times in the first frame of the
    app, as a sample of the app made it look: with the calls of the
    host in their order (`mdcore_set_style`, `mdcore_set_top_inset`,
    `mdcore_set_markdown`, `mdcore_note_scroll`,
    `mdcore_set_page_width`, `mdcore_resize`,
    `mdcore_draw_with_window`, then a caret) and the core of that app
    build, the first frame is one widths step and 565 ms, as in the
    benchmark of the core, for each font of the app's settings. No
    cause was found for the rest of the 3.2 seconds of the sample.
  With them, the lines of a cell with no shaping know more texts: one
  "." or "," or ":" in a word, a "-" between two letters (a line can
  end after it), and a word that is wider than its column, which is
  cut at its characters (all three the same lines as the text system
  for random texts in 17 fonts). The table of 20,000 rows, core alone:
  first view 594 to 17 ms (7,648 to 250 million instructions), to its
  end 523 to 77, a new width there 955 to 78, a typed character at a
  caret there 929 to 116; the one of 2,000 rows: 44.5 to 11.4, 48 to
  10, 77 to 10, 78 to 13. The corpus has two such tables by name
  (`table-mixed`, `table-mixed20`), and a test counts the shaped texts
  of one (`test_a_table_of_real_cells_shapes_its_words_one_time`).
- **2026-12-05** — The root for the ":" (a second review of the
  branch). With the words of 2026-12-04, each time and each ratio was
  a word of its own: a column with another time in each row, as a
  table of a log has it, was shaped for each row, up to three times.
  The ":" is now a contextual character with a number between each two
  characters (`widths_between`), and a time is a sum. Measured: the
  28,561 texts of five characters with a ":" in the middle, from 13
  characters of each kind, in four faces of the font of the system
  (the ones with two ":" side by side have no sum and are words), and
  random texts in 17 fonts; none was off. Where it failed: a line
  that the text system cuts in a word beside the ":" (a time in a
  column that is narrower than it) has another width than its bytes,
  0.15 to 0.6 points, and the sum of the piece as a text of its own
  was wrong too for three of 6,000 lines: such a line is shaped. Tried and left: one shaping
  for the two sides of a word, from the places of a caret, which was
  0.28 points off for "…". The list of words of a font starts again
  when it is full. The lines with no shaping have a check when a table
  is laid out (`TABLE_WRAPS_CHECKED`, `Layout.breaks_shaped`), as the
  widths have. Tests for the property: two times the rows shape the
  same number of texts, a column of times shapes none of its cells, a
  table with more words than a font keeps is the shaped one. The two
  tables of mixed cells of the corpus have a column of times now
  (`corpus.py` VERSION 3: the files of all documents have a new name
  and the same bytes, but for those two).
- **2026-12-05** — Selected cells of a table (Decisions, "A selection
  over two cells of a table selects cells"). Unit tests: the rectangle,
  the rows of a selection from outside, the two copies, and the box on
  the grid, the edits of the delete steps. The maintainer checked the
  box, Return and the delete steps in the app. On the hidden display
  the window of the test build opened on another Space, which draws no
  frame: the test program on the core and builds on the screen were the
  checks.
- **2026-12-05** — The menu of the right button on the native page:
  the system's items for selected text in both modes (Look Up,
  Translate, Search With, Share, Writing Tools, Speech; the system adds
  Ask Siri and Services), Copy and Copy as Plain Text in Read mode, the
  web editor's items in Edit Mode. Writing Tools through a coordinator.
  Core: `mdcore_selection_rect`, `mdcore_selection_bounds`,
  `mdcore_selection_part`, `mdcore_replace_part`. Checked on the screen
  with a right-click in both modes and with Look Up; the panels of
  Writing Tools, Translate, and Search were not driven by a test.
- **2026-12-05** — A double click selects a word, a triple click the
  paragraph (a line in code), a drag after them whole words or lines,
  and the right button the word at the pointer (`mdcore_mouse` phases 2
  and 3, `mdcore_select_word`). The rule of a word is the one of the
  Option and arrow keys (`document.word_bytes`, which `word_source` of
  the formatting bar uses too). The second click selects at the offset
  of the source under the first one, not at its own point: in Edit Mode
  the first click made the marks at the caret show, and "**bold**"
  moved under the pointer. Checked in
  the caret walk of `bench.m` (both modes, a drag, the right button).
- **2026-12-06** — An edit in a large table lays out only its rows
  (the maintainer's task after #787). The first profile: 385 ms for a
  typed character in a table of 20,000 rows, from `advance` laying out
  each row of the table again after a change of its block. A change
  of one table to one of the same shape now says the rows that are the
  same at its start and its end (`compare_rows`, from the commit of an
  edit and from `reveal_block`), and `remake_rows` keeps their
  records. The idea of the start and end that stay comes from how an
  editor keeps the lines of a wrapped text around an edit. Core alone,
  a typed character at a caret: 372 to 57.9 ms for 20,000 rows
  (instructions -85 %). What
  is left of that is the parse of the table and the map of the caret
  (the next two pull requests of the stack).
- **2026-12-06** — A key in a row of a large table parses only that
  row (the second pull request of the stack). After the layout of only
  the changed rows, a key in the table of 20,000 rows was a parse of
  all 2.5 MB of it. `prepare_rows` parses the header, the line of the
  alignments, and the edited lines, and `commit_rows` puts the new
  cells in the place of the old ones (in their place when the number
  of rows is the same, as for a key in a cell). The rows at the two
  ends of the edited lines that did not change are found (an edit from
  the space after the first bar of a row has the row before in its
  range), so the layout keeps them. Core alone, a typed character at
  a caret: 365 to 33.7 ms for 20,000 rows (instructions -91 %).
- **2026-12-06** — The map of the caret in a large table is of its row
  (the third pull request of the stack). After the first two, a key in
  the table of 20,000 rows was mostly `caret_changed`: the map of the
  caret's block, a parse of all of the table, after each key. The map
  is now of the caret's row and the row before it, from a parse of
  them with the header. The first version parsed the caret's row only,
  and an offset at the bar that starts a row was then in no cell: the
  map of all of the table gives it the end of the last cell of the row
  before. Core alone, a typed character at a caret: 368 to 11.3 ms for
  20,000 rows (instructions -97 %: 208 million of 6,400), 36.6 to 3.4
  for 2,000, 9.3 to 2.6 for the table of the benchmark; a step of the
  caret 27 to 47 % fewer instructions.
- **2026-12-06** — Tab and Shift-Tab in native Edit Mode, as the web
  editor has them (`indentMarkdownListItems` and `indentLess` of the
  editor bundle): `document.tab_edit` (on the pieces of a format
  edit, `pieces_edit`), `mdcore_indent`, and `insertTab:`/`insertBacktab:` of the view. Tab
  puts four spaces at the start of each line of the selection when its
  first line is a list item, and is a tab character at the caret in the
  code of a fenced block and after the spaces at the start of a line of
  text; Shift-Tab takes up to four columns of spaces and tabs from the
  start of each line. One edit for all of the lines, one step of Undo
  (`format_apply`, as the formatting bar), and the selection stays at
  its text, as the reference editor maps a selection through the edit
  of each row. Checked on the screen of the app (a list item one level
  deeper and back), in `indent_test.odin`, and in the caret walk of
  `bench.m` (Undo gives the source of before).
- **2026-12-06** — Text alignment of Settings → Reading in the native
  page (`mdcore_style.text_align`, `layout.block_align`). Left, center,
  right, or justified for paragraphs, headings, and list items, as the
  style sheet of the web page gives `text-align` to `p`, `li`, and the
  headings; a block that HTML aligns (a tag around it, `Block.inside`,
  or a block of HTML with an `align`), a block of HTML that shows as its
  source, code, and tables keep their own. Justified is a new
  `base.Align`: each line but the last one and one that ends with a
  line break is CoreText's justified line over the width of the column
  (`text.line_justify`); a released line is justified again when it is
  shaped again (`Line.justified`, in the room that `Line` had, so it
  stays 64 bytes). Tested in `alignment_test.odin` (each setting, the
  HTML and the code keep their place). The check on the hidden display
  did not run: the window of the app opened on another Space of the
  main display, where Accessibility does not see it.
- **2026-12-06** — Strict line breaks of Settings → Reading in the
  native page (`mdcore_style.strict_line_breaks`,
  `Document.line_breaks`). The web page shows a line break of the
  source in a paragraph (a soft break) as a line break, and joins the
  lines only with the setting on; the native page joined them always.
  The parser makes a soft break "\n" or " " as the document says, each
  parse of a piece takes the rule from the document (`prepare`,
  `block_map`, `format`), and `mdcore_set_style` parses all of the
  source again when the rule changes, after the lock of the source as
  each change takes it. A soft break is one byte either way, so the
  blocks, the addresses, and the caret stay. A core with no style
  (`bench.m`) has the default of the app, line breaks: the numbers of
  the benchmark are of documents with more lines from here (see
  `BENCHMARKS.md`). Tested in `line_breaks_test.odin`.
- **2026-12-06** — Character and word spacing of Customize Theme in the
  native page (`mdcore_style.letter_spacing`, `word_spacing`, in `em`
  as `ReaderLayoutSetting.cssVariables` gives them to the web page). A
  run of text that is no code gets a kern after each character, and a
  larger one after each space and space with no break
  (`text.Run.letter`, `Run.word`; one number object for each value of a
  paragraph, one attribute for each group of spaces). A table with
  spacing shapes each cell (`table_measured`), since `text.Widths` has
  no spacing (Open work). Tested in `spacing_test.odin`. `/simplify`
  ran over the three pull requests of the Reading settings at the end;
  its fixes went into each of them (an explicit `Block.aligned`, the
  parse again for another line break rule as an edit, one helper for a
  kern), and the pull-requests skill now says to run it on each pull
  request before the first push.
- **2026-12-07** — The pills of a block on macOS 15. The native page
  had none there: `BlockGlassHUD` was a view of macOS 26 only, and each
  call of the native view stopped before it. The view is of macOS 15
  now: the surface of a pill is glass on macOS 26 and a material of the
  system with a light tint and a hairline edge before it
  (`PillMaterialView`); the buttons, the places, and the actions are
  the same code. The material is below the buttons and not around
  them: inside a material the system blends text and icons with it,
  and they were gray. The maintainer chose the look in the app: a
  gray tint was "washed out", a shadow was not wanted. The web page
  keeps its pills of HTML on macOS 15. Checked on macOS 27 with the
  launch argument of Debug builds that gives the pills of macOS 15
  (`-MarkdownPreview.htmlBlockControls YES`), on a diagram and on a
  code block; not on a Mac with macOS 15.
- **2026-12-07** — Pictures that are pasted or dragged in native Edit
  Mode. The maintainer set the release of the native renderer to two
  items, this one and a change to front matter. The core has no part
  in it: the view asks its owner to save the pictures of a pasteboard
  (`NativeRendererView.pastedImageSaver`,
  `DocumentWindowController.savePastedImages`) and pastes their
  Markdown (`mdcore_paste`), and the owner saves the document, as after
  a paste in the web editor. A pasteboard with image files gives the
  files and not its picture, which is the icon of the first file (the
  first build pasted that icon). The page area takes the drag
  (`PageArea.draggingUpdated`), and the caret goes with the pointer.
  Not checked on the hidden display: a view there has no keys and no
  drag; the maintainer checked the paste and the drag on the screen.
- **2026-12-07** — Containers, the first of three pull requests for
  alerts: each block knows the quotes and items around it in order, and
  which of them start and end at it (`Shape.nest`, `opens`, `closes`,
  in the room of a heading level that was an `int`). A quote of many
  blocks has one bar with round ends at its top and bottom only, and a
  list in a quote has the bar at the left of its items (`quotes_test`,
  `containers_test`). `/simplify` ran before the first push: `closes`
  from the parser in the place of a look at the next block, and the
  bars of the box below the view in the place of a margin of boxes.
  The benchmark found that an edit before a quote that goes on past the
  blocks that the edit compares was a parse of all of the document:
  that parse ends in the quote, so the last compared block closes it
  (`prepare_piece` now leaves `closes` of that block out).
- **2026-12-07** — Alerts in the native page, the second of three pull
  requests: GitHub alerts and Obsidian callouts, with their kinds,
  titles, and fold marks (the fifth patch of the parser copy,
  `alert-tags.patch`), as a card with the icon and the color of the
  kind (Decisions, "Alerts are a container with a title block").
  `/simplify` ran before the first push: the title in the parser copy
  as a header of level 0 with the tag as its mark, in the place of a
  split of the first paragraph and a reader of the tag in the core.
- **2026-12-09** — Alerts that fold, the third of three pull requests:
  a click on the title of a callout with a fold mark opens and closes
  it in Read mode, with a slide of its body, a fade of its text, and a
  chevron that turns (Decisions, "A closed alert is blocks with no
  height"). `/simplify` ran two times before the first push. The first
  found that a change of only the title left the other blocks of the
  alert as they were (`folds_spread`). The second found that a close
  had its state closed and its boxes open for the time of the slide, so
  a layout pass in a frame gave the body no height: the alert is open
  until the last frame now. It also found that the check boxes of the
  host stayed while the page slid under them (`fold_shown`).
- **2026-12-10** — The reader gives a column of a table another width
  with a drag of its edge, and a double click fits it to
  its name (Decisions, "The widths of columns that the reader sets are
  of the view"). A table that is too wide for the text scrolls
  sideways and keeps the widths of its columns (Decisions, "A table
  that is too wide scrolls sideways"). Open: "The columns of a table
  of the reader" in Open work.
- **2026-12-11** — The menu of the right button on a cell of a table
  in Edit Mode adds, deletes, and moves its row and its column
  (`document/table_edits.odin`, `mdcore_table_op`). An edit of rows is
  an edit of lines; an edit of columns writes each line of the table
  again from the cells of the parser (`cell_source`), never from a scan
  for pipes, and with one space around each cell: the maintainer's
  files are not lined up, and a writer that keeps the pads of a source
  must first say what a pad is in a row with a wide character. Next in
  this work: the controls on the edges of a table that open the same
  menus (a prototype exists; the maintainer chose the controls on the
  edges, with the system's menu), then sort, alignment, and copy.
- **2026-12-11** — The controls on the edges of a table open the Row
  and the Column menu (`TableHandles.swift` in the host;
  `mdcore_table_cell_near` gives the places of the column, the row,
  and the table). The maintainer's choices from the prototype, to keep: a
  control only near its edge, with a small area; the accent color only
  while its menu is open, no change for the pointer on it; the menu of
  the system; the controls of other cells stay in reach while a menu is
  open; the box of the selected column or row has the radius of the
  table at the table's corners: it is the core's own selection of
  cells (`mdcore_table_select`), not a view of the host, which would be
  as high as all of a table of 20,000 rows. For each move of the
  pointer the host asks `mdcore_table_cell_near`: the frame records
  give the column in a time that does not grow with the rows, and the
  row (a binary search in the records of the rows, `row_at`) is given
  only near the left edge, where the row has its edits. The menu of
  the system takes about 0.3 s after it closes before a next press
  counts: the host sees a press on a control with a timer while the
  menu is open, closes the menu, and opens the next one itself. Edit
  Mode only for now.
- **2026-12-12** — The layout keeps a record of each row of a table
  that is laid out (`Row`: its top, its first record, its first line;
  `Box.row_first`, `row_end`), cut, moved, and packed with the other
  records of a part. A row at a height is a binary search
  (`row_at`), and the end of the rows is one helper (`row_edge`).
  The frame of a view, the highlights of selected text and of the
  matches of Find, the looks at the pointer (text, link, picture,
  cell), a click (`hit_test`), the line of a caret (`line_of_byte`),
  the box of selected cells, and the edit of rows (`row_start`) use
  only the rows in their range (`box_spans`, `lines_near`), not a walk
  of all of the records of the table. A table of 20,000 rows: a frame
  156 to 9 µs, a click 197 to 8.5 µs. Still a walk of all of a table:
  `cells_of` after an edit of rows, and a sideways scroll of a wide
  table (`table_move` moves each record).
- **2026-12-12** — An address in a table stays in its row across an
  edit of other rows (`document.moved` with `Change.rows_head`,
  `rows_tail`, `rows_grew`, `columns`); one in the row that changed
  is at the start of that row. Before, the reader's place in a long
  table went to the top of the table on each key in Edit Mode, and the
  view went there until the scroll to the caret brought it back, some
  rows lower than before. The selection ends and the match of Find
  keep their rows the same way.
- **2026-12-14** — Expand Table on the native page: a small control at
  the top right corner of a table, in each mode, opens the table alone
  in a window of the native renderer at the full width of the window
  (`NativeTableWindow.swift`, a style with `column_width = 0`). The
  core gives the table as a Markdown table, the source of each cell
  (`mdcore_table_markdown`), so a table in a quote or a list opens
  alone. The control is in `TableHandles`, which now works in Read
  mode too (the controls on the edges stay in Edit Mode); the look at
  the pointer is the one `mdcore_table_cell_near` already gives. The
  maintainer's choices: a small control like the ones on the edges,
  only near the corner, no change for the pointer on it, and the
  system's response to a press (a glass button; the glass of the edge
  controls is interactive on macOS 27); Expand Table also in the menu
  of the right button. Not yet: the header row does not stay at the
  top of the window.
- **2026-12-14** — The Row and Column menus in Read mode: the controls
  on the edges of a table and the menu of the right button on a cell
  show in Read mode too, and an edit saves the file at once, as a
  click on a task does (`documentChangedInReadMode`). `mdcore_table_op`
  works in a view with no caret: it changes the source with
  `edit_away`, as `mdcore_code_set_language` does, and no caret comes.
  Read mode selects no cells while the menu is open: a selection there
  needs a caret, and a caret makes the page an editor (each alert
  opens). The window of an expanded table has no edits (its owner does
  not save).
  Taken out again on 2026-12-16 (below).
- **2026-12-16** — The source view, its seventh part: the colors of
  the kinds of Markdown text, as a source editor of Markdown shows them
  (the user's reference): a heading and its marks, a rule, and the
  mark of a list item in the color of a keyword; bold text with its
  marks in the color of a preprocessor word, italic text in the color
  of a function; code in a line in the color of a string; a link in the
  color of links, its address with its brackets in the color of a URL;
  raw HTML in the colors of the HTML grammar; the bars of a table gray.
  The colors are the ones of the roles of code, so they follow the
  theme in light and dark (`src/plain_colors.odin`).
- **2026-12-16** — The source view, a review of the stack found: a
  line that starts with a byte order mark stopped the program when the
  source view shaped it (CoreFoundation drops the mark from the start
  of the bytes; `text.paragraph_create` puts a word joiner in its
  place). No test or check had a document with the mark: a check of
  the source view needs one. Also: the caret of the source stays after
  the mark; a caret in front matter comes back to the page at its
  first block; the text of an input method goes in with
  `mdcore_insert_marked` (no bracket pair for a quote mark of a dead
  key).
- **2026-12-16** — The source view, its sixth part: the numbers of the
  view as a whole against `main`, in the core and in the app
  (`BENCHMARKS.md`, "The source view as a whole"). No code.
- **2026-12-16** — The source view, its fifth part: Find
  (`src/plain_find.odin`, `document.text_find`), the rows of an item or
  a quote under its text, lines from right to left, the band of the
  line of the caret, and Writing Tools; the launch argument that the
  switch was behind is gone. Decisions, "Find in the source has its
  own matches, as ranges of bytes" and "A row of the source has a start
  of its own". A match in text of two directions (a Latin word in a
  line of Hebrew) has its width now, on the page too
  (`text.line_x_span`).
- **2026-12-15** — The source view, its fourth part: the rules of the
  keys (Return goes on with a list and a quote, Tab, a fence and
  brackets that close) and the format commands with the bar, which read
  a target that each view makes from its caret (`src/plain_format.odin`,
  `src/document/source_keys.odin`). Decisions, "A format command reads
  a target, not the caret of a view" and "The keys of the source view
  have rules of their own, in `document`".
- **2026-12-15** — The source view, its third part: the looks of the
  Markdown (bold, italic, a line through text, links, gray marks and
  quotes, the colors of the language of a fence and of YAML in front
  matter), from one parse of a piece that notes the marks of all of
  its blocks (`src/plain_colors.odin`, `src/document/marks.odin`).
  Decisions, "The looks of the Markdown in the source view come from
  the parser, by piece"; Open work, "The source view, the open parts".
- **2026-12-15** — The source view, its second part: the caret, the
  selection, typed text, the delete keys, copy, and Undo
  (`src/plain_edit.odin`, `src/source/caret.odin`), and a change of the
  text that reads only its lines again (`src/source/edit.odin`).
  Decisions, "The caret of the source is a field of its own" and "A
  change of the text reads only its lines again". `select_to` has a
  form for a caller that holds the lock of the state (`select_held`),
  and the rule for an offset through an edit is one procedure
  (`offset_through`).
- **2026-12-15** — The source view, its first part: the Markdown source
  as plain text in the native view (`src/source`, `src/plain.odin`,
  `mdcore_set_source_mode`), with the numbers of the lines, lines that
  wrap, and the switch from the page and back that keeps the text at
  the top of the view. Decisions, "The source of the document is a view
  of its own package"; Open work, "The source view, the open parts".
  `glyph_quad` and `entry_quad` moved from `layout` to `text`, for the
  two packages that make quads of glyphs. The frame of the page is a
  procedure of its own now (`page_frame`), and `show`, `scroll_to`, and
  `keep_window` work for the two views. The page path measures the
  same as `main` (`BENCHMARKS.md`).
- **2026-12-15** — Typing in a large table. A profile of the app, not
  of the core alone, gave the order of the work: a key costs 5 to 14 ms
  of CPU in the app for a document with no large table and 43 to 70 ms
  in a table of 20,000 rows, and there over 90 % was the measure of
  each cell for the widths of the columns. The layout keeps the widths
  of the cells of the table of the last change of rows (`Kept_Cells`,
  four bytes for a cell), and the widths of the shaped text of the
  widest cells: 13.4 to 3.8 ms in the core, 43 to 6.5 ms in the app.
  A key that changes the width of a column laid out all of the table
  again; the rows now move sideways when each cell keeps its lines
  (`columns_move`, with the columns of the table kept beside the
  widths of its cells, `Kept_Cells.made`): 792 M to 51 M instructions
  for such a key in the app.
  Open after it, from the same profile: the scroll views of code blocks and wide tables
  that the host sets again after each key (their scrollers flash,
  about 1.7 ms), and the outline of all of the document after keys
  (3 ms at 10 MB).
- **2026-12-15** — The caret left its column in a table. A point in a
  table found the line that was nearest in height (`hit_test`), so a
  point below the one line of a cell, beside a cell of two lines, found
  the second line of that other cell: the Down key went to another
  column, and a click below the text of a cell put the caret in the
  cell beside it. A point at the height of a row now finds the nearest
  line of the cell of its column first (the first or the last column
  for a point left or right of the table); a cell with no line keeps
  the search by height.
- **2026-12-16** — The page describes itself: the blocks, their texts
  and items, their frames (exact or estimated), the rectangles of a
  range, and the text at a point, for an accessibility tree of the host
  (Decisions, "The page describes itself for accessibility"). A full
  tree of the `long` document (15,360 blocks) costs 2.5 ms in the core,
  and the frames of all of its blocks 0.4 ms (`BENCHMARKS.md`). A
  figure laid out for its place keeps the text of the view where it is.
- **2026-12-16** — No edits of a table in Read mode. The maintainer's
  word: the menus that change a table are a bad idea there. The
  controls on the edges and the Row and Column menus of the right
  button are of Edit Mode only again, and `mdcore_table_op` works only
  in a view with a caret. What stays in Read mode: Expand Table, the
  drag of a column edge (it changes the view, not the file), a click
  on a task, and the language of a code block, with the alert of a
  document that cannot save. Do not bring the edits of a table back to
  Read mode without the maintainer's word.
- **2026-12-16** — VoiceOver reads the native page in Read mode: a tree
  of elements for its blocks, a rotor of headings, tasks that a press
  checks, and the scroll to an element that the cursor comes to. The
  tree of `long` is made in 12 ms when a client asks (`BENCHMARKS.md`);
  with no client nothing is made.
- **2026-12-16** — VoiceOver: links, footnote numbers, and pictures in a
  text are elements; a press opens a link, goes to a note, or opens and
  closes an alert; rotors of links, pictures, and lists.
- **2026-12-16** — VoiceOver: tables with rows, columns, a header row,
  and cells; a cell of a wide table moves the table into view.
- **2026-12-16** — Paper, the first step of print and export: a
  renderer with no surface, the paper style, and the layout of all of
  the document (Decisions, "Paper is a layout of all of the document").
  `tests/paper.m` tests it through the C API, from `test.sh`, which now
  builds the library for it (and so needs Xcode's Metal compiler).
  Nothing that a reader sees changes yet.
- **2026-12-16** — Pages of paper (`paper_pages`, `mdcore_paper_pages`,
  `mdcore_paper_page`). The tests cut 2,400 generated documents at
  random page heights (60 seeds): no line or row on two pages, nothing
  drawn between pages, no page that ends with a heading after text.
- **2026-12-16** — Paper draws (`mdcore_paper_draw`,
  `mdcore_paper_images`): `tests/paper.m` writes the full sample as a
  PDF and checks it with PDFKit (the size of each page, text inside the
  margins, each word of the document in the PDF), and a diagram before
  text.
- **2026-12-16** — Print of a native page: File ▸ Print, the toolbar,
  and Finder's Print draw pages of paper of the core, in the print
  panel of the web path (Decisions, "Print of a native page").
- **2026-12-16** — Export as PDF of a native page, its two styles, and
  links, an outline, and details in a saved PDF (`mdcore_paper_links`;
  Decisions, "Export as PDF of a native page").
- **2026-12-17** — Each empty line is a line of the page. The
  maintainer tried Return between "#" and the text of a heading, and Up
  and Down then skipped the one empty line between the empty heading
  and its text, which the view of the source showed. The maintainer
  chose, in place of "each but the last" (2026-11-25), the model of an
  editor of lines (as Obsidian): each empty line of the source is a
  line of the page and a place for the caret, in Read mode and Edit
  Mode the same, and the space between two blocks is that line; text
  typed in the line right under a paragraph is the next line of that
  paragraph. Return puts in one line break, so Return at the start of
  the text of a heading leaves "# " and the text on the next line, as
  Obsidian does. A heading that is only its "#"s has a place for the
  caret after them. Checked in the app with keys: Return in the
  heading, then Up and Down through each line, with typed text in each.
- **2026-12-17** — Export of a native page as PNG and HTML, and paper
  shows the front matter closed when the window does (Decisions,
  "Export as PNG and HTML of a native page").
- **2026-12-17** — VoiceOver in Edit Mode: the page is a text area of
  the Markdown source, with the caret and the selection (a client can
  set them), lines, the rectangles of a range, the text at a point,
  notices of edits and moves, and rotors of headings and tables.
- **2026-12-17** — A table too wide for the paper at the widths of its
  widest words is made smaller as one piece, and no word of a table
  breaks on paper but one wider than the page (Decisions, "A table on
  paper").
- **2026-12-16** — Raw HTML, the tags of a style (the plan of
  2026-12-16, phase 1 of `native-html-tags-plan.md`, step 2 of the
  plan of 2026-11-30). `<b strong>`, `<i em cite var dfn>`,
  `<s del strike>`, and `<code samp tt>` give the styles that exist,
  through one procedure (`html_style`) for a tag in the text of a
  paragraph and in a block of HTML. Their counts are in `Html_State`
  (apart from the counts of Markdown, which the parser balances), and
  `current_style` adds the styles with a count; they end with the text
  or cell (`push_block`, the end of a cell, the end of a block of
  HTML), and a later run of the same block of HTML keeps them. A tag adds no space and does not
  end a run of text. The new styles (`<u>`, `<mark>`, `<sub>`, `<sup>`,
  `<kbd>`, `<small>`) are the next phase.
- **2026-12-16** — Raw HTML, the styles that only HTML gives (phase 2
  of `native-html-tags-plan.md`). `Inline_Set` is 16 bits now (`Span`
  stays 32 bytes), with `Underline`, `Highlight`, `Sub`, `Super`,
  `Key`, `Small` from `<u ins>`, `<mark>`, `<sub>`, `<sup>`, `<kbd>`,
  `<small>`. The maintainer chose the look of a key for `<kbd>` (not
  the plain monospace of the web page): `<kbd>` gives `Code` and
  `Key`, so it is a group of inline code (its font, its room, one
  group in a wrap), and `decorate_line` puts a box of the color of the
  edge one line lower behind its box. A line under text is a `Decor`
  as the line through it is; the color behind `<mark>` is a `Fill` as
  high as the box of inline code, from `mdcore_style.highlight` (the
  web page's yellow; weaker on a dark page). `<sub>` and `<sup>` have
  the size of the number of a footnote; `span_raise` gives the
  display their place, as it did for that number only, and the boxes
  and lines that `decorate_line` draws for them (and the caret in
  code) move with them. Touching highlighted spans have one box, so a
  change of style in a `<mark>` makes no notch. Open: the selection
  stands at the line of the text, not at the raised or lowered glyphs
  (as for the number of a footnote).
- **2026-12-17** — Raw HTML, the tags at the caret (phase 3 of
  `native-html-tags-plan.md`, decision D2 of the maintainer: an inline
  tag shows at the caret as `**` does; a block of HTML keeps its card
  of source). A tag of a style or `<a>` in a paragraph is a `Pair` of
  marks with its own end tag (`html_tag_marks`). md4c gives no range of
  the element for raw HTML, so the end tag is looked for in the rest of
  the block (`html_end_tag`, with the depth of tags of the same name),
  only for the block of the caret or the one that `block_map` maps. A
  caret from the start of the tag to the end of its end tag shows both
  as `.Mark` text; the end tag shows when it comes (`Html_State.shown`).
  The start tag's mark goes before the style starts, so a key's split
  (`Html_State.split`) is for its text and not for the mark. A tag with
  no text between it and its end tag never shows: an item that is only
  `<b></b>` has no block, and a mark would make one, which breaks the
  rule that marks make the blocks that a parse with none makes
  (`test_marks_make_no_block_for_an_item_with_no_text`). Not done:
  `<br>` and `<img>` at the caret.
- **2026-12-17** — Raw HTML, `<details>` (phase 4 of
  `native-html-tags-plan.md`, decision D3 of the maintainer: the look of
  a browser). A `<details>` is a container of its own kind
  (`Nest_Kind.Details`) whose first block is its title, a paragraph with
  `Marker.Alert` and `Alert_Kind.Details`: the text of its `<summary>`,
  or with none the word of the host (`mdcore_figure_messages.details`,
  "Details"). So it folds with the code of alerts (`layout/folds.odin`),
  closed unless the tag has `open`, and open in an editor. It has no
  card, no bar, no room, and no record (`push_containers`); the chevron
  is at the left of the summary, in the look of the text of the page.
  It has no marks in the source, so it does NOT count in `quote_depth`,
  which stays the count of ">" that the code of edits reads: a first
  version counted it there and took it out again for the marks, and the
  review found six places that read the marks and were missed (the
  parse of one row of a table, Code Block, list marks...).
  `details_depth` counts the levels in `Shape.nest` (bit 2 of a level is
  only `Details`; `Shape` had no byte for a count), and `nest_depth`
  adds it. It ends at its end tag, at the end of the Markdown container
  it opened in (`html_containers_end` in `leave_block`), or at the end of
  the document. A parse of a piece does not start in one
  (`starts_piece` reads `nest_depth`).
- **2026-12-17** — Raw HTML, `<blockquote>`, `<hr>`, and `<pre>` (phase
  5 of `native-html-tags-plan.md`). `<blockquote>` is the second
  container of raw HTML (`Nest_Kind.Html_Quote`, 5): the code of
  `<details>` became one for both (`html_container_open`, `_close`,
  `html_containers_end`; an end tag closes only the inner container of
  its kind). Bit 2 of a level of `Shape.nest` is the bit of raw HTML
  (`HTML_BITS`, `nest_is_html`), so `html_depth` is one count of bits.
  Like `<details>` it has no marks and does NOT count in `quote_depth`;
  the bars of a block are `quote_bars` (`quote_depth` plus the
  `<blockquote>` levels, one load for a block with no raw HTML), which
  the layout reads for the indent, the bars, and the record slices. The
  edit checks compare containers with `same_containers`. `<hr>` alone on
  its line is a `Rule`. `<pre>` that starts its line, with an end tag
  that ends its line, is a `Code` block with `two_shapes` (its HTML at
  the caret): the text as it is, entities decoded, tags dropped, `<br>`
  a line break, `lang` or `class="language-x"` the language. Its last
  line break is left out of the source that is read, not popped after:
  a popped byte left the place of the piece one byte past the text, and
  the caret walk found it (a Shift step out of the block and back).
  `indented_code` keeps it out of the edits of indented code. A caret
  walk failure on `<div>` with two `<p>` (Select All, delete) is on main
  too, not from this.
- **2026-12-17** — The core gives a host what a book (EPUB) of a native
  page needs: the styled runs of a text, the alignment of the columns of
  a table, a formula as SVG, and a diagram as a drawing in a context
  (Decisions, "A book (EPUB) of a native page").
- **2026-12-17** — A native page exports as an EPUB book: the app writes
  its XHTML from those calls, with no web page. Formulas are SVG
  pictures, diagrams PNG pictures; the book passes `epubcheck`.
- **2026-12-17** — Raw HTML, `<picture>` for a dark page (after the
  survey in Decisions, "Which raw HTML the native page shows"). A
  `<source>` in a `<picture>` with `media="(prefers-color-scheme: dark)"`
  gives the image a second address (`Target.dark`, the first one of its
  `srcset`); one for a light page is the address, and the `<img>` is
  then the dark one. Only a whole `(prefers-color-scheme: dark)` or
  `light` query counts (entities read first); a source with another
  or a longer query is none, the first source of a look wins (as in a
  browser), and an `<img>` or `</picture>` ends the sources
  (`Html_State.picture`). A source counts only in an open `<picture>`
  and in the block of its `<img>`: the state ends with each block, so
  a parse of a part of the document gives what a full parse gives. The
  parse does not know the look of the page: the host says it
  (`mdcore_style.dark`, from the same look as the theme colors), and
  `layout.image_address` picks the address, so a change of the look
  asks the host for the other picture and the document is not parsed
  again. `mdcore_image_at` gives the address of the picture that
  shows; an HTML image has no image popover (`editsImage` is false).
  Not done: an `<img>` with
  `#gh-dark-mode-only` or `#gh-light-mode-only` (two images, one
  hidden on each look).
- **2026-12-17** — Raw HTML, `<table>` (phase 7 of
  `native-html-tags-plan.md`). `html_table` reads a `<table>` that
  starts its line, with its end tag at the end of a line of the same
  block of HTML, as `html_pre` reads a `<pre>`: one `Block_Kind.Table`
  with `two_shapes` (its HTML at the caret). The rows and cells are
  read first (`Html_Table`, `Html_Row`, `Html_Cell`: a row for each
  `<tr>`, a cell for `<td>`/`<th>`, `thead`/`tbody`/`tfoot` ignored),
  then the columns are the most cells of a row and each row is padded,
  because the parser gives no column count as it does for a Markdown
  table. The first row is the header (D4 of the plan; a table with no
  `<th>` too). `colspan` and `rowspan` add empty cells (`Html_Table.down`
  for the rows below), not joined cells. A cell's edge is the source
  between its tags, so a click in it puts the caret there (with no
  edges the caret walk found "no caret at a click"); a cell with no
  source (from a span) is MISSING at the end of the one before. A
  picture in a cell marks `p.table` (`append_object`), so
  `b.pictured` is read from it: without it a row kept its height when
  the picture loaded and the picture drew over the row below.
  The places of the text of a cell are noted with `len(p.cells)` as
  their cell (`append_text`), which is 0 here (the cells are made
  after the table is read): each cell keeps the range of its places
  (`Html_Cell.places`), and they get the cell's number when the table is
  made. Without that each piece mapped to cell 0, and the caret walk
  found it (Shift+Right out of the table and back did not come back).
  `markdown_table` (a table that is not `two_shapes`) is the test of
  the edits and copies that write rows of pipes: `table_op_allowed`
  (the Row and Column menus are off), `cells_clear_edit`,
  `rows_delete_edit`, Backspace in an empty cell, and `cells_source`
  (a copy of cells of an HTML table is their text, as Copy as Plain
  Text). The "</table>" is found with a byte search, kept for the
  `<table>` tags before it (`Html_Run.table_close`, as `pre_close`).
  Of 1,009 tables in the README survey, 858 (85%) have no empty line and
  show as tables; the others have Markdown in their cells (an empty
  line ends the block of HTML) and stay plain. The Return steps of the
  caret walk fail for a table as for `<div>` with two `<p>` on main.
  The walk's line-down check reads a correct step as "higher" when the
  step goes from one block that shows its source to the next one (two
  tables with no text between them): two blocks change their height
  and the check knows only the sum (`page_moved`).
- **2026-12-18** — The window of a diagram (Open in Window) has the
  look of the system's Quick Look panel, as the window of an expanded
  table has since #867 (the maintainer asked for the same UI). The
  window is shared code now (`PreviewPanelWindow` in
  `md-preview/Helpers/PreviewPanelFrame.swift`, moved out of
  `NativeTableWindow.swift`): it makes the frame around a content view,
  shows its title in the strip, closes on Escape while it is the key
  window, and tells the Full Screen button its state. The diagram stays
  a web view in the card, with its zoom and its drag
  (`MermaidDiagramPopup`). Share and Copy give the text of the diagram,
  which the page gives with its SVG
  (`NativeRendererAppParts.presentDiagram(svg:source:…)`; the web page
  sends `source` in its `mermaidPopup` message). The window goes to
  full screen as the table window does. For that it is
  `.fullScreenPrimary`, no longer an auxiliary panel: it does not show
  over a document that is in full screen, and it does not come to the
  active Space when a second diagram opens from another one
  (`.moveToActiveSpace` is gone; the Space changes, as for the table
  window). The window and its web view go with the close, as the table
  window's do, so a window closed in full screen does not come back in
  full screen. The old panel was never the main window; this window is,
  so the menu commands of a document (Find, the sidebar, Edit Mode) now
  go to the document in front (`activeDocumentWindowController` in
  `AppDelegate`), which corrects the table window too. Checked in a
  Debug build from the native page
  (`-MarkdownPreview.debugFigureControls "4,popup"` on
  `samples/mermaid-heavy.md`): the look, Copy, a drag that moves the
  drawing and not the window, Escape; and the table window still opens,
  shows its title, and closes on Escape. Not checked on screen: the
  window from the web page (a test reads `source` in its message), full
  screen, a second diagram opened while the window shows, and the menu
  commands with two documents open.
- **2026-12-19** — The clock of the render loop, measured again (no
  code changed). A framework for apps in Rust moved from `CVDisplayLink`
  to the display link of a view, on the main run loop, and the
  maintainer asked if the native renderer can use that. On macOS 27.2.1
  the display link of a view has the full rate (120 calls a second; 64
  on 27.0.1, the entry of 2026-11-23), so the reason of the rule was
  no longer true on this system. A test build with the clock as a
  launch argument gave another reason, which is the rule now: the
  system gives the app the scroll events at the start of a refresh,
  the display link of a view calls there too, before the event is
  handled, and `CVDisplayLink` calls about 5 ms later. So a step of a
  scroll is on the screen at the next refresh with `CVDisplayLink` and
  one refresh later with the other one (6.7 against 15.0 ms). The
  frames a second are the same, a key does not use the clock (24.8 ms
  to its frame on the screen with each), and no clock had a long wait
  for a drawable. The pauses of 50 to 67 ms of the entry of 2026-12-02
  did not come again in the bare program, with each clock, while the
  ColorSync processes used no CPU: that fits them as the cause, and
  does not prove it. A lesson for tests: a first driver that scrolled
  with a timer in the app gave `CVDisplayLink` a fifth fewer frames,
  only because its steps came at the time of the clock's call, where no
  event comes; scroll events that are posted to the system from another
  process have the timing of the system. The framework's reason for
  its change was a wait of 33 ms in `nextDrawable` on base M4 and M5
  Macs, with frames that are drawn on the main thread after a call on
  the link's thread; the native renderer draws on the link's thread,
  and no such Mac was measured. Numbers: `BENCHMARKS.md`, "The clock of
  the render loop".
- **2026-12-20** — The pill of a table: Copy and Expand Table (the
  maintainer asked for the look of the buttons of a code block, in
  place of the small control of 2026-12-14 that showed only near the
  corner, then for the place above the table and for Copy). It is the
  surface and the buttons of `BlockGlassHUD` (`BlockGlassHUD.tablePill`),
  in `PillControl` of `TableHandles`: above the table, out of it, with
  its right edge at the right edge of the table (of the view, for a
  table that goes past it), while the pointer is on the table, with the
  fill of a pill button under the pointer. Copy puts the table on the
  pasteboard as a Markdown table (`mdcore_table_markdown`, as Copy of
  the window of a table; a table of HTML as its HTML) and shows a check
  mark for a moment (`HUDButton.showCopy`, which the pills of a block
  use too): only for a table that is on the pasteboard, and not on the
  pill of another table. The pill of a table narrower than it, at the
  left edge of the view, has its left edge at that edge. The pill
  stays at the top of the view, over the table, on a table that goes
  past it, while it fits above the bottom of the table, and goes with
  its table at a scroll by a conversion, with no call of the core
  (`TableHandles.scrolled`): the look at the pointer can be late while
  a frame has the core. It is not hidden and shown again there: a
  button that hides loses the fill under the pointer. A pointer in the
  room above the table, on its way to the pill, keeps the pill, and so
  does one on a pill that is wider than its table: the look goes into
  the table whose pill shows (`TableHandles.pill`, `PillControl.holds`,
  `probe`). In Edit Mode a pointer in that room is only for an edge
  control that it is on. The controls of a table now go when the
  pointer leaves the page and when the window is no more the key one
  (no look at the pointer follows there): the pill shows for the whole
  table, so it stayed for a pointer that left the view from a table. The pill
  is a little smaller than the pills of a block (28 points high with
  buttons of 22, for 32 and 24: the maintainer asked for it). The room
  above a table is still less: the pill is a little over the end of a
  line of text above the table that reaches it. A first form
  of the same day had Expand Table alone, beside the top right corner;
  the maintainer saw it and chose the top. A view that cannot expand
  (Quick Look, the window of a table) has no pill, so no Copy. No core
  code changed. Checked in a window that is not in front with a launch
  argument of Debug builds (`-MarkdownPreview.debugTableControls
  "x,y[,scroll]"`: the controls for a pointer at that point of the
  view): the place above a narrow table and above a wide one, and
  Expand Table by its press of accessibility. Not checked there: the
  page under the pill after a scroll (such a window draws no new
  frame), the pointer on its way from the table to the pill, a press
  of the mouse on a button, Copy (it writes the pasteboard of the
  maintainer), and macOS 15.
- **2026-12-19** — The background of the table window and the diagram
  window (`PreviewPanelWindow`) is the glass alone, as in the system's
  Quick Look panel (the maintainer saw that it was not the same). The
  cause, read from the panel's views on macOS 27.2: the panel's material
  view (`QLPreviewBackgroundView`, a subclass of `NSPopoverFrame`) has
  no layers of a material, and ours drew the window-background material
  under the glass, which made the glass pale when the window was active
  and opaque gray when it was not. `ClearEffectView` is a material view
  with an empty `updateLayer()`, where AppKit makes those layers: it
  still gives the window its corners (`maskImage`) and the strip its
  vibrant style. This is public API, but it depends on where AppKit
  makes the layers; if a later system makes them in another place, the
  window gets the look of before. Without a material view as the
  content view (the glass alone, or the glass with the frame as its
  `contentView`), the shadow of the window gets square corners. In full
  screen there is only black behind the window, and the glass goes dark
  gray under the dark text of the strip, so a material shows behind the
  glass there (`fullScreenMaterial`), from the start of the move to full
  screen. Also: the round buttons did not show on a dark appearance.
  `Bundle.image(forResource:)` gives the black image of the panel on
  each appearance, and "plus lighter" adds nothing with black; the
  image is white there now. Checked with a test program that compiles
  `PreviewPanelFrame.swift` and shows the window and the real panel on
  the same colored backdrop: light and dark, active and not active, a
  dark backdrop, full screen and back. In a Debug build, Expand Table
  opens the window with the table. Not checked: macOS 26, the look
  before macOS 26 (no change in its code), and the diagram window.
- **2026-12-20** — The room above the table in the table window is the
  room at its sides (the maintainer saw that the two were not the same:
  40 points at the left, 24 above). The page of a document has 0.6 of
  the page padding above its first block (`TOP_PAD`), and the table
  window used that page. A new style field, `page_top`
  (`mdcore_style`, `base.Style`), gives the layout another room above
  the first block; 0 is the layout's own one, so the page of a document
  does not change. The style of the table window (`.fillsWidth`) sets it
  to the page padding, and the zoom scales it. The layout uses the whole
  points of it (`page_top`), as `column_x` does for the left edge of the
  column: with the page padding at a zoom of 0.97 (38.8 points) the two
  rooms differed by one pixel before that. The room below the last
  block is the page padding, as before. Test:
  `test_the_room_above_the_first_block`. Checked in a Debug build on
  macOS 27.2 at a zoom of 0.97: 38 points from the card to the table at
  the left and above.
- **2026-12-20** — In the table window the scroller of a table that
  scrolls sideways is at the bottom of the window (the maintainer asked
  for it; it was 20 points below the table, with empty room below it).
  Host only: with `fillsWidth`, the scroll view of the table
  (`updateCodeScrollers`) goes down to the end of the page, which is as
  high as the view at least (`updatePageArea`), and the kept range of
  the scroll views has that end, so a window of another height places
  it again. A sideways scroll in the room below the table moves the
  table too. In the page of a document the scroller stays below its
  table (Decisions, "A table that is too wide scrolls sideways"). A
  table that is higher than the window has the scroller at the end of
  the page, so it shows when the reader is at the end; a scroller that
  stays at the bottom of the window during a scroll up and down is not
  done. Checked in a Debug build on macOS 27.2, light appearance: a
  table that fits (windows of 520 and 600 points), and a window of 350
  points with the page at its end. The window was behind other windows,
  where the view draws no frame for a scroll, so the place of the
  scroller was read from the screenshot and the place of the page from
  Accessibility.
- **2026-12-20** — The window of a diagram keeps its frame (the
  maintainer saw that it opened wide each time). Each
  `MermaidDiagramPopup.present` set the 16:9 frame of 90 % of the screen
  again, in the middle of the screen, also for a window that showed.
  That frame is now only the first one (`firstFrame`): a new window
  takes the frame that the reader left the last one with
  (`setFrameAutosaveName`, "MermaidDiagramWindow", which also gives the
  window the saved frame), as the window of a table does, and a window
  that shows keeps its frame for the next diagram. Checked in a Debug
  build with `-MarkdownPreview.debugFigureControls "4,popup"`: the
  first frame with no saved one, a new frame after a quit and a launch,
  and after a close and a new diagram in the same process. Not checked:
  a saved frame of a display that is no longer there, and a window
  closed in full screen.
- **2026-12-20** — The window of a table and the window of a diagram
  grow from their block in the page when they open and go back to it
  when they close, as the system's Quick Look panel does from a picture
  (the maintainer saw that the windows came up in their place with the
  system's small move, and the panel from the picture). The page gives
  the window a closure for where the block is on the screen at the time
  of the call (`screenFrameSource`, through
  `NativeRendererAppParts.presentTable` and `presentDiagram`): the part
  of the frame of the block that shows below the toolbar, from the frame
  that the page had at the open; `nil` when none of it shows, the page
  is on another Space, or it shows another file, and the window then
  opens and closes with no move. `PreviewPanelWindow.present` and its
  `close` run the move (`WindowZoomTransition`). The window server
  scales the whole window, with its shadow and its glass, and the frame
  of the window never changes, so the saved frame and the layout of the
  table do not change during the move. AppKit has no call for that: the
  move uses `CGSSetWindowTransform` and `CGSMainConnectionID`, calls of
  the system that are not in its headers, looked up by name (`dlsym`);
  with none, and with Reduce Motion, the windows open as before. The
  times and the curves are from a recording of the panel: 0.2 s to open,
  fast first; 0.17 s to close. The window keeps its shape: on the block
  it is as large as fits in the part that shows. The window of a diagram
  waits for the web view to draw the diagram (0.5 s at most) and grows
  with it. A window that shows gets the next table or diagram with no
  move, and goes back to that one. The windows of the web page have no
  such place and open as before. Also: the round Close and Full Screen
  buttons act on their own window; with no target, a press from an
  accessibility client in an app that was not active closed the main
  window. The place that the window goes back to is from the layout
  at the open, as the one of a picture for the system's panel: after a
  new layout of the same file (an edit above the block, another width)
  it is where the block was; `mdcore_layout_revision` is no check for
  that, because it also goes up when a part gets its real height. A
  move ends before the system moves the window to full screen or to the
  Dock, and a window on its way out does not go there. Checked in a
  Debug build on macOS 27.2 with a capture of the
  app's windows at 120 frames per second (ScreenCaptureKit, one app):
  Expand Table from the menu of the right button and Close, and the
  window of a diagram (`-MarkdownPreview.debugFigureControls "4,popup"`)
  open and close. Not checked: macOS 26 and before, two displays, a
  close in full screen (it has no move by the code), and Reduce Motion.
- **2026-12-20** — One FSEvents stream watches local images per document.
  The native page keeps the store and replaces only the changed pictures,
  including when their dimensions stay the same. Not built or run yet.
- **2026-12-21** — The image watch matches /private paths from FSEvents.
  Same-size replacement has a pixel test in Swift and a request test
  with an offscreen Metal layer in tests/paper.m. Neither run yet.
- **2026-12-21** — The native page groups writes during an image read
  into one follow-up read per address. No build or app run yet.
- **2026-12-21** — Both renderers now share one FileWatcher per local
  image path in a document. After a rename or deletion it tries that
  path once after 200 ms. No build or test run yet.
- **2026-12-21** — When a block with an image goes, the existing sweep
  checks the remaining image references. The host drains
  `mdcore_image_removed` before new requests, stops animations, releases
  watches and drops cached images. No build or project tests yet.
- **2026-12-22** — Only the native document view watches local images.
  Switching to the classic renderer releases the watches.
