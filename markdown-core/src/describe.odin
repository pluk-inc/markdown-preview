package mdcore

// The calls that describe the page to a host, for a reader who does not
// see it: the blocks and their texts, where they are, and what is at a
// point. They know no platform: an accessibility client of a host is
// made from them. See the header.

import "base"
import "core:c"
import "core:sync"
import "document"
import "history"
import "layout"
import "source"

// See the header: `mdcore_block_info`, field by field.
Host_Block :: struct {
	kind:                 c.int,
	marker:               c.int,
	level:                c.int,
	alert_kind:           c.int,
	fold:                 c.int,
	ordered:              u32,
	lists:                u32,
	hidden:               bool,
	has_items:            bool,
	number:               c.long,
	item:                 c.long,
	line:                 c.long,
	nest:                 u64,
	depth, opens, closes: c.long,
	columns, rows:        c.long,
	source_start:         c.long,
	source_end:           c.long,
	line_start:           c.long,
	text_len:             c.long,
	name_len:             c.long,
	name:                 [HOST_NAME_MOST]u8,
}

#assert(size_of(Host_Block) == 208)

// See the header: `mdcore_inline`.
Host_Inline :: struct {
	kind:       c.int,
	from, to:   c.long,
	number:     c.long,
	target:     [^]u8,
	target_len: c.long,
	label:      [^]u8,
	label_len:  c.long,
	width, height, width_part: f64,
}

// See the header: `mdcore_frame`.
Host_Frame :: struct {
	x, y, width, height: f64,
	exact:               bool,
}

// See the header: `mdcore_rect`.
Host_Rect :: struct {
	x, y, width, height: f64,
}

// See the header. No lock.
@(export)
mdcore_document_revision :: proc "c" (handle: rawptr) -> c.long {
	ctx := cast(^Ctx)handle
	// Two counts that only go up: their sum goes up with each one.
	return c.long(sync.atomic_load(&ctx.doc.revision) + sync.atomic_load(&ctx.page.shape_changes))
}

// See the header. No lock.
@(export)
mdcore_source_revision :: proc "c" (handle: rawptr) -> c.long {
	ctx := cast(^Ctx)handle
	return c.long(sync.atomic_load(&ctx.source_changes))
}

// See the header.
@(export)
mdcore_block_count :: proc "c" (handle: rawptr) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	return c.long(ctx.doc.count)
}

// See the header.
@(export)
mdcore_blocks :: proc "c" (handle: rawptr, first: c.long, out: [^]Host_Block, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	doc := &ctx.doc
	if first < 0 || int(first) >= doc.count {
		return 0
	}
	end := min(doc.count, int(first) + max(int(capacity), 0))
	// Through the parts: the source of each block ends where the next
	// one starts.
	p, slot := document.locate(doc, int(first))
	for block := int(first); block < end; p, slot = p + 1, 0 {
		part := doc.parts[p]
		blocks := document.part_blocks(part)
		for ; slot < len(blocks) && block < end; slot += 1 {
			start := block == 0 ? 0 : part.source + blocks[slot].source
			next := len(doc.source)
			if slot + 1 < len(blocks) {
				next = part.source + blocks[slot + 1].source
			} else if p + 1 < len(doc.parts) && doc.parts[p + 1].count > 0 {
				next = doc.parts[p + 1].source + doc.parts[p + 1].blocks[0].source
			}
			out[block - int(first)] = host_block(ctx, block, part, &blocks[slot], start, next)
			out[block - int(first)].line_start = c.long(part.source + blocks[slot].source)
			block += 1
		}
	}
	return c.long(end - int(first))
}

@(private = "file")
host_block :: proc(ctx: ^Ctx, block: int, part: ^document.Part, b: ^document.Block, start, end: int) -> (h: Host_Block) {
	kind := document.described_kind(&ctx.doc, b)
	h = {
		marker       = c.int(b.marker),
		level        = c.int(b.level),
		number       = c.long(b.marker == .Alert ? 0 : b.number),
		item         = c.long(b.item),
		nest         = b.nest,
		depth        = c.long(document.nest_depth(b)),
		opens        = c.long(document.nest_opens(b)),
		closes       = c.long(document.nest_closes(b)),
		columns      = c.long(b.columns),
		rows         = c.long(document.table_rows(b)),
		source_start = c.long(start),
		source_end   = c.long(end),
	}
	h.ordered, h.lists = b.ordered, b.lists
	if b.kind != .Table {
		h.text_len = c.long(len(b.text.bytes))
	}
	for &t in document.block_texts(b) {
		h.has_items ||= document.has_items(&t)
	}
	if b.marker == .Task_Open || b.marker == .Task_Done {
		h.line = c.long(document.task_line(&ctx.doc, part, b))
	}
	if b.marker == .Alert {
		alert, fold := document.alert_of(b)
		// As the view shows it: the reader opens and closes alerts.
		if ctx.layout_valid && fold != .None {
			fold = layout.alert_closed(&ctx.page, block, b) ? .Closed : .Open
		}
		h.alert_kind, h.fold = c.int(alert), c.int(fold)
		// The title that the page shows: its own, or its type.
		title := len(b.text.bytes) > 0 ? string(b.text.bytes) : layout.alert_default_title(&ctx.page, block, b)
		h.name_len = c.long(copy_name(h.name[:], title))
	}
	if ctx.layout_valid {
		h.hidden = layout.block_hidden(&ctx.page, block, b)
		// A figure whose drawing failed shows as its code.
		if kind == .Figure && !layout.figure_shows(&ctx.page, b) {
			kind = .Code
		}
	}
	h.kind = c.int(kind)
	if b.kind == .Code {
		h.name_len = c.long(copy_name(h.name[:], b.language))
	}
	return
}

// Copies a name (of a language, of an alert) into the room of a host. A
// name that is cut ends with a whole character. Returns its bytes.
@(private)
copy_name :: proc(out: []u8, name: string) -> int {
	size := min(len(name), len(out))
	for size > 0 && size < len(name) && name[size] & 0xc0 == 0x80 {
		size -= 1
	}
	return copy(out, name[:size])
}

// See the header.
@(export)
mdcore_block_text :: proc "c" (handle: rawptr, block, cell: c.long, length: ^c.long) -> [^]u8 {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	length^ = 0
	t := document.text_at(&ctx.doc, {block = int(block), cell = int(cell)})
	if t == nil {
		return nil
	}
	// A copy: the document can change after the call.
	clear(&ctx.describe_text)
	append(&ctx.describe_text, ..t.bytes)
	length^ = c.long(len(ctx.describe_text))
	// Not nil for an empty text, which is a text.
	reserve(&ctx.describe_text, 1)
	return raw_data(ctx.describe_text)
}

// See the header.
@(export)
mdcore_block_inlines :: proc "c" (handle: rawptr, block, cell: c.long, out: [^]Host_Inline, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	t := document.text_at(&ctx.doc, {block = int(block), cell = int(cell)})
	if t == nil {
		return 0
	}
	found := make([dynamic]document.Inline_Item, context.temp_allocator)
	document.inline_items(&ctx.doc, t, &found)
	written := found[:min(len(found), max(int(capacity), 0))]
	// Copies, in memory that does not move while the pointers are made.
	size := 0
	for item in written {
		size += len(item.target) + len(item.label)
	}
	clear(&ctx.describe_items)
	reserve(&ctx.describe_items, size)
	for item, i in written {
		target := raw_data(ctx.describe_items)[len(ctx.describe_items):]
		append(&ctx.describe_items, item.target)
		label := raw_data(ctx.describe_items)[len(ctx.describe_items):]
		append(&ctx.describe_items, item.label)
		out[i] = {
			c.int(item.kind), c.long(item.from), c.long(item.to), c.long(item.number), target, c.long(len(item.target)), label, c.long(len(item.label)),
			f64(item.width), f64(item.height), f64(item.width_part),
		}
	}
	return c.long(len(found))
}

// See the header: `mdcore_run`.
Host_Run :: struct {
	from, to: c.long,
	style:    c.int,
}

// See the header.
@(export)
mdcore_block_runs :: proc "c" (handle: rawptr, block, cell: c.long, out: [^]Host_Run, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	t := document.text_at(&ctx.doc, {block = int(block), cell = int(cell)})
	if t == nil {
		return 0
	}
	for span, i in t.spans[:min(len(t.spans), max(int(capacity), 0))] {
		out[i] = {c.long(span.start), c.long(span.end), host_style(span)}
	}
	return c.long(len(t.spans))
}

// The bits of `mdcore_run.style`.
@(private = "file")
host_style :: proc(span: document.Span) -> (bits: c.int) {
	@(static, rodata)
	BITS := [document.Inline]c.int {
		.Bold      = 1,
		.Italic    = 2,
		.Code      = 4,
		.Strike    = 8,
		.Link      = 16,
		.Note      = 32,
		.Mark      = 0,
		.Underline = 128,
		.Highlight = 256,
		.Sub       = 512,
		.Super     = 1024,
		.Key       = 2048,
		.Small     = 4096,
		.Shipped   = 0,
	}
	for style in span.style {
		bits |= BITS[style]
	}
	if document.is_object(span) {
		bits |= 64
	}
	return
}

// See the header.
@(export)
mdcore_table_aligns :: proc "c" (handle: rawptr, block: c.long, out: [^]c.int, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	if block < 0 || int(block) >= ctx.doc.count {
		return 0
	}
	b := document.block_at(&ctx.doc, int(block))
	if b.kind != .Table {
		return 0
	}
	for align, i in b.aligns[:min(len(b.aligns), max(int(capacity), 0))] {
		out[i] = align == .Force_Left ? 0 : c.int(align)
	}
	return c.long(len(b.aligns))
}

// See the header.
@(export)
mdcore_block_frames :: proc "c" (handle: rawptr, first: c.long, out: [^]Host_Frame, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || capacity <= 0 {
		return 0
	}
	frames := make([]layout.Block_Frame, int(capacity), context.temp_allocator)
	count := layout.block_frames(&ctx.page, int(first), frames)
	for f, i in frames[:count] {
		out[i] = {f.x, f.y, f.width, f.height, f.exact}
	}
	return c.long(count)
}

// See the header.
@(export)
mdcore_block_frame :: proc "c" (handle: rawptr, block, cell: c.long, out: ^Host_Frame) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return false
	}
	f := layout.block_frame(&ctx.page, int(block), int(cell)) or_return
	out^ = {f.x, f.y, f.width, f.height, f.exact}
	return true
}

// See the header.
@(export)
mdcore_block_lay_out :: proc "c" (handle: rawptr, block: c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || block < 0 || int(block) >= ctx.doc.count {
		return false
	}
	take_place(ctx)
	if layout.lay_out_block(&ctx.page, int(block), view_y(ctx)) {
		layout_changed(ctx)
	}
	return true
}

// See the header.
@(export)
mdcore_block_range_rects :: proc "c" (handle: rawptr, block, cell, from, to: c.long, out: [^]Host_Rect, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return 0
	}
	rects := make([dynamic]layout.Page_Rect, context.temp_allocator)
	layout.range_rects(&ctx.page, int(block), int(cell), int(from), int(to), &rects)
	return rects_out(rects[:], out, capacity)
}

// See the header.
@(export)
mdcore_block_line_starts :: proc "c" (handle: rawptr, block, cell: c.long, out: [^]c.long, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || block < 0 || int(block) >= ctx.doc.count {
		return 0
	}
	starts := make([dynamic]int, context.temp_allocator)
	layout.line_starts(&ctx.page, int(block), int(cell), &starts)
	for start, i in starts[:min(len(starts), max(int(capacity), 0))] {
		out[i] = c.long(start)
	}
	return c.long(len(starts))
}

// See the header.
@(export)
mdcore_place_at :: proc "c" (handle: rawptr, x, y: f64, block, cell, byte: ^c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || ctx.doc.count == 0 {
		return false
	}
	at := layout.hit_test(&ctx.page, f32(x), shown_page_y(ctx, y)) or_return
	block^, cell^, byte^ = c.long(at.block), c.long(at.cell), c.long(at.byte)
	return true
}

// The calls of Edit Mode. An editor is a text area of the source for a
// client: offsets are bytes of the source, and the caret is the end of
// the selection.

// The address of the text at an offset of the source: with the map of
// the caret when the offset is in it, or with one made for its block
// (of the row, in a table). The caller holds `source_lock`; the
// document has a block.
@(private = "file")
source_address :: proc(ctx: ^Ctx, offset: int) -> document.Address {
	block := document.block_at_offset(&ctx.doc, offset)
	if ctx.caret >= 0 && block == ctx.caret_at.block && document.map_has_offset(ctx.caret_cover, offset) {
		return document.address_for(&ctx.doc, ctx.caret_places[:], block, offset)
	}
	return document.address_of(&ctx.doc, offset)
}

// See the header.
@(export)
mdcore_selection_range :: proc "c" (handle: rawptr, from, to: ^c.long) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	if ctx.plain_on {
		// The view of the source: its selection is bytes of the source.
		if ctx.plain_caret < 0 {
			return false
		}
		first, last, selected := plain_selected(ctx)
		if !selected {
			first, last = ctx.plain_caret, ctx.plain_caret
		}
		from^, to^ = c.long(first), c.long(last)
		return true
	}
	// The bytes that a copy takes (`document.copy_range`): a client hears
	// the source of the text that shows as selected, with the marks of an
	// element or a block that is all in it.
	first, last := ctx.caret, ctx.caret
	if start, end, selected := document.selection_range(ctx.selection); selected {
		if from, to, copied := document.copy_range(&ctx.doc, start, end); copied {
			first, last = from, to
		}
	}
	if first < 0 {
		return false
	}
	from^, to^ = c.long(first), c.long(last)
	return true
}

// See the header.
@(export)
mdcore_select_range :: proc "c" (handle: rawptr, from, to: c.long, upstream: bool) -> bool {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	if from < 0 || to < 0 || int(max(from, to)) > len(ctx.doc.source) {
		return false
	}
	if ctx.plain_on {
		if ctx.plain_caret < 0 {
			return false
		}
		hold(ctx)
		history.seal(&ctx.history)
		plain_select(ctx, int(from), int(to))
		ctx.caret_upstream = upstream
		return true
	}
	if ctx.doc.count == 0 {
		return false
	}
	hold(ctx)
	if ctx.caret < 0 {
		ctx.selection = {}
		if from != to {
			ctx.selection = {anchor = source_address(ctx, int(from)), focus = source_address(ctx, int(to)), active = true}
		}
		front_rows_end(ctx)
		show_selection(ctx)
		return true
	}
	// A move of the caret: typing after it is a step of Undo of its own.
	history.seal(&ctx.history)
	select_held(ctx, int(from), int(to))
	ctx.caret_upstream = upstream
	return true
}

@(export)
mdcore_source_move :: proc "c" (handle: rawptr, offset: c.long, move: Move, goal: ^f64, side: ^bool) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	if ctx.plain_on || !ctx.layout_valid || ctx.doc.count == 0 || offset < 0 || int(offset) > len(ctx.doc.source) || move < min(Move) || move > max(Move) {
		return -1
	}
	at := source_address(ctx, int(offset))
	upstream := (side != nil && side^) || (int(offset) == ctx.caret && ctx.caret_upstream)
	next: document.Address
	next_upstream, found: bool
	if move in MOVES_VERTICAL {
		x, _, _, placed := layout.caret_y(&ctx.page, at, upstream)
		if !placed {
			return -1
		}
		if goal != nil {
			if goal^ < 0 {
				goal^ = f64(x)
			}
			x = f32(goal^)
		}
		next, next_upstream, found = line_step(ctx, at, upstream, x, move == .Down)
	} else {
		next, next_upstream, found = move_from(ctx, at, upstream, move, 0)
	}
	if !found {
		return -1
	}
	stop, ok := stop_from(ctx, next, move != .Left && move != .Up && move != .Line_End)
	if !ok {
		return -1
	}
	defer stop_delete(stop)
	if side != nil {
		side^ = next_upstream && stop.at == next
	}
	return c.long(stop.offset)
}

// See the header.
@(export)
mdcore_source_rects :: proc "c" (handle: rawptr, from, to: c.long, out: [^]Host_Rect, capacity: c.long) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	size := len(ctx.doc.source)
	if from < 0 || to < from || int(to) > size {
		return 0
	}
	if ctx.plain_on {
		// The view of the source: one rectangle, from the first row of the
		// range to its last.
		if !ctx.plain_valid {
			return 0
		}
		if capacity > 0 {
			x, y, width, height: f64
			plain_range_bounds(ctx, int(from), int(to), &x, &y, &width, &height)
			out[0] = {x, y, width, height}
		}
		return 1
	}
	if !ctx.layout_valid || ctx.doc.count == 0 {
		return 0
	}
	a := source_address(ctx, int(from))
	b := from == to ? a : source_address(ctx, int(to))
	rects := make([dynamic]layout.Page_Rect, context.temp_allocator)
	add :: proc(rects: ^[dynamic]layout.Page_Rect, f: layout.Block_Frame) {
		if f.height > 0 {
			append(rects, layout.Page_Rect{f.x, f.y, f.width, f.height})
		}
	}
	frame :: proc(ctx: ^Ctx, block, cell: int, rects: ^[dynamic]layout.Page_Rect) {
		if f, ok := layout.block_frame(&ctx.page, block, cell); ok {
			add(rects, f)
		}
	}
	// The bar of a caret at an address, with its empty paragraph or the
	// spaces after a text that it is in.
	caret :: proc(ctx: ^Ctx, at: document.Address, rects: ^[dynamic]layout.Page_Rect) {
		if x, y, height, ok := layout.caret_bar_y(&ctx.page, at, false); ok {
			append(rects, layout.Page_Rect{f64(x), y, 0, f64(height)})
		}
	}
	if from == to {
		caret(ctx, a, &rects)
	} else if a.block == b.block && a.cell == b.cell {
		layout.range_rects(&ctx.page, a.block, a.cell, a.byte, b.byte, &rects)
	} else {
		// The text of `a` to the end of its block or cell, each block and
		// cell after it whole, and the text of `b` from its start. An end
		// with no text of the range (the start of a line of a table is
		// at the end of the row above it) gives no place of a caret.
		if text := document.text_at(&ctx.doc, a); text != nil && a.byte < len(text.bytes) {
			layout.range_rects(&ctx.page, a.block, a.cell, a.byte, len(text.bytes), &rects)
		}
		for cell in a.cell + 1 ..< (a.block == b.block ? b.cell : len(document.block_texts(document.block_at(&ctx.doc, a.block)))) {
			frame(ctx, a.block, cell, &rects)
		}
		if b.block > a.block + 1 {
			// One walk of the page for the blocks between.
			frames := make([]layout.Block_Frame, b.block - a.block - 1, context.temp_allocator)
			for f in frames[:layout.block_frames(&ctx.page, a.block + 1, frames)] {
				add(&rects, f)
			}
		}
		if b.block > a.block {
			for cell in 0 ..< b.cell {
				frame(ctx, b.block, cell, &rects)
			}
		}
		if b.byte > 0 {
			layout.range_rects(&ctx.page, b.block, b.cell, 0, b.byte, &rects)
		}
	}
	// Text that does not show (marks away from the caret, a fence line):
	// the place of a caret at the text nearest to it.
	if len(rects) == 0 {
		caret(ctx, b, &rects)
	}
	return rects_out(rects[:], out, capacity)
}

// See the header.
@(export)
mdcore_source_at :: proc "c" (handle: rawptr, x, y: f64, side: ^bool) -> c.long {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	hold(ctx)
	if ctx.plain_on {
		if !ctx.plain_valid {
			return -1
		}
		offset, upstream := source.offset_at(&ctx.plain, f32(x), y)
		if side != nil {
			side^ = upstream
		}
		return c.long(offset)
	}
	if !ctx.layout_valid || ctx.doc.count == 0 {
		return -1
	}
	at, upstream, hit := layout.caret_hit(&ctx.page, f32(x), y)
	if !hit {
		return -1
	}
	stop, found := stop_from(ctx, at, true)
	if !found {
		return -1
	}
	defer stop_delete(stop)
	if side != nil {
		side^ = upstream && stop.at == at
	}
	return c.long(stop.offset)
}

// Writes at most `capacity` rectangles for the host and gives how many
// there are.
@(private = "file")
rects_out :: proc(rects: []layout.Page_Rect, out: [^]Host_Rect, capacity: c.long) -> c.long {
	for r, i in rects[:min(len(rects), max(int(capacity), 0))] {
		out[i] = {r.x, r.y, r.width, r.height}
	}
	return c.long(len(rects))
}
