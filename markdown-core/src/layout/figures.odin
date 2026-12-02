package layout

import "../base"
import "../document"
import "../extension"
import "../svg"
import "../text"
import "core:math"
import "core:mem"
import "core:strings"
import "core:time"

// Figures: a fenced code block of a language that an extension draws
// (`Shape.figure`, "mermaid") shows as its figure (a diagram) in the
// place of the card of its code, as the web page shows it: a frame of
// the width of the text with a thin line around it and no background,
// and in it the drawing in the middle, at its own size, smaller when the
// frame is narrower than the drawing and its padding, never larger. The
// frame is as high as the drawing with its padding, and no higher than
// `FIGURE_MOST`. Read mode and Edit Mode show it the same; with the
// caret in its lines the block is code (`Shape.as_code`), as a block of
// HTML is its source there (a decision of the maintainer for raw HTML,
// which a diagram follows).
//
// The figure is made while its block is laid out: the extension gives its
// size at once. It is kept with the pictures of the owner (`Pictures`),
// by its language and its text: a new layout (a new width, a frame of a
// scroll) does not make it again, and two blocks with the same text are
// one figure. Its pixels are the pixels of a picture, as for an image,
// but the core makes them and not the host (`mdcore_draw_figures`). A
// figure that fails (an error in the text, a type of diagram that the
// extension does not have) leaves the block a code block.
//
// The records of a figure are two decorations of its box: the first one
// is the drawing (`Decor.picture`), the second the frame: a box with an
// edge (`Decor.edge`) and a clear fill, so the line is drawn as the one
// around a code card is, in whole pixels on each side (`edged_quads`). It has no line of text: a caret and a selection take
// it as one thing, at its start or at its end (`figure_hit`).

// The numbers of the web page, in points of a page with no zoom.
FIGURE_PAD :: 16.0 // between the frame and the drawing (`diagramStagePadding`)
FIGURE_MOST :: 720.0 // the most height of a frame (the web page: also no higher than 70 % of the window)
FIGURE_RADIUS :: 15.0 // the corners of the frame
FIGURE_LINE_ALPHA :: 31 // the line of the frame (`EDGE` wide): the color of the text, 12 % of it

// A figure that a block has: the number of its picture, and its size in
// points of a page with no zoom.
@(private)
Block_Figure :: struct {
	id:            u32,
	width, height: f32,
}

// The key of the figure of a block in the pictures: no address of an
// image starts with a zero byte (the parser makes another character of
// one).
@(private)
figure_key :: proc(b: ^document.Block, allocator := context.temp_allocator) -> string {
	return strings.concatenate({"\x00", b.language, "\x00", string(b.text.bytes)}, allocator)
}

// The zoom of the page (`base.Style.zoom`).
@(private)
zoom_of :: proc(l: ^Layout) -> f32 {
	return l.style.zoom > 0 ? f32(l.style.zoom) : 1
}

// The figure of a block, made when it has none yet. False for a block
// that shows as code: no code block of a language that an extension
// draws (`Shape.figure`), its code at the caret, a figure that failed,
// and a layout with no pictures.
@(private)
block_figure :: proc(l: ^Layout, b: ^document.Block) -> (figure: Block_Figure, ok: bool) {
	if l.pictures == nil || b.figure == 0 || b.as_code {
		return
	}
	record, _ := picture_record(l.pictures, figure_key(b))
	if !record.figure || record.state == .Unknown {
		figure_make(l, extension.block_numbered(b.figure), b, record)
	}
	if record.state != .Sized {
		return
	}
	return {record.id, record.width, record.height}, true
}

// Appends the selected text of `doc` to `out` as UTF-8, as the page shows
// it: a figure that shows as a drawing as the Markdown that makes it, and
// one that failed as its code (`document.Figure_Shown`). A figure of a
// block that was not laid out yet is made here, as its layout would make
// it. The page can have no layout (before the first one, and after a new
// style): a figure is then made with `style`, the one that the next
// layout takes, so a copy shows what that layout will show.
selection_text :: proc(l: ^Layout, doc: ^document.Document, style: base.Style, s: document.Selection, out: ^[dynamic]u8) {
	shown :: proc(data: rawptr, b: ^document.Block) -> bool {
		_, ok := block_figure((^Layout)(data), b)
		return ok
	}
	if l.doc != doc {
		// No layout of `doc`: no records to keep, and fonts of the style.
		begin(l, nil, style, 0)
	}
	document.selection_text(doc, s, out, {shown, l})
}

// Makes the figure of a block, with the fonts and colors of the style.
@(private)
figure_make :: proc(l: ^Layout, maker: ^extension.Block, b: ^document.Block, record: ^Picture) {
	zoom := zoom_of(l)
	measurer := Figure_Measurer{l, context.allocator}
	look := extension.Look {
		measure = {figure_width, &measurer},
		font_size = f32(l.style.body_size) / zoom,
		font_family = text.font_family(l.style.body_font, context.temp_allocator),
		mono_family = text.font_family(l.style.code_font, context.temp_allocator),
		text = l.style.text,
		background = l.style.code_background,
		link = l.style.link,
	}
	made, ok := maker.figure(b.language, string(b.text.bytes), &look, context.allocator)
	delete(record.svg)
	record.figure, record.stale = true, true
	l.pictures.made += 1
	l.pictures.figures_new = true
	record.made = l.pictures.made
	record.svg = made.svg
	record.failures, record.retry_at = 0, {}
	// Markup that the SVG package does not read would be an empty frame
	// for ever: the block shows as code, as for a figure that failed.
	if ok {
		drawing, opened := svg.open(transmute([]u8)made.svg, empty_images = true)
		svg.close(drawing)
		ok = opened
	}
	if !ok || made.width <= 0 || made.height <= 0 {
		delete(record.svg)
		record.svg = ""
		record.state, record.width, record.height = .Failed, 0, 0
		return
	}
	record.state, record.width, record.height = .Sized, made.width, made.height
}

// The wait after the first draw of a figure that gave no pixels; it
// doubles with each one after, to the most.
FIGURE_RETRY_FIRST :: 250 * time.Millisecond
FIGURE_RETRY_MOST :: 8 * time.Second

// True when the owner draws the pixels of a figure at a size (`pixels`)
// and notes the size as asked: when the ones at the renderer are too few
// (`fewer`), or of another look, or a draw before gave none. Not while
// the wait after a draw that gave none runs: a drawing that never gives
// pixels does not cost a draw at each frame.
figure_ask :: proc(record: ^Picture, fewer: bool, pixels: [2]i32, now: time.Tick) -> bool {
	if !record.stale && !fewer {
		return false
	}
	if record.failures > 0 && time.tick_diff(now, record.retry_at) > 0 {
		return false
	}
	record.asked = pixels
	record.stale = false
	return true
}

// A draw of a figure gave no pixels (the system had no memory for them):
// the figure is asked for again after a wait (`figure_ask`). Nothing for
// a draw of a make before, or of a size that a newer ask replaced.
figure_draw_failed :: proc(record: ^Picture, made: u32, pixels: [2]i32, now: time.Tick) {
	if record.made != made || record.asked != pixels {
		return
	}
	record.asked = {}
	record.stale = true
	record.failures = min(record.failures, 254) + 1
	wait := FIGURE_RETRY_FIRST * time.Duration(1 << uint(min(record.failures - 1, 8)))
	record.retry_at = time.tick_add(now, min(wait, FIGURE_RETRY_MOST))
}

// The earliest time at which a figure whose draw gave no pixels is asked
// again (`figure_ask`): nothing changes the page then, so the owner draws
// a frame at that time for it. A figure waits until the first display
// list after its time (`shown_at`, the time of the last one): a failure
// that comes back after its time still gets that frame (its time is then
// `now`), and a figure out of the view does not ask for frames again and
// again (a display list asks only for the ones in the view). None when no
// figure waits.
figures_retry_at :: proc(p: ^Pictures, now, shown_at: time.Tick) -> (at: time.Tick, waits: bool) {
	for _, &record in p.by_address {
		if !record.figure || !record.stale || record.failures == 0 || time.tick_diff(record.retry_at, shown_at) >= 0 {
			continue
		}
		when_ := record.retry_at
		if time.tick_diff(now, when_) < 0 {
			when_ = now
		}
		if !waits || time.tick_diff(when_, at) > 0 {
			at, waits = when_, true
		}
	}
	return
}

// A draw of a figure gave its pixels: the next failure waits the
// shortest time again.
figure_drawn :: proc(record: ^Picture, made: u32) {
	if record.made == made {
		record.failures, record.retry_at = 0, {}
	}
}

// The data of the measurer of a figure: the layout, and the allocator of
// the layout. An extension's library can call the measurer with another
// `context.allocator` (the diagram library gives the arena of its render,
// which it empties after the render), and a size of a font that is new
// goes into the layout's list of fonts, which must not be in that arena.
@(private)
Figure_Measurer :: struct {
	l:         ^Layout,
	allocator: mem.Allocator,
}

// The width of a text of a figure, in the fonts of the page
// (`extension.Measurer`): the data is a `Figure_Measurer`.
@(private)
figure_width :: proc(data: rawptr, s: string, size: f32, style: extension.Text_Styles) -> f32 {
	m := (^Figure_Measurer)(data)
	l := m.l
	context.allocator = m.allocator
	kind: Font_Kind
	switch {
	case .Mono in style:
		kind = .Mono
	case .Bold in style && .Italic in style:
		kind = .Bold_Italic
	case .Bold in style:
		kind = .Bold
	case .Italic in style:
		kind = .Italic
	}
	return text.text_width(s, font(l, kind, size))
}

// True when a figure made with one style is the figure of another one:
// the two give an extension the same look (`extension.Look`: the faces
// of the fonts that it measures with, the size of the text of a page
// with no zoom, the colors). Another zoom alone is the same figure,
// larger: its frame is made again by the layout, and its pixels by the
// owner, which asks for more of them when the frame shows more.
figure_look_same :: proc(a, b: base.Style) -> bool {
	zoom :: proc(s: base.Style) -> f64 {
		return s.zoom > 0 ? s.zoom : 1
	}
	if a.body_size / zoom(a) != b.body_size / zoom(b) || a.text != b.text || a.code_background != b.code_background || a.link != b.link {
		return false
	}
	return text.font_same_face(a.body_font, b.body_font) && text.font_same_face(a.bold_font, b.bold_font) && text.font_same_face(a.code_font, b.code_font)
}

// Forgets how each figure was made: a new style (other fonts, other
// colors) makes each again when a layout meets it. Its pixels show until
// the new ones are there (`Picture.stale`). The owner calls it only for a
// style whose look is another one (`figure_look_same`).
figures_forget :: proc(p: ^Pictures) {
	for _, &record in p.by_address {
		if record.figure {
			record.state = .Unknown
			record.stale = true
		}
	}
}

// Frees the records of the figures that no block of the document has
// now: an edit, a reload, or a new document made other ones, and each
// record holds the text of its block (its key) and its markup. Their
// numbers stay places in `addresses` that a new picture takes
// (`FREE_SLOT`), and go to `gone`: the owner frees their pixels. A
// figure that a block gets again is made again. Nothing to do when no
// figure was made since the last sweep: then none can be left over but
// the ones of blocks that an edit took out, which wait for the next one.
// The owner calls this after a change of the document.
figures_sweep :: proc(p: ^Pictures, doc: ^document.Document, gone: ^[dynamic]u32) {
	if !p.figures_new {
		return
	}
	p.figures_new = false
	for part in doc.parts {
		for &b in document.part_blocks(part) {
			if b.figure == 0 {
				continue
			}
			if record, has := &p.by_address[figure_key(&b)]; has {
				record.kept = true
			}
		}
	}
	for &address, i in p.addresses {
		record, has := &p.by_address[address]
		if !has || !record.figure {
			continue
		}
		if record.kept {
			record.kept = false
			continue
		}
		delete(record.svg)
		delete_key(&p.by_address, address)
		delete(address)
		address = FREE_SLOT
		append(&p.free_ids, u32(i + 1))
		append(gone, u32(i + 1))
	}
}

// Where the frame of a figure and its drawing are, in a width at x and
// from y, in points.
@(private)
figure_frame :: proc(l: ^Layout, figure: Block_Figure, x, y, width: f32) -> (frame, drawing: [4]f32) {
	zoom := zoom_of(l)
	pad := FIGURE_PAD * zoom
	w, h := figure.width * zoom, figure.height * zoom
	// The web page: the frame as wide as the text, and as high as its
	// width gives for the proportions of the drawing, no higher than the
	// drawing with its padding and than its limit.
	high := min(width * h / w, FIGURE_MOST * zoom, h + 2 * pad)
	across := max(min((width - 2 * pad) / w, 1), 0.01)
	// A drawing more than about 16 times wider than high has no room in
	// that frame (its padding is all of it, and the web page draws
	// nothing): here it gets the room that its width gives it.
	if need := min(h * across, FIGURE_MOST * zoom - 2 * pad); high - 2 * pad < need / 2 {
		high = need + 2 * pad
	}
	scale := max(min(across, (high - 2 * pad) / h), 0.01)
	dw, dh := w * scale, h * scale
	return {x, y, width, high}, {x + (width - dw) / 2, y + (high - dh) / 2, dw, dh}
}

// Lays out the figure of a block at x and y in a width: its two
// decorations, and the bars of its quotes. The bottom of its frame.
@(private)
place_figure :: proc(l: ^Layout, b: ^document.Block, figure: Block_Figure, x, y, width: f32) -> f32 {
	frame, drawing := figure_frame(l, figure, x, y, width)
	append(&l.work.decor, Decor{x = drawing[0], y = drawing[1], w = drawing[2], h = drawing[3], picture = figure.id, kind = .Picture})
	line := l.style.text
	line.a = FIGURE_LINE_ALPHA
	zoom := zoom_of(l)
	append(&l.work.decor, Decor{x = frame[0], y = frame[1], w = frame[2], h = frame[3], radius = FIGURE_RADIUS * zoom, edge = line})
	push_quote_bars(l, b, y, frame[3])
	return y + frame[3]
}

// True for the box of a figure: its first decoration is the drawing.
@(private)
is_figure :: proc(part: ^Part, box: Box) -> bool {
	return box.decor_end > box.decor_first && part.decor[box.decor_first].kind == .Picture
}

// The quad of the drawing of a figure, for the display list: a picture,
// with the pixels of the size that it shows at. A box that has no pixels
// yet shows nothing (`show_pictures` of the owner).
@(private)
figure_show :: proc(l: ^Layout, d: Decor, scale: f32, top, origin_y: f64) {
	quad := rect_quad(d.x, d.y, d.w, d.h, {}, 0, scale, top, origin_y)
	quad.kind = .Picture
	append(&l.shown, base.Shown_Picture{d.picture, quad, figure_pixel_size(quad.size)})
}

// The most pixels of the drawing of a figure: 32 MB of them. A figure is
// as wide as the text, and up to `FIGURE_MOST` high, both larger with the
// zoom: on a large display with a zoom, its pixels at the size that it
// shows were more than the memory of all pictures that are not in view
// (`renderer.PICTURES_KEPT`). A larger one is drawn at a smaller scale,
// with its proportions, and shown larger (as an image whose file has
// fewer pixels than its place shows, `Picture.most`).
FIGURE_PIXELS_MOST :: 8 * 1024 * 1024

// The size in pixels of the drawing of a figure that shows at a size in
// pixels: that size, or less over `FIGURE_PIXELS_MOST`.
@(private)
figure_pixel_size :: proc(size: [2]f32) -> [2]i32 {
	w, h := max(size[0], 1), max(size[1], 1)
	if area := w * h; area > FIGURE_PIXELS_MOST {
		scale := math.sqrt(FIGURE_PIXELS_MOST / area)
		w, h = w * scale, h * scale
	}
	return {max(i32(w), 1), max(i32(h), 1)}
}

// The address of a figure at a point of the page: a figure is one thing
// for a caret and a selection, at its start for a point in its upper
// half and at its end for one in its lower half (of the box down to the
// bottom of its frame). False for a point on no figure, and for one in
// the empty lines below the frame, which are lines for a caret as after
// any block.
@(private)
figure_hit :: proc(l: ^Layout, y: f64) -> (at: document.Address, ok: bool) {
	p := first_part_below(l, y)
	if l.doc == nil || p >= len(l.parts) {
		return
	}
	part := &l.parts[p]
	from_top := f32(y - part.top)
	slot := first_box_below(part, from_top)
	if slot >= len(part.boxes) || from_top < part.boxes[slot].top || !is_figure(part, part.boxes[slot]) {
		return
	}
	box := part.boxes[slot]
	frame := part.decor[box.decor_first + 1]
	bottom := frame.y + frame.h
	if from_top >= bottom {
		return
	}
	b := &l.doc.parts[p].blocks[slot]
	at = {block = l.doc.starts[p] + slot}
	if from_top >= (box.top + bottom) / 2 {
		at.byte = len(b.text.bytes)
	}
	return at, true
}

// The place of a caret at a figure: the top of its frame at its start,
// the bottom at its end, in a line of code. A figure is one thing, so an
// address between its two ends (a byte of its code, where the caret was
// while the code showed, or in a window that does not have the keys) has
// no place: a move up or down that left the code finds no line next to
// it (`line_again` of the core), and no caret shows in the drawing.
@(private)
figure_caret :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block, at: document.Address) -> (x, top, height: f32, ok: bool) {
	if at.byte != 0 && at.byte != len(b.text.bytes) {
		return
	}
	frame := part.decor[box.decor_first + 1]
	height = text_line_height(l, b)
	top = at.byte > 0 ? frame.y + frame.h - height : frame.y
	return frame.x, top, height, true
}

// The top of the frame of a block that shows as its figure, on the page,
// and its height. False for each other block, and for one with no
// records.
figure_y :: proc(l: ^Layout, block: int) -> (y: f64, height: f32, ok: bool) {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return
	}
	p, slot := document.locate(l.doc, block)
	part := &l.parts[p]
	if slot >= blocks_done(part) || !is_figure(part, part.boxes[slot]) {
		return
	}
	frame := part.decor[part.boxes[slot].decor_first + 1]
	return part.top + f64(frame.y), frame.h, true
}

// The highlight of a figure that a selection has all of: its frame, in
// the color of the selection, under the drawing.
@(private)
figure_selected :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block, block: int, from, to: document.Address, scale: f32, origin_y: f64, out: ^[dynamic]base.Quad) {
	start, end := document.Address{block = block}, document.Address{block = block, byte = len(b.text.bytes)}
	if document.before(start, from) || document.before(to, end) || !document.before(from, to) {
		return
	}
	frame := part.decor[box.decor_first + 1]
	append(out, rect_quad(frame.x, frame.y, frame.w, frame.h, l.style.selection, frame.radius, scale, part.top, origin_y))
}
