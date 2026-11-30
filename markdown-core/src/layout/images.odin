package layout

import "../base"
import "../document"
import "../text"
import "core:math"
import "core:strings"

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
// another size makes the blocks with it again (`picture_changed`).
//
// The pixels of a picture are with the renderer. The display list has a
// quad for each picture that the view is near (`Layout.shown`), and asks
// for the pixels of one that has none, at the size that it shows at: a
// large photo in a narrow column costs the memory of what shows.

// What is known of the picture of an image.
Picture_State :: enum u8 {
	Unknown, // nothing yet: the host was asked, or will be
	Sized, // its size is known
	Failed, // there is no picture for its address
}

Picture :: struct {
	state:         Picture_State,
	// Its own size, in points of a page with no zoom: a pixel of the
	// file is a point, as a pixel of a web page is.
	width, height: f32,
	// Its number for the renderer, from 1: the place of its address in
	// `Pictures.addresses`.
	id:            u32,
	// The renderer has pixels for it. Until then its place is a box.
	drawn:         bool,
	// The size in px of the pixels that the renderer has, or that the
	// host was asked for; 0 for none.
	pixels:        [2]i32,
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
	// and a display list met it.
	wanted:     [dynamic]Wanted,
}

pictures_destroy :: proc(p: ^Pictures) {
	for address in p.addresses {
		delete(address)
	}
	delete(p.by_address)
	delete(p.addresses)
	delete(p.wanted)
	p^ = {}
}

// The record of the picture of an address, made when it is not there.
// The address stays valid for a short time only: until the next one is
// made.
@(private)
picture_record :: proc(p: ^Pictures, address: string) -> (record: ^Picture, fresh: bool) {
	if known, has := &p.by_address[address]; has {
		return known, false
	}
	key := strings.clone(address)
	append(&p.addresses, key)
	p.by_address[key] = {id = u32(len(p.addresses))}
	return &p.by_address[key], true
}

// What is known of the picture of an address. An address that the layout
// meets for the first time goes to the list for the host.
@(private)
picture :: proc(l: ^Layout, address: string) -> Picture {
	if l.pictures == nil {
		return {}
	}
	record, fresh := picture_record(l.pictures, address)
	if fresh {
		append(&l.pictures.wanted, Wanted{address = l.pictures.addresses[record.id - 1]})
	}
	return record^
}

// Sets the size of the picture of an address, or that it has none. True
// when that is other than before: the blocks with the picture have
// another layout then (`picture_changed`).
picture_set :: proc(p: ^Pictures, address: string, state: Picture_State, width: f32 = 0, height: f32 = 0) -> bool {
	record, _ := picture_record(p, address)
	if record.state == state && record.width == width && record.height == height {
		return false
	}
	record.state, record.width, record.height = state, width, height
	return true
}

// Forgets each picture: the addresses are of other files now (a document
// of another folder). The blocks with images are made again, and the
// layout asks for each picture again as it meets it. True when a block
// was made again.
pictures_forget :: proc(l: ^Layout) -> (changed: bool) {
	if l.pictures == nil {
		return
	}
	pictures_destroy(l.pictures)
	if l.doc == nil {
		return
	}
	for p in 0 ..< len(l.parts) {
		blocks := l.doc.parts[p]
		for slot in 0 ..< blocks.count {
			if blocks.blocks[slot].pictured {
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

IMAGE_RADIUS :: 8.0 // the corners of a picture, as the web renderer has them (`img`)
// The side of the box that stands for a picture with no size yet, and
// for one that failed, in sizes of the text around it.
IMAGE_EMPTY :: 1.0

// The size of the image of a span in a paragraph, in points: the size of
// its picture, not wider than the room of the paragraph, with the same
// proportions. `known`: the picture has a size.
@(private)
image_size :: proc(l: ^Layout, look: Text_Look, image: u32) -> (width, height: f32, known: bool) {
	side := math.round(IMAGE_EMPTY * look.size)
	if image == 0 || int(image) > len(l.doc.links) {
		return side, side, false
	}
	p := picture(l, l.doc.links[image - 1].address)
	if p.state != .Sized || p.width <= 0 || p.height <= 0 {
		return side, side, false
	}
	width, height = p.width, p.height
	if limit := look.limit > 0 ? look.limit : l.column; width > limit {
		height *= limit / width
		width = limit
	}
	return width, max(height, 1), true
}

// The room of an image in its line. Its middle is at the middle of the
// small letters of the text around it, as the web renderer has an image
// in a paragraph (`vertical-align: middle`).
@(private)
image_room :: proc(l: ^Layout, look: Text_Look, image: u32) -> text.Object {
	width, height, _ := image_size(l, look, image)
	_, _, x_height := text.font_metrics(font(l, .Regular, look.size))
	below := max(height / 2 - x_height / 2, 0)
	return {width, height - below, below}
}

// A picture of at least this part of the size that it shows at is not
// asked for again: a window that grows a little shows the pixels that
// it has, a little larger.
PIXELS_ENOUGH :: 0.9

// The quad of an image whose room starts at `x` on a line with its
// baseline at `baseline`, in points from the top of its part: its
// picture (`Layout.shown`) when the renderer has pixels for it, a box in
// `rects` when not. A picture with a size and too few pixels for the
// size that it shows at goes to the list for the host.
@(private)
image_show :: proc(l: ^Layout, look: Text_Look, image: u32, x, baseline: f32, scale: f32, top, origin_y: f64, rects: ^[dynamic]base.Quad) {
	room := image_room(l, look, image)
	quad := rect_quad(x, baseline - room.ascent, room.width, room.ascent + room.descent, l.style.code_background, IMAGE_RADIUS, scale, top, origin_y)
	record: ^Picture
	if l.pictures != nil && image > 0 && int(image) <= len(l.doc.links) {
		record, _ = &l.pictures.by_address[l.doc.links[image - 1].address]
	}
	if record == nil || record.state != .Sized {
		append(rects, quad)
		return
	}
	// The pixels of the size that it shows at, and not more than its
	// file has.
	wide := min(i32(math.ceil(room.width * scale)), i32(record.width))
	high := max(i32(math.round(f32(wide) * record.height / record.width)), 1)
	if f32(record.pixels[0]) < f32(wide) * PIXELS_ENOUGH {
		record.pixels = {wide, high}
		append(&l.pictures.wanted, Wanted{l.pictures.addresses[record.id - 1], record.pixels})
	}
	if !record.drawn {
		append(rects, quad)
		return
	}
	quad.kind = .Picture
	append(&l.shown, base.Shown_Picture{record.id, quad})
}

// After the picture of an address got another size or state: each block
// with it that is laid out is made again. True when a block was. The
// caller puts the reader's place back, as after a change of the
// document.
picture_changed :: proc(l: ^Layout, address: string) -> (changed: bool) {
	if l.doc == nil {
		return
	}
	for p in 0 ..< len(l.parts) {
		blocks := l.doc.parts[p]
		for slot in 0 ..< blocks.count {
			b := &blocks.blocks[slot]
			if b.pictured && block_has_picture(l, b, address) {
				// A block with no records gets another estimate.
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
block_has_picture :: proc(l: ^Layout, b: ^document.Block, address: string) -> bool {
	for &t in document.block_texts(b) {
		for span in t.spans {
			if span.image > 0 && int(span.image) <= len(l.doc.links) && document.is_object(span) && l.doc.links[span.image - 1].address == address {
				return true
			}
		}
	}
	return false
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
			if _, h, known := image_size(l, look, span.image); known {
				height += max(h - look.line_height, 0)
			}
		}
	}
	return
}
