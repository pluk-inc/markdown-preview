package mdcore

// The commands and the rules of the keys in the view of the source
// (plain.odin). A format command is the one of the page: it reads a
// `Target`, which is made here from the caret of the source, and its
// edit goes in with `plain_apply`. Return and the brackets have rules
// of their own (`document.source_break`, `document.pair_typed`): the
// source shows its marks, so a key works with the text as it is.

import "core:strings"
import "document"
import "history"

// `format_target` for the view of the source. The caller holds `source_lock`.
@(private)
plain_format_target :: proc(ctx: ^Ctx) -> (t: Target, ok: bool) {
	if ctx.plain_caret < 0 {
		return
	}
	doc := &ctx.doc
	src := doc.source
	t.caret = ctx.plain_caret
	t.from, t.to = t.caret, t.caret
	from, to, selected := plain_selected(ctx)
	if selected {
		t.from, t.to = from, to
	}
	if t.from < doc.hidden {
		// In front matter: no command.
		t.empty = true
		return t, true
	}
	// An empty line: a command for blocks types its mark there. (Read
	// only for a caret that is in no block: a line of code can be long.)
	blank :: proc(src: []u8, caret: int) -> bool {
		// (After a byte order mark, which shows nothing.)
		line := max(document.line_start(src, caret), document.bom_size(src))
		line_end, _ := document.line_at(src, line)
		return len(strings.trim_space(string(src[line:line_end]))) == 0
	}
	if doc.count == 0 {
		// Not in a line with text that is of no block (a definition
		// of a link).
		is_blank := blank(src, t.caret)
		t.empty = !is_blank
		t.in_empty = !selected && is_blank
		return t, true
	}
	inside: bool
	t.block, inside = document.block_of_offset(doc, t.caret)
	if !inside {
		// In an empty line a mark is typed; a line of no block that
		// has text (a definition of a link) has no command.
		t.empty = true
		t.in_empty = !selected && blank(src, t.caret)
	}
	if selected {
		// The blocks that the selection has text of: not one that it
		// only starts after, and not one that it ends before.
		first, first_inside := document.block_of_offset(doc, from)
		last := document.block_at_offset(doc, to)
		if from < document.block_start(doc, first) {
			first_inside = true
		}
		// (From the end of the text of a block: none of it, also with
		// no later block; an empty block has its end at its start.)
		first_end := document.content_end(doc, first)
		if !first_inside || (from >= first_end && (first < last || first_end > document.block_start(doc, first))) {
			first += 1
		}
		if to <= document.block_start(doc, last) {
			last -= 1
		}
		t.first, t.last, t.blocks = first, last, first <= last && first < doc.count
	} else if inside {
		t.first, t.last, t.blocks = t.block, t.block, true
	}
	if !inside {
		return t, true
	}
	b := document.block_at(doc, t.block)
	if !format_styles(b) {
		return t, true
	}
	if selected {
		// All of the selection in the text of the block; in a table, in
		// one cell.
		if from < document.block_start(doc, t.block) || to > document.content_end(doc, t.block) {
			return t, true
		}
	}
	// In a table, in the source of one cell, as the parser has the
	// edges of the cells (a bar after "\" and one in code are text of a
	// cell; the line under the header is of no cell). Also for a caret:
	// a link that a command puts in the line under the header would end
	// the table.
	if b.kind == .Table {
		start, end, has := document.cell_source(doc, t.block, document.address_of(doc, from).cell)
		if !has || from < start || to > end {
			return t, true
		}
	}
	t.range = true
	return t, true
}

// `format_pairs` for the source: the marks of the block of a target
// with a range. One parse of the block (of one row of a table), which
// is kept for the next command while the source does not change: the
// host asks for the state of the bar after each move of the caret.
@(private)
plain_format_pairs :: proc(ctx: ^Ctx, t: Target) -> []document.Pair {
	cover := ctx.plain_pairs_cover
	if !ctx.plain_pairs_valid || ctx.plain_pairs_block != t.block || !document.map_has_offset(cover, t.from) || !document.map_has_offset(cover, t.to) {
		clear(&ctx.plain_pairs)
		places: [dynamic]document.Place
		places, ctx.plain_pairs_cover = document.caret_map(&ctx.doc, t.block, t.from, &ctx.plain_pairs)
		delete(places)
		ctx.plain_pairs_block, ctx.plain_pairs_valid = t.block, true
	}
	return ctx.plain_pairs[:]
}

// `format_type` for the source: the mark of a command for blocks goes
// in at the caret, which is in an empty line. A fence gets an empty
// line and its closing fence, with the caret in the line.
@(private)
plain_type_mark :: proc(ctx: ^Ctx, mark: string) -> bool {
	// In the place of the spaces of the line: a mark after four of
	// them would be code.
	src := ctx.doc.source
	line := max(document.line_start(src, ctx.plain_caret), document.bom_size(src))
	line_end, _ := document.line_at(src, line)
	text, caret := mark, line + len(mark)
	if strings.has_prefix(mark, "```") {
		nl := document.line_ending(src)
		text = strings.concatenate({mark, nl, nl, "```"}, context.temp_allocator)
		caret += len(nl)
	}
	plain_apply(ctx, {line, line_end, text}, -1, caret, caret)
	return true
}

// `mdcore_indent` for the source: a level of a list where `tab_edit`
// makes one. Else Tab is a tab character, at the caret or in the place
// of the selection, as the source is the text as it is. Not at a caret
// in a line of no block, and not for a selection in a code block: lines
// of code that look like items of a list are code. The caller holds
// `source_lock`.
@(private)
plain_indent :: proc(ctx: ^Ctx, t: Target, outdent: bool) -> bool {
	doc := &ctx.doc
	lists := doc.count > 0 && !(t.from == t.to && t.empty && !outdent)
	if lists {
		// Each block of the caret or the selection: a line of code
		// that looks like an item of a list is code.
		// (Of a selection, to its last byte: not a block that it ends
		// right before.)
		last := t.from < t.to ? t.to - 1 : t.to
		for block in document.block_at_offset(doc, t.from) ..= document.block_at_offset(doc, last) {
			if document.block_at(doc, block).kind == .Code {
				lists = false
				break
			}
		}
	}
	if lists {
		edit, from_after, to_after, character, has_edit := document.tab_edit(doc, t.from, t.to, outdent, context.temp_allocator)
		if has_edit && !character {
			format_apply(ctx, t, edit, from_after, to_after)
			return true
		}
	}
	return !outdent && plain_insert(ctx, "\t", .Other)
}

// `mdcore_insert_break` for the source (`document.source_break`). Text
// that is selected goes first, in the same step of Undo.
@(private)
plain_break :: proc(ctx: ^Ctx) {
	if ctx.plain_caret < 0 {
		return
	}
	from, to, selected := plain_selected(ctx)
	anchor := selected ? ctx.plain_anchor : -1
	history.begin(&ctx.history, .Other, ctx.plain_caret, anchor, ctx.caret_upstream, plain_selects_all(ctx, anchor))
	// The bytes that went, for `mdcore_deleted_text`: the selection.
	clear(&ctx.gone)
	if selected {
		append(&ctx.gone, ..ctx.doc.source[from:to])
		change_source_held(ctx, "", [2]int{from, to})
	}
	start, end, text, caret := document.source_break(&ctx.doc, from)
	defer delete(text)
	change_source_held(ctx, text, [2]int{start, end})
	history.end(&ctx.history, caret)
	context.temp_allocator = ctx.temp
	hold(ctx)
	plain_set_caret(ctx, caret, false)
}

// `mdcore_insert` for the source: typed text takes the place of the
// selection, or goes in at the caret. One character that is a bracket
// or a quote mark has the rules of `document.pair_typed`.
@(private)
plain_typed :: proc(ctx: ^Ctx, text: string, kind: history.Kind, pairs := true) -> bool {
	if ctx.plain_caret < 0 {
		return false
	}
	from, to, _ := plain_selected(ctx)
	closers := ctx.plain_closers
	key, close := document.Pair_Key.None, u8(0)
	if pairs && kind == .Typing && len(text) == 1 {
		key, close = document.pair_typed(ctx.doc.source, from, to, text[0], closers)
	}
	clear(&ctx.gone)
	switch key {
	case .None:
		plain_insert(ctx, text, kind) or_return
		// A bracket that goes in as it is (a paste, or one typed
		// before a letter) is not the one of the brackets after the
		// caret: Backspace takes it alone. (Not a quote mark, as an
		// apostrophe in a word: it closes nothing after the caret.)
		for c in transmute([]u8)text {
			if close := document.pair_close(c); close != 0 && close != c {
				closers = 0
				break
			}
		}
	case .Skip:
		context.temp_allocator = ctx.temp
		hold(ctx)
		plain_set_caret(ctx, from + 1, false)
		closers -= 1
	case .Pair:
		plain_apply(ctx, {from, from, string([]u8{text[0], close})}, -1, from + 1, from + 1)
		closers += 1
	case .Wrap:
		inner := string(ctx.doc.source[from:to])
		wrapped := strings.concatenate({text, inner, string([]u8{close})})
		defer delete(wrapped)
		backward := ctx.plain_caret == from
		plain_apply(ctx, {from, to, wrapped}, ctx.plain_anchor, backward ? to + 1 : from + 1, backward ? from + 1 : to + 1)
		closers = 0
	}
	// The brackets after the caret stay known through text that is
	// typed before them.
	ctx.plain_closers = closers
	return true
}
