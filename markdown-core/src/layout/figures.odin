package layout

import "../base"
import "../document"
import "../extension"
import "../text"
import "core:fmt"
import "core:mem"
import "core:strings"

// Figures: a fenced code block of a language that an extension draws
// (`extension.claims`, "mermaid") shows as its figure (a diagram) in the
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
// figure that fails shows a message in its place, above its code, in the
// same frame (an error in the text, no text: `Picture_State.Message`), or
// leaves the block a code block (a type of diagram that the extension
// does not draw yet).
//
// The records of a figure are two decorations of its box: the first one
// is the drawing (`Decor.picture`), the second the line of the frame
// (`Decor.ring`). It has no line of text: a caret and a selection take
// it as one thing, at its start or at its end (`figure_hit`). A message
// has the line of the frame first and lines of text (`place_message`):
// its code is code that a caret and a selection are in, as in a code
// block.
//
// The reader can zoom and move the drawing in its frame (`Zoom`), as the
// web page lets them: the frame stays, and the drawing is drawn again at
// the pixels that the frame shows, not made larger from the pixels it
// had.

// The numbers of the web page, in points of a page with no zoom.
FIGURE_PAD :: 16.0 // between the frame and the drawing (`diagramStagePadding`)
FIGURE_MOST :: 720.0 // the most height of a frame
FIGURE_VIEW :: 0.7 // and no more of the height of the view than this
FIGURE_RADIUS :: 15.0 // the corners of the frame
FIGURE_LINE :: 0.5 // the line of the frame
FIGURE_LINE_ALPHA :: 31 // its color: the color of the text, 12 % of it

// A figure that a block has: the number of its picture, and its size in
// points of a page with no zoom. Or a message in its place (`failed`).
@(private)
Block_Figure :: struct {
	id:            u32,
	width, height: f32,
	failed:        bool,
	failure:       extension.Failure,
}

// The text of a message, as the web page has it (`diagramMessageCSS`):
// 0.88 of the size of the body text, in the font of code, with the
// line height of the body text, 12 points above and below and 16 at the
// sides, in the frame of a figure.
MESSAGE_SIZE :: 0.88
MESSAGE_PAD_X :: 16.0
MESSAGE_PAD_Y :: 12.0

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

// True for a block that an extension draws: a figure, or its code at
// the caret, or a figure that failed.
@(private)
figure_code :: proc(b: ^document.Block) -> bool {
	if b.kind != .Code || !b.fenced {
		return false
	}
	_, claimed := extension.claims(b.language)
	return claimed
}

// The figure of a block, made when it has none yet. False for a block
// that shows as code: no code block of a language that an extension
// draws, its code at the caret, a figure that the extension does not
// draw, and a layout with no pictures.
@(private)
block_figure :: proc(l: ^Layout, b: ^document.Block) -> (figure: Block_Figure, ok: bool) {
	if l.pictures == nil || b.kind != .Code || !b.fenced || b.as_code {
		return
	}
	maker := extension.claims(b.language) or_return
	record, _ := picture_record(l.pictures, figure_key(b))
	if !record.figure || record.state == .Unknown {
		figure_make(l, maker, b, record)
	}
	#partial switch record.state {
	case .Sized:
		return {id = record.id, width = record.width, height = record.height}, true
	case .Message:
		return {id = record.id, failed = true, failure = record.failure}, true
	}
	return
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
	made, result := maker.figure(b.language, string(b.text.bytes), &look, context.allocator)
	delete(record.svg)
	record.figure, record.stale = true, true
	record.made += 1
	record.svg = made.svg
	record.failure = {}
	if result != .Drawn || made.width <= 0 || made.height <= 0 {
		delete(record.svg)
		record.svg = ""
		record.state, record.width, record.height = .Failed, 0, 0
		if result == .Failed {
			record.state, record.failure = .Message, made.failure
		}
		return
	}
	record.state, record.width, record.height = .Sized, made.width, made.height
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

// Forgets how each figure was made: a new style (other fonts, other
// colors, another zoom) makes each again when a layout meets it. Its
// pixels show until the new ones are there (`Picture.stale`).
figures_forget :: proc(p: ^Pictures) {
	for _, &record in p.by_address {
		if record.figure {
			record.state = .Unknown
			record.stale = true
		}
	}
}

// The height that the view gives a frame at most: the web page has
// `min(70vh, 720px)`. With no height of the view (a layout that no view
// shows), only the fixed limit.
@(private)
figure_most :: proc(l: ^Layout) -> f32 {
	most := FIGURE_MOST * zoom_of(l)
	if l.view_height > 0 {
		most = min(most, FIGURE_VIEW * l.view_height)
	}
	return most
}

// Where the frame of a figure and its drawing are, in a width at x and
// from y, in points.
@(private)
figure_frame :: proc(l: ^Layout, figure: Block_Figure, x, y, width: f32) -> (frame, drawing: [4]f32) {
	zoom := zoom_of(l)
	pad := FIGURE_PAD * zoom
	w, h := figure.width * zoom, figure.height * zoom
	most := figure_most(l)
	// The web page: the frame as wide as the text, and as high as its
	// width gives for the proportions of the drawing, no higher than the
	// drawing with its padding and than its limit (of the view, and
	// fixed). The drawing fits in the frame less its padding, in the
	// middle, never larger than its size.
	high := min(width * h / w, most, h + 2 * pad)
	across := max(min((width - 2 * pad) / w, 1), 0.01)
	// One difference, on purpose (the maintainer's choice): a drawing
	// more than about 16 times wider than high has no room in that frame
	// (its padding is all of it, and the web page draws it a few points
	// high, which no one can read). Here it gets the room that its width
	// gives it.
	if need := min(h * across, most - 2 * pad); high - 2 * pad < need / 2 {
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
	append(&l.work.decor, Decor{x = drawing[0], y = drawing[1], w = drawing[2], h = drawing[3], picture = figure.id})
	line := l.style.text
	line.a = FIGURE_LINE_ALPHA
	zoom := zoom_of(l)
	append(&l.work.decor, Decor{x = frame[0], y = frame[1], w = frame[2], h = frame[3], color = line, radius = FIGURE_RADIUS * zoom, ring = FIGURE_LINE * zoom})
	push_quote_bars(l, b, y, frame[3])
	return y + frame[3]
}

// The look of the text of the message of a figure and of its code. The
// message of no text has the color of secondary text, as in the web
// page, and so does text in a quote (`Text_Look.quote`).
@(private)
message_look :: proc(l: ^Layout, b: ^document.Block, figure: Block_Figure) -> Text_Look {
	size := MESSAGE_SIZE * l.m.body
	return {size = size, line_height = size * l.m.line_height, mono = true, quote = b.quote_depth > 0 || figure.failure.kind == .Empty}
}

// The start of the box of a message: the line of the frame, which grows
// with the lines (`message_grow`), and the bars of its quotes.
@(private)
message_begin :: proc(l: ^Layout, b: ^document.Block, x, width: f32) {
	line := l.style.text
	line.a = FIGURE_LINE_ALPHA
	zoom := zoom_of(l)
	append(&l.work.decor, Decor{x = x, y = l.y, w = width, color = line, radius = FIGURE_RADIUS * zoom, ring = FIGURE_LINE * zoom})
	push_quote_bars(l, b, l.y, 0)
}

// Lays out the message of a figure that failed and the code of its
// block, as the web page shows them: the message, an empty line, and the
// code with no empty lines at its end (none for a block with no text).
// Down to `until`, as the lines of a code block: true at the end of the
// block. The frame and the bars of its quotes are as high as the lines.
@(private)
place_message :: proc(l: ^Layout, b: ^document.Block, slot: int, figure: Block_Figure, x, width, until: f32) -> bool {
	zoom := zoom_of(l)
	pad_x, pad_y := MESSAGE_PAD_X * zoom, MESSAGE_PAD_Y * zoom
	look := message_look(l, b, figure)
	code := len(strings.trim_right_space(string(b.text.bytes)))
	box := l.work.boxes[slot]
	if l.code_offset == 0 {
		l.y += pad_y
		// The message is a text of no source, as the number of a list
		// item is (`Para.src` nil): no caret and no selection is in it.
		message := len(figure_message(l, b))
		append(&l.work.paras, Para{block = slot, len = message, look = look})
		para := len(l.work.paras) - 1
		shape_para(l, l.open, &l.work.paras[para])
		l.y = place_para(l, para, x + pad_x, l.y, width - 2 * pad_x)
		if code > 0 {
			l.y += look.line_height
		}
	}
	finished := code == 0 || place_code(l, b, x, width, until, look, pad_x, 0, code, false)
	bottom := l.y + (finished ? pad_y : 0)
	for &d in l.work.decor[box.decor_first:][:1 + b.quote_depth] {
		d.h = bottom - box.top
	}
	if finished {
		l.y = bottom
	}
	return finished
}

// The text of the message of a figure that failed, in the words of the
// host (`Layout.words`). Working memory.
@(private)
figure_message :: proc(l: ^Layout, b: ^document.Block) -> string {
	failure: extension.Failure
	if record, has := l.pictures.by_address[figure_key(b)]; has {
		failure = record.failure
	}
	words := l.words != nil ? l.words : &DEFAULT_WORDS
	return extension.message(words, failure)
}

@(private)
DEFAULT_WORDS := extension.MESSAGES

// The shaped text of the message of a figure (`place_message`).
@(private)
shape_message :: proc(l: ^Layout, part: int, para: ^Para) {
	label := figure_message(l, &l.doc.parts[part].blocks[para.block])
	runs := [1]text.Run{{start = 0, end = len(label), font = font(l, .Mono, para.size)}}
	para.handle = text.paragraph_create(label, runs[:])
}

// True for the box of a figure: its first decoration is the drawing.
@(private)
is_figure :: proc(part: ^Part, box: Box) -> bool {
	return box.decor_end > box.decor_first && part.decor[box.decor_first].picture != 0
}

// True for the box of the message of a figure that failed: its first
// decoration is the line of its frame (`message_begin`), which the card
// of a code block does not have.
is_message :: proc(part: ^Part, box: Box) -> bool {
	return box.decor_end > box.decor_first && part.decor[box.decor_first].picture == 0 && part.decor[box.decor_first].ring > 0
}

// The quad of the drawing of a figure, for the display list: a picture,
// with the pixels of the size that it shows at. A box that has no pixels
// yet shows nothing (`show_pictures` of the owner). A figure that the
// reader zoomed or moved is a picture of all of its frame (`zoom_show`).
@(private)
figure_show :: proc(l: ^Layout, d, frame: Decor, block: int, scale: f32, top, origin_y: f64) {
	if l.zooms != nil {
		if z, has := &l.zooms.by_block[block]; has && !zoom_none(z^) {
			zoom_show(l, z, d, frame, scale, top, origin_y)
			return
		}
	}
	quad := rect_quad(d.x, d.y, d.w, d.h, {}, 0, scale, top, origin_y)
	quad.kind = .Picture
	append(&l.shown, base.Shown_Picture{d.picture, quad, {i32(quad.size[0]), i32(quad.size[1])}})
}

// Zoom and move: the web page lets the reader make the drawing of a
// figure larger and smaller in its frame (the buttons, Command or
// Control with the wheel, a pinch, a double click) and move it (a drag),
// and keeps that for the figure (`attachZoom` in the app's
// `MarkdownHTML+Mermaid.swift`). The frame stays as it is, and what is
// out of it does not show.
//
// The state of one figure: the drawing as the frame shows it with no
// zoom, `scale` times larger from the top left of the frame, and then
// moved by `x` and `y`, in points of a page with no zoom (the web page
// keeps CSS pixels). The owner keeps it for each block by its number
// (`Zooms`); a change of the document moves the numbers
// (`zooms_moved`), and a block that changed loses its state, as a figure
// of the web page that is drawn again.
Zoom :: struct {
	scale: f32, // 1: as the frame shows it
	x, y:  f32,
	// The size of the frame that x and y are of (a page with no zoom):
	// at a scale of 1 or less the drawing stays in the middle of a frame
	// that gets another size, as the web page keeps it (`cacheRect`).
	frame: [2]f32,
	// The picture of all of the frame with the drawing at this zoom, a
	// picture of its own: the pixels of the frame are drawn again for
	// each zoom and move, at the size that the frame shows (`zoom_show`).
	id:    u32,
}

Zooms :: struct {
	by_block: map[int]Zoom,
	made:     int, // how many pictures of zooms were made, for their keys
}

zooms_destroy :: proc(z: ^Zooms) {
	delete(z.by_block)
	z^ = {}
}

// The limits of the web page, and its steps.
ZOOM_LEAST :: 0.25
ZOOM_MOST :: 8.0
ZOOM_IN :: 1.25 // a press of the button
ZOOM_OUT :: 0.8

// True for a zoom that shows the drawing as the frame does with none.
@(private)
zoom_none :: proc(z: Zoom) -> bool {
	return z.scale == 1 && z.x == 0 && z.y == 0
}

// After a change of the document: each zoom of a block that the change
// did not reach is at the new number of its block; the others go.
zooms_moved :: proc(z: ^Zooms, change: document.Change) {
	if z == nil || len(z.by_block) == 0 {
		return
	}
	kept := make([dynamic]struct {
			block: int,
			zoom:  Zoom,
		}, 0, len(z.by_block), context.temp_allocator)
	for block, zoom in z.by_block {
		if block < change.first {
			append(&kept, struct {
					block: int,
					zoom:  Zoom,
				}{block, zoom})
		} else if block >= change.first + change.removed {
			append(&kept, struct {
					block: int,
					zoom:  Zoom,
				}{block + change.added - change.removed, zoom})
		}
	}
	clear(&z.by_block)
	for k in kept {
		z.by_block[k.block] = k.zoom
	}
}

// The frame of the figure of a block and its drawing, laid out for it,
// in points; y counts from the top of the page. False for a block that
// is no figure that shows its drawing.
figure_place :: proc(l: ^Layout, block: int, lay := true) -> (frame, drawing: [4]f64, ok: bool) {
	if l.doc == nil || block < 0 || block >= l.doc.count {
		return
	}
	if lay {
		lay_out_block(l, block)
	}
	p, slot := document.locate(l.doc, block)
	part := &l.parts[p]
	if slot >= len(part.boxes) || !is_figure(part, part.boxes[slot]) {
		return
	}
	box := part.boxes[slot]
	f, d := part.decor[box.decor_first + 1], part.decor[box.decor_first]
	return {f64(f.x), part.top + f64(f.y), f64(f.w), f64(f.h)}, {f64(d.x), part.top + f64(d.y), f64(d.w), f64(d.h)}, true
}

// The figure of the drawing at a point of the page: its block. False for
// a point on no figure that shows its drawing (a message is text).
figure_at :: proc(l: ^Layout, x: f32, y: f64) -> (block: int, ok: bool) {
	at := figure_hit(l, y) or_return
	// Its box is there: no layout, which this call must not make (the
	// pointer asks it for each move).
	frame, _ := figure_place(l, at.block, false) or_return
	if f64(x) < frame[0] || f64(x) >= frame[0] + frame[2] {
		return
	}
	return at.block, true
}

// The zoom of the figure of a block, with the size of its frame now: a
// drawing at a scale of 1 or less stays in the middle of a frame of
// another size, and one that the reader moved keeps that move.
@(private)
zoom_of_block :: proc(l: ^Layout, block: int, frame: [4]f64) -> Zoom {
	z := Zoom{scale = 1}
	if l.zooms != nil {
		z = l.zooms.by_block[block] or_else z
	}
	page := f64(zoom_of(l))
	size := [2]f32{f32(frame[2] / page), f32(frame[3] / page)}
	if z.frame != size {
		if z.frame != {} && z.scale < 1 {
			z.x += (size[0] - z.frame[0]) * (1 - z.scale) / 2
			z.y += (size[1] - z.frame[1]) * (1 - z.scale) / 2
		}
		z.frame = size
	}
	return z
}

@(private)
zoom_keep :: proc(l: ^Layout, block: int, z: Zoom) {
	if zoom_none(z) {
		delete_key(&l.zooms.by_block, block)
		return
	}
	z := z
	if z.id == 0 {
		l.zooms.made += 1
		record, _ := picture_record(l.pictures, fmt.tprintf("\x00zoom\x00%d", l.zooms.made))
		record.figure, record.state = true, .Sized
		z.id = record.id
	}
	l.zooms.by_block[block] = z
}

// Makes the drawing of the figure of a block `factor` times larger (or
// smaller) at a point of the page, within the limits, as the web page
// does (`zoomAt`): the point stays where it is, and a drawing at a scale
// of 1 or less is in the middle of its frame. True when the zoom changed.
figure_zoom :: proc(l: ^Layout, block: int, factor: f32, x: f32, y: f64) -> bool {
	if l.zooms == nil || l.pictures == nil {
		return false
	}
	frame, _ := figure_place(l, block) or_return
	z := zoom_of_block(l, block, frame)
	next := clamp(z.scale * factor, ZOOM_LEAST, ZOOM_MOST)
	if next == z.scale {
		return false
	}
	page := f64(zoom_of(l))
	px, py := f32((f64(x) - frame[0]) / page), f32((y - frame[1]) / page)
	ratio := next / z.scale
	z.x = px - (px - z.x) * ratio
	z.y = py - (py - z.y) * ratio
	z.scale = next
	if z.scale <= 1.001 {
		z.x = z.frame[0] * (1 - z.scale) / 2
		z.y = z.frame[1] * (1 - z.scale) / 2
	}
	zoom_keep(l, block, z)
	return true
}

// Moves the drawing of the figure of a block by a distance in points of
// the page, as a drag does on the web page (with no limit). True when it
// moved.
figure_pan :: proc(l: ^Layout, block: int, dx, dy: f32) -> bool {
	if l.zooms == nil || l.pictures == nil || (dx == 0 && dy == 0) {
		return false
	}
	frame, _ := figure_place(l, block) or_return
	z := zoom_of_block(l, block, frame)
	page := zoom_of(l)
	z.x += dx / page
	z.y += dy / page
	zoom_keep(l, block, z)
	return true
}

// The drawing of the figure of a block as the frame shows it with no
// zoom. True when it had a zoom or a move.
figure_unzoom :: proc(l: ^Layout, block: int) -> bool {
	if l.zooms == nil {
		return false
	}
	_, had := l.zooms.by_block[block]
	delete_key(&l.zooms.by_block, block)
	return had
}

// The zoom of the figure of a block, in percent as the web page writes
// it (`Math.round(scale * 100)`).
figure_percent :: proc(l: ^Layout, block: int) -> int {
	if l.zooms == nil {
		return 100
	}
	z := l.zooms.by_block[block] or_else Zoom{scale = 1}
	return int(z.scale * 100 + 0.5)
}

// The quad of a figure with a zoom: all of its frame, with the round
// corners of the frame, so what is out of it does not show. Its picture
// is the drawing of the part of the drawing that the frame shows
// (`Picture.view`, in parts of the view box of the drawing), made again
// for each other part: sharp at each zoom.
@(private)
zoom_show :: proc(l: ^Layout, z: ^Zoom, d, frame: Decor, scale: f32, top, origin_y: f64) {
	page := zoom_of(l)
	size := [2]f32{frame.w / page, frame.h / page}
	if z.frame != size {
		if z.frame != {} && z.scale < 1 {
			z.x += (size[0] - z.frame[0]) * (1 - z.scale) / 2
			z.y += (size[1] - z.frame[1]) * (1 - z.scale) / 2
		}
		z.frame = size
	}
	// The drawing with the zoom, from the top left of the frame.
	zx := z.x * page + z.scale * (d.x - frame.x)
	zy := z.y * page + z.scale * (d.y - frame.y)
	zw, zh := z.scale * d.w, z.scale * d.h
	view := [4]f32{-zx / zw, -zy / zh, frame.w / zw, frame.h / zh}
	record := picture_numbered(l.pictures, z.id)
	if record.view != view || record.source != d.picture {
		record.view, record.source = view, d.picture
		record.made += 1
		record.stale = true
	}
	quad := rect_quad(frame.x, frame.y, frame.w, frame.h, {}, FIGURE_RADIUS * page, scale, top, origin_y)
	quad.kind = .Picture
	append(&l.shown, base.Shown_Picture{z.id, quad, {i32(quad.size[0]), i32(quad.size[1])}})
}

// The address of a figure at a point of the page: a figure is one thing
// for a caret and a selection, at its start for a point in its upper
// half and at its end for one in its lower half. False for a point on no
// figure.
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
	b := &l.doc.parts[p].blocks[slot]
	at = {block = l.doc.starts[p] + slot}
	if from_top >= (box.top + box.bottom) / 2 {
		at.byte = len(b.text.bytes)
	}
	return at, true
}

// The place of a caret at a figure (in a window that does not have the
// keys, where its code does not show): the top of its frame at its
// start, the bottom at its end, in a line of code.
@(private)
figure_caret :: proc(l: ^Layout, part: ^Part, box: Box, b: ^document.Block, at: document.Address) -> (x, top, height: f32) {
	frame := part.decor[box.decor_first + 1]
	height = text_line_height(l, b)
	top = at.byte > 0 ? frame.y + frame.h - height : frame.y
	return frame.x, top, height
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

// A new height of the view: each figure whose frame gets another height
// with it (`figure_most`) is laid out again, in one pass of the document.
// True when one was; the caller puts the reader's place back, as after a
// change of the document. A figure that is lower than the limit of the
// view before and after it keeps its records.
figures_refit :: proc(l: ^Layout, height: f32) -> (changed: bool) {
	before := l.view_height
	l.view_height = height
	if before == height || l.doc == nil || l.pictures == nil {
		return
	}
	for part, p in l.doc.parts {
		for &b, slot in document.part_blocks(part) {
			if !figure_code(&b) {
				continue
			}
			figure, ok := block_figure(l, &b)
			if !ok || figure.failed {
				continue
			}
			x := l.column_x + list_x(l, &b) + f32(b.quote_depth) * l.m.quote_indent
			width := l.column - (x - l.column_x)
			l.view_height = before
			old, _ := figure_frame(l, figure, x, 0, width)
			l.view_height = height
			new, _ := figure_frame(l, figure, x, 0, width)
			if old[3] != new[3] {
				remake_blocks(l, p, slot, 1)
				changed = true
			}
		}
	}
	if changed {
		sum_tops(l)
	}
	return
}

// The markup of the figure of a block (its SVG, with the colors of the
// look), for a window of its own. Empty for a block with no figure.
figure_markup :: proc(l: ^Layout, block: int) -> string {
	if l.doc == nil || l.pictures == nil || block < 0 || block >= l.doc.count {
		return ""
	}
	b := document.block_at(l.doc, block)
	if !figure_code(b) {
		return ""
	}
	record, has := l.pictures.by_address[figure_key(b)]
	return has && record.state == .Sized ? record.svg : ""
}
