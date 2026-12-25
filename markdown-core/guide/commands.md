# Commands of Edit Mode — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the formatting bar, Tab, Copy and Cut, and the menu of the right button.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **A copy in Edit Mode is the Markdown source of the selection**
  (2026-12-01, the maintainer's choice; `document/copy.odin`,
  `mdcore_selection_source`). Read mode copies as the web reader does
  (the next Decision, "A copy in Read mode"). The web editor (CodeMirror) has
  no copy of its own: its selection is a range of the source, and a
  copy writes the bytes of that range as one plain-text type
  (`text/plain`, nothing else), so a Copy in native Edit Mode writes
  one plain-text type too. The native selection is two addresses of
  the text that shows, so the core says which bytes of the source they
  select:
  1. Each end is at the source of the character beside it: the start
     at the first byte of the first selected character, the end after
     the last byte of the last one. A mark that is not between two
     selected characters is not in the copy ("bo" of "**bold**" is
     "bo"); each mark, list mark, quote mark, and line of a table
     between them is ("a **bo", "oted\n> mo", "b |\n| - | - |\n| 1").
  2. An element whose text is all selected comes with its marks:
     "**bold**", "[docs](http://x.y)", "`make`", "[^a]" for the number
     of a footnote, "$a+b$" for a formula (an image is one character
     with all of its source in any case). Not while its marks show at
     the caret (a selection that Shift made from there): then the
     reader sees the marks that are selected. The web editor's mouse
     selection of a word in bold text has no marks (its two ends are in
     the text node of the word); this rule takes them, because a copy
     of the whole thing that has a style is the copy of the style too,
     and a paste of it in the editor gives the same text.
  3. A block whose text is all selected, at an end of the selection,
     comes with all of its lines: "# Title", "- [ ] task",
     "> quoted\n> more", the fences of code, the line under a heading,
     all the rows of a table, "[^a]: Note.". An end at the start of
     the text of a block selects nothing of it: the copy ends with the
     line breaks before the block (no "- " of it).
  4. A selection of all of the text (Select All) copies all of the
     source: front matter, a rule or HTML before the first text,
     definitions of links and the last line break after the last one
     (not a byte order mark). So Select All copies the file, as in the
     web editor. Not for one end alone: the web reader takes the start
     of the source for a selection from the start of its page, and a
     first form here did too, but then a copy of the first heading in
     Edit Mode had the front matter, which the web editor does not give
     for that line.

  Cut in Edit Mode takes the selection out as Delete does and puts the
  bytes that went on the pasteboard (`mdcore_deleted_text`, the same as
  Control-K), so the pasteboard has what left the document. Where a
  delete takes another range than a copy, the two differ: a delete
  keeps the marks of a style that keeps text ("bo" of "**bold**" cuts
  "bo" and leaves "**ld**", and a paste of "bo" at the caret is then
  outside of the bold text), and it keeps the kind of the first block. Read
  mode has Copy as Plain Text of the Edit menu (the item of the web
  reader), with the text of the page; it is off in Edit Mode, as in the
  web editor.
- **A copy in Read mode is the copy of the web reader** (2026-12-02,
  the maintainer's choice; `document.reader_copy`,
  `mdcore_selection_reader_copy`). The web reader's Copy works with
  blocks and lines of the source (`markdownForSelection`, with the
  `data-source-line` of each block), not with marks, and native Read
  mode gives the same, as one plain-text type:
  1. A selection in one block is the text that the page shows, also for
     all of the text of bold text or a link ("bold", not "**bold**"), or
     all of the lines of the block when all of its text is selected
     ("## Title", the fences of code, all the rows of a table).
  2. A selection over two blocks or more is the source from its first
     block to its last one. The first and the last block each give all
     of their lines when all of their text is selected, and the text
     that the page shows of them when not ("ne\n- **two**\nth" for a
     selection from "ne" of "- one" to "th" of "- three"). The source
     between them is all there.
  3. An end that selects no character of its block is in the block next
     to it. The web reader, by the browser's range, takes the block of
     such an end with nothing of its text, so the copy starts or ends
     with an empty part and its line break; this is the one rule that
     is not the same, as the line break was no part of the selection.
  4. An end with no text of the page past it goes on to that end of the
     source (a rule or HTML before the first text, definitions of links
     and the last line break after the last one), as in the web reader.
     Front matter only when all of the text is selected: on the web page
     the front matter panel is text that a selection from the first
     heading does not hold, and the native panel has no selection.

  The web reader also writes HTML with the Markdown; the native page has
  no HTML of a selection, so it writes the plain text only. Copy as Plain
  Text stays the text of the page.
- **The menu of the right button is the system's** (2026-12-05, the
  maintainer asked for the items that a text view of the system has, in
  both modes). Each item is the system's own: Look Up
  (`showDefinition(for:at:)`), Translate (the Translation framework's
  `translationPresentation`, in a view of SwiftUI at the selection),
  Search With (the search service of the system, as WebKit calls it,
  named for the engine of the `NSPreferredWebServices` default), Share
  (`NSSharingServicePicker.standardShareMenuItem`), Writing Tools, Speech
  (the Edit menu's submenu, with `startSpeaking:` / `stopSpeaking:` on
  the view), and the edit and Format items of the main menu. The view is
  an `NSServicesMenuRequestor`: with that the system adds Ask Siri and
  Services by itself; a text protocol alone (`NSTextInputClient`) gives
  no item (tried in a test program), and `NSTextView` makes its Look Up,
  Translate, and Search items in its own code. Edit Mode also has the
  web editor's items (Format, the inline styles, the code blocks, Insert
  Table; `EditorBlockStyleItem` for both editors). Writing Tools needs
  an `NSWritingToolsCoordinator`: with none, AppKit shows its items off.
  The coordinator has the limited behavior (results in the system's
  panel, no animation of the page), plain-text results; Edit Mode gives
  it the source of the selection (`mdcore_selection_part`, the same text
  that Services get) and Replace goes through `mdcore_replace_part`,
  which refuses a source that changed since. The two frameworks that
  this links (AVFAudio for Speech, the Translation part of SwiftUI) add
  41 images and about 0.7 ms to a warm process start (a test program,
  mean of 15 runs).
- **A command of the formatting bar is one edit that the core makes
  from the marks of the parser** (2026-12-04). The bar is the bar of
  the app that the web editor has (`DocumentWindowController+FormattingBar`):
  it asks a protocol (`FormattingEditor`: the controls that the editor
  has, `exec`, the state at the caret), which the web editor and the
  native view are, and shows only the groups of controls that the
  editor names. The core has one call for a style
  (`mdcore_format_toggle`) and one for the state
  (`mdcore_format_state`). The edit (`document.format_edit`) reads no
  Markdown: each pair of marks of the block has its style from the
  parser (`Pair.style`), so "the text has the style" is "a pair of the
  style has the range in its text", for a caret anywhere in bold text
  too (the web editor looks only at the characters beside the
  selection). To set a style, the marks of the same style in the range
  go, so one text has one pair. A range that has a part of an element
  of another style is refused, and so is text in code. The change is a
  step of Undo of its own, with the rules of typed text off (as
  `edit_away`), and the text stays selected (`select_to`).

## Open work

The formatting bar (2026-12-04):

- The bar has each control of the web editor's bar
  (`formattingControls` of the native view), with the switch to the
  Markdown source since the source has Find (2026-12-16; until then
  the switch was behind a launch argument).
- The popover of the block styles (`mdcore_format_block`): code in a
  fence is made only of paragraphs, headings, and code by its indent
  that are in no quote and no list, and the text of code is made only
  of code that is in none. A new table comes only where it is a block
  of the page (not in a quote, not between items of a list in a list).
  To make them with the marks of the container on each line is open.
  "Plain Text Block" makes a fence with no language, not code by its
  indent as the web editor does: a fence needs no empty line before
  it and is the code that the page shows with a pill. "None" does
  nothing for a table (the web editor makes lines with tabs of it),
  and nothing for code right after the last line of a paragraph with
  no empty line between them (its lines would be lines of that
  paragraph). The native app passes localized first-row headings to
  the core through `mdcore_insert_table`. Each heading is a nonempty
  UTF-8 byte span, already escaped for a Markdown table cell. The web
  editor receives the same headings through `EditorHTML`.
- The popovers of the bar are checked on the hidden display by the
  accessibility actions of their buttons (`AXPress`), which need no
  pointer.
- The popover of a link in a link shows its text and an empty address:
  the core does not give the target of the link (`mdcore_link_selection`
  gives the text only, as the web editor does), and a link by a
  definition ("[text][id]") becomes a link with its address in it. The
  target and the title of the link for the popover are open.
- The Link command of the Format menu opens the popover at the link
  button of the bar (`linkUsesPopover`); the native view has no link
  command with no popover. A caret in a word gets a link with the
  address as its text at the caret, not a link of the word.
- The quote command has no control in the bar yet: the bar has it in
  the popover of the block styles, which comes with the code block.
  It is in the Format menu.
- A style command and a heading command do nothing for a selection
  over two blocks or two cells of a table. A list command and the
  quote command are for each block of the selection.
- `list_edit` finds the mark of the item of a block with the helpers
  that Return uses (`list_mark_at`, `skip_quote_marks`), in the bytes
  that the parser gives as the marks of the first line; the box of a
  task goes with the mark. It parses each block of the selection for
  its first line (`block_lines`): for a selection of all of a long
  document that is one parse of a block for each block. A note of the
  range of the item mark with the block is the fix for both.
- A list command and the quote command ask the same check as the
  heading command (`edit_keeps_blocks`): no edit when the blocks would
  say another text, or when a block at a side would be another block
  (the text of an item in an item, as body text, is a line of the text
  before it). A list command moves the lines of the later blocks of an
  item with the width of its mark, so they stay in the item; not in a
  quote, where the indent is after the ">" of each line, and the
  command does nothing there for an item with later blocks.
- A new item of a numbered list has the number 1 (or counts on from an
  item of the selection); it does not read the number of the item
  before the selection. A list command does nothing for a code block
  and a table that are not in an item.
- The quote command puts ">" at the start of each line of the blocks,
  so it is for blocks of the page and for whole items of a list of the
  page. For one block in a list item it is only for a paragraph of one
  line with no check box (the ">" goes before its text); blocks that
  start or end in a list in a list have no edit. Out of a quote, a
  line loses its first ">": in a quote in a quote that is the outer
  one. A line of code with an indent that starts with ">" in such a
  selection loses it too.
- The popover of the lists was not opened on the hidden display (it
  needs a click); the lists were set with the keys of the Format menu.
- A heading command for a paragraph of some lines makes a heading of
  the line of the caret, and the lines before and after it stay
  paragraphs, as the web editor does. A heading with a line under it
  and more than one line of text gets its "#"s at the first line only.
- `heading_edit` finds the "#"s of a heading in the bytes that the
  parser gives as the marks of its line (from the start of the line to
  the start of its text), the "#"s that close the line after the end
  of its text, and the line under a heading after its last line of
  text. The parser knows the three ranges; a note of them with
  `Text_Line` (a patch of the line analysis of the parser) takes the
  three scans out.
- A heading command for a later line of a paragraph in a quote does
  nothing when the line has not the ">" of each quote, and it does
  nothing for a later line in a list item: the heading would leave its
  container. To give such a line the marks of its container is open.
- A heading command makes no edit that changes what the lines say, or
  what the block before and the block after are (`edit_keeps_blocks`:
  a parse of the blocks with those two, before and after the edit):
  "abc ###" as a heading loses its "###", body text of "# # abc" is a
  heading again, a style over two lines is cut by a heading of one of
  them, a later line with no ">" leaves its quote, body text right
  after a quote is a line of that quote, and body text with a rule
  under it is a heading again. To make such an edit with an escape of
  the bytes, with the marks of the container for the line, or with an
  empty line at the side, is open. The style commands ask the check too
  (`mdcore_format_toggle`), but for the two marks with nothing between
  them.
- The popover of the text style was not opened on the hidden display
  (it needs a click); the levels were set with the keys of the Format
  menu, and the title of the button was read from the screen.
- A caret in no word at the start of a line gets no marks (the two
  marks alone can be a rule or a fence there). A style that waits for
  the next text that is typed, with no marks in the source before it,
  is the fix: the system's bar of a text view works so.
- The word of a caret is the word of a move by a word, in the text as
  the page shows it (`word_source`, `in_word`: letters, digits, "_").
  Text of a script with no spaces (Chinese, Japanese) is one word up
  to the next mark of punctuation; the word rules of the system are
  not asked.
- A caret in code that is in bold text takes the bold away from all of
  that text (the button shows bold there, and the code is bold on the
  page). To set a style in code is refused.
- The marks of code that go with a style command are found in the
  range of the mark of the parser (`code_mark_range`: the backticks
  and one space), as `note_mark` finds them for the marks that show.
  One place for the two (the end of the backticks in `Pair`) is open.
- The marks are "**", "*", and "~~". Italic text that touches a letter
  on its outer side and the "*" of another style ("*a*bc" with "bc"
  selected) can read as another style; no parse checks the result.
- Not tried in a window: a click on a button of the bar (the hidden
  display sends no pointer; the commands were sent as the keys of the
  Format menu), the bar of macOS 15 (a row of all of the width: the
  native page has no room for it at its top there), and a command in a
  cell of a table.
- Redo of a style command puts the caret after the text; it does not
  select the text again (Undo does).
- The view gives the inspector no text of the selection
  (`formattingDidChange` with nil), as before.

Tab and Shift-Tab (2026-12-06, `document/indent.odin`):

- Tab in a table does nothing: the web editor goes to the next cell
  (and makes a row after the last one), which the native view has no
  command for yet.
- Tab makes an item no deeper than one level below the item above it
  (`can_nest`), unlike the web editor: in the maintainer's test a third
  Tab made the item text of the line above, which Markdown reads so.
  The item above is found by the lines of the source (a line of text
  with no spaces at its start ends the list), not by the parsed list.
- Tab sees a list item by the mark at the start of its line
  (`list_line` on `list_mark_at`), as the web editor does, not by the
  block, and puts its spaces at the start of the line. So an item in a
  quote ("> - a") is not one for Tab (spaces before the ">" would end
  the quote), and a line of code that looks like an item ("- x" in a
  fence) is one for a selection. The parsed block (`list_depth`,
  `marker`) and spaces after the marks of a quote would do both right.
- The check on the screen sends keys to an app that is not in front:
  Command-Z and Command-S do not reach the menu then, and the menu of
  Accessibility (Edit > Undo) reaches no key window. Undo of Tab is
  checked in the caret walk of `bench.m` and in the tests.

Copy (2026-12-01):

- Copy (both modes) and Cut were not tried in a window: the menu items
  are off while the app is not in front. A check needs the app in
  front (ask first) or a key of the view itself for them.
- A selection cannot be dragged out of the page (no drag source).
- Cut takes what a delete takes, not the range of a copy: Cut of all of
  the text of a heading leaves "# " and puts only the text on the
  pasteboard.

The menu of the right button (2026-12-05):

- Writing Tools has the limited behavior: no change of the text in the
  page with an animation (that needs previews of ranges of text from the
  renderer), no Writing Tools for all of the document with no selection.
- Look Up draws its highlight in a system font of the height of the
  line, not in the page's font.
