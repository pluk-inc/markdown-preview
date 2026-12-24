# Containers and alerts — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the containers of a block (quote, list, alert) and alerts that fold.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **A block knows its containers, from the outer one in** (2026-12-07,
  with the maintainer's word, before alerts). The quotes and the items
  of lists that a block is in are in its shape: their kinds in order
  (`Shape.nest`, three bits for each level, 21 levels, since
  `<details>` on 2026-12-17; two bits and 32 before), how many of the
  inner ones start at it (`opens`), and how many end at it (`closes`).
  The parser sets them (`nest_push`, `nest_close`, `add_block`). Not a
  list of containers in the document with a number in each block, which
  the open work said: a parse of a piece starts only where no
  container is open or at the first block of one (`starts_piece`), so
  the containers of a piece are whole and its blocks carry all of them;
  a list beside the blocks would need its numbers moved for each edit,
  and the compare of two blocks (`layout_equal`) sees a change of a
  container in the shape. The two counts (`list_depth`, `quote_depth`)
  stay for the code that reads them. A quote has one bar: the bar of a
  block that goes on in a quote reaches up through the space above the
  block (`Layout.gap`), and its corners are round only where the quote
  starts and ends (`Decor_Kind.Bar`); the display draws the bars of
  the first box below the view, which reach into it. Each bar is where
  its quote starts inside the containers around it, so a list in a
  quote has the bar at the left of its items.

- **Alerts are a container with a title block** (2026-12-07). The
  parser copy reads the tag (`alert-tags.patch`): the line of the tag is
  the first block of the alert, a header of level 0 whose text is the
  title, so the tag is the mark of its line, as the "#" of a heading is.
  The core makes it a paragraph with `Marker.Alert` (its kind and fold
  mark in `number`, `alert_of`), and the alert a container of its own
  kind (`Nest_Kind.Alert`) that counts in `quote_depth`, as its marks in
  the source are the marks of a quote. Its look is not the one of a
  quote (`quoted`): a card at the sides of its blocks (`nest_x`), one
  slice for each block (`Decor_Kind.Card`), drawn as the bars of a quote
  are, from `opens` and `closes`, first in its box. The title has the
  icon of its kind (`Decor_Kind.Icon`: GitHub's icons of the web page,
  drawn as shapes of the gray atlas) and its color (`Style.alert`, the
  web page's colors from the host). With no authored title, a built-in type
  uses the host's translation. An unknown type uses its own name
  (`alert_default_title`). The window and the print and export session
  each call `mdcore_set_alert_titles` before loading the first document.
  The core copies `count` pairs of NUL-terminated UTF-8 strings, each a
  lowercase tag followed by its title. If the titles change later, call
  `mdcore_resize` afterward to lay out the new titles.
- **A closed alert is blocks with no height, and a slide is of the
  frame, not of the layout** (2026-12-09, `layout/folds.odin`). An alert
  with a fold mark has a chevron after its title and folds in Read mode
  (`Layout.unfolded` is true in an editor, where each alert is open and
  its tag shows at the caret as the mark of a heading does). What the
  reader did is a map from the title block to open or closed
  (`Layout.folds`), only for what differs from the mark; it follows a
  change of the document (`folds_moved`) and goes with the document.
  A block in the body of a closed alert gets an empty box
  (`block_hidden`), and the title ends the card that the last block of
  the alert ends (`shown_closes`). A change of the document of one
  block covers only that block, so the layout makes the blocks of the
  quote or alert around the change again (`folds_spread`): a title
  whose mark changed hides or shows blocks that the change did not
  reach. Find, the outline, and a footnote open the closed alerts
  around their target (`fold_reveal`).
  The slide after a click (`mdcore_fold_toggle`) makes no layout in its
  frames. The alert is open in the layout and in its state for all of
  the slide, also one that closes: it closes at the last frame
  (`fold_slide_end`), so no layout pass of a frame sees a state that
  the boxes are not of. The renderer draws the same display list in
  three bands with a scissor (`renderer.Slide`): the page above the
  body, the part of the body that shows (its text and pictures by an
  alpha, in the shader), and from the cut on the page with a larger
  scroll offset, so the hidden part of the body is skipped. A click on
  the same title in the slide turns it back from where it is. The
  chevron turns through twelve shapes of the gray atlas
  (`CHEVRON_TURNS`), chosen when the display list is made
  (`fold_turn`). Tried and removed: a title that gets smaller while the
  button is down (no control of the system does that). Each press on a
  title that folds is one on a control: the second click of a fast
  pair toggles and selects no word (`mdcore_fold_at`, the host).

## Open work

- **Containers**: done in its first form (Decisions, "A block knows its
  containers"). Open: the x of the text is still the two counts
  (`list_x` and `quote_depth`), and the bars walk `nest`; the two agree
  (`nest_x` is that helper now: the card of an alert has its padding
  at the two sides). A block keeps the kinds of 32
  levels; past them, a level counts as a quote until the block has a
  bar for each of its quotes (`quote_depth`), so the bars of such a
  block can stand in other places than its quotes.
- **Alerts, the open parts**: while the body of an alert slides, the
  pills of a code block and the selection of a drag are at the places
  of the layout, not of the frame (the check boxes, the scroll views of
  code, the pointer, and a click on a link, a footnote, a picture, or a
  diagram go through the slide: `fold_shown`, `fold_page_y`), and the height of the page changes at the last frame
  of a close. Copy and Select All in Read mode were not checked against
  the body of a closed alert. An alert with more than 256 blocks or 64 KB
  of source opens and closes with no slide (`FOLD_SLIDE_MOST`,
  `FOLD_SLIDE_BYTES`). What the reader did to an alert stays for a file
  that takes the place of another in the same view, when the title
  block is one that the two have the same (as the zoom of a diagram). The space above and below the
  card of an alert is the one of a large block of the native page, as
  above and below a table; the web page has about 4.5 points more at the
  two sides, as it has below a table. Under a fill of the card with an
  alpha (a theme), the line of the card is two lines at its sides, with
  none at its top and bottom (`append_card`). The toolbar says that a
  caret in an alert is in a quote (`quote_depth`), as the source has it.
