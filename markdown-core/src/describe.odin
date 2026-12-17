package mdcore

// The calls that describe the page to a host, for a reader who does not
// see it: the blocks and their texts, where they are, and what is at a
// point. They know no platform: an accessibility client of a host is
// made from them. See the header.

import "base:runtime"
import "core:c"
import "core:sync"
import "document"
import "layout"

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
	text_len:             c.long,
	name_len:             c.long,
	name:                 [HOST_NAME_MOST]u8,
}

#assert(size_of(Host_Block) == 200)

// See the header: `mdcore_inline`.
Host_Inline :: struct {
	kind:       c.int,
	from, to:   c.long,
	number:     c.long,
	target:     [^]u8,
	target_len: c.long,
	label:      [^]u8,
	label_len:  c.long,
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

// See the header.
@(export)
mdcore_block_count :: proc "c" (handle: rawptr) -> c.long {
	context = runtime.default_context()
	ctx := cast(^Ctx)handle
	hold(ctx)
	return c.long(ctx.doc.count)
}

// See the header.
@(export)
mdcore_blocks :: proc "c" (handle: rawptr, first: c.long, out: [^]Host_Block, capacity: c.long) -> c.long {
	context = runtime.default_context()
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
		title := len(b.text.bytes) > 0 ? string(b.text.bytes) : document.alert_title(&ctx.doc, block)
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
	context = runtime.default_context()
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
	context = runtime.default_context()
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
		out[i] = {c.int(item.kind), c.long(item.from), c.long(item.to), c.long(item.number), target, c.long(len(item.target)), label, c.long(len(item.label))}
	}
	return c.long(len(found))
}

// See the header.
@(export)
mdcore_block_frames :: proc "c" (handle: rawptr, first: c.long, out: [^]Host_Frame, capacity: c.long) -> c.long {
	context = runtime.default_context()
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
	context = runtime.default_context()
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
	context = runtime.default_context()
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
	context = runtime.default_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid {
		return 0
	}
	rects := make([dynamic]layout.Page_Rect, context.temp_allocator)
	layout.range_rects(&ctx.page, int(block), int(cell), int(from), int(to), &rects)
	for r, i in rects[:min(len(rects), max(int(capacity), 0))] {
		out[i] = {r.x, r.y, r.width, r.height}
	}
	return c.long(len(rects))
}

// See the header.
@(export)
mdcore_block_line_starts :: proc "c" (handle: rawptr, block, cell: c.long, out: [^]c.long, capacity: c.long) -> c.long {
	context = runtime.default_context()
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
	context = runtime.default_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	hold(ctx)
	if !ctx.layout_valid || ctx.doc.count == 0 {
		return false
	}
	at := layout.hit_test(&ctx.page, f32(x), fold_page_y(ctx, y)) or_return
	block^, cell^, byte^ = c.long(at.block), c.long(at.cell), c.long(at.byte)
	return true
}
