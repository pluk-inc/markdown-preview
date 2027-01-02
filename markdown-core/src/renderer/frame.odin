package renderer

import "../base"
import "../text"

// A frame that shows a part of the page moved up: the page from `cut`
// of the view on (px from its top) shows what is `shift` px below it, so
// the part of the page between is out of the frame. Between `fade_top`
// and `cut`, the text and the pictures show by `alpha` (0 to 1) and the
// rest as it is. The display list is as it is: for a part of the page
// that comes into view or goes out of it over some frames.
Slide :: struct {
	cut, shift:      f32,
	fade_top, alpha: f32,
}

Header :: struct {
	y, height, shift: f32,
}

// Quads on the GPU. Each new list gets a new buffer, so a frame that the
// GPU still draws keeps the buffer it was given.
@(private)
Quad_Buffer :: struct {
	buffer: Buffer,
	count:  int,
}

@(private)
Atlas_Texture :: struct {
	texture:    Texture,
	generation: int,
}

@(private)
Texture_Kind :: enum u8 {
	Gray,
	Color,
}

destroy :: proc(r: ^Renderer) {
	release_objects(r)
	pictures_destroy(r)
	r^ = {}
}

@(private)
replace_quads :: proc(q: ^Quad_Buffer, quads: []base.Quad) {
	fresh: Buffer
	if len(quads) > 0 {
		fresh = buffer_make(quads)
		if fresh == nil {
			return // out of memory: keep what the GPU has
		}
	}
	object_release(q.buffer)
	q.buffer, q.count = fresh, len(quads)
}

// Sends the atlas rows that changed since the last call. `always` makes the
// texture also when the atlas is empty.
@(private)
sync_atlas :: proc(atlas: ^text.Atlas, t: ^Atlas_Texture, kind: Texture_Kind, always := false) {
	dirty := atlas.dirty_y1 > atlas.dirty_y0 && atlas.pixels != nil
	if t.texture != nil && t.generation != atlas.generation {
		// The atlas was emptied or grew. A new texture, so a frame that the
		// GPU still draws keeps the old pixels.
		object_release(t.texture)
		t.texture = nil
		if atlas.pixels != nil && atlas.pen_y + atlas.row_h > 0 {
			atlas.dirty_y0, atlas.dirty_y1 = 0, atlas.pen_y + atlas.row_h
			dirty = true
		}
	}
	if !dirty && !(always && t.texture == nil) {
		return
	}
	if t.texture == nil {
		t.texture = texture_make(kind, atlas.w, atlas.h)
		t.generation = atlas.generation
	}
	if t.texture == nil || !dirty {
		return // no texture: the rows stay dirty for the next call
	}
	y0, rows := atlas.dirty_y0, atlas.dirty_y1 - atlas.dirty_y0
	size := atlas.w * atlas.bpp
	if texture_write(t.texture, y0, rows, size, size, raw_data(atlas.pixels[y0 * size:])) {
		atlas.dirty_y0, atlas.dirty_y1 = atlas.h, 0
	}
}

sync_atlases :: proc(r: ^Renderer, cache: ^text.Glyph_Cache) {
	if cache.gray.w == 0 {
		return // no scale yet
	}
	// The gray texture always exists, so a page with no text (a rule, only
	// emoji) still draws.
	sync_atlas(&cache.gray, &r.gray, .Gray, true)
	sync_atlas(&cache.color, &r.color, .Color)
}

// The GPU objects that a renderer, or a frame, has a reference to: the
// buffers and the textures of the glyphs. The textures of the pictures
// are the renderer's (`Renderer.textures`); a frame has its own
// references to the ones that it draws.
@(private)
objects :: proc(r: ^Renderer) -> [7]rawptr {
	return {r.rects.buffer, r.selection.buffer, r.glyphs.buffer, r.overlay.buffer, r.gray.texture, r.color.texture, r.pictures.buffer}
}

set_display :: proc(r: ^Renderer, rects, glyphs: []base.Quad, pictures: []base.Shown_Picture) {
	replace_quads(&r.rects, rects)
	replace_quads(&r.glyphs, glyphs)
	quads := picture_quads(r, pictures)
	replace_quads(&r.pictures, quads)
	// With no room for the new quads the buffer is the one of before:
	// no picture is drawn from it with the numbers of the new list.
	if r.pictures.count != len(quads) {
		clear(&r.draws)
	}
}

set_selection :: proc(r: ^Renderer, quads: []base.Quad) {
	if !has_surface(r) {
		return
	}
	replace_quads(&r.selection, quads)
}

set_overlay :: proc(r: ^Renderer, quads: []base.Quad) {
	replace_quads(&r.overlay, quads)
}

// All that one frame draws: a copy of the renderer's state with its own
// references to the buffers and the textures. It is taken while the caller
// holds the view's state and drawn after, so the wait for a drawable holds
// no other call.
Frame :: struct {
	// The list of the pictures (`draws`) is a copy, memory of the frame,
	// with a reference to each texture; the textures by number are not
	// the frame's.
	using state: Renderer,
	scroll_px:   f32,
	slide:       Maybe(Slide),
	header:      Maybe(Header),
}

@(private)
release_objects :: proc(r: ^Renderer) {
	for object in objects(r) {
		object_release(object)
	}
}

frame_begin :: proc(r: ^Renderer, scroll_px: f32, slide: Maybe(Slide) = nil, header: Maybe(Header) = nil) -> Frame {
	for object in objects(r) {
		object_retain(object)
	}
	frame := Frame{state = r^, scroll_px = scroll_px, slide = slide, header = header}
	frame.textures, frame.draws = nil, nil
	if len(r.draws) > 0 {
		frame.draws = make([dynamic]Picture_Draw, 0, len(r.draws))
		for draw in r.draws {
			if entry, has := r.textures[draw.id]; has {
				object_retain(entry.texture)
				append(&frame.draws, Picture_Draw{draw.id, draw.quad, entry.texture})
			}
		}
	}
	return frame
}

@(private)
frame_release :: proc(f: ^Frame) {
	release_objects(&f.state)
	for draw in f.draws {
		object_release(draw.texture)
	}
	delete(f.draws)
	f.draws = nil
}

// The bands of a frame, from the top of the view: with a slide (`Slide`)
// the page down to the part that fades, that part down to the cut, and
// from the cut on what is `shift` below it. With no slide, all of the
// view is the last. A pinned header (`Header`) takes its place out of them.
@(private)
Band :: struct {
	y, end:        int,
	scroll, alpha: f32,
}

@(private)
frame_bands :: proc(f: ^Frame, height: int) -> (bands: [7]Band) {
	slide := f.slide.? or_else Slide{}
	cut := min(int(max(slide.cut, 0)), height)
	top := min(int(max(slide.fade_top, 0)), cut)
	parts := [3]Band{{0, top, f.scroll_px, 1}, {top, cut, f.scroll_px, slide.alpha}, {cut, height, f.scroll_px + slide.shift, 1}}
	header := f.header.? or_else Header{}
	from := clamp(int(header.y), 0, height)
	to := clamp(int(header.y + header.height), from, height)
	behind := min(from, int(header.y + header.shift))
	for part, i in parts {
		above, below := part, part
		above.end, below.y = min(part.end, behind), max(part.y, to)
		bands[2 * i], bands[2 * i + 1] = above, below
	}
	bands[6] = {from, to, f.scroll_px + header.shift, 1}
	return
}
