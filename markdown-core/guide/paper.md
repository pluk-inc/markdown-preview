# Paper: print and export — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has print, PDF, PNG, HTML, and EPUB of a native page.

## Decisions

These came from the maintainer. Do not undo one without asking.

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
- `renderer/paper.odin` draws the steps of a page, and a backend
  (`paper_darwin.odin`, `paper_linux.odin`) defines the type `Paper`, the
  context, and `paper_save`, `paper_restore`, `paper_move`, `paper_scale`,
  `paper_path`, `rounded_rect`, `paper_fill_path`, `paper_stroke_path`,
  `clip_to_page`, and `paper_image`.
- Paper is a style (`Style.paper`, the height of the printable area of a
  page): a table never scrolls sideways, code wraps, each alert shows
  open, and a picture or a figure is no higher than a page, down to a
  whole point (`paper_height`), because each page shows whole lines.
  Read mode and paper differ for alerts: a closed alert on paper would
  hide its text with no way to open it (the maintainer can still
  decide that paper keeps the reader's folds).
- A host that shows paper on a screen, with no surface of the core (the pane
  of a terminal: `plugins/rex`), sets `Style.paper_scrolls` (2027-01-01):
  a table of the page itself and the lines of code keep their size and go
  sideways, as in a view, with the same calls (`mdcore_scrolling_codes`,
  `mdcore_code_scroll_to`). Each place that fits what is wide into the
  page asks `fits_paper`, not `on_paper`. A page shows such a block where
  it moved, and code only in its card (`Paper_Text.sides`).
  `mdcore_paper_draw_wide` draws one block alone, whole and not moved, so
  the host can keep it as a picture and move the picture. Print and export
  do not set it. Alerts fold there as in a view (`all_open`): the host calls
  `mdcore_fold_toggle` with no slide, then lays out again. A search, a
  heading, or a footnote can open an alert too, so the host compares
  `mdcore_document_revision` after each of these. Paper keeps its top then,
  not the reader's place (`restore_place`): its pages start at the top. `mdcore_heading_tops` opens
  none, so a host can keep the reader's place with it.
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
- Paper keeps the shaped text of one page at a time (`paper_page_ops`
  calls `keep`): each read of a page (its pictures, its links, its
  drawing) shapes the lines of that page again. So a host reads what it
  needs of a page together, and not all pages for one thing and then all
  of them for the next. Before, the text of all pages stayed, 130 bytes
  for each byte of the document.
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
  text, and figures as vector paths (`svg.draw_into`; one with a mask
  or a blur as pixels at three times its size, because each is a bitmap in
  the SVG drawer). The host draws the pictures of images (`mdcore_paper_images`)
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
  above too. The clip of a page lets one point more (times the zoom) show at the start of
  the first page and at the end of the last one: the outer half of the
  edge of a box there.
- Print of a native page (`macos/md-preview/Features/NativeRenderer/Paper`):
  a `NativePaperSession` has a context with no surface, the text of the
  page (unsaved changes too), and its own local image reads. The page
  and its exports share up to six web downloads. If the header lacks
  the size, the full download goes to the back of the queue. Exports
  reuse known sizes, cached pictures and pending requests. Closing a
  session, removing a link or reaching the size deadline cancels a
  download only when its last reader leaves. At the deadline the layout
  proceeds without waiting for the store to cancel unfinished reads. Print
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

## Open work

- Paper does not draw the tints of the lines of a diff in code blocks
  yet (`paper_page_ops`).
- A footnote's number is no link in a PDF. A
  picture prints at a point for each pixel, as on screen; the web path
  prints a pixel at 0.75 point (a CSS pixel).
