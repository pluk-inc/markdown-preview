# Accessibility — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has what the page tells VoiceOver in Read mode and Edit Mode.

## Decisions

These came from the maintainer. Do not undo one without asking.

### The page describes itself for accessibility (2026-12-16)

The first step for VoiceOver with the native renderer: calls of the core
that describe the page (`src/describe.odin`, `document/describe.odin`,
`layout/describe.odin`, the header's "The page for a reader who does not
see it"). The host makes its accessibility tree from them; the core
knows no platform. The app's native page uses them in Read mode
(`PageAccessibility.swift`, below).

- The text of a block for these calls is the text that the layout has,
  with U+FFFC for an image and a formula, and the items of
  `mdcore_block_inlines` say what each one is (the alternative text, the
  LaTeX). The core gives no text with those put in: then the offsets of
  the text, of `mdcore_block_range_rects`, and of `mdcore_place_at`
  would be of two texts. A host puts the words in when it makes its
  string, in the same pass that makes the UTF-16 offsets.
- A text is addressed as a caret is (`document.text_at`): cell 0 for a
  block that is no table. Only a frame takes -1, for all of a table.
- The frames never lay out: a block with no records has a frame from
  the estimated heights of its part (`exact` false). A host that needs
  many asks `mdcore_block_frames`, one walk of each part; a call for
  each block adds the estimates before it again (Numbers).
- `mdcore_block_lay_out` lays out the part of a block with the text at
  the reader's view kept where it is: `layout.lay_out_block` takes the
  height of the view as its anchor (`view`). Without it, the block's
  own part stays in place, and the text of the view moved by all that
  a part above it grew (240 points in the test). The figure calls
  (`figure_lay_out`) had the same jump for a figure above the view, and
  take the view too now. It opens no closed alert, as `block_top` does.
- The calls hold the state as each other call does (`hold`). The parse
  of the rest of a large document runs with `source_lock` only, so they
  do not wait for it; they describe the part that is there, and the
  revision goes up when the rest comes.
- `Document.revision` goes up with each change of the blocks or their
  texts (`document.changed`: `commit`, `reveal_block`, `set_task_done`,
  `take_line_breaks`). A host matches its old elements to the new ones
  by kind and source start; the core has no stable block ids for this.
- A figure is `Figure` while its drawing did not fail
  (`layout.figure_shows`, which makes no figure): one that failed shows
  as its code, and is `Code`. A formula that stands alone is one rule
  for the page and for the kind (`document.formula_alone`).
- What an accessibility client of AppKit does with such elements
  (a test program with 10,000 `NSAccessibilityElement`s and a client
  that reads them through `AXUIElement`, 2026-12-16, macOS 27.2): the
  role `AXHeading` gives the role description "heading" and the level
  as the value; `accessibilityCustomRotors` show as `AXCustomRotors`
  (a heading rotor is type 4); custom actions show in the names of the
  actions; `AXScrollToVisible` reaches an element only through
  `accessibilityPerformAction(_:)` (the constant is in the SDK from
  macOS 26); the system search for headings
  (`AXUIElementsForSearchPredicate`) is not there for such a tree. All
  10,000 children came in 10 ms, and role, value, and frame of all of
  them in 450 ms. AppKit asks `accessibilityChildren` again for each
  query: the host keeps the array. On the SDK of macOS 27,
  `NSAccessibilityElement` does not conform to
  `NSAccessibilityElementProtocol` by itself; a subclass declares it and
  gives `accessibilityIdentifier`. What VoiceOver says, and if it sends
  the scroll when its cursor comes to an element, needs a person with
  VoiceOver: not checked.
- `mdcore_block_info` has what the host would otherwise guess: `name`
  is the name that the page shows for a block (the language of code, the
  title of an alert, its own or the type of its tag:
  `document.alert_title`, which the layout's marker uses too), and
  `line` is the source line of a task's "[ ]", which
  `mdcore_set_task_checked` takes.
- `mdcore_document_revision` counts an alert that opens or closes too
  (`Layout.fold_changes`): which blocks are `hidden` is part of what
  `mdcore_blocks` says, and a host makes its tree again for it.
- `mdcore_block_line_starts` gives the lines of a text from the layout's
  line records, and the start after each line break (an empty line of
  code has no record). A host that guesses them from
  `mdcore_block_range_rects` and `mdcore_place_at` gets a text from right
  to left wrong: the left edge of its line is not its start.

The host's tree (`macos/md-preview/Features/NativeRenderer/PageAccessibility.swift`,
2026-12-16):

- The page view is the one element that AppKit knows (role group,
  "Document", with the heading rotor). Its children are made when a
  client first asks, and made again when a client asks after the
  document revision changed. A new layout only posts
  `layoutChanged`, once a run-loop turn and only while VoiceOver is
  on: a key in Edit Mode makes no tree.
- Containers come from `nest`/`depth`/`opens`: a quote is a group
  ("quote"), a list item a group in a list (an item goes into the list
  right before it when that has the same kind), an alert a group named
  by its title (its title block has no element). The links and images
  of the title are the alert's first children; a closed alert has only
  those, as the page shows no body.
- A block is a heading (AXHeading, level as value), text that reads by
  line and word (a paragraph, the lines of code in a group named by its
  language), a table (below), an image (a figure by its
  language, a formula by its LaTeX), or a check box (a task, which a
  press checks through the same path as a click on its box). A rule has
  none.
- The text that a client reads puts the words of an image (its
  alternative text, else its file name) and of a formula (its LaTeX)
  where the core has U+FFFC, and maps the client's UTF-16 offsets to the
  core's bytes (`SpokenText`), for headings and cells too. A range of a
  client that ends in the words of an item has all of the item. The lines
  come from `mdcore_block_line_starts`, kept until the layout revision
  changes (a window of another width wraps the text in another way).
- A list goes on only when the block before is in one of its items: a
  rule between two lists makes two lists, though it has no element.
- A text with items (`has_items`) has children, made when a client asks:
  a link (one for its parts of other styles, named by its text, its
  address as `URL` when it has a scheme; a press is a click in Read
  mode), a footnote number ("Footnote 1", the note's text as help; a
  press goes to the note), a picture (its words). A formula in a text is
  its words in the text. A formula block is an image with the role
  description "math", a diagram one with "diagram".
- A press on an alert that folds opens or closes it at once
  (`mdcore_fold_toggle_block`, the block form of the click's
  `mdcore_fold_toggle`), and the tree is made again in the press, so the
  client reads its new state and blocks right after.
- A table is an `AXTable`: its rows are its children, its columns are
  made when a client asks, its first row is the header, and a row makes
  its cells (each with a text that reads) when a client asks for them,
  so a long table costs one element a row until then. A cell's frame
  follows the table that scrolls sideways (its decor has the scroll),
  and a client that goes to a cell out of the width of the text moves
  the table as a caret does (`mdcore_block_reveal_cell`, the same rule
  as `table_reveal`: `table_reveal_span`). A link in a cell moves the
  table to the link, not to its cell: a cell wider than the text shows
  from its left edge.
- Rotors: headings, links (with footnote numbers), pictures, lists,
  tables. Each
  has the elements of the tree in page order, made on the first search
  after a change; a search goes from the place of the current item
  (block, then byte in its text).
- A block element stays the same object through a change that keeps its
  kind and its source start (so the cursor of a client stays on a task
  that was checked). The elements of links and pictures in a text are
  made again after each change. A press of a task or an alert first
  makes the tree again, and fails for an element that it no longer has.
- `markdown-core/tests/axdump.swift` prints the tree of a running app
  (`swift markdown-core/tests/axdump.swift <pid> [--frames]`). A window
  on another Space is not in `AXWindows`: the tool reads `AXMainWindow`.

Edit Mode (2026-12-17, `SourceAccessibility` in the same file): the page
view is a text area (`AXTextArea`) of the Markdown source, marks and all,
and has no tree. The view's `accessibilityFocusedUIElement` gives it, as
the view, not the page, is the first responder.

- Why the source and not the shown text: the caret and each edit are
  source offsets already, and the shown text changes under the caret
  (marks show and hide), so its offsets move while the reader types. A
  reader who edits Markdown hears the marks, as in a text editor. So the
  two modes differ for a client on purpose.
- The calls: `mdcore_selection_range`, `mdcore_select_range`,
  `mdcore_source_rects`, `mdcore_source_at`, `mdcore_source_revision`.
  The range that a client reads is the range that a copy in Edit Mode
  takes (`document.copy_range`, "A copy in Edit Mode"): part of bold
  text reads with no marks, bold text that is all selected with its
  "**", Select All as all of the source. So a range that a client sets
  can read back larger. `selection_offsets` (where text goes) is not
  used: it puts the "**" before selected bold text in also when only a
  part is selected. Source text that does not show (a fence line, marks
  away from the caret) has the rectangle of a caret at the text nearest
  to it.
- With the view of the source on (`mdcore_set_source_mode`) the text
  area is the same one: the four calls use its caret, its selection
  (raw bytes, no copy rule), and its rows.
- The text is made again only when `mdcore_source_revision` changes
  (an edit, a new text, a task), not with `mdcore_document_revision`,
  which also changes with the marks at the caret and a picture that
  loads. The notices compare the core's byte offsets and that count, so
  a key makes no copy of the text when no client reads it.
- A line is a line of the source, counted in Swift from the source (one
  pass when a client first asks for a line of a new text, in the UTF-16
  offsets that the client counts in). A paragraph that wraps is
  one line: lines of the page would need a layout of every block before
  the caret to be numbered. Up and Down in a wrapped paragraph then
  keep the line number; what VoiceOver says for them is not checked.
- Notices: `valueChanged` after an edit and `selectedTextChanged` after
  a move, once in a run-loop turn, only after a client read the text.
  Entering or leaving Edit Mode posts `focusedUIElementChanged` while
  VoiceOver is on, as the page is another kind of element then.
- Rotors in Edit Mode: headings (by their text) and tables (by their
  header line), as ranges of the source from `line_start` (the first
  block's `source_start` is 0, before front matter) to `source_end`. The
  items are made again when `mdcore_document_revision` changes: raw HTML
  at the caret is one block with the HTML after it, with no change of
  the source. A line ends with LF, CR LF, or a CR alone. Links and pictures have no source range in `mdcore_block_inlines`, so
  they have no rotor here yet.

## Open work

VoiceOver: the core describes the page, and Read mode has a tree of
elements for its blocks (Decisions, "The page describes itself for
accessibility"), and in Edit Mode the page is a text area of the
source. Open: front matter (the core has no call for its keys and
values yet), rotors of links and pictures in Edit Mode (they need source
ranges of the items of a text), `NSTextInputClient` on the source
offsets (it gives an input method only the text that is not final),
custom actions for the controls that show on hover, and the same in
Quick Look. Each needs a check by a person with VoiceOver.
