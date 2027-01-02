# Markdown core — timeline

The project log of `markdown-core/`. `AGENTS.md` and the files of `guide/` have the state, the decisions,
and the open work. Add an entry here when a session changes one of them. Do
not rewrite the history.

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
  The entry of 2026-12-22 replaces the way the move is made and its times.
- **2026-12-21** — The pill of a table shows for a pointer up to 48
  points above the table, in the width of the table (the maintainer
  asked for it: the pill showed only when the pointer was on the table,
  and a pointer that comes down to the table went through the place of
  the pill before the pill was there). It is room for the pointer only:
  the space above a table does not change. The host looks a second time
  for a pointer on no table, at a point under it (`hoverTarget`,
  `TableHandles.approach`), in steps of 12 points, the nearest first: a
  look at the full height alone goes past the bottom of a low table
  from a pointer near its top, and a table of one row at the smallest
  text size (about 20 points) is higher than a step. In Edit Mode such a pointer gets only an edge control
  that it is on, as a pointer on its way to the pill did. A pointer
  beside a table or under it gets no pill, and the look that follows
  the pointer while a menu is open does not change. No core code
  changed.
- **2026-12-22** — Every install starts with the native renderer (the
  maintainer's decision). Since #888 only new installs did, and the app
  stored `web` for the others. That stored value looks the same as a
  choice of the reader, so the switch moves both, one time for each
  install (`RendererSetting.startNativeOnce`). The classic renderer stays
  in Settings, and a reader who turns it on after the switch keeps it.
- **2026-12-22** — The windows of a table and of a diagram open and close
  with the effect of the system's Quick Look panel itself, in place of
  our own move (the maintainer saw that the first frame was a half
  transparent window of another size over the page, where a picture in
  the panel starts solid and exactly on itself). `WindowZoomTransition`
  gets the effect from `QLWindowEffectsLibrary` of QuickLookUI, a class
  that is not in its headers, looked up by name; with none, and with
  Reduce Motion, the windows open and close with no move.
  `CGSSetWindowTransform` is no longer used. The times are the panel's:
  0.5 s to open, 0.2 s to close. The content of the window, not the
  whole window, is on the block at the start, and a picture of the block
  (`CGWindowListCreateImage` of the page's window) is in front of it.
  The fades of the effect are taken out, because the page showed through
  the window around a flat block: the window is solid on all of the way,
  and only the picture fades, in 0.03 s. Known: the window of a table
  shows the table at its normal text size and not at the width of the
  window, so the table changes its size during that fade, at the start
  of an opening and at the end of a close. A debug build with
  `-MarkdownPreview.panelZoomSlowdown 10` moves ten times slower.
  Checked in a Debug build on macOS 27.2 with recordings of the app's
  windows (ScreenCaptureKit), both windows, open and close, at normal
  speed and ten times slower, and a close during an opening. Not
  checked: macOS 26 and before, dark mode, two displays, and Reduce
  Motion.
- **2026-12-22** — The pictures of a renderer are shared code
  (`renderer/pictures.odin`, `Picture_Store`): which ones have pixels,
  and which go when they are too many. A backend gives the type of the
  pixels, `picture_make`, and `picture_drop`. `guide/render-loop.md` says
  what it must do for them, also from which threads the two come. The reason:
  a second backend (the web, later OpenGL) had to copy all of it. No
  change of what the app does.
- **2026-12-12** — #828 localizes generated table headings and built-in
  callout titles through the app’s string catalog. The two editors share
  the same table headings, and the core selects the first header after
  insertion. Authored callout titles and custom tag names keep their
  prior rendering.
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
- **2026-12-23** — Limited image watches across windows, covered symbolic
  link replacement and checked replacement files through the media
  resolver. New reads wait for cache eviction. Print and export own
  their reads and can reuse cached web pictures. No build or project
  tests run for this change.
- **2026-12-24** — Right-to-left (RTL) layout support in the native
  renderer (`text.reads_left`, `Para.rtl`). First-strong-character
  detection moved from `source` into `text` (skipping neutrals,
  isolates, Arabic-Indic digits, and `\uFFFC` objects) and drives
  `BaseWritingDirection` in CoreText, right-alignment for RTL paragraphs
  and headings (including the last line of justified text via
  `CTLineGetPenOffsetForFlush`), right-side blockquote bars and list /
  task / alert markers, LTR-locked code blocks and formula errors, and
  per-cell auto-RTL alignment on default (`---`) table columns while
  preserving explicit `:---` (`Force_Left`) and left-to-right column
  order. Page selections and inline decorations now use per-run visual
  ranges (`text.line_x_ranges` / `text.line_x_directed`) for mixed-bidi
  lines. Checked visually on `samples/rtl-test.md` and an RTL math /
  table / alert fixture, plus unit tests in `text/bidi_test.odin` and
  `layout/rtl_test.odin` and `paper.m`.
- **2026-12-22** — The widths with no shaping (`text/widths.odin`), the
  state of a line (`text/line.odin`), the spaces of word spacing, and the
  box of a shape are shared code, for a second text backend. No change of
  what the app does.
- **2026-12-22** — A text backend for Linux (HarfBuzz, FreeType,
  Fontconfig, Cairo), after a measured comparison with Pango
  (`guide/linux.md`). `test.sh` runs on Linux too, and its packages side
  by side; a CI job runs it on amd64 and arm64. A chart with numbers near
  10^-205 had other grid lines on Linux, because `math.pow` is the one of
  the system: powers of ten are parsed from their text now.
- **2026-12-22** — SVG on Linux, with Cairo. It draws all 3293 fixtures
  of the diagrams, in 0.3 ms each.
- **2026-12-22** — Formulas and the layout on Linux: the math library is
  built for it too, and the unit tests of every package pass there.
- **2026-12-22** — The library builds on Linux: a renderer with OpenGL ES
  (`renderer/gl_linux.odin`), and paper with Cairo. What a frame draws
  and the steps of paper are shared code now (`renderer/frame.odin`,
  `renderer/paper.odin`). CI draws the samples and compares them with
  pictures in the repository. The comparison with the Mac, with the same
  fonts, found that the box of inline code was too wide on Linux.
- **2026-12-24** — On Linux a frame goes to the host in a buffer of the GPU,
  with no copy.
- **2026-12-25** — Bold text can end between punctuation and
  a CJK character, "**注意：**文字" (issue #559): a sixth patch of the
  md4c copy, `pkg/md4c/cjk-emphasis.patch`. The 652 examples of the
  CommonMark 0.31.2 spec give the same output of the parser as before.
- **2026-12-27** — A host on Linux that is not in Odin can make fonts for its
  style (`mdcore_font_create`), for the Qt app in `linux/`. A range for
  `mdcore_select_range` can go backwards, for a Shift-click before the caret.
- **2026-12-28** — The native preview and exports share web image downloads
  per document. The Mac checks file identity before watching an image.
  The Linux app releases the metadata of removed images.
- **2026-12-28** — The core drops late pixels until the host supplies the
  image size. Export stops waiting for image sizes before cleaning up
  outstanding reads. The Mac retries interrupted watch registration once.
- **2026-12-29** — The tests of the core on a Mac run on Xcode Cloud, with
  the Swift tests and at the same time (`ci_scripts/`); the GitHub jobs on a
  Mac are gone, because they waited minutes for a machine or got none.
  `test.sh` builds `extensions/syntax` with optimization. A pull request
  runs the Linux jobs on amd64 only, and `main` on arm64 too.
- **2026-12-29** — The tests on Xcode Cloud start after the build of one
  small service (scheme `macos-tests`), not of the app; the app is built
  for a release pull request and for `main`.
- **2026-12-29** — The tests of paper and of the frames build the library
  with no optimization (`MDCORE_OPTIMIZATION`): `test.sh` on a Mac goes
  from about 100 s to 30 s.
- **2026-12-29** — A container image with the packages and the compiler of
  the Linux jobs (`.github/containers/core-linux/`), published from `main`.
  The jobs do not use it yet.
- **2026-12-29** — The Linux jobs of the core run in that image.
- **2026-12-29** — The app build on Xcode Cloud starts for a push to `main`
  only, not for a release pull request: the `main` below it has a build.
- **2026-12-29** — With Dutch, Turkish, Catalan, or Romanian as a preferred
  language, a table cell with a mark before a letter of another script is
  shaped as a whole one time and kept, because the text system splits its line there and the sum of its
  words was up to 1 point too narrow (#972). `test.sh` runs the tests of
  `src/text` with Dutch too.
- **2026-12-29** — `isFlipped` of the page and of the views around it does
  not belong to the main actor: the performance HUD of Metal reads it on
  another queue, and the app ended there (#981).
- **2026-12-29** — A document can have text and no block: raw HTML that
  shows nothing, after the caret left it. The caret stops there and no
  longer looks up a block, which ended the app (#979).
- **2026-12-29** — A failed check of the core gives its file, line, and
  numbers to the host (`mdcore_set_failure_handler`), and the app puts them
  in the crash report. The report of #980 did not say what failed.
- **2026-12-29** — The app's release notes show in the native renderer, with
  the look that the web page has: columns, pills, avatars
  (`document/release.odin`, `layout/release.odin`).
- **2026-12-29** — The macOS app, its Xcode project, tests, scripts, and
  changelog are in `macos/`, beside `linux/`. Paths of the app in the older
  entries here start at the top of the repository.
- **2026-12-30** — A link to `#part` goes to the tag of raw HTML with that
  `id` or `name` before it looks for a heading (#1003,
  `document/named_place.odin`).
- **2026-12-30** — The Mac tests and the app build also run on Blacksmith
  (`.github/workflows/macos.yml`). With the packages and the core from a
  cache, the app build job took 89 s in place of 294 to 410 s.
- **2026-12-30** — The Linux jobs of a pull request compile each package of
  the core on its own (`MDCORE_SEPARATE_MODULES`): 5 s, not 114 s, on a Mac.
  The compile used one processor, so a larger machine did not help.
- **2026-12-30** — The core builds for iOS (arm64, a device and the
  simulator) with no change of its source: `build.sh` reads the platform
  from `PLATFORM_NAME`, and `pkg/ratex` has the library for both. The iOS
  app itself comes in `ios/`.
- **2026-12-30** — The iOS app in `ios/` shows a document with the core:
  scroll, light and dark, diagrams, math (`ios/AGENTS.md`).
- **2026-12-31** — Text input of iOS on the source of the document. New calls:
  `mdcore_source_move`, and `mdcore_set_undo_gap`: the wait that starts a new
  step of Undo is 0.8 s there, because the keys of a screen come slower than the
  0.3 s of a hardware keyboard. `mdcore_source_at` and `mdcore_select_range`
  have the side of a line that wraps.
- **2026-12-31** — `mdcore_select_range` and `mdcore_selection_range` work with
  no caret too: iOS selects text in Read mode through them.
- **2026-12-31** — The SVG package draws the badges of a README (shields.io,
  GitHub Actions, Codecov, badgen, badge.fury.io): blur, `textLength`, a
  gradient in parts of its shape, a mask of light, the even-odd rule, an SVG in
  the SVG, and a file with no view box. iOS showed gray boxes for them, as it has
  no other way to draw an SVG. The Mac draws them with the core now too: its own
  drawing had no blur and no `textLength`.
- **2027-01-01** — The two Xcode Cloud workflows are off: Blacksmith ran the
  same tests in 1 min 35 s, not 2 min 41 s. The release of the macOS app
  builds on Blacksmith too, with Xcode 27.2.
- **2027-01-01** — A closed `<details>` keeps only the empty lines after its
  last block. Before, each hidden block kept its own, so a closed part had a
  gap below it that grew with its body (`layout.shows_empties`).
- **2027-01-01** — A heading after an empty line has half of its text size more
  above it (`layout.space_above`), so it is nearer to the text that it heads.
  A heading in a list item keeps the spacing of the list.
  Xcode's Markdown editor has the same rule.
- **2027-01-01** — Paper can keep wide tables and code at their size, for a host
  that shows it on a screen (`mdcore_style.paper_scrolls`,
  `mdcore_paper_draw_wide`): the block of the Rex terminal moves them sideways.
- **2027-01-01** — The places of the matches of Find for a host with no surface
  (`mdcore_find_rects`): the block of the Rex terminal marks them.
- **2027-01-01** — Alerts fold on paper that a host shows on a screen
  (`paper_scrolls`), and the tops of all headings open no alert
  (#1070, `guide/paper.md`).
- **2027-01-01** — Paper draws the edge of a box that starts or ends the document
  whole, and a host with no surface gets the place of the selected rows of
  front matter (`mdcore_front_rows_rect`, `guide/paper.md`).
- **2027-01-02** — A held scroll key moves the page at one speed, and a new key
  press goes on from the speed of the scroll (`KeyScrollMotion`,
  `guide/render-loop.md`). Before, each repeat started a new ease out.
- **2027-01-02** — A picture whose shorter side is less than 64 points is not
  rounded, so icons and badges keep their own shape (#899,
  `guide/images-html.md`).
- **2027-01-02** — The header of a table stays at the top of the view while its
  rows scroll (#901, `guide/tables.md`): one more band of the frame, with no
  change of the layout.
