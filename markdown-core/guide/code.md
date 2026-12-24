# Code — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has code blocks, their card, syntax colors, and inline code.

## Decisions

These came from the maintainer. Do not undo one without asking.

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

## Open work

The language of a code block (2026-12-04):

- The empty name on a line with more words ("```swift title=a") makes
  the next word the language. A rule for such lines (keep them, or take
  all of the info string out) is the maintainer's to choose.
- A name that the line of a fence cannot have (white space in it) is
  refused: `mdcore_code_set_language` returns false and the old
  language stays. What the host shows then is the host's to say.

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
