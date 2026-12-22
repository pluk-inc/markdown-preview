# Front matter — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the panel of front matter.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **Front matter is no Markdown for the core** (2026-11-26, the
  maintainer's choice). The bytes of a byte order mark and of front matter
  at the top of the source (`document.hidden_start`, the rule of the app's
  web page) are blank lines for the parser (`masked_start`: front matter
  as spaces with its line breaks, the mark as line breaks, since spaces
  would make the first line code): they make no block and do not show,
  and each offset and line after them is as it was. The web page shows
  front matter as a panel of keys and values, and so does the native
  page (2026-11-27, `layout/panel.odin`): the core reads the entries
  with the rules of the app's parser (`document.front_matter`;
  `frontmatter_cases.json` tests the two parsers), and the panel is an
  area of its own above the first part, with its own records
  (`Layout.panel`; `sum_tops` starts the parts below it), so no caret
  and no address of a selection is in it. A drag selects whole rows of
  it, as the cells of a table (2026-12-08, the maintainer's choice):
  `Ctx.front_rows` holds the rows beside `Ctx.selection`, each other
  selection ends them (`front_rows_end`), `front_drag` makes them, and a
  copy has their lines of the source before the text
  (`Front_Entry.lines`, `panel_rows_source`). Open: a key that changes
  selected rows, and a part of a value in Read mode. A reader adds an
  entry (2026-12-17, the maintainer's choice): Return in a value opens
  an empty row below it with a field of the host for the key
  (`Panel_Edit.adding`, `mdcore_front_adding`, `mdcore_front_new_key`),
  and Return or Tab writes "key:" or `key = ""` in a line of its own
  (`document.front_entry_add`, `mdcore_add_front_entry`); a key that the
  front matter has, or one that the parser would not read back, is
  refused. The panel is a card with the fill and the corners of a code
  block (`CODE_RADIUS`), in the font of code: the keys in a column, the values beside
  them, and each item of a sequence on a token (`Style.token`; the one
  below the pointer is darker, `panel_point`). A reader closes it to its
  first row (`Layout.panel_closed`; the host keeps that in its
  settings). In Edit Mode a reader changes a value in place
  (2026-12-08, the maintainer's choice: in the panel, with no card of
  the YAML source, and with no way to add a key). The host puts a text
  view of its own over the value, at the pixels of the page, with the
  numbers that the core gives (`mdcore_front_value_of`,
  `mdcore_front_text_width`); while it is there the panel gives the
  value its room and does not draw it (`Panel_Edit`,
  `mdcore_front_typing`). The value goes into the source with its form
  kept (`document.front_value_edit`, `Front_Form`): quotes stay, a
  sequence stays in brackets or in lines, a folded text (`>`) stays in
  lines below its key. A literal text (`|`), a value that goes on in
  lines with no mark, a folded text with an empty line in it, a
  sequence in lines with a comment or an empty line in it, and a TOML
  text of some lines (`"""`), a value below a key in quotes, an array
  or a table that goes on in lines, a TOML array with an item that is no
  text in quotes, a sequence with an item that has a key, and a folded
  text with a "#" line below it are `Fixed`: the panel shows them and does not change them. The edit is
  one change of the source through the one entry point, so Undo takes
  it back. The owner can ask for the text while the field is open (a
  save, the inspector: `fetchMarkdown`), and the typed value goes into
  the document then; Escape takes those changes back (`mdcore_undo`, one for
  each), and such a value is more than one step of Undo. The host
  draws the frame that hides or shows the value with the field
  (`drawNow`), and the keys go from one field to the next with no stop
  in the text of the document, which would show its caret. The arrows up and down go from value to value, and between
  the first line of the text and the last value. The Go menu has the
  plain arrow keys, and a menu gets a key before the view with the
  keys: the text view turns those items off while it has the keys, as
  the page does with a caret. The document
  keeps where they end (`Document.hidden`, `unclosed`), so an edit in the
  body reads no more of the source for them; an edit that can change
  them is a parse of all (`hidden_changes`). A caret in a document with
  no block starts after them.

## Open work

Known limits, found in review and left on purpose:

- The panel of front matter is laid out all at one time and keeps the
  shaped text of each row (`layout/panel.odin`). That is right for the
  few rows of a usual file. Front matter of thousands of rows costs its
  layout at the first frame and keeps that memory while the document is
  open. Form, when a file needs it: rows that are laid out and released
  with the view, as the lines of a part are.
- A line break of Unicode (U+2028, U+0085) in front matter is a line for
  the app's parser and none for the core: the lines of the headings after
  it differ by that many.
