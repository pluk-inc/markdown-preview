# The look of the page — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has colors, list marks, alignment, line breaks, and spacing.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **The bullet of a list item is a small circle in the color of the
  text** (2026-11-25): a quarter of the size of the text across, a third
  of it before the text, as the bullet of a text font is. Not the
  circle of the web preview, which is larger and has the color of a
  link; the maintainer saw that one in a test build and said no. The
  numbers of a numbered list have the color of the text too.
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

## The page of release notes

The app's release notes have the look of a changelog, the same as the web
page's (`MarkdownHTML.releaseNotesCSS`): change one, change the other
(2026-12-29, the maintainer's choice over the look of a plain document).

- The host says that a document is release notes
  (`mdcore_set_release_notes`), and only for a file that the reader cannot
  edit: `document.release_shape` makes one block of the items of a list, so
  an edit has no block to go to. A file of the reader that starts with the
  marker is a plain document in the view. Paper goes by the marker alone.
- Such a document is always parsed in full, and has no map to its source
  (`block_map` gives nothing): a parse of a piece has other blocks.
- The host gives the two fonts of the page only with release notes. They
  cost time at a launch, and no other document has them.
- The items are a `.Table` block with one column in the document. How many
  stand side by side is known to the layout only (`Box.across`), so the
  document does not change with the width of the window. The row of a cell
  is `cell_row`, never `cell / columns`.
- What a paragraph of an item is comes from its text (`release_part`): all
  bold and first is the title, only links is the pills. Who shipped it is
  read by the parser, from the class in the source (`Inline.Shipped` on the
  avatars), so notes that an older app saved have it too. The name in it is
  medium only in `<b>`: the parser gives a `<span>` no style.
- The room of a pill is spacing after the character before it
  (`text.Run.after`), and the caret stands in the middle of that spacing.
  `pill_rect` is the one place that knows it, for the drawing and the click.
- The gap after an avatar is a part of the room of its object: CoreText adds
  no spacing after a character with a run delegate.
- Paper does not crop an avatar that is not square; the view does.

## Open work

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

Right-to-left text (2026-12-24, `text.reads_left`, `Para.rtl`):

- Direction is detected per paragraph by the first strong character
  (`text.reads_left`, shared with `source`), skipping neutral characters,
  directional isolates, Arabic-Indic digits, and `\uFFFC` (inline math
  and image objects). `text.paragraph_create` accepts a `Direction`
  (`.Natural`, `.LTR`, `.RTL`) and applies `BaseWritingDirection` only
  when non-natural, so LTR documents pay no extra `CTParagraphStyle`
  cost.
- RTL paragraphs and headings right-align when `Style.text_align` is
  `.Document` and no raw HTML `align` attribute is set; justified RTL
  paragraphs keep their final line and lines before hard breaks
  right-aligned. RTL lines use `CTLineGetPenOffsetForFlush`
  (`text.line_flush_x`) so trailing spaces on wrapped lines stay inside
  the right edge.
- Blockquotes place their bar and indent on the right when the first
  block of the quote is RTL (keeping multi-paragraph quotes unbroken).
  RTL list items, tasks, alerts, and `<details>` mirror their indent and
  markers/icons to the right. Code blocks and formula error lines lock
  to `.LTR` when needed so RTL comments do not reverse code syntax.
- Table columns keep column 0 on the left; `base.Align.Force_Left`
  distinguishes explicit `:---` (and HTML `align="left"`) from default
  `---`, so RTL cells auto-align right in default columns while explicit
  alignments stay respected. `align_mark` still serializes left columns
  as `"---"`.
- Mixed-direction inline decorations (`decorate_line`) and page
  selections (`selection_quads`) use visual glyph runs
  (`text.line_x_ranges` / `text.line_x_directed`) so LTR runs inside RTL
  paragraphs do not collapse to zero width or highlight unselected
  letters.
- Known limit: when Edit Mode reveals raw `$...$` inline math inside an
  RTL paragraph, weak `$` delimiters can visually cluster on one side of
  the LTR LaTeX under CoreText's UAX #9 ordering.
