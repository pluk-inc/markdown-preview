# The source view — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the view of the Markdown source (the package `source`): its rows, caret, keys, Find, and looks.

## Decisions

These came from the maintainer. Do not undo one without asking.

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

## Open work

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
