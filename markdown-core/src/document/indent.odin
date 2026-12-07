package document

import "core:strings"

// Tab and Shift-Tab of Edit Mode, as the editor of the web view has them
// (`indentMarkdownListItems` and `indentLess` in the editor bundle).
//
// Four spaces at the start of a line make most Markdown blocks code, but
// a list item one level deeper: so Tab indents the lines only where the
// first line of the range is a list item. Not deeper than one level below
// the item above it (the maintainer's choice, 2026-12-06; the web editor
// has no limit): Markdown reads an item that is deeper than that as text
// of the item above, which then shows "one - two".
// In the code of a fenced block Tab is a tab character at the caret, and
// in other text too, after the spaces at the start of its line. Shift-Tab
// takes one level (4 columns) from the start of each line of the range.

// The spaces of one level of indent, and the columns of a tab.
@(private)
INDENT :: "    "
@(private)
TAB_COLUMNS :: 4

// True for a line of the source from `line` to `end` that starts with
// the mark of a list item (`list_mark_at`), after spaces and tabs, with a
// space, a tab, or the end of the line after it. Not a line of a quote:
// four spaces before its ">" would end the quote, not make its item
// deeper.
@(private)
list_line :: proc(source: []u8, line, end: int) -> bool {
	mark_end, _, found := list_mark_at(source, line + leading_space(source[line:end]), end)
	return found && (mark_end == end || source[mark_end] == ' ' || source[mark_end] == '\t')
}

// The columns of spaces and tabs, a tab to its next stop.
@(private)
columns_of :: proc(spaces: []u8) -> (columns: int) {
	for ch in spaces {
		columns = ch == '\t' ? columns + TAB_COLUMNS - columns % TAB_COLUMNS : columns + 1
	}
	return
}

// The column where the text of the list item of a line (`list_line`)
// starts: after its mark and the spaces after it, or one column after
// the mark for none or for more than four.
@(private)
item_text_column :: proc(source: []u8, line, end: int) -> int {
	mark_end, _, _ := list_mark_at(source, line + leading_space(source[line:end]), end)
	after := leading_space(source[mark_end:end])
	if after == 0 || columns_of(source[line:mark_end + after]) - columns_of(source[line:mark_end]) > 4 {
		return columns_of(source[line:mark_end]) + 1
	}
	return columns_of(source[line:mark_end + after])
}

// True when Tab can make the list item of a line one level deeper: the
// nearest item above it at its level or above (an item further in is of
// a deeper level) has its text after the start of this one, so the item
// is no deeper than one level below it yet. Lines with spaces at their
// start are of the items above; a line of text with none ends the list.
@(private)
can_nest :: proc(source: []u8, line, end: int) -> bool {
	at := columns_of(source[line:line + leading_space(source[line:end])])
	for above := line; above > 0; {
		before := above - 1
		if before > 0 && source[before] == '\n' && source[before - 1] == '\r' {
			before -= 1
		}
		above = line_start(source, before)
		above_end, _ := line_at(source, above)
		space := leading_space(source[above:above_end])
		switch {
		case above + space == above_end:
			// An empty line.
		case list_line(source, above, above_end):
			if columns_of(source[above:above + space]) <= at {
				return at < item_text_column(source, above, above_end)
			}
		case space == 0:
			return false
		}
	}
	return false
}

// How many spaces and tabs a line starts with.
@(private)
leading_space :: proc(line: []u8) -> (count: int) {
	for count < len(line) && (line[count] == ' ' || line[count] == '\t') {
		count += 1
	}
	return
}

// The edit of Tab (`outdent` false) or Shift-Tab for a range of the
// source (`from` = `to` for a caret), and where the two ends of the range
// are after it, at their text. False, with no edit, where the key
// changes nothing.
//
// Tab: four spaces at the start of each line of the range (`lines_range`)
// when its first line is a list item that can be one level deeper
// (`can_nest`); a tab character at a caret in the
// code of a fenced block, and at a caret after the spaces at the start
// of other text (before them it would make the line code); nothing in a
// table, where a tab would be text of the cell. `character`: no edit,
// the caller types a tab character at the caret (in a fenced block with
// no line of code yet, typed text makes the line). Shift-Tab: each line
// gets one level (4 columns, a tab to its next stop) less of the spaces
// and tabs at its start, as spaces, and keeps the ones that stay the
// same. The edit has the lines that change, from the first to the last.
tab_edit :: proc(doc: ^Document, from, to: int, outdent: bool, allocator := context.allocator) -> (edit: Edit, from_after, to_after: int, character, ok: bool) {
	source := doc.source
	start, end := lines_range(source, from, to)
	if !outdent {
		first_end, _ := line_at(source, start)
		item := start < len(source) && list_line(source, start, first_end)
		if from == to && doc.count > 0 {
			b := block_at(doc, block_at_offset(doc, from))
			if b.kind == .Table {
				return
			}
			if (b.kind == .Code && b.fenced) || (!item && from > start + leading_space(source[start:first_end])) {
				// The caller types it, as a typed character.
				character, ok = true, true
				return
			}
		}
		if !item || !can_nest(source, start, first_end) {
			return
		}
	}
	pieces := make([dynamic]Piece, context.temp_allocator)
	for line := start; line < end; {
		line_end, next := line_at(source, line)
		if !outdent {
			append(&pieces, Piece{line, 0, INDENT})
		} else {
			space := leading_space(source[line:line_end])
			indent := max(columns_of(source[line:line + space]) - TAB_COLUMNS, 0)
			// The spaces at the start that the new indent has too stay.
			keep := 0
			for keep < space && keep < indent && source[line + keep] == ' ' {
				keep += 1
			}
			if space > keep || indent > keep {
				append(&pieces, Piece{line + keep, space - keep, strings.repeat(" ", indent - keep, context.temp_allocator)})
			}
		}
		line = next
	}
	if len(pieces) == 0 {
		return
	}
	return pieces_edit(source, pieces[:], allocator), pieces_moved(pieces[:], from, true), pieces_moved(pieces[:], to, true), false, true
}
