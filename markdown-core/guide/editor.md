# Edit Mode — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the caret, the keys, the marks at the caret, Return, delete, Undo, and the base that the editor stands on.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **Edit Mode shows what the Edit Mode of the web view shows**
  (2026-11-25): the text as a reader sees it, with the Markdown marks
  only where the caret is, and the source of the document as a view of
  its own. The rules of the web editor are the ones to copy
  (`macos/scripts/editor-bundle/entry-cm.js`, `buildDecorations`): marks show
  only with the keys in the view and nothing selected; the marks of
  bold, italic, strikethrough, inline code, a link (with its target),
  and a backslash show when the caret is in their text or at an end of
  it; the marks of a heading, a list item, a quote, a rule, and a code
  fence show when the caret is in their line; the check box of a task
  stays a check box; a table cell shows its source while it has the
  caret. Not done yet: see Open work.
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
  apart (the iOS app sets 0.8 s: with 0.3 s, an Undo of text from
  the glass keyboard took back one letter) go on in one group, as the forms of the text of an input method
  do; a move of the caret ends a group, and so does a line break that
  is typed. A new text from the host (a file that another app changed)
  ends the history: its steps are of a source that is no more. The
  bytes of the history are kept to 16 MB; the oldest groups go first.

## Open work

Known limits, found in review and left on purpose:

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
- The time from a key to its frame has no program in `bench/`: it was
  measured with a build that has time stamps in the view and in the render
  loop (`BENCHMARKS.md`, "The frame for a key does not wait for the
  refresh"). A program for it needs a way to put a caret in a window that
  is not in front, and signposts for the key and for its frame.
- After each key the render loop sees another layout revision (the edit
  made it on the main thread) and reports the frame to the main thread,
  which then finds nothing to do. The hop stays: a layout that a frame
  makes is found the same way.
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
    (`layout.space_above`), but for a heading, which has half of its
    text size more (2027-01-01, the rule of Xcode's Markdown editor):
    with a line above and a line below, it was in the middle between two
    texts and not nearer to its own. Not for a heading in a list item,
    which keeps the spacing of the list; only blocks with no empty line between keep
    the space between two blocks. So the space above a block is of the
    block before it, and a change that gives that block empty lines or
    takes all of them away lays out the next block again
    (`layout.remake_after`). The empty lines after the last block of a
    closed alert show below its card: a line with nothing in it ends a
    quote, so they are lines after the alert, and the body that a fold
    hides and shows (`fold_body`) ends above them. A `<details>` can
    have empty lines after its title and between its blocks too: those
    are of the body, so they go with it (`layout.shows_empties`). A first form showed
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
