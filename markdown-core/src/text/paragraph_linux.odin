package text

import "../base"
import "base:runtime"
import "core:math"
import "core:slice"
import "core:sync"
import "core:unicode/utf8"

@(private)
CUT_KEEPS_KERNING :: false

@(private)
TAB_WIDTH :: 28

@(private)
Item_Kind :: enum u8 {
	Text,
	Object,
	Tab,
	Break,
}

@(private)
Item :: struct {
	start, end:   i32,
	first, count: i32,
	font:         ^Font,
	script:       u32,
	level, base:  u8,
	spaced:       bool,
	kind:         Item_Kind,
}

@(private)
Shaped :: struct {
	advance, dx, dy: f32,
	cluster:         i32,
	id:              u16,
	unsafe:          bool,
}

@(private)
Mark :: enum u8 {
	Line,
	Caret,
}
@(private)
Marks :: bit_set[Mark;u8]

Paragraph :: struct {
	text:   string,
	len:    int,
	runs:   [dynamic]Run,
	items:  [dynamic]Item,
	glyphs: [dynamic]Shaped,
	marks:  []Marks,
	spaced: bool,
}

@(private)
ends_line :: proc(r: rune) -> bool {
	return r == '\n' || r == '\r' || r == 0x85 || r == 0x2028 || r == 0x2029
}

@(private)
runs_ordered :: proc(p: ^Paragraph, runs: []Run) {
	at := 0
	ordered := true
	for run in runs {
		ordered &&= run.start == at && run.end > run.start && run.end <= p.len && run.font != nil
		at = run.end
	}
	if ordered && at == p.len {
		append(&p.runs, ..runs)
	} else {
		owner := make([]i32, p.len, context.temp_allocator)
		fallback: base.Font
		for run, r in runs {
			fallback = fallback == nil ? run.font : fallback
			for i in clamp(run.start, 0, p.len) ..< clamp(run.end, 0, p.len) {
				owner[i] = i32(r) + 1
			}
		}
		for start := 0; start < p.len; {
			end := start + 1
			for end < p.len && owner[end] == owner[start] {
				end += 1
			}
			run := owner[start] == 0 ? Run{} : runs[owner[start] - 1]
			if end != run.end {
				run.after = 0
			}
			run.start, run.end = start, end
			run.font = run.font == nil ? fallback : run.font
			append(&p.runs, run)
			start = end
		}
	}
	for run in p.runs {
		font_retain(run.font)
	}
}

paragraph_create :: proc(s: string, runs: []Run, paper := false, pieces: []int = nil, dir := Direction.Natural) -> ^Paragraph {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	p := new(Paragraph)
	p.len = len(s)
	bytes := slice.clone(transmute([]u8)s)
	p.text = string(bytes)
	if len(s) == 0 || len(runs) == 0 {
		return p
	}
	shaped_texts += 1
	ascii, special := true, false
	for b in bytes {
		ascii &&= b < 0x80
		special ||= b < 0x20
	}
	if !ascii {
		for i := 0; i < len(s); {
			r, n := utf8.decode_rune_in_string(p.text[i:])
			if r == utf8.RUNE_ERROR && n <= 1 {
				bytes[i] = '?'
				n = 1
			}
			special ||= ends_line(r)
			i += n
		}
	}
	runs_ordered(p, runs)
	for run in p.runs {
		special ||= run.object != nil
		p.spaced ||= run.letter != 0 || run.word != 0 || run.after != 0
		ascii &&= font_of(run.font).face.ascii
	}
	if !special {
		itemize(p, 0, len(s), ascii, dir)
	} else {
		for start := 0; start < len(s); {
			end := start
			next := start
			for next < len(s) {
				r, n := utf8.decode_rune_in_string(p.text[next:])
				if ends_line(r) {
					end = next
					next += n
					if r == '\r' && next < len(s) && s[next] == '\n' {
						next += 1
					}
					break
				}
				next += n
				end = next
			}
			base := u8(dir == .RTL)
			if end > start {
				from := len(p.items)
				base = itemize(p, start, end, ascii, dir)
				cut_special(p, from)
			}
			if next > end {
				append(&p.items, Item{start = i32(end), end = i32(next), font = font_of(run_at(p, end).font), level = base, base = base, kind = .Break})
			}
			start = next
		}
	}
	buffer := buffer_take()
	defer buffer_give(buffer, p.len)
	x: f64
	for &item in p.items {
		item.first = i32(len(p.glyphs))
		item_shape(p, item, int(item.start), int(item.end), buffer, &p.glyphs)
		item.count = i32(len(p.glyphs)) - item.first
		if !special {
			continue
		}
		if item.kind == .Tab {
			stop := (math.floor(x / TAB_WIDTH) + 1) * TAB_WIDTH
			p.glyphs[item.first].advance += f32(stop - x)
		}
		for g in p.glyphs[item.first:] {
			x += f64(g.advance)
		}
		x = item.kind == .Break ? 0 : x
	}
	shrink(&p.glyphs)
	shrink(&p.items)
	return p
}

paragraph_destroy :: proc(p: ^Paragraph) {
	if p == nil {
		return
	}
	for run in p.runs {
		font_release(run.font)
	}
	delete(p.items)
	delete(p.glyphs)
	delete(p.marks)
	delete(p.runs)
	delete(p.text)
	free(p)
}

@(private)
run_index :: proc(p: ^Paragraph, at: int) -> int {
	lo, hi := 0, len(p.runs) - 1
	for lo < hi {
		mid := (lo + hi) / 2
		if p.runs[mid].end <= at {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

@(private)
run_at :: proc(p: ^Paragraph, at: int) -> Run {
	return p.runs[run_index(p, at)]
}

@(private)
cut_special :: proc(p: ^Paragraph, from: int) {
	old := slice.clone(p.items[from:], context.temp_allocator)
	resize(&p.items, from)
	for item in old {
		for at := int(item.start); at < int(item.end); {
			run := run_at(p, at)
			piece := item
			piece.start = i32(at)
			stop := at
			if run.object != nil {
				piece.kind = .Object
				stop = min(int(item.end), run.end)
			} else if p.text[at] == '\t' {
				piece.kind = .Tab
				stop = at + 1
			} else {
				for stop < int(item.end) && p.text[stop] != '\t' {
					if stop >= run.end {
						run = run_at(p, stop)
						if run.object != nil {
							break
						}
					}
					stop += 1
				}
			}
			piece.end = i32(stop)
			append(&p.items, piece)
			at = stop
		}
	}
}

@(private)
joins_before :: proc(r: rune) -> bool {
	switch r {
	case 0 ..< 0x300:
		return false
	case 0x200C ..= 0x200D, 0x1F3FB ..= 0x1F3FF, 0xE0020 ..= 0xE007F:
		return true
	}
	category := hb_unicode_general_category(hb_unicode_funcs_get_default(), u32(r))
	return category >= HB_SPACING_MARK && category <= HB_NON_SPACING_MARK
}

@(private)
is_emoji :: proc(r: rune) -> bool {
	switch r {
	case 0x1F000 ..= 0x1FAFF, 0x231A ..= 0x231B, 0x23E9 ..= 0x23F3, 0x25FD ..= 0x25FE, 0x2614 ..= 0x2615, 0x2648 ..= 0x2653, 0x267F, 0x2693, 0x26A1, 0x26AA ..= 0x26AB, 0x26BD ..= 0x26BE, 0x26C4 ..= 0x26C5, 0x26CE, 0x26D4, 0x26EA, 0x26F2 ..= 0x26F3, 0x26F5, 0x26FA, 0x26FD, 0x2705, 0x270A ..= 0x270B, 0x2728, 0x274C, 0x274E, 0x2753 ..= 0x2755, 0x2757, 0x2795 ..= 0x2797, 0x27B0, 0x27BF, 0x2B1B ..= 0x2B1C, 0x2B50, 0x2B55:
		return true
	}
	return false
}

@(private)
itemize_ascii :: proc(p: ^Paragraph, start, end: int) {
	first := len(p.items)
	for run in p.runs[run_index(p, start):] {
		a, b := max(run.start, start), min(run.end, end)
		if a >= b {
			break
		}
		f := font_of(run.font)
		if n := len(p.items); n > first && p.items[n - 1].font == f && p.items[n - 1].spaced == (run.letter != 0) {
			p.items[n - 1].end = i32(b)
			continue
		}
		append(&p.items, Item{start = i32(a), end = i32(b), font = f, script = HB_LATIN, spaced = run.letter != 0})
	}
}

@(private)
Fallback_Known :: struct {
	font, to: ^Font,
	char:     rune,
	script:   u32,
}

@(private)
itemize :: proc(p: ^Paragraph, start, end: int, ascii: bool, dir: Direction) -> (base: u8) {
	if ascii && dir != .RTL {
		itemize_ascii(p, start, end)
		return
	}
	text := p.text[start:end]
	runes := make([]rune, len(text) + 1, context.temp_allocator)
	at := make([]i32, len(text) + 1, context.temp_allocator)
	n := 0
	turns := dir == .RTL
	for r, i in text {
		runes[n], at[n] = r, i32(start + i)
		turns ||= r >= 0x590
		n += 1
	}
	at[n] = i32(end)
	levels := make([]i8, n, context.temp_allocator)
	if turns {
		types := make([]u32, n, context.temp_allocator)
		brackets := make([]u32, n, context.temp_allocator)
		fribidi_get_bidi_types(raw_data(runes), i32(n), raw_data(types))
		fribidi_get_bracket_types(raw_data(runes), i32(n), raw_data(types), raw_data(brackets))
		direction := FRIBIDI_DIRECTIONS[dir]
		fribidi_get_par_embedding_levels_ex(raw_data(types), raw_data(brackets), i32(n), &direction, raw_data(levels))
		base = u8(direction & 1)
	}
	scripts := scripts_of(runes[:n])
	run := run_at(p, start)
	first := len(p.items)
	last: ^Font
	known: [64]Fallback_Known
	fallback :: proc(known: []Fallback_Known, font: ^Font, char: rune, script: u32) -> ^Font {
		entry := &known[int(char) % len(known)]
		if entry.font != font || entry.char != char || entry.script != script {
			entry^ = {font, font_fallback(font, char, script), char, script}
		}
		return entry.to
	}
	for r, i in runes[:n] {
		byte_ := int(at[i])
		if byte_ >= run.end {
			run = run_at(p, byte_)
			last = nil
		}
		script := scripts[i]
		f := font_of(run.font)
		next := runes[i + 1]
		glyph: u32
		switch {
		case last != nil && ((runes[i - 1] != ' ' && joins_before(r)) || (runes[i - 1] == 0x200D && last.face.color)):
			f = last
		case next == 0xFE0F || (is_emoji(r) && next != 0xFE0E):
			f = fallback(known[:], f, r, EMOJI)
		case r == ' ' || r < 0x20 || (r < 0x7F && f.face.ascii) || ends_line(r) || hb_font_get_nominal_glyph(f.hb, u32(r), &glyph) != 0:
		case:
			f = fallback(known[:], f, r, script)
		}
		last = f
		spaced := run.letter != 0
		if count := len(p.items); count > first {
			item := &p.items[count - 1]
			if item.font == f && item.level == u8(levels[i]) && item.script == script && item.spaced == spaced {
				item.end = at[i + 1]
				continue
			}
		}
		append(&p.items, Item{start = at[i], end = at[i + 1], font = f, script = script, level = u8(levels[i]), base = base, spaced = spaced})
	}
	return
}

@(private)
scripts_of :: proc(runes: []rune) -> []u32 {
	funcs := hb_unicode_funcs_get_default()
	n := len(runes)
	scripts := make([]u32, n, context.temp_allocator)
	for i := 0; i < n; {
		script := HB_COMMON
		j := i
		for ; j < n && runes[j] != ' '; j += 1 {
			own := HB_COMMON
			switch runes[j] {
			case 'a' ..= 'z', 'A' ..= 'Z':
				own = HB_LATIN
			case 0 ..< 0x80:
			case:
				own = hb_unicode_script(funcs, u32(runes[j]))
			}
			if own != HB_COMMON && own != HB_INHERITED {
				if script == HB_COMMON {
					for &early in scripts[i:j] {
						early = own
					}
				}
				script = own
			}
			scripts[j] = script
		}
		if script == HB_COMMON {
			for &word in scripts[i:j] {
				word = HB_LATIN
			}
		}
		if j < n {
			scripts[j] = j > 0 ? scripts[j - 1] : HB_LATIN
			j += 1
		}
		i = j
	}
	return scripts
}

@(private)
spare_buffers: [8]rawptr

@(private)
buffer_take :: proc() -> rawptr {
	for &spare in spare_buffers {
		if buffer := sync.atomic_exchange(&spare, nil); buffer != nil {
			return buffer
		}
	}
	return hb_buffer_create()
}

@(private)
BUFFER_KEPT_MOST :: 16 * 1024

@(private)
buffer_give :: proc(buffer: rawptr, used: int) {
	if used > BUFFER_KEPT_MOST {
		hb_buffer_destroy(buffer)
		return
	}
	for &spare in spare_buffers {
		if _, swapped := sync.atomic_compare_exchange_strong(&spare, nil, buffer); swapped {
			return
		}
	}
	hb_buffer_destroy(buffer)
}

@(private)
item_shape :: proc(p: ^Paragraph, item: Item, start, end: int, buffer: rawptr, out: ^[dynamic]Shaped) {
	first := len(out)
	switch item.kind {
	case .Break:
		append(out, Shaped{cluster = i32(start)})
		return
	case .Object:
		append(out, Shaped{cluster = i32(start), advance = run_at(p, start).object.?.width})
	case .Tab:
		append(out, Shaped{cluster = i32(start)})
	case .Text:
		text_shape(p, item, start, end, buffer, out)
	}
	if !p.spaced {
		return
	}
	rtl := item.level & 1 == 1
	glyphs := out[first:]
	for from := 0; from < len(glyphs); {
		cluster, to := cluster_next(glyphs, end, rtl, from, 0)
		k := run_index(p, cluster.start)
		run := p.runs[k]
		if run.object == nil {
			glyphs[to - 1].advance += run.letter + (space_at(p.text, cluster.start) > 0 ? run.word : 0)
		}
		for ; k < len(p.runs) && p.runs[k].end <= cluster.end; k += 1 {
			glyphs[to - 1].advance += p.runs[k].after
		}
		from = to
	}
}

@(private)
text_shape :: proc(p: ^Paragraph, item: Item, start, end: int, buffer: rawptr, out: ^[dynamic]Shaped) {
	hb_buffer_clear_contents(buffer)
	hb_buffer_add_utf8(buffer, raw_data(p.text), i32(p.len), u32(start), i32(end - start))
	hb_buffer_set_direction(buffer, item.level & 1 == 1 ? HB_RTL : HB_LTR)
	hb_buffer_set_script(buffer, item.script)
	hb_buffer_set_language(buffer, hb_language_get_default())
	if item.spaced {
		off := [2]Hb_Feature{{tag("liga"), 0, 0, max(u32)}, {tag("clig"), 0, 0, max(u32)}}
		hb_shape(item.font.hb, buffer, &off[0], 2)
	} else {
		hb_shape(item.font.hb, buffer, nil, 0)
	}
	count: u32
	infos := hb_buffer_get_glyph_infos(buffer, &count)
	places := hb_buffer_get_glyph_positions(buffer, &count)
	first := len(out)
	resize(out, first + int(count))
	#no_bounds_check for i in 0 ..< int(count) {
		info, place := infos[i], places[i]
		out[first + i] = {
			advance = f32(place.x_advance) * UNIT,
			dx      = f32(place.x_offset) * UNIT,
			dy      = f32(place.y_offset) * UNIT,
			cluster = i32(info.cluster),
			id      = u16(info.id),
			unsafe  = info.mask & 1 != 0,
		}
	}
}

@(private)
thai_breaker: rawptr
@(private)
thai_lock: sync.Mutex
@(private)
breaks_once: sync.Once

@(private)
paragraph_marks :: proc(p: ^Paragraph) {
	if p.marks != nil {
		return
	}
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	p.marks = make([]Marks, p.len + 1)
	sync.once_do(&breaks_once, proc() {
		init_linebreak()
		init_graphemebreak()
		thai_breaker = th_brk_new(nil)
	})
	lines := make([]u8, p.len, context.temp_allocator)
	carets := make([]u8, p.len, context.temp_allocator)
	set_linebreaks_utf8(raw_data(p.text), uint(p.len), nil, raw_data(lines))
	set_graphemebreaks_utf8(raw_data(p.text), uint(p.len), nil, raw_data(carets))
	thai := false
	for i in 0 ..< p.len {
		if lines[i] <= 1 {
			p.marks[i + 1] += {.Line}
		}
		if carets[i] == 0 {
			p.marks[i + 1] += {.Caret}
		}
		if i > 0 && p.text[i - 1] == ' ' && (p.text[i] == '(' || p.text[i] == '[' || p.text[i] == '{') {
			p.marks[i] += {.Line}
		}
		thai ||= p.text[i] == 0xE0
	}
	if thai && thai_breaker != nil {
		thai_marks(p)
	}
}

@(private)
thai_marks :: proc(p: ^Paragraph) {
	word := make([dynamic]u8, context.temp_allocator)
	for i := 0; i < p.len; {
		clear(&word)
		from := i
		for i < p.len {
			r, n := utf8.decode_rune_in_string(p.text[i:])
			if r < 0xE01 || r > 0xE5B {
				break
			}
			append(&word, u8(r - 0xE00 + 0xA0))
			i += n
		}
		if len(word) == 0 {
			_, n := utf8.decode_rune_in_string(p.text[i:])
			i += n
			continue
		}
		append(&word, 0)
		places := make([]i32, len(word), context.temp_allocator)
		sync.lock(&thai_lock)
		count := th_brk_find_breaks(thai_breaker, raw_data(word), raw_data(places), len(word))
		sync.unlock(&thai_lock)
		for place in places[:max(count, 0)] {
			p.marks[from + int(place) * 3] += {.Line}
		}
	}
}
