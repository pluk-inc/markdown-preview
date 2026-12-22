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
