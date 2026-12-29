package text

import "../base"
import "base:runtime"
import "core:slice"
import "core:unicode/utf8"

@(private)
Visual :: struct {
	item:       i32,
	start, end: i32,
	level:      u8,
	own:        bool,
	x, width:   f64,
	places:     []f64,
	glyphs:     []Shaped,
}

@(private)
Line_Shape :: struct {
	visuals:                []Visual,
	edge:                   int,
	width, ascent, descent: f32,
}

@(private)
Line_Handle :: ^Line_Shape

@(private)
item_at :: proc(p: ^Paragraph, at: int) -> int {
	lo, hi := 0, len(p.items)
	for lo < hi {
		mid := (lo + hi) / 2
		if int(p.items[mid].end) <= at {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

@(private)
glyph_from :: proc(glyphs: []Shaped, at: int, rtl: bool) -> int {
	lo, hi := 0, len(glyphs)
	for lo < hi {
		mid := (lo + hi) / 2
		if (int(glyphs[mid].cluster) < at) != rtl {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

@(private)
slice_glyphs :: proc(p: ^Paragraph, item: Item, start, end: int) -> (glyphs: []Shaped, safe: bool) {
	all := p.glyphs[item.first:][:item.count]
	if start <= int(item.start) && end >= int(item.end) {
		return all, true
	}
	cut_is_safe :: proc(all: []Shaped, glyph, at: int) -> bool {
		return glyph >= 0 && glyph < len(all) && int(all[glyph].cluster) == at && !all[glyph].unsafe
	}
	rtl := item.level & 1 == 1
	a, b := glyph_from(all, start, rtl), glyph_from(all, end, rtl)
	safe = true
	if start > int(item.start) {
		safe &&= cut_is_safe(all, rtl ? a - 1 : a, start)
	}
	if end < int(item.end) {
		safe &&= cut_is_safe(all, rtl ? b - 1 : b, end)
	}
	return rtl ? all[b:a] : all[a:b], safe
}

@(private)
hangs_at_end :: proc(r: rune) -> bool {
	switch r {
	case ' ', '\t', '\n', '\r', 0x85, 0x2028, 0x2029, 0x1680, 0x2000 ..= 0x2006, 0x2008 ..= 0x200A, 0x205F, 0x3000:
		return true
	}
	return false
}

@(private)
handle_make :: proc(p: ^Paragraph, start, end: int) -> Line_Handle {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	shape := new(Line_Shape)
	shape.edge = end
	for shape.edge > start {
		r, n := utf8.decode_last_rune_in_string(p.text[:shape.edge])
		if !hangs_at_end(r) {
			break
		}
		shape.edge -= n
	}
	edge := shape.edge
	first, last := item_at(p, start), item_at(p, end - 1)
	visuals := make([dynamic]Visual, 0, last - first + 2, context.temp_allocator)
	base_level := first < len(p.items) ? p.items[first].base : 0
	highest: u8
	shown: f64
	for k := first; k < len(p.items) && int(p.items[k].start) < end; k += 1 {
		item := p.items[k]
		a, b := max(start, int(item.start)), min(end, int(item.end))
		cut := edge > a && edge < b && item.level | base_level != 0 ? edge : b
		for a < b {
			glyphs, safe := slice_glyphs(p, item, a, cut)
			if !safe {
				buffer := buffer_take()
				defer buffer_give(buffer, cut - a)
				own: [dynamic]Shaped
				item_shape(p, item, a, cut, buffer, &own)
				shrink(&own)
				glyphs = own[:]
			}
			width: f64
			for g in glyphs {
				width += f64(g.advance)
				shown += int(g.cluster) < edge ? f64(g.advance) : 0
			}
			level := a >= edge ? base_level : item.level
			highest = max(highest, level)
			append(&visuals, Visual{item = i32(k), start = i32(a), end = i32(cut), level = level, own = !safe, width = width, glyphs = glyphs})
			a, cut = cut, b
		}
		up, down := item.font.ascent, item.font.descent
		if item.kind == .Object {
			object := run_at(p, int(item.start)).object.?
			up, down = object.ascent, object.descent
		}
		shape.ascent, shape.descent = max(shape.ascent, up), max(shape.descent, down)
	}
	shape.width = f32(shown)
	for level := highest; level > 0; level -= 1 {
		for i := 0; i < len(visuals); {
			j := i
			for j < len(visuals) && visuals[j].level >= level {
				j += 1
			}
			slice.reverse(visuals[i:j])
			i = max(j, i + 1)
		}
	}
	shape.visuals = slice.clone(visuals[:])
	visuals_place(shape)
	return shape
}

@(private)
visuals_place :: proc(shape: ^Line_Shape) {
	x: f64
	for v in shape.visuals {
		x -= int(v.start) >= shape.edge && v.level & 1 == 1 ? v.width : 0
	}
	for &v in shape.visuals {
		v.x = x
		x += v.width
	}
}

@(private)
handle_free :: proc(handle: Line_Handle) {
	for v in handle.visuals {
		if v.own {
			delete(v.glyphs)
		}
		delete(v.places)
	}
	delete(handle.visuals)
	free(handle)
}

@(private)
handle_numbers :: proc(handle: Line_Handle) -> (width, ascent, descent: f32) {
	return handle.width, handle.ascent, handle.descent
}

@(private)
line_make :: proc(p: ^Paragraph, start, end: int) -> Line {
	line := Line {
		handle = handle_make(p, start, end),
		para   = p,
		start  = start,
		end    = end,
	}
	line.width, line.ascent, line.descent = handle_numbers(line.handle)
	return line
}

@(private)
mark_before :: proc(p: ^Paragraph, at, floor: int, mark: Mark) -> int {
	for i := at - 1; i > floor; i -= 1 {
		if mark in p.marks[i] {
			return i
		}
	}
	return floor
}

paragraph_next_line :: proc(p: ^Paragraph, start: int, width: f32) -> (line: Line, ok: bool) {
	if start >= p.len || len(p.items) == 0 {
		return
	}
	room := f64(width) + 0.001
	end := p.len
	x: f64
	walk: for k := item_at(p, start); k < len(p.items); k += 1 {
		item := p.items[k]
		if item.kind == .Break {
			end = int(item.end)
			break
		}
		rtl := item.level & 1 == 1
		all := p.glyphs[item.first:][:item.count]
		if int(item.start) < start {
			all, _ = slice_glyphs(p, item, start, int(item.end))
		}
		for i := 0; i < len(all); {
			at := int(all[rtl ? len(all) - 1 - i : i].cluster)
			advance: f64
			for i < len(all) {
				same := all[rtl ? len(all) - 1 - i : i]
				if int(same.cluster) != at {
					break
				}
				advance += f64(same.advance)
				i += 1
			}
			r, _ := utf8.decode_rune_in_string(p.text[at:])
			if x + advance > room && at > start && !hangs_at_end(r) {
				paragraph_marks(p)
				opening := mark_before(p, at + 1, start, .Line)
				end = opening > start ? opening : at
				break walk
			}
			x += advance
		}
	}
	line = line_make(p, start, end)
	for f64(line.width) > room {
		paragraph_marks(p)
		before := mark_before(p, line.end, start, .Line)
		if before == start {
			before = mark_before(p, line.end, start, .Caret)
		}
		if before == start {
			break
		}
		line_destroy(line)
		line = line_make(p, start, before)
	}
	return line, true
}

paragraph_natural_width :: proc(p: ^Paragraph) -> f32 {
	width: f64
	for g in p.glyphs {
		width += f64(g.advance)
	}
	return f32(width)
}

paragraph_least_width :: proc(p: ^Paragraph) -> f32 {
	if p.len == 0 {
		return 0
	}
	paragraph_marks(p)
	least: f32
	start := 0
	for i in 1 ..= p.len {
		if i == p.len || .Line in p.marks[i] {
			piece := handle_make(p, start, i)
			least = max(least, piece.width)
			handle_free(piece)
			start = i
		}
	}
	return least
}

@(private)
IDEOGRAPHS :: 0x2E80

@(private)
cluster_ends :: proc(glyphs: []Shaped, i: int) -> bool {
	return i + 1 == len(glyphs) || glyphs[i + 1].cluster != glyphs[i].cluster
}

line_justify :: proc(line: ^Line, width: f32, again := false) {
	if line.handle == nil || (width <= line.width && !again) {
		return
	}
	p, shape := line.para, line.handle
	gap_after :: proc(p: ^Paragraph, shape: ^Line_Shape, at: int, spaces: bool) -> bool {
		if at >= shape.edge {
			return false
		}
		if spaces {
			return space_at(p.text, at) > 0
		}
		r, n := utf8.decode_rune_in_string(p.text[at:])
		return r >= IDEOGRAPHS && at + n < shape.edge
	}
	gaps: int
	spaces := true
	for attempt in 0 ..< 2 {
		spaces = attempt == 0
		for v in shape.visuals {
			for g, i in v.glyphs {
				gaps += int(cluster_ends(v.glyphs, i) && gap_after(p, shape, int(g.cluster), spaces))
			}
		}
		if gaps > 0 {
			break
		}
	}
	if gaps == 0 {
		return
	}
	each := (width - shape.width) / f32(gaps)
	for &v in shape.visuals {
		if !v.own {
			v.glyphs, v.own = slice.clone(v.glyphs), true
		}
		delete(v.places)
		v.places = nil
		v.width = 0
		for &g, i in v.glyphs {
			if cluster_ends(v.glyphs, i) && gap_after(p, shape, int(g.cluster), spaces) {
				g.advance += each
			}
			v.width += f64(g.advance)
		}
	}
	visuals_place(shape)
	shape.width = width
	line.width = width
	line.justified = true
}

line_glyphs :: proc(line: Line, out: ^Glyph_Buffer) {
	clear(&out.runs)
	clear(&out.glyphs)
	for v in line.handle.visuals {
		item := line.para.items[v.item]
		if item.kind == .Break || item.kind == .Tab || len(v.glyphs) == 0 {
			continue
		}
		first := len(out.glyphs)
		non_zero_resize(&out.glyphs, first + len(v.glyphs))
		x := v.x
		for g, i in v.glyphs {
			out.glyphs[first + i] = Glyph{id = g.id, at = {x + f64(g.dx), f64(g.dy)}, index = int(g.cluster)}
			x += f64(g.advance)
		}
		append(&out.runs, Glyph_Run{base.Font(item.font), first, len(out.glyphs)})
	}
}

@(private)
Cluster :: struct {
	start, end:  int,
	left, width: f64,
	rtl:         bool,
}

@(private)
cluster_next :: proc(glyphs: []Shaped, end: int, rtl: bool, from: int, x: f64) -> (cluster: Cluster, to: int) {
	to = from + 1
	first := glyphs[from]
	cluster = {start = int(first.cluster), left = x, width = f64(first.advance), rtl = rtl}
	for to < len(glyphs) && glyphs[to].cluster == first.cluster {
		cluster.width += f64(glyphs[to].advance)
		to += 1
	}
	if cluster.rtl {
		cluster.end = from > 0 ? int(glyphs[from - 1].cluster) : end
	} else {
		cluster.end = to < len(glyphs) ? int(glyphs[to].cluster) : end
	}
	return
}

@(private)
cluster_whole :: proc(p: ^Paragraph, c: Cluster) -> bool {
	_, n := utf8.decode_rune_in_string(p.text[c.start:])
	return c.start + n >= c.end
}

@(private)
cluster_edge :: proc(p: ^Paragraph, c: Cluster, at: int) -> f64 {
	parts, before := 1, 0
	if !cluster_whole(p, c) {
		paragraph_marks(p)
		for i in c.start + 1 ..< c.end {
			if .Caret in p.marks[i] {
				parts += 1
				before += int(i <= at)
			}
		}
	}
	before = at >= c.end ? parts : before
	part := c.width * f64(before) / f64(parts)
	return c.rtl ? c.left + c.width - part : c.left + part
}

@(private)
glyph_x :: proc(v: ^Visual, glyph: int) -> f64 {
	SUMMED_MOST :: 128
	if len(v.glyphs) <= SUMMED_MOST {
		x := v.x
		for g in v.glyphs[:glyph] {
			x += f64(g.advance)
		}
		return x
	}
	if v.places == nil {
		v.places = make([]f64, len(v.glyphs))
		x: f64
		for g, i in v.glyphs {
			v.places[i] = x
			x += f64(g.advance)
		}
	}
	return v.x + v.places[glyph]
}

@(private)
visual_mirrored :: proc(p: ^Paragraph, v: Visual, x: f64) -> f64 {
	return (v.level ~ p.items[v.item].level) & 1 == 0 ? x : 2 * v.x + v.width - x
}

@(private)
caret_edge :: proc(line: Line, inside, at: int) -> (edge: f64, found: bool) {
	for &v in line.handle.visuals {
		if inside < int(v.start) || inside >= int(v.end) {
			continue
		}
		rtl := line.para.items[v.item].level & 1 == 1
		from := glyph_from(v.glyphs, inside + 1, rtl)
		if !rtl && from > 0 {
			from = glyph_from(v.glyphs, int(v.glyphs[from - 1].cluster), rtl)
		} else if !rtl || from == len(v.glyphs) {
			continue
		}
		c, _ := cluster_next(v.glyphs, int(v.end), rtl, from, glyph_x(&v, from))
		return visual_mirrored(line.para, v, cluster_edge(line.para, c, at)), true
	}
	return 0, false
}

@(private)
caret_in_room :: proc(line: Line, at: int) -> f64 {
	p := line.para
	if !p.spaced || at <= line.start {
		return 0
	}
	run := p.runs[run_index(p, at - 1)]
	if run.end != at || run.after == 0 {
		return 0
	}
	back := f64(run.after) * (at < line.end ? 0.5 : 1)
	for v in line.handle.visuals {
		if at > int(v.start) && at <= int(v.end) {
			item := p.items[v.item]
			return item.kind == .Break ? 0 : item.level & 1 == 1 ? back : -back
		}
	}
	return 0
}

@(private)
caret_edges :: proc(line: Line, at: int) -> (after, before: f64) {
	has_after, has_before: bool
	after, has_after = caret_edge(line, at, at)
	before, has_before = caret_edge(line, at - 1, at)
	if !has_after {
		after = before
	}
	if !has_before {
		before = after
	}
	if room := caret_in_room(line, at); room != 0 {
		if abs(after - before) < 0.01 {
			after += room
		}
		before += room
	}
	return
}

line_x_pair_for_index :: proc(line: Line, index: int) -> (primary, secondary: f32) {
	after, before := caret_edges(line, clamp(index, line.start, line.end))
	return f32(after), f32(before)
}

line_x_for_index :: proc(line: Line, index: int) -> f32 {
	at := clamp(index, line.start, line.end)
	if !line.para.spaced {
		if x, found := caret_edge(line, at, at); found {
			return f32(x)
		}
	}
	after, _ := caret_edges(line, at)
	return f32(after)
}

line_flush_x :: proc(line: Line, flush, room: f32) -> f32 {
	return (room - line.width) * flush
}

line_x_ranges :: proc(line: Line, from, to: int, out: ^[dynamic][2]f32) {
	clear(out)
	if line.handle == nil || from >= to {
		return
	}
	for v in line.handle.visuals {
		start, end := max(int(v.start), from), min(int(v.end), to)
		if start >= end {
			continue
		}
		first, last := v.x, v.x + v.width
		if start > int(v.start) || end < int(v.end) {
			first, _ = caret_edge(line, start, start)
			last, _ = caret_edge(line, end - 1, end)
		} else if v.level & 1 == 1 {
			first, last = last, first
		}
		if start == from {
			if before, found := caret_edge(line, start - 1, start); found && abs(before - first) < 0.01 {
				first += caret_in_room(line, start)
			}
		}
		if end == to && end < line.end {
			last += caret_in_room(line, end)
		}
		span_append(out, f32(min(first, last)), f32(max(first, last)))
	}
	if len(out) == 0 {
		lo, hi := line_x_span(line, from, to)
		append(out, [2]f32{lo, hi})
	}
}

line_index_for_x :: proc(line: Line, x: f32) -> int {
	p := line.para
	first, last := -1, -1
	for v, i in line.handle.visuals {
		if p.items[v.item].kind != .Break {
			first = first < 0 ? i : first
			last = i
		}
	}
	if first < 0 {
		return line.start
	}
	visuals := line.handle.visuals[first:last + 1]
	if f64(x) <= visuals[0].x {
		v := visuals[0]
		return int(v.level & 1 == 1 ? v.end : v.start)
	}
	for v in visuals {
		if f64(x) >= v.x + v.width {
			continue
		}
		left := v.x
		x := visual_mirrored(p, v, f64(x))
		for from := 0; from < len(v.glyphs); {
			c, to := cluster_next(v.glyphs, int(v.end), p.items[v.item].level & 1 == 1, from, left)
			left += c.width
			from = to
			if x >= left && from < len(v.glyphs) {
				continue
			}
			best := c.start
			distance := abs(cluster_edge(p, c, c.start) - x)
			next := cluster_whole(p, c) ? c.end : c.start + 1
			for i in next ..= c.end {
				if i < c.end && .Caret not_in p.marks[i] {
					continue
				}
				room := i == c.end ? caret_in_room(line, i) : 0
				if d := abs(cluster_edge(p, c, i) + room - x); d < distance {
					best, distance = i, d
				}
			}
			return best
		}
	}
	v := visuals[len(visuals) - 1]
	return int(v.level & 1 == 1 ? v.start : v.end)
}

@(private)
font_splits_scripts :: proc(font: base.Font) -> bool {
	return false
}

@(private)
shape_ascii :: proc(s: string, font: base.Font) -> (shaped: Ascii_Shape, own_font: bool) {
	runs := [1]Run{{start = 0, end = len(s), font = font}}
	p := paragraph_create(s, runs[:])
	defer paragraph_destroy(p)
	for item in p.items {
		if item.font != font_of(font) {
			return shaped, false
		}
	}
	if len(p.glyphs) > len(s) {
		return shaped, false
	}
	for g, k in p.glyphs {
		shaped.glyphs[k], shaped.indices[k], shaped.starts[k] = g.id, int(g.cluster), shaped.width
		shaped.width += f64(g.advance)
	}
	shaped.count = len(p.glyphs)
	return shaped, true
}
