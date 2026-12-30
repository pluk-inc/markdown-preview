# The document and the layout — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the document model, edits of the source, the parts, the layout records, and the reader's place.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **A reader at the end of the document is kept by the first line that
  shows, as at each other place** (2026-11-24). With a narrower window the
  end then goes out of view. Browsers and editors do the same; only a
  view of text that grows (a terminal, a log) keeps the end. Do not add a
  rule for the end to a resize.

## Rules for the code

- **Punctuation beside a CJK character does not stop bold text.**
  CommonMark leaves the marks of "**注意：**文字" as text,
  because no blank comes after them, and Chinese and Japanese put none
  there. The rule is in the parser (`pkg/md4c/cjk-emphasis.patch`), for
  runs of two or more "*" only: with a single "*", the names in
  "所有*.md文件和*.txt文件" would lose their marks. Fullwidth letters and
  digits count as CJK characters, as in the "CJK-friendly emphasis"
  proposal. Text with no CJK character is read as in CommonMark.
  The classic renderer and the web editor do not have the rule.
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

## Open work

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
- A change in a run of many link definitions parses all of them again:
  with the 2,200 definitions of the 1 MB fixture (all that a delete of
  all of its text leaves) one change costs tens of ms, and the walk of
  `bench.m` with its Undo check runs for many minutes on that file.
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

- **Layout records hold resolved colors**, and `mdcore_style` is mirrored
  field by field in three places. A change of colors alone (light, dark, a
  theme) throws the layout away. Form: color roles in the records,
  resolved in `display`; the style compares its geometry and clears only
  the display list for a color change. The colors of code did not wait
  for this: no record holds one, the display takes them from the runs
  of the block and the style (Decisions, "Syntax colors"). It stays
  open for the decorations and the colors of the other text.
- **The host must call `mdcore_resize` after a new style or document**, or
  the next draw shows nothing. Form: one private `ensure_layout` in the
  core that every entry calls.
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
