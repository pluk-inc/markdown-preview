package mdcore

// The caret, the selection, and the edits of the view of the source
// (plain.odin). The caret and the other end of the selection are
// offsets of the source, as the caret of the page is; they are fields
// of their own, so the page's caret is none while the source shows and
// each call that is of the page finds no caret. An edit goes the one
// way that the source changes (`change_source_held`), into the same
// history as the edits of the page.

import "core:math"
import "core:sync"
import "document"
import "history"
import "renderer"
import "source"

// The two ends of the selected text of the source, in the order of the
// text. False for no caret and for a caret with nothing selected.
@(private)
plain_selected :: proc(ctx: ^Ctx) -> (from, to: int, selected: bool) {
	if ctx.plain_caret < 0 {
		return
	}
	from, to = min(ctx.plain_caret, ctx.plain_anchor), max(ctx.plain_caret, ctx.plain_anchor)
	return from, to, from < to
}

// The height of the page that the reader's view starts at: what stays
// where it is when a line gets another count of rows.
@(private)
plain_top :: proc(ctx: ^Ctx) -> f64 {
	return transmute(f64)sync.atomic_load(&ctx.host_scroll) + ctx.top_inset
}

// Puts the caret at an offset of the source. With `extend` the other
// end of the selection stays; else the selection ends at the caret.
// The caller holds the two locks.
@(private)
plain_set_caret :: proc(ctx: ^Ctx, caret: int, extend: bool, upstream := false) {
	// Not before a byte order mark: text that is typed there would be
	// before the mark, which is then no mark of the file any more.
	ctx.plain_caret = clamp(caret, document.bom_size(ctx.doc.source), len(ctx.doc.source))
	if !extend {
		ctx.plain_anchor = ctx.plain_caret
	}
	ctx.caret_upstream = upstream
	ctx.caret_goal = nil
	ctx.plain_closers = 0
	if !ctx.plain_valid {
		return
	}
	plain_active(ctx)
	// The row of the caret is of the shaped text of its line.
	if source.measure(&ctx.plain, ctx.plain_caret, plain_top(ctx)) {
		layout_changed(ctx)
		ctx.display_valid = false
	}
	if ctx.display_valid {
		show_selection(ctx)
	}
}

// Selects the text between two offsets of the source, with the caret at
// the second one. The caller holds the two locks.
@(private)
plain_select :: proc(ctx: ^Ctx, anchor, caret: int, upstream := false) {
	ctx.plain_anchor = clamp(anchor, document.bom_size(ctx.doc.source), len(ctx.doc.source))
	plain_set_caret(ctx, caret, true, upstream)
}

// The x that a caret keeps on its way up and down through the rows.
@(private)
plain_goal :: proc(ctx: ^Ctx, caret: int, upstream: bool) -> f32 {
	if goal, kept := ctx.caret_goal.?; kept {
		return goal
	}
	x, _ := source.caret_spot(&ctx.plain, caret, upstream)
	return x
}

// The view knows the caret: the number of its line has the color of
// the text. For a caret in another line, the quads of the two numbers
// get their colors in the display list as it is, and the renderer gets
// the list again: no text is made into quads for it.
@(private)
plain_active :: proc(ctx: ^Ctx) {
	if ctx.plain_valid && source.set_active(&ctx.plain, ctx.plain_caret, ctx.glyphs[:]) && ctx.display_valid {
		renderer.set_display(&ctx.gpu, ctx.rects[:], ctx.glyphs[:], nil)
	}
}

// The quads of the matches of Find, of the selection and of the caret,
// for `show_selection`.
@(private)
plain_selection_quads :: proc(ctx: ^Ctx) {
	if !ctx.plain_valid {
		return
	}
	// The band of the line of the caret is under all.
	source.band_quad(&ctx.plain, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &ctx.selection_quads)
	source.find_quads(&ctx.plain, ctx.plain_find[:], ctx.plain_find_active, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &ctx.selection_quads)
	if ctx.plain_caret < 0 {
		return
	}
	from, to, _ := plain_selected(ctx)
	source.selection_quads(&ctx.plain, from, to, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &ctx.selection_quads)
	if !ctx.caret_hidden {
		source.caret_quad(&ctx.plain, ctx.plain_caret, ctx.caret_upstream, ctx.shown_y0, ctx.shown_y1, ctx.scale, ctx.origin_px, &ctx.selection_quads)
	}
}

// Not between the two bytes of a line break of two bytes, which is one
// place: the offset goes on to the side that the move goes to.
@(private)
plain_whole_break :: proc(src: []u8, offset: int, forward: bool) -> int {
	if offset > 0 && offset < len(src) && src[offset] == '\n' && src[offset - 1] == '\r' {
		return forward ? offset + 1 : offset - 1
	}
	return offset
}

// Where a move takes a caret from an offset. `off_edge`: up in the
// first row or down in the last one, which go to the ends of the text.
@(private)
plain_target :: proc(ctx: ^Ctx, move: Move, from: int, upstream: bool, goal: f32) -> (to: int, to_upstream, off_edge: bool) {
	src := ctx.doc.source
	v := &ctx.plain
	switch move {
	case .Left, .Right:
		to = plain_whole_break(src, document.char_step(src, from, move == .Right), move == .Right)
	case .Word_Left, .Word_Right:
		to = plain_whole_break(src, document.word_step(src, from, move == .Word_Right), move == .Word_Right)
	case .Up, .Down:
		stepped: bool
		to, to_upstream, stepped = source.row_step(v, from, upstream, move == .Down, goal)
		if !stepped {
			return move == .Down ? len(src) : 0, false, true
		}
	case .Line_Start:
		to, _, _ = source.row_range(v, from, upstream)
	case .Line_End:
		_, to, to_upstream = source.row_range(v, from, upstream)
	case .Paragraph_Start, .Paragraph_End:
		start, end := source.line_range(v, source.line_of(v, from))
		to = move == .Paragraph_Start ? start : end
	case .Document_Start:
		to = 0
	case .Document_End:
		to = len(src)
	}
	return
}

// `mdcore_caret_move` for the source. The caller holds the two locks.
@(private)
plain_move :: proc(ctx: ^Ctx, move: Move, extend: bool) -> bool {
	if ctx.plain_caret < 0 || !ctx.plain_valid {
		return false
	}
	from, to, selected := plain_selected(ctx)
	caret, upstream := ctx.plain_caret, ctx.caret_upstream
	vertical := move == .Up || move == .Down
	// With text selected and no `extend`, a step to a side goes to that
	// end of the selection, and a step up or down starts from it.
	if selected && !extend {
		forward := move == .Right || move == .Down
		if move == .Left || move == .Right {
			plain_set_caret(ctx, forward ? to : from, false)
			return true
		}
		if vertical {
			caret, upstream = forward ? to : from, false
		}
	}
	goal := vertical ? plain_goal(ctx, caret, upstream) : 0
	target, target_upstream, off_edge := plain_target(ctx, move, caret, upstream, goal)
	ctx.caret_off_edge = off_edge
	moved := target != ctx.plain_caret || target_upstream != ctx.caret_upstream || (selected && !extend)
	plain_set_caret(ctx, target, extend, target_upstream)
	if vertical {
		ctx.caret_goal = goal
	}
	return moved
}

// `mdcore_caret_set_in` for the source: the start of the first row that
// is all at the height `top` or below it, and above `bottom`.
@(private)
plain_caret_in :: proc(ctx: ^Ctx, top, bottom: f64) -> bool {
	if !ctx.plain_valid {
		return false
	}
	v := &ctx.plain
	_, line_top := source.line_at(v, top)
	rows := max((top - line_top) / f64(v.row), 0)
	whole := math.ceil(rows)
	// A range lower than a row: the row at its top, which it shows part
	// of, and not the next one, which is below it.
	if line_top + (whole + 1) * f64(v.row) > bottom {
		whole = math.floor(rows)
	}
	offset, _ := source.offset_at(v, 0, line_top + (whole + 0.5) * f64(v.row))
	plain_set_caret(ctx, offset, false)
	return true
}

// The word that an offset of the source is in or at an end of, or the
// one character there (a space, a sign), as a double click on the page
// selects them. `ok` is false for an empty line.
@(private)
plain_word :: proc(ctx: ^Ctx, offset: int) -> (first, last: int, word, ok: bool) {
	first, last, word = document.word_bytes(ctx.doc.source, offset)
	return first, last, word, first < last
}

// `mdcore_mouse` for the source. The caller holds the two locks.
@(private)
plain_mouse :: proc(ctx: ^Ctx, x, y: f64, phase: int) {
	if !ctx.plain_valid {
		return
	}
	offset, upstream := source.offset_at(&ctx.plain, f32(x), y)
	if phase != 1 {
		ctx.mouse_down, ctx.mouse_dragged = {x, y}, false
		ctx.plain_unit = nil
		switch phase {
		case 2:
			if first, last, _, ok := plain_word(ctx, offset); ok {
				ctx.plain_unit = Plain_Unit{first, last, false}
			}
		case 3:
			first, last := source.line_span(&ctx.plain, offset)
			ctx.plain_unit = Plain_Unit{first, last, true}
		}
		if unit, has := ctx.plain_unit.?; has {
			plain_select(ctx, unit.first, unit.last)
		} else {
			plain_set_caret(ctx, offset, false, upstream)
		}
		return
	}
	if !ctx.mouse_dragged {
		if abs(x - ctx.mouse_down.x) + abs(y - ctx.mouse_down.y) < MOUSE_SLOP {
			return
		}
		ctx.mouse_dragged = true
	}
	unit, by_unit := ctx.plain_unit.?
	if !by_unit {
		plain_set_caret(ctx, offset, true, upstream)
		return
	}
	// A drag after a double or a triple click selects whole words or
	// lines, and keeps the first one.
	first, last := offset, offset
	if unit.lines {
		first, last = source.line_span(&ctx.plain, offset)
	} else if a, b, _, ok := plain_word(ctx, offset); ok {
		first, last = a, b
	}
	if offset < unit.first {
		plain_select(ctx, unit.last, min(first, unit.first))
	} else {
		plain_select(ctx, unit.first, max(last, unit.last))
	}
}

// `mdcore_select_word` for the source.
@(private)
plain_select_word :: proc(ctx: ^Ctx, x, y: f64) -> bool {
	if !ctx.plain_valid {
		return false
	}
	offset, upstream, inside := source.offset_hit(&ctx.plain, f32(x), y)
	if from, to, selected := plain_selected(ctx); selected && offset >= from && offset <= to {
		return true
	}
	// A word at the point, not only near it: a point after the end of
	// its row (or before its start) has the nearest offset there, which
	// is at a word, but no word is under it.
	if first, last, word, _ := plain_word(ctx, offset); word && inside {
		plain_select(ctx, first, last)
		return true
	}
	plain_set_caret(ctx, offset, false, upstream)
	return false
}

// Makes an edit of the source as one command of the history, which
// puts the caret and the selection of before back, and puts the caret
// at `caret_after`, with the text from `anchor_after` selected when
// that is another offset. `anchor`: the other end of the selection of
// before, or -1. The caller holds `source_lock`, and not the lock of
// the state.
@(private)
plain_apply :: proc(ctx: ^Ctx, edit: document.Edit, anchor, anchor_after, caret_after: int, kind := history.Kind.Other) {
	history.begin(&ctx.history, kind, ctx.plain_caret, anchor, ctx.caret_upstream, plain_selects_all(ctx, anchor))
	change_source_held(ctx, edit.text, [2]int{edit.start, edit.end})
	history.end(&ctx.history, caret_after)
	context.temp_allocator = ctx.temp
	hold(ctx)
	if caret_after >= 0 {
		plain_select(ctx, anchor_after, caret_after)
	}
}

// A selection from `anchor` to the caret is all of the source (after a
// byte order mark): Select All for the page, as Undo gives it back
// there. False for no selection (`anchor` -1).
@(private)
plain_selects_all :: proc(ctx: ^Ctx, anchor: int) -> bool {
	src := ctx.doc.source
	return anchor >= 0 && min(anchor, ctx.plain_caret) <= document.bom_size(src) && max(anchor, ctx.plain_caret) == len(src)
}

// Puts `text` in the place of a range of the source, as one command of
// the history, and the caret after it. The bytes
// that went are the ones of `mdcore_deleted_text`. False for a change
// of nothing. The caller holds `source_lock`, and not the lock of the
// state.
@(private)
plain_replace :: proc(ctx: ^Ctx, from, to: int, text: string, kind: history.Kind) -> bool {
	from := clamp(from, 0, len(ctx.doc.source))
	to := clamp(to, from, len(ctx.doc.source))
	if from == to && len(text) == 0 {
		return false
	}
	anchor := -1
	if _, _, selected := plain_selected(ctx); selected {
		anchor = ctx.plain_anchor
	}
	append(&ctx.gone, ..ctx.doc.source[from:to])
	// A replace of a range, as the host asks it, puts no caret in a view
	// that has none.
	caret := ctx.plain_caret < 0 ? -1 : from + len(text)
	plain_apply(ctx, {from, to, text}, anchor, caret, caret, anchor >= 0 ? .Other : kind)
	return true
}

// Text takes the place of the selection of the source, or goes in at
// the caret.
@(private)
plain_insert :: proc(ctx: ^Ctx, text: string, kind: history.Kind) -> bool {
	if ctx.plain_caret < 0 {
		return false
	}
	from, to, _ := plain_selected(ctx)
	clear(&ctx.gone)
	return plain_replace(ctx, from, to, text, kind)
}

// `mdcore_delete` for the source. The caller holds `source_lock`, and
// not the lock of the state.
@(private)
plain_delete :: proc(ctx: ^Ctx, move: Move) -> bool {
	clear(&ctx.gone)
	from, to: int
	kind := history.Kind.Other
	closers := ctx.plain_closers
	pair := false
	{
		// The rows of the lines are of the state: a frame lets shaped
		// text go.
		context.temp_allocator = ctx.temp
		hold(ctx)
		if ctx.plain_caret < 0 || !ctx.plain_valid {
			return false
		}
		selected: bool
		if from, to, selected = plain_selected(ctx); !selected {
			caret, upstream := ctx.plain_caret, ctx.caret_upstream
			goal := move == .Up || move == .Down ? plain_goal(ctx, caret, upstream) : 0
			// (Not into a byte order mark: the caret stops after it.)
			first := document.bom_size(ctx.doc.source)
			target, _, _ := plain_target(ctx, move, caret, upstream, goal)
			target = max(target, first)
			move := move
			// At the end of a line, to the end of the line takes the
			// line break, and at its start, to the start takes the one
			// before: as on the page.
			if target == caret && (move == .Paragraph_End || move == .Paragraph_Start) {
				move = move == .Paragraph_End ? .Right : .Left
				target, _, _ = plain_target(ctx, move, caret, upstream, 0)
				target = max(target, first)
			}
			#partial switch move {
			case .Left:
				kind = .Back
			case .Right:
				kind = .Forward
			}
			from, to = min(target, caret), max(target, caret)
			// Backspace between a bracket and the one that a typed
			// character put after it takes the two.
			if pair = move == .Left && closers > 0 && from == caret - 1 && document.pair_at_caret(ctx.doc.source, caret); pair {
				to += 1
			}
		}
	}
	plain_replace(ctx, from, to, "", kind) or_return
	if pair {
		ctx.plain_closers = closers - 1
	} else if kind == .Back && !opens_pair(ctx.gone[:]) {
		// Backspace of a character before the caret: the brackets
		// after the caret are as they were, and stay known (the next
		// Backspace takes "(" with its ")"). Not when it took a
		// bracket that opens (with a mark that combines with it).
		ctx.plain_closers = closers
	}
	return true
}

// The bytes have a character that a typed one gets a pair for.
@(private)
opens_pair :: proc(bytes: []u8) -> bool {
	for b in bytes {
		if document.pair_close(b) != 0 {
			return true
		}
	}
	return false
}

// `mdcore_delete_lines` for the source: the lines of the selection or
// of the caret go, each with its line break; the last line of the text
// with the one before it. A selection that ends at the start of a line
// does not take that line, as on the page.
@(private)
plain_delete_lines :: proc(ctx: ^Ctx) -> bool {
	clear(&ctx.gone)
	first, last: int
	{
		// The lines of the view are of the state.
		context.temp_allocator = ctx.temp
		hold(ctx)
		if ctx.plain_caret < 0 || !ctx.plain_valid {
			return false
		}
		from, to, selected := plain_selected(ctx)
		first, _ = source.line_span(&ctx.plain, from)
		_, last = source.line_span(&ctx.plain, selected ? to - 1 : to)
		src := ctx.doc.source
		if last == len(src) && (last == first || src[last - 1] != '\n') && first > 0 {
			first -= 1
			if first > 0 && src[first - 1] == '\r' {
				first -= 1
			}
		}
	}
	// The byte order mark stays: it is no text of the first line.
	return plain_replace(ctx, max(first, document.bom_size(ctx.doc.source)), last, "", .Other)
}

// The caret and the selection of the source after a step of Undo or
// Redo: as they were before the command, or after it. The caller holds
// `source_lock`.
@(private)
plain_replayed :: proc(ctx: ^Ctx, caret, anchor: int, upstream: bool) {
	if caret < 0 || ctx.plain_caret < 0 {
		return
	}
	context.temp_allocator = ctx.temp
	hold(ctx)
	plain_select(ctx, anchor >= 0 ? anchor : caret, caret, upstream)
}

// The caret and the selection of the page go to the source with the
// switch to it, and come back with the switch to the page: they are
// offsets of the same text. The caller holds the two locks.
@(private)
plain_take_caret :: proc(ctx: ^Ctx) {
	caret, anchor := ctx.caret, ctx.caret
	if ctx.caret >= 0 && ctx.selection.active && ctx.selection.all {
		// Select All is all of the source, also what the page does not
		// show (front matter, the marks at its ends).
		anchor, caret = document.bom_size(ctx.doc.source), len(ctx.doc.source)
	} else if from, to, selected := selection_offsets(ctx); selected {
		anchor = caret == from ? to : from
	}
	// Not before a byte order mark: a page caret at 0 from before a
	// reload that added one would type in front of it.
	if caret >= 0 {
		bom := document.bom_size(ctx.doc.source)
		caret, anchor = clamp(caret, bom, len(ctx.doc.source)), clamp(anchor, bom, len(ctx.doc.source))
	}
	ctx.plain_caret, ctx.plain_anchor = caret, anchor
	ctx.caret_upstream, ctx.caret_goal, ctx.plain_unit = false, nil, nil
	ctx.plain_closers, ctx.plain_pairs_valid = 0, false
}

// An offset of the source of before a change, in the source after it:
// as much later as the source is longer (`grown` bytes) for one after
// the bytes from `start` to `end` that changed, and at the end of the
// new text for one in them.
@(private)
offset_through :: proc(offset, start, end, grown: int) -> int {
	switch {
	case offset >= end:
		return offset + grown
	case offset > start:
		return end + grown
	}
	return offset
}

// The bar of a caret at an offset of the source, for the host.
@(private)
plain_bar :: proc(ctx: ^Ctx, offset: int, upstream: bool, x, y, height: ^f64) -> bool {
	if offset < 0 || !ctx.plain_valid {
		return false
	}
	bx, top, h := source.caret_bar(&ctx.plain, offset, upstream)
	x^, y^, height^ = f64(bx), top, f64(h)
	return true
}

// `mdcore_selection_bounds` for the source: from the start to the end
// of the selected text in one row, and the width of the text for more
// rows.
@(private)
plain_selection_bounds :: proc(ctx: ^Ctx, x, y, width, height: ^f64) -> bool {
	if !ctx.plain_valid {
		return false
	}
	from, to := plain_selected(ctx) or_return
	plain_range_bounds(ctx, from, to, x, y, width, height)
	return true
}

// The rectangle of a range of the source in the view of the source, as
// `plain_selection_bounds` gives it for the selection.
@(private)
plain_range_bounds :: proc(ctx: ^Ctx, from, to: int, x, y, width, height: ^f64) {
	v := &ctx.plain
	x0, top0 := source.caret_spot(v, from, false)
	x1, top1 := source.caret_spot(v, to, true)
	if top0 == top1 {
		x^, width^ = f64(min(x0, x1)), f64(abs(x1 - x0))
	} else {
		left := source.text_left(v)
		x^, width^ = f64(left), f64(ctx.layout_width - left)
	}
	y^, height^ = top0, top1 + f64(v.row) - top0
}

// The selected bytes of the source, into the buffer of a copy.
@(private)
plain_copy :: proc(ctx: ^Ctx) {
	if from, to, selected := plain_selected(ctx); selected {
		append(&ctx.clipboard, ..ctx.doc.source[from:to])
	}
}
