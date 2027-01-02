# Tables — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has tables: cells, selection, column widths, the sideways scroll, and edits of rows.

## Decisions

These came from the maintainer. Do not undo one without asking.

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
- **The header of a table stays at the top of the view** (2027-01-02, #901,
  `layout.table_pinned`, `renderer.Header`), in Read mode, Edit Mode, Quick
  Look, and the table window. It is a thing of the frame, not of the
  layout: a frame draws the page in bands, and the band of the header
  shows the header row from its place in the page. So what is on the
  header (the selection, Find, a sideways scroll) is right with no other
  code, and a scroll step makes no new display list. For that, the
  display list has the header row of each table that reaches into the
  view (`box_spans`), and `header_trim` gives its shaped text back: kept,
  the range of lines with shaped text goes over all rows.
  - The rows go behind the header and do not show above it. With a tab
    bar there are some points between the bar and the page, and cut rows
    showed there.
  - There are 8 points between the toolbar and the header (the
    maintainer: it touched the toolbar). They are of the band
    (`TABLE_PINNED_ROOM`), so they show what is above the header in the
    page: the color of a note for a table in one.
  - The last row takes the header up with it. A table with no row, and a
    header higher than `TABLE_PINNED_MOST` of the view (with no keyboard,
    `mdcore_set_bottom_inset`), pins nothing.
  - A pointer on the pinned header is on the header row
    (`shown_page_y`). A drag that started in the rows goes on to the rows
    behind the header: it would jump to the top of the table
    (`header_press`).
  - The caret has its place in the page: typing in the pinned header
    scrolls to the real one. A host that scrolls to a place adds the
    header to the room above it (`mdcore_header_over`).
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
  `layout/tables.odin`, `text.Widths` in `text/widths.odin`).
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
    With Dutch, Turkish, Catalan, or Romanian as a preferred language
    of the Mac, the text system splits a line in the font of the
    system before the first letter of another script, and a mark
    before that letter loses its kerning (`Привет “quoted”` is 1
    point wider). Such a text is then one `Word` with its spaces,
    shaped as a whole and kept (`font_splits_scripts`, which asks for
    one pair, Cyrillic and Latin; #972). Not a width of the word in its context: a line of
    Greek and Latin splits only when something else in it needs it (a
    "—", a ":", an "fi", a Cyrillic letter). Not a language on the
    text either: it changes the font of Han characters and the forms
    of the reader's language. `test.sh` runs the tests of `src/text`
    with Dutch too: `defaults write` sets the languages of a program
    by the name of its file. On Linux `scripts_of` starts again at
    each space: the marks at the start of a word have the script of
    its first letter, and a mark inside a word the one of the letter
    before it. So a word is the same alone and in a line; a change of
    that needs `font_splits_scripts` on Linux too.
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
    The rules of those breaks are shared by all text backends: a
    backend must break the texts of `widths_breaks_known` as
    `widths_break` does, or a row changes its lines when it is shaped.
    One rule is a constant of the backend (`CUT_KEEPS_KERNING`): in
    CoreText, a line that ends inside a word keeps the kerning of its
    last letter with the letter after it.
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
- **The windows of a table and of a diagram open as a picture does in
  Quick Look** (2026-12-22, the maintainer saw a half transparent first
  frame of the wrong size). `WindowZoomTransition` uses the scale effect
  of the system's panel (`QLWindowEffectsLibrary` of QuickLookUI, not in
  its headers, looked up by name). An effect with other parts than the
  known ones is not used, and the window then opens with no move.
  - The fades of the effect are taken out on purpose: a flat block does
    not cover the window, and the page showed through around it. The
    window is solid on all of the way, and only the picture of the block
    in front of it fades (0.03 s).
  - The part of the card that starts on the block has the shape of the
    block, or the picture and the window get different scales.
  - The picture is from `CGWindowListCreateImage` through `dlsym`: it is
    not in the Swift SDK, and ScreenCaptureKit asks the reader for the
    screen. A window of this app needs no permission.
  - Known: the window shows the table at its normal text size, so two
    sizes of it overlap during that fade.
  - AppKit keeps a closed window in memory for a time, and one window at
    a time can have a frame autosave name. `PreviewPanelWindow` gives its
    name up when it closes, or the next window opens at its first size.
  - `-MarkdownPreview.panelZoomSlowdown 10` makes a Debug build move ten
    times slower. The windows move only on the Space that shows.

## Open work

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

- A paste of text with line breaks into a cell of a table puts
  `<br>` for them (`document.cell_text`), also with the caret in inline
  code of the cell, where the tag shows as text of the code. Return
  there has the rule for code (`cell_break`: the break goes out of the
  marks); the paste could split its text the same way.
