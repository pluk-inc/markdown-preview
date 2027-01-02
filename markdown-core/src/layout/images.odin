package layout

import "../base"
import "../document"
import "../extension"
import "../text"
import "core:math"
import "core:strings"
import "core:time"

// Images: an image of the document is one character of the text of its
// block (`document.OBJECT`), and the layout gives that character the
// room of the picture in its line, as the text system gives a letter its
// room. So an image stands between words, images stand in a row, and a
// paragraph with only an image is the same case. A line with an image
// can be higher than the lines of its paragraph (`Line.height`).
//
// The layout keeps no record of an image: the place of one is the place
// of its character in its line, and its size comes from what the owner
// knows of its picture (`Pictures`) each time. A picture that gets
// another size makes the blocks with it again (`pictures_apply`).
//
// The pixels of a picture are with the renderer, and the layout knows
// nothing of them. The display list has a quad for each picture with a
// size that the view is near, with the pixels that it shows at
// (`Layout.shown`): the owner asks the host for those, so a large photo
// in a narrow column costs the memory of what shows, and draws a box
// for a picture that has no pixels yet.

// What is known of the picture of an image.
Picture_State :: enum u8 {
	Unknown, // nothing yet: the host was asked, or will be
	Sized, // its size is known
	Failed, // there is no picture for its address
	// Of a figure: it failed, and a message is in its place
	// (`Picture.failure`, figures.odin).
	Message,
}

Picture :: struct {
	state:         Picture_State,
	// Its own size, in points of a page with no zoom.
	width, height: f32,
	// How many pixels its file has across: more are not asked for. 0
	// for a picture that has as many as are asked for (a drawing of
	// lines and curves).
	most:          i32,
	// Its number for the renderer, from 1: the place of its address in
	// `Pictures.addresses`.
	id:            u32,
	// Its size or its state is another one than the blocks with it were
	// laid out with (`pictures_apply`).
	changed:       bool,
	// The size in px of the pixels that the host was asked for last; 0
	// for none. The owner's: the layout does not read it.
	asked:         [2]i32,
	// Of a figure that an extension made (figures.odin): the core makes
	// its pixels, and the host is never asked. Its markup, memory of the
	// pictures; the number of the make of its markup (`Pictures.made`),
	// so that pixels of a markup before are not taken
	// (`mdcore_draw_figures`); and that the pixels at the renderer are of
	// another look (a theme before), or that a draw of them gave none,
	// and are made again, while what there is shows until then.
	figure:        bool,
	stale:         bool,
	made:          u32,
	svg:           string,
	failure:       extension.Failure, // of a figure that is a message
	// Of the picture of a figure with a zoom (`zoom_show`): the figure
	// whose markup it draws, the part of its view box that the frame
	// shows now (x, y, width, height, in parts of the view box), and the
	// part that the pixels at the renderer show (`figure_drawn`), which
	// is a view before while a draw is slower than the steps of a drag.
	source:        u32,
	view:          [4]f32,
	drawn:         [4]f32,
	// Of a figure: the draws of its markup in a row that gave no pixels,
	// and the time before which it is not drawn again
	// (`figure_draw_failed`).
	failures:      u8,
	retry_at:      time.Tick,
	// A block or zoom still uses the picture during a sweep.
	kept:          bool,
}

// What the host is asked for: the picture of an address. With a size in
// px, its pixels at that size; with none, its size.
Wanted :: struct {
	address: string, // a key of `Pictures.by_address`
	pixels:  [2]i32,
}

// The pictures of the images of a document, by the address that the
// image has in the source. Two images with one address are one picture.
// The owner of a layout keeps them: they stay for a new layout (another
// width, another style) and for a document that changed.
Pictures :: struct {
	by_address: map[string]Picture, // the keys are memory of this record
	addresses:  [dynamic]string, // the keys, in the order of their numbers
	// What the host was not asked for yet, in the order that a layout
	// and the owner met it.
	wanted:     [dynamic]Wanted,
	removed:    [dynamic]string,
	// The numbers of pictures whose records went (`pictures_sweep`): their
	// place in `addresses` is `FREE_SLOT`, and a new picture takes one.
	free_ids:   [dynamic]u32,
	// How many times a figure was made, for the life of the owner: each
	// make takes the next number (`Picture.made`). Never less, also when
	// the pictures are forgotten (`pictures_clear`) and a number of a
	// picture is another one's: pixels of a markup that a draw took
	// before that are of no record then.
	made:       u32,
	// A figure was made since the last `pictures_sweep`.
	figures_new: bool,
	// The numbers of pictures whose records went
	// (`picture_free`): the owner frees their pixels, and empties this.
	gone:       [dynamic]u32,
}

// The address of a number whose picture went (`pictures_sweep`): a key of
// no record, as no address of an image starts with a zero byte and the
// key of a figure has its language after it.
@(private)
FREE_SLOT :: "\x00"

pictures_destroy :: proc(p: ^Pictures) {
	for address in p.addresses {
		if address != FREE_SLOT {
			delete(address)
		}
	}
	for _, record in p.by_address {
		delete(record.svg)
	}
	delete(p.by_address)
	delete(p.addresses)
	delete(p.wanted)
	for address in p.removed {
		delete(address)
	}
	delete(p.removed)
	delete(p.free_ids)
	delete(p.gone)
	p^ = {}
}

// Forgets each picture, but how many figures were made (`Pictures.made`).
pictures_clear :: proc(p: ^Pictures) {
	made := p.made
	pictures_destroy(p)
	p.made = made
}

// The record of the picture of an address, made when it is not there.
// The record stays at its address until the next one is made.
picture_record :: proc(p: ^Pictures, address: string) -> (record: ^Picture, fresh: bool) {
	if known, has := &p.by_address[address]; has {
		return known, false
	}
	key := strings.clone(address)
	id: u32
	if len(p.free_ids) > 0 {
		id = pop(&p.free_ids)
		p.addresses[id - 1] = key
	} else {
		append(&p.addresses, key)
		id = u32(len(p.addresses))
	}
	p.by_address[key] = {id = id}
	return &p.by_address[key], true
}

// The record of the picture with a number. Nil for a number of no
// picture: one whose record went, and one of pictures that were
// forgotten.
picture_numbered :: proc(p: ^Pictures, id: u32) -> ^Picture {
	if id == 0 || int(id) > len(p.addresses) {
		return nil
	}
	record, has := &p.by_address[p.addresses[id - 1]]
	return has ? record : nil
}

// Asks the host for the pixels of a picture at a size, or with no size
// for its size.
picture_want :: proc(p: ^Pictures, record: ^Picture, pixels: [2]i32 = {}) {
	append(&p.wanted, Wanted{p.addresses[record.id - 1], pixels})
}

@(private)
keep_images :: proc(p: ^Pictures, doc: ^document.Document, b: ^document.Block) {
	for &t in document.block_texts(b) {
		for span in t.spans {
			target, ok := document.image_target(doc, span)
			if !ok || target.math != .None {
				continue
			}
			if record, has := &p.by_address[target.address]; has {
				record.kept = true
			}
			if record, has := &p.by_address[target.dark]; target.dark != "" && has {
				record.kept = true
			}
		}
	}
}

// The address of the picture that the page shows for an image: on a
// dark page the dark one of a "<picture>", if it has one.
image_address :: proc(l: ^Layout, target: document.Target) -> string {
	return l.style.dark && target.dark != "" ? target.dark : target.address
}

// The picture of the image of a span. An address that the layout meets
// for the first time goes to the list for the host. Nil with no
// pictures, and for a span with no image.
@(private)
image_picture :: proc(l: ^Layout, span: document.Span) -> ^Picture {
	target, has := document.image_target(l.doc, span)
	// A formula is an object with no picture: its LaTeX is no address
	// to ask the host for.
	if l.pictures == nil || !has || target.math != .None {
		return nil
	}
	record, fresh := picture_record(l.pictures, image_address(l, target))
	if fresh {
		picture_want(l.pictures, record)
	}
	return record
}

// What is known of the picture of the image of a span, with no record
// made for one that the layout did not meet. Nil for none.
@(private)
image_known :: proc(l: ^Layout, span: document.Span) -> ^Picture {
	target, has := document.image_target(l.doc, span)
	if l.pictures == nil || !has {
		return nil
	}
	record, _ := &l.pictures.by_address[image_address(l, target)]
	return record
}

// Sets the size of the picture of an address, or that it has none. True
// when that is other than before: the blocks with the picture have
// another layout then, which `pictures_apply` gives them.
picture_set :: proc(p: ^Pictures, address: string, state: Picture_State, width: f32 = 0, height: f32 = 0, most: i32 = 0) -> bool {
	record, _ := picture_record(p, address)
	if record.state == state && record.width == width && record.height == height && record.most == most {
		return false
	}
	record.state, record.width, record.height, record.most = state, width, height, most
	record.changed = true
	return true
}

// Makes the blocks with images again: all of them, or the ones with a
// picture that changed. A block with no records gets another estimate.
@(private)
remake_pictured :: proc(l: ^Layout, all: bool) -> (changed: bool) {
	if l.doc == nil {
		return
	}
	for part, p in l.doc.parts {
		for &b, slot in document.part_blocks(part) {
			// All: also a figure, whose picture was one of the pictures.
			if (b.pictured && (all || block_picture_changed(l, &b))) || (all && b.figure != 0) {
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

@(private)
block_picture_changed :: proc(l: ^Layout, b: ^document.Block) -> bool {
	for &t in document.block_texts(b) {
		for span in t.spans {
			if target, has := document.image_target(l.doc, span); has && document.is_object(span) {
				if record, known := l.pictures.by_address[image_address(l, target)]; known && record.changed {
					return true
				}
			}
		}
	}
	return false
}

// After `picture_set` for one picture or many: each block with a picture
// that changed is made again, in one pass of the document. True when a
// block was. The caller puts the reader's place back, as after a change
// of the document.
pictures_apply :: proc(l: ^Layout) -> (changed: bool) {
	if l.pictures == nil {
		return
	}
	changed = remake_pictured(l, false)
	for _, &record in l.pictures.by_address {
		record.changed = false
	}
	return
}

// Forgets each picture: the addresses are of other files now (a document
// of another folder). The blocks with images are made again, and the
// layout asks for each picture again as it meets it. True when a block
// was made again.
pictures_forget :: proc(l: ^Layout) -> bool {
	if l.pictures == nil {
		return false
	}
	pictures_clear(l.pictures)
	return remake_pictured(l, true)
}

IMAGE_RADIUS :: 8.0 // the corners of a picture, as the web renderer has them (`img`)
IMAGE_ROUND_FROM :: 64.0
IMAGE_NO_LIMIT :: 1e6
// The side of the box that stands for a picture with no size yet, and
// for one that failed, in sizes of the text around it.
IMAGE_EMPTY :: 1.0

// The size of an image in a paragraph, in points: the size of its
// picture, not wider than the room of the paragraph, with the same
// proportions. `known`: the picture has a size.
// `asked`: the size that the tag of an image of raw HTML asks for
// (`image_asked`); with a width or a height only, the other one keeps
// the proportions of the picture.
@(private)
image_size :: proc(l: ^Layout, look: Text_Look, record: ^Picture, asked: Asked = {}) -> (width, height: f32, known: bool) {
	limit := look.limit > 0 ? look.limit : l.column
	// The sizes of a picture and of its tag are of a page with no zoom:
	// the zoom makes them larger with the text, as the page zoom of the
	// web view does, and as paper at the size of its print does.
	zoom := zoom_of(l)
	wide := asked.width_part > 0 ? asked.width_part * limit : asked.width * zoom
	asked_high := asked.height * zoom
	known = record != nil && record.state == .Sized && record.width > 0 && record.height > 0
	switch {
	case !known && wide > 0 && asked_high > 0:
		// With the two sizes from its tag, the place of a picture is
		// right before its picture is there.
		width, height = wide, asked_high
	case !known:
		side := math.round(IMAGE_EMPTY * look.size)
		return side, side, false
	case wide > 0 && asked_high > 0:
		width, height = wide, asked_high
	case wide > 0:
		width, height = wide, record.height * wide / record.width
	case asked_high > 0:
		width, height = record.width * asked_high / record.height, asked_high
	case:
		width, height = record.width * zoom, record.height * zoom
	}
	if width > limit {
		height *= limit / width
		width = limit
	}
	// Paper: no higher than a page, which a picture cannot go past
	// (`paper_height`).
	if page := paper_height(l); page > 0 && height > page && look.limit < IMAGE_NO_LIMIT {
		width *= page / height
		height = page
	}
	return width, max(height, 1), known
}

// The size that the tag of an image of raw HTML asks for: in points, 0
// for none, and its width as a part of the width of the text, 0 for
// none.
@(private)
Asked :: struct {
	width, height: f32,
	width_part:    f32,
}

// What the tag of the image of a span asks for; nothing for an image of
// Markdown.
@(private)
image_asked :: proc(l: ^Layout, span: document.Span) -> Asked {
	target, _ := document.image_target(l.doc, span)
	return {target.width, target.height, target.width_part}
}

// The room of the object of a span in its line: of a formula or of an
// image.
@(private)
object_room :: proc(l: ^Layout, look: Text_Look, span: document.Span) -> text.Object {
	if target, is_formula := document.formula_target(l.doc, span); is_formula {
		return formula_room(l, look, target)
	}
	room, _ := image_room(l, look, image_picture(l, span), image_asked(l, span))
	return room
}

// The room of an image in its line. Its middle is at the middle of the
// small letters of the text around it, as the web renderer has an image
// in a paragraph (`vertical-align: middle`).
@(private)
image_room :: proc(l: ^Layout, look: Text_Look, record: ^Picture, asked: Asked = {}) -> (room: text.Object, known: bool) {
	width, height: f32
	width, height, known = image_size(l, look, record, asked)
	if look.release == .Shipped {
		return avatar_room(l, look), known
	}
	_, _, x_height := text.font_metrics(font(l, .Regular, look.size))
	below := max(height / 2 - x_height / 2, 0)
	return {width, height - below, below}, known
}

// The quad of an image whose room starts at `x` on a line with its
// baseline at `baseline`, in points from the top of its part: for a
// picture with a size, a picture of the display list (`Layout.shown`),
// with the pixels of the size that it shows at and not more than its
// file has; for each other one, a box in `rects`.
@(private)
image_show :: proc(l: ^Layout, look: Text_Look, span: document.Span, x, baseline: f32, scale: f32, top, origin_y: f64, rects: ^[dynamic]base.Quad) {
	record, room, high, radius, known := image_box(l, look, span)
	quad := rect_quad(x, baseline - room.ascent, room.width, high, l.style.code_background, radius, scale, top, origin_y)
	if !known {
		append(rects, quad)
		return
	}
	// The pixels have the proportions of the picture. A tag of raw HTML
	// with a width and a height can show it in other proportions: then
	// enough pixels for the side that is larger in the picture.
	across := room.width
	if by_height := high * record.width / record.height; by_height > across + 0.5 {
		across = by_height
	}
	wide := i32(math.ceil(across * scale))
	if record.most > 0 {
		wide = min(wide, record.most)
	}
	quad.kind = .Picture
	append(&l.shown, base.Shown_Picture{record.id, quad, {wide, max(i32(math.round(f32(wide) * record.height / record.width)), 1)}, look.release == .Shipped ? avatar_view(record.width, record.height) : base.ALL_PIXELS})
}

// Where the top of a line of text of a paragraph with no picture is
// whose text stands on the same line as the text of a line that a
// picture made higher: what is placed from the top of a line of text
// (the decorations of the text, the mark of a list item) is placed
// from there.
@(private)
text_top :: proc(l: ^Layout, para: ^Para, line: text.Line, top, height: f32) -> f32 {
	if height <= para.line_height {
		return top
	}
	ascent, descent, _ := text.font_metrics(font(l, .Regular, para.size))
	return line_baseline(top, height, line.ascent, line.descent) - line_baseline(0, para.line_height, ascent, descent)
}

// After the text of a list item was placed: with a first line that a
// picture made higher, the number or the check box of the item goes
// down with the text of that line. (The circle of a bullet is placed
// from the line of the text when it is drawn.) `first_line`: the lines
// of the box from there are of the text.
@(private)
settle_marker :: proc(l: ^Layout, slot, first_line: int) {
	work := &l.work
	box := work.boxes[slot]
	if first_line >= len(work.lines) {
		return
	}
	first := work.lines[first_line]
	down := text_top(l, &work.paras[first.para], first.line, first.top, first.height) - first.top
	if down <= 0 {
		return
	}
	for &line in work.lines[box.line_first:first_line] {
		line.top += down
	}
	for i := len(work.tasks) - 1; i >= 0 && work.tasks[i].block == slot; i -= 1 {
		work.tasks[i].y += down
	}
}

// The height that the images of a block add to its estimate: for each
// image with a known size that is higher than a line, what it is higher.
@(private)
estimate_images :: proc(l: ^Layout, b: ^document.Block, look: Text_Look) -> (height: f32) {
	if !b.pictured {
		return
	}
	for &t in document.block_texts(b) {
		for span in t.spans {
			if !document.is_object(span) {
				continue
			}
			if target, is_formula := document.formula_target(l.doc, span); is_formula {
				height += formula_estimate(look, target)
				continue
			}
			if _, h, known := image_size(l, look, image_picture(l, span), image_asked(l, span)); known {
				height += max(h - look.line_height, 0)
			}
		}
	}
	return
}

// The image that a point of the page is on: the address of its
// character in the document, and its place on the page in points. False
// for each other point, and for what is not laid out.
image_at :: proc(l: ^Layout, x: f32, y: f64) -> (at: document.Address, left: f32, top: f64, width, height: f32, ok: bool) {
	p := first_part_below(l, y)
	if l.doc == nil || p >= len(l.parts) {
		return
	}
	part := &l.parts[p]
	from_top := f32(y - part.top)
	slot := first_box_below(part, from_top)
	if slot >= len(part.boxes) || from_top < part.boxes[slot].top {
		return
	}
	b := &l.doc.parts[p].blocks[slot]
	if !b.pictured || b.release != .None {
		return
	}
	box := part.boxes[slot]
	// Of a table, the lines of the row at the point only.
	first_line, end_line := lines_near(part, box, from_top)
	for i in first_line ..< end_line {
		line := part.lines[i]
		para := &part.paras[line.para]
		if para.src == nil || from_top < line.top || from_top >= line.top + line.height || x < line.x || x > line.x + line.line.width {
			continue
		}
		shaped := shaped_line(l, p, i)
		first, end := para.base + shaped.line.start, para.base + shaped.line.end
		baseline := line_baseline(shaped.top, shaped.height, shaped.line.ascent, shaped.line.descent)
		for span in para.src.spans[document.span_index(para.src, first):] {
			if span.start >= end {
				break
			}
			if !document.is_object(span) {
				continue
			}
			// A formula is no image: a click on it puts the caret at it.
			if _, is_formula := document.formula_target(l.doc, span); is_formula {
				continue
			}
			// A look only: a move of the pointer asks the host for no
			// picture.
			room, _ := image_room(l, para.look, image_known(l, span), image_asked(l, span))
			// Its left edge, also in text that reads from right to left,
			// where the place of a caret before it is its right edge.
			edge, _ := text.line_char_edges(shaped.line, span.start - para.base, span.end - para.base)
			x0 := shaped.x + edge
			y0 := baseline - room.ascent
			if x < x0 || x >= x0 + room.width || from_top < y0 || from_top >= y0 + room.ascent + room.descent {
				continue
			}
			at = {block = l.doc.starts[p] + slot, cell = document.cell_of(b, para.src), byte = span.start}
			return at, x0, part.top + f64(y0), room.width, room.ascent + room.descent, true
		}
	}
	return
}

// The picture of an image of a line, its room, its height, the radius of
// its corners (no rounder than a half circle), and
// if its size is known.
@(private)
image_box :: proc(l: ^Layout, look: Text_Look, span: document.Span) -> (record: ^Picture, room: text.Object, high, radius: f32, known: bool) {
	record = image_picture(l, span)
	asked := image_asked(l, span)
	room, known = image_room(l, look, record, asked)
	high = room.ascent + room.descent
	side := min(room.width, high)
	if look.release == .Shipped {
		return record, room, high, side / 2, known
	}
	free := look
	free.limit = IMAGE_NO_LIMIT
	free_width, free_height, _ := image_size(l, free, record, asked)
	if !known || min(free_width, free_height) >= IMAGE_ROUND_FROM * zoom_of(l) {
		radius = min(IMAGE_RADIUS, side / 2)
	}
	return
}
