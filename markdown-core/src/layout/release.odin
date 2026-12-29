package layout

import "../base"
import "../document"
import "../text"
import "core:bytes"
import "core:math"
import "core:strings"

Release_Text :: enum u8 {
	None,
	Date,
	Title,
	Version,
	Intro,
	Item_Title,
	Body,
	Shipped,
	Links,
}

@(private)
RELEASE_MUTED :: 0.55
@(private)
RELEASE_COLUMN_LEAST :: 15.0
@(private)
RELEASE_COLUMN_GAP :: 3.0
@(private)
RELEASE_ROW_GAP :: 2.4
@(private)
RELEASE_AVATAR :: 1.85
@(private)
RELEASE_PILL_GAP :: 0.35
@(private)
RELEASE_PILL_LINE :: 1.0

@(private)
Release_Icon :: enum u8 {
	Pull,
	Issue,
}

@(private)
RELEASE_ICONS := [Release_Icon]string {
	.Pull = "M1.5 3.5a2.5 2.5 0 1 1 5 0a2.5 2.5 0 1 1-5 0ZM3 3.5a1 1 0 1 0 2 0a1 1 0 1 0-2 0Z" +
	"M1.5 12.5a2.5 2.5 0 1 1 5 0a2.5 2.5 0 1 1-5 0ZM3 12.5a1 1 0 1 0 2 0a1 1 0 1 0-2 0Z" +
	"M9.5 12.5a2.5 2.5 0 1 1 5 0a2.5 2.5 0 1 1-5 0ZM11 12.5a1 1 0 1 0 2 0a1 1 0 1 0-2 0Z" +
	"M3.25 5.25a.75.75 0 0 1 1.5 0v5.5a.75.75 0 0 1-1.5 0Z" +
	"M7.5 3.25H9.5A3.25 3.25 0 0 1 12.75 6.5V10.75a.75.75 0 0 1-1.5 0V6.5A1.75 1.75 0 0 0 9.5 4.75H7.5a.75.75 0 0 1 0-1.5Z" +
	"M8.47 1.97A.75.75 0 0 1 9.53 3.03L8.03 4.53A.75.75 0 0 1 6.97 3.47Z" +
	"M6.97 4.53A.75.75 0 0 1 8.03 3.47L9.53 4.97A.75.75 0 0 1 8.47 6.03Z",
	.Issue = "M1 8a7 7 0 1 1 14 0a7 7 0 1 1-14 0ZM2.5 8a5.5 5.5 0 1 0 11 0a5.5 5.5 0 1 0-11 0Z" +
	"M6.75 8a1.25 1.25 0 1 1 2.5 0a1.25 1.25 0 1 1-2.5 0Z",
}

@(private)
release_font :: proc(l: ^Layout, look: Text_Look, style: document.Inline_Set) -> base.Font {
	if .Code not_in style || look.release == .Version {
		#partial switch look.release {
		case .Title:
			return font(l, .Title, look.size)
		case .Item_Title, .Version:
			return font(l, .Medium, look.size)
		case .Shipped:
			if .Bold in style {
				return font(l, .Medium, look.size)
			}
		}
	}
	return span_font(l, style, look.size, look.heading)
}

@(private)
release_muted :: proc(l: ^Layout) -> base.Color {
	color := l.style.text
	color.a = u8(math.round(f32(color.a) * RELEASE_MUTED))
	return color
}

@(private)
release_look :: proc(l: ^Layout, kind: Release_Text, limit: f32, highlight := false) -> Text_Look {
	scale, line, extra := f32(1), l.m.line_height, f32(0)
	switch kind {
	case .None, .Date, .Shipped:
	case .Title:
		scale, line = 2.6, 1.1
	case .Version:
		scale = 0.923
		line /= scale
	case .Intro:
		scale, line = 1.154, 1.45
	case .Item_Title:
		scale = highlight ? 1.385 : 1.154
	case .Body:
		line = 1.55
	case .Links:
		scale, line = 0.846, 1.8
		extra = 2 * RELEASE_PILL_LINE * zoom_of(l) + RELEASE_PILL_GAP * l.m.body
	}
	look := Text_Look{size = l.m.body * scale, heading = kind == .Intro, limit = limit, release = kind}
	look.line_height = math.round(look.size * line + extra)
	return look
}

@(private)
RELEASE_TEXTS := #partial [document.Release_Role]Release_Text {
	.Date    = .Date,
	.Title   = .Title,
	.Version = .Version,
	.Intro   = .Intro,
	.Thanks  = .Date,
}

@(private)
release_of :: proc(para: ^Para) -> Release_Text {
	return para.src != nil ? para.release : .None
}

@(private)
release_gap :: proc(l: ^Layout, block: int, b: ^document.Block) -> f32 {
	before: document.Release_Role
	if block > 0 {
		before = document.block_at(l.doc, block - 1).release
	}
	em: f32
	switch b.release {
	case .None, .Group:
	case .Date:
		first := block
		for first > 0 && document.block_at(l.doc, first - 1).release == .Group {
			first -= 1
		}
		em = first > 0 ? 4.5 : 0
	case .Title:
		em = 0.15 * 2.6
	case .Version:
		em = 1.1
	case .Intro:
		em = 1.6 * 1.154
	case .Items, .Highlight:
		em = before == .Highlight ? RELEASE_ROW_GAP : 2.6
	case .Thanks:
		em = RELEASE_ROW_GAP
	}
	return em * l.m.body
}

@(private)
place_release_text :: proc(l: ^Layout, b: ^document.Block, x, y, width: f32) -> f32 {
	kind := RELEASE_TEXTS[b.release]
	look := release_look(l, kind, width)
	para := make_para(l, &b.text, 0, len(b.text.bytes), look)
	if kind == .Version {
		return place_pills(l, para, x, y, width)
	}
	room := kind == .Intro ? min(width, 36 * look.size) : width
	align := block_align(l, b, l.work.paras[para].rtl)
	return place_para(l, para, x + aligned(align, width - room, l.work.paras[para].rtl), y, room, align)
}

@(private)
release_columns :: proc(l: ^Layout, block: int, b: ^document.Block, width: f32) -> (count: int, column: f32) {
	gap := RELEASE_COLUMN_GAP * l.m.body
	column = (width - gap) / 2
	alone := len(b.cells) == 1 && (block == 0 || document.block_at(l.doc, block - 1).release != .Highlight)
	if b.release == .Highlight || alone || column < RELEASE_COLUMN_LEAST * l.m.body {
		return 1, width
	}
	return 2, column
}

@(private)
place_release_grid :: proc(l: ^Layout, block: int, b: ^document.Block, x, width: f32) {
	count, column := release_columns(l, block, b, width)
	l.work.boxes[len(l.work.boxes) - 1].across = u8(count)
	for first := 0; first < len(b.cells); first += count {
		if first > 0 {
			l.y += RELEASE_ROW_GAP * l.m.body
		}
		append(&l.work.rows, Row{top = l.y, decor = i32(len(l.work.decor)), line = i32(len(l.work.lines))})
		bottom := l.y
		for &cell, at in b.cells[first:min(first + count, len(b.cells))] {
			left := x + f32(at) * (column + RELEASE_COLUMN_GAP * l.m.body)
			bottom = max(bottom, place_release_item(l, &cell, left, l.y, column, b.release == .Highlight))
		}
		l.y = bottom
	}
}

@(private)
Release_Part :: struct {
	from, to: int,
	kind:     Release_Text,
}

@(private)
release_part :: proc(t: ^document.Text, at: ^int) -> (part: Release_Part, ok: bool) {
	from := at^
	if from >= len(t.bytes) {
		return
	}
	end := bytes.index_byte(t.bytes[from:], '\n')
	part = {from, end < 0 ? len(t.bytes) : from + end, .Body}
	at^ = part.to + 1
	bold, links, first, pictured, name := true, true, true, false, false
	for span in t.spans[document.span_index(t, from):] {
		if span.start >= part.to {
			break
		}
		pictured ||= first && document.is_object(span)
		first = false
		name = .Bold in span.style
		bold &&= .Bold in span.style
		links &&= .Link in span.style || strings.trim_space(string(t.bytes[max(span.start, from):min(span.end, part.to)])) == ""
	}
	if pictured {
		part.kind = name ? .Shipped : .Body
	} else if from == 0 && bold {
		part.kind = .Item_Title
	} else if links {
		part.kind = .Links
	}
	return part, true
}

@(private)
release_part_gap :: proc(l: ^Layout, part: Release_Part) -> f32 {
	if part.from == 0 {
		return 0
	}
	#partial switch part.kind {
	case .Shipped:
		return 1.2 * l.m.body
	case .Links:
		return 0.8 * l.m.body
	}
	return 0.5 * l.m.body
}

@(private)
place_release_item :: proc(l: ^Layout, t: ^document.Text, x, y, width: f32, highlight: bool) -> f32 {
	y := y
	from: int
	for part in release_part(t, &from) {
		y += release_part_gap(l, part)
		para := make_para(l, t, part.from, part.to, release_look(l, part.kind, width, highlight))
		if part.kind == .Links {
			y = place_pills(l, para, x, y, width)
		} else {
			y = place_para(l, para, x, y, width, cell_align(.Left, l.work.paras[para].rtl))
		}
	}
	return y
}

@(private)
is_pills :: proc(para: ^Para) -> bool {
	kind := release_of(para)
	return kind == .Links || kind == .Version
}

@(private)
para_spans :: proc(para: ^Para) -> (spans: []document.Span, first: int) {
	first = document.span_index(para.src, para.base)
	end := first
	for end < len(para.src.spans) && para.src.spans[end].start < para.base + int(para.len) {
		end += 1
	}
	return para.src.spans[first:end], first
}

@(private)
Pill :: struct {
	lead, trail: f32,
	icon:        Maybe(Release_Icon),
}

@(private)
pill_of :: proc(l: ^Layout, look: Text_Look, span: document.Span) -> (pill: Pill, ok: bool) {
	line := RELEASE_PILL_LINE * zoom_of(l)
	if look.release == .Version {
		return {lead = line + 0.75 * look.size, trail = line + 0.75 * look.size}, .Code in span.style
	}
	if span.link <= 0 || span.link > len(l.doc.links) {
		return
	}
	pill = {lead = line + 0.65 * look.size, trail = line + 0.65 * look.size}
	address := l.doc.links[span.link - 1].address
	if !strings.contains(address, "/releases/") {
		pill.lead = line + 1.8 * look.size
		pill.icon = strings.contains(address, "/issues/") ? .Issue : .Pull
	}
	return pill, true
}

@(private)
pill_space :: proc(l: ^Layout, t: ^document.Text, look: Text_Look, i: int) -> f32 {
	for next in t.spans[i + 1:] {
		if pill, ok := pill_of(l, look, next); ok {
			return RELEASE_PILL_GAP * l.m.body + pill.lead - text.text_width(" ", font(l, .Regular, look.size))
		}
	}
	return 0
}

@(private)
pill_runs :: proc(l: ^Layout, t: ^document.Text, from, to: int, look: Text_Look, runs: ^[dynamic]text.Run) {
	first := document.span_index(t, from)
	for span, i in t.spans[first:] {
		if span.start >= to {
			break
		}
		r := text.Run{start = max(span.start, from) - from, end = min(span.end, to) - from, font = release_font(l, look, span.style)}
		if pill, ok := pill_of(l, look, span); ok {
			r.after = pill.trail
		} else {
			r.after = pill_space(l, t, look, first + i)
		}
		append(runs, r)
	}
}

@(private)
place_pills :: proc(l: ^Layout, index: int, x, y, width: f32) -> f32 {
	para := &l.work.paras[index]
	most_lead, most_trail: f32
	spans, first_span := para_spans(para)
	for span in spans {
		pill := pill_of(l, para.look, span) or_continue
		most_lead, most_trail = max(most_lead, pill.lead), max(most_trail, pill.trail)
	}
	gap := para.release == .Links ? RELEASE_PILL_GAP * l.m.body : 0
	first := len(l.work.lines)
	bottom := place_para(l, index, x, y - gap / 2, width - most_lead - most_trail)
	for &line in l.work.lines[first:] {
		if pill, ok := pill_of(l, para.look, document.span_at(para.src, para.base + line.line.start)^); ok {
			line.x += pill.lead
		}
		for _, i in spans {
			rect := pill_rect(l, para, line, first_span + i) or_continue
			push_grid(l, rect.x, rect.y, rect.w, rect.h, rect.h / 2)
			if icon, has := rect.icon.?; has {
				size := para.size
				append(&l.work.decor, Decor {
					x     = rect.x + RELEASE_PILL_LINE * zoom_of(l) + 0.5 * size,
					y     = rect.y + (rect.h - size) / 2,
					w     = size,
					h     = size,
					color = release_muted(l),
					icon  = ICON_RELEASE + Icon(icon),
					kind  = .Icon,
				})
			}
		}
	}
	return bottom - gap / 2
}

@(private)
Pill_Rect :: struct {
	x, y, w, h: f32,
	icon:       Maybe(Release_Icon),
}

@(private)
pill_rect :: proc(l: ^Layout, para: ^Para, line: Line, i: int) -> (rect: Pill_Rect, ok: bool) {
	span := para.src.spans[i]
	line_start, line_end := para.base + line.line.start, para.base + line.line.end
	if span.start < line_start || span.start >= line_end {
		return
	}
	pill := pill_of(l, para.look, span) or_return
	left := line.x + text.line_x_for_index(line.line, span.start - para.base)
	if span.start > line_start && i > 0 {
		left += pill_space(l, para.src, para.look, i - 1) / 2
	}
	end := min(span.end, line_end)
	right := line.x + text.line_x_for_index(line.line, end - para.base)
	if end < line_end {
		right -= pill.trail / 2
	}
	ascent, descent, _ := text.font_metrics(release_font(l, para.look, span.style))
	edges := 2 * RELEASE_PILL_LINE * zoom_of(l)
	rect.x, rect.w, rect.icon = left - pill.lead, right + pill.trail - (left - pill.lead), pill.icon
	rect.h = para.release == .Version ? ascent + descent + 0.5 * para.size + edges : 1.8 * para.size + edges
	baseline := line_baseline(line.top, line.height, line.line.ascent, line.line.descent)
	rect.y = baseline - (ascent - descent) / 2 - rect.h / 2
	return rect, true
}

@(private)
pill_link_at :: proc(l: ^Layout, p, first, end: int, x, y: f32) -> (link: int, ok: bool) {
	part := &l.parts[p]
	for i in first ..< end {
		line := part.lines[i]
		para := &part.paras[line.para]
		if release_of(para) != .Links || y < line.top || y >= line.top + line.height {
			continue
		}
		shaped := shaped_line(l, p, i)^
		spans, first_span := para_spans(para)
		for span, n in spans {
			rect := pill_rect(l, para, shaped, first_span + n) or_continue
			if x >= rect.x && x < rect.x + rect.w && y >= rect.y && y < rect.y + rect.h {
				return span.link - 1, span.link <= len(l.doc.links)
			}
		}
	}
	return
}

@(private)
avatar_side :: proc(look: Text_Look) -> f32 {
	return math.round(RELEASE_AVATAR * look.size)
}

@(private)
avatar_after :: proc(t: ^document.Text, i: int, look: Text_Look) -> f32 {
	last := i + 1 >= len(t.spans) || !document.is_object(t.spans[i + 1])
	return (last ? 0.7 : 0.4) * look.size
}

@(private)
avatar_room :: proc(l: ^Layout, look: Text_Look) -> text.Object {
	side := avatar_side(look)
	ascent, descent, _ := text.font_metrics(font(l, .Regular, look.size))
	below := side / 2 - (ascent - descent) / 2
	return {side, side - below, below}
}

@(private)
avatar_view :: proc(width, height: f32) -> [4]f32 {
	side := min(width, height)
	w, h := side / width, side / height
	return {(1 - w) / 2, (1 - h) / 2, w, h}
}

@(private)
estimate_release :: proc(l: ^Layout, block: int, b: ^document.Block) -> f32 {
	height := release_gap(l, block, b)
	if !document.release_grid(b) {
		look := release_look(l, RELEASE_TEXTS[b.release], l.column)
		return height + estimate_lines(len(b.text.bytes), look.size, l.column) * look.line_height
	}
	count, column := release_columns(l, block, b, l.column)
	for first := 0; first < len(b.cells); first += count {
		if first > 0 {
			height += RELEASE_ROW_GAP * l.m.body
		}
		row: f32
		for &cell in b.cells[first:min(first + count, len(b.cells))] {
			item: f32
			from: int
			for part in release_part(&cell, &from) {
				look := release_look(l, part.kind, column, b.release == .Highlight)
				item += release_part_gap(l, part) + estimate_lines(part.to - part.from, look.size, column) * look.line_height
			}
			row = max(row, item)
		}
		height += row
	}
	return height
}

@(private)
release_row_at :: proc(l: ^Layout, part: ^Part, box: Box, row: int, at: f32) -> int {
	next := row + 1
	if box.across > 0 && next < int(box.row_end) && at >= part.rows[next].top - RELEASE_ROW_GAP * l.m.body / 2 {
		return next
	}
	return row
}

@(private)
release_column_at :: proc(l: ^Layout, box: Box, x: f32) -> int {
	return box.across > 1 && x >= l.column_x + l.column / 2 ? 1 : 0
}

@(private)
cell_row :: proc(box: Box, b: ^document.Block, cell: int) -> int {
	return int(box.row_first) + cell / (box.across > 0 ? int(box.across) : max(b.columns, 1))
}
