# Outline, links, Find, footnotes — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the outline, links that open, Find and its bar, and footnotes.

## Decisions

These came from the maintainer. Do not undo one without asking.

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
  (`mdcore_heading_top`), so the core has no rule for such names. A name
  that the source itself has, in a tag of raw HTML, is the core's to find
  ("Places that raw HTML names"). The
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
- **Places that raw HTML names** (2026-12-30, #1003,
  `document/named_place.odin`, `mdcore_anchor_top`). A link to `#part`
  goes to the tag with the `id` "part", else to an `<a>` with that `name`,
  else to a heading, else to the top for "top": the order of a browser,
  with large and small letters different for the first two. Generated
  reports need it, since their headings change and their ids do not. The
  parser says which bytes are raw HTML, so a tag in code or in a comment
  is no place, nor one in text that it hides (`html_shown`, "<script>").
  The page goes to what shows after the tag, and the view of the source to
  the line of the tag. No list of the names is kept: a
  followed link looks at the bytes for the name (0.6 ms for 1 MB), and only
  when it can be there parses all of the source (7 ms for 1 MB). Opening,
  scrolling, and typing do nothing for it.
- A host with no surface (the pane of a terminal: `plugins/rex`) marks the
  matches itself, at the places of `mdcore_find_rects` (2027-01-01), and says
  with `mdcore_note_scroll` where the view is before a search.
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

## Open work

- **Links to a place that raw HTML names, in an export**: a PDF and an EPUB
  of the native renderer still go only to headings (`PaperLink`). A call
  that gives all of the names of a document at one time is needed first:
  `mdcore_anchor_top` parses the source for each link.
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
  the split view.
- On macOS 15 the view starts below the toolbar and the tab bar, and its
  `topInset` is the height of the rows of the app below them: the find
  bar and the formatting bar (`legacyRowsHeight`).
