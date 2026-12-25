package text

import "../base"
import "core:math"
import "base:intrinsics"

GRAY_W :: 1024 * ATLAS_WIDER
GRAY_H :: 2048 / ATLAS_WIDER
COLOR_W :: 512 * ATLAS_WIDER
COLOR_H :: 512 / ATLAS_WIDER
ATLAS_MAX_H :: TEXTURE_MOST
ATLAS_WIDER :: 16384 / TEXTURE_MOST

// A texture's pixels on the CPU side, filled from the top in rows. The
// renderer uploads the rows between dirty_y0 and dirty_y1 and then empties
// that range.
Atlas :: struct {
	w, h:         int,
	bpp:          int,
	pixels:       []u8,
	pen_x, pen_y: int,
	row_h:        int,
	dirty_y0:     int, // empty when dirty_y1 <= dirty_y0
	dirty_y1:     int,
	// Changes when the atlas is emptied or its height grows. A texture made
	// for another generation must be made again.
	generation:   int,
	// A bitmap found no room at the largest size: the glyphs of other
	// sizes fill it (a pinch goes through many text sizes). The owner
	// empties the cache between two frames (`cache_full`, `cache_empty`).
	full:         bool,
}

Glyph_Entry :: struct {
	x, y, w, h: u16, // atlas px; w == 0: the glyph has no pixels
	left, top:  i16,
	is_color:   bool,
}

// One place of the table of a font: the entry of a glyph at one place
// of the pen in a pixel. `key` is 0 for a place that is free.
@(private)
Glyph_Slot :: struct {
	key:   u32,
	entry: Glyph_Entry,
}

@(private)
Cached_Font :: struct {
	font:     base.Font,
	is_color: bool,
	// The entries of the glyphs of the font that were asked for: a
	// table of its own for each font, with a size that is a power of
	// two and half of its places free at least. A frame asks for each
	// glyph that it shows, so a glyph is found with one multiplication
	// and most often one read of memory; the key is the number of the
	// glyph and the place of the pen, with no hash of a struct.
	slots:    []Glyph_Slot,
	count:    int,
	shift:    u32, // 32 less the power of two of the size
}

@(private)
slot_key :: #force_inline proc "contextless" (glyph: u16, bin: u8) -> u32 {
	return u32(glyph) * SUBPIXEL_BINS + u32(bin) + 1
}

// The place where the search for a key starts.
@(private)
slot_start :: #force_inline proc "contextless" (f: ^Cached_Font, key: u32) -> u32 {
	return (key * 0x9E3779B1) >> f.shift
}

// Puts an entry in the table of a font; the table has a free place.
@(private)
slot_put :: proc(f: ^Cached_Font, key: u32, entry: Glyph_Entry) {
	mask := u32(len(f.slots) - 1)
	at := slot_start(f, key)
	for f.slots[at].key != 0 {
		at = (at + 1) & mask
	}
	f.slots[at] = {key, entry}
}

// The entry of a key in the table of a font.
@(private)
slot_find :: #force_inline proc(f: ^Cached_Font, key: u32) -> (entry: Glyph_Entry, found: bool) #no_bounds_check {
	if len(f.slots) == 0 {
		return
	}
	mask := u32(len(f.slots) - 1)
	for at := slot_start(f, key); f.slots[at].key != 0; at = (at + 1) & mask {
		if f.slots[at].key == key {
			return f.slots[at].entry, true
		}
	}
	return
}

// Keeps the entry of a key that the table of a font does not have. The
// table is two times as large when half of it is full.
@(private)
slot_add :: proc(f: ^Cached_Font, key: u32, entry: Glyph_Entry) {
	if (f.count + 1) * 2 > len(f.slots) {
		old := f.slots
		size := max(len(old) * 2, 64)
		f.slots = make([]Glyph_Slot, size)
		f.shift = 32 - u32(intrinsics.count_trailing_zeros(size))
		for slot in old {
			if slot.key != 0 {
				slot_put(f, slot.key, slot.entry)
			}
		}
		delete(old)
	}
	slot_put(f, key, entry)
	f.count += 1
}

@(private)
slots_free :: proc(f: ^Cached_Font) {
	delete(f.slots)
	f.slots, f.count, f.shift = nil, 0, 0
}

// Every glyph that was drawn, at one backing scale.
Glyph_Cache :: struct {
	scale:      f32,
	fonts:      [dynamic]Cached_Font,
	gray:       Atlas,
	color:      Atlas,
	rasterizer: Rasterizer,
	// The shapes that were drawn (`cache_shape`): each is in the gray
	// atlas, as a glyph is.
	shapes:     map[Shape_Key]Shape_Entry,
	// The text sizes change (a pinch, a new style): a number that goes
	// up for each change (`cache_new_sizes`). `prepared` is the change
	// that the last display made room for (`cache_prepare`), and
	// `emptied_for` the one that a full atlas emptied the cache for
	// (`cache_retry_full`): one time at most for each.
	sizes:       int,
	prepared:    int,
	emptied_for: int,
	// How many times the cache was emptied, for a log and the tests.
	empties:     int,
}

// A shape at one size: `id` is a number of its outline that the caller
// makes (two outlines with one number are one shape), `size` the
// pixels of one unit of its points, `piece` the part of its width.
Shape_Key :: struct {
	id:    u64,
	size:  f32,
	fill:  bool,
	piece: int,
}

// How wide a piece of a shape is at the most, in pixels: a shape that
// is wider (a brace over all of a long formula, at two pixels for a
// point) is as many pieces as it needs, each a row of the atlas.
SHAPE_PIECE :: GRAY_W / ATLAS_WIDER / 2

// What a piece of a shape is: one of more, the last one (it can have
// no pixels), or one that the atlas had no room for.
Shape_State :: enum u8 {
	More,
	Last,
	No_Room,
}

@(private)
Shape_Entry :: struct {
	entry: Glyph_Entry,
	state: Shape_State,
}

// The place of a piece of a shape in the gray atlas. It is drawn the
// first time. `left` and `top` of the entry are from the origin of the
// points of the shape, in pixels; y of the points goes down.
cache_shape :: proc(c: ^Glyph_Cache, id: u64, steps: []base.Step, size: f32, fill: bool, piece := 0) -> (Glyph_Entry, Shape_State) {
	key := Shape_Key{id, size, fill, piece}
	if kept, found := c.shapes[key]; found {
		return kept.entry, kept.state
	}
	kept := Shape_Entry{state = .Last}
	if bitmap, ok := rasterize_shape(steps, size, fill, piece * SHAPE_PIECE, SHAPE_PIECE); ok {
		kept.entry = atlas_put(&c.gray, bitmap, false)
		switch {
		case kept.entry.w == 0:
			kept.state = .No_Room
		case bitmap.w == SHAPE_PIECE:
			kept.state = .More
		}
		shape_free(bitmap)
	}
	c.shapes[key] = kept
	return kept.entry, kept.state
}

@(private)
atlas_reset :: proc(a: ^Atlas, w, h, bpp: int) {
	a^ = Atlas {
		w          = w,
		h          = h,
		bpp        = bpp,
		pixels     = a.pixels,
		dirty_y0   = h,
		generation = a.generation + 1,
	}
}

@(private)
atlas_alloc :: proc(a: ^Atlas, w, h: int) -> (x, y: int, ok: bool) {
	if w > a.w {
		return
	}
	if a.pen_x + w > a.w {
		a.pen_x = 0
		a.pen_y += a.row_h
		a.row_h = 0
	}
	// Full: double the height. Quads keep their place, because they hold
	// atlas pixels, not fractions of the atlas.
	for a.pen_y + h > a.h {
		if a.h * 2 > ATLAS_MAX_H {
			a.full = true
			return
		}
		a.h *= 2
		a.generation += 1
		a.dirty_y0, a.dirty_y1 = 0, a.pen_y + a.row_h
	}
	if needed := a.w * a.h * a.bpp; len(a.pixels) < needed {
		grown := make([]u8, needed)
		copy(grown, a.pixels)
		delete(a.pixels)
		a.pixels = grown
	}
	x, y = a.pen_x, a.pen_y
	a.pen_x += w
	a.row_h = max(a.row_h, h)
	a.dirty_y0 = min(a.dirty_y0, y)
	a.dirty_y1 = max(a.dirty_y1, y + h)
	return x, y, true
}

// Sets the backing scale. A new scale empties the cache, because every
// bitmap in it has the old size.
cache_set_scale :: proc(c: ^Glyph_Cache, scale: f32) {
	if c.scale == scale {
		return
	}
	c.scale = scale
	// Other sizes in pixels: a full atlas may be emptied again.
	c.sizes += 1
	c.prepared = c.sizes
	rasterizer_set_scale(&c.rasterizer, scale)
	for &f in c.fonts {
		slots_free(&f)
	}
	clear(&c.shapes)
	atlas_reset(&c.gray, GRAY_W, GRAY_H, 1)
	atlas_reset(&c.color, COLOR_W, COLOR_H, 4)
}

// An atlas had no room for a bitmap since the cache was emptied: a glyph
// or a shape has no pixels.
cache_full :: proc(c: ^Glyph_Cache) -> bool {
	return c.gray.full || c.color.full
}

// Empties the cache at the same scale, and lets the fonts go: their
// numbers (`font_id`) are not valid after it. Only between two frames:
// the quads of a frame hold places in the atlases. Each atlas keeps the
// height that it grew to: the glyphs that come next fill it again, and
// each growth costs a frame of 40 to 50 ms (the texture is made again).
cache_empty :: proc(c: ^Glyph_Cache) {
	c.empties += 1
	for &f in c.fonts {
		font_release(f.font)
		slots_free(&f)
	}
	clear(&c.fonts)
	clear(&c.shapes)
	atlas_reset(&c.gray, GRAY_W, max(c.gray.h, GRAY_H), 1)
	atlas_reset(&c.color, COLOR_W, max(c.color.h, COLOR_H), 4)
}

// The text sizes changed: the glyphs of the sizes before are not
// shown now. The owner calls it from any call that holds the cache; the
// next display makes room (`cache_prepare`).
cache_new_sizes :: proc(c: ^Glyph_Cache) {
	c.sizes += 1
}

// The rows of an atlas that have glyphs, from the top.
@(private)
atlas_used :: proc(a: ^Atlas) -> int {
	return a.pen_y + a.row_h
}

// How many fonts the cache keeps through changes of the text sizes:
// each size is fonts of its own, and `font_id` looks through them.
FONTS_KEPT :: 64

// At the start of a display, after the text sizes changed: an atlas
// that is half full or more is emptied, so the glyphs of the new sizes
// have room, and so are the fonts of the old sizes when they are many.
// A pinch goes through about 30 sizes; with this no display of it finds
// the atlas full. Only between two frames, as `cache_empty`.
cache_prepare :: proc(c: ^Glyph_Cache) {
	if c.prepared == c.sizes {
		return
	}
	c.prepared = c.sizes
	if atlas_used(&c.gray) * 2 >= ATLAS_MAX_H || atlas_used(&c.color) * 2 >= ATLAS_MAX_H || len(c.fonts) > FONTS_KEPT {
		cache_empty(c)
	}
}

// After the quads of a display: true when the atlas was full, the
// cache is now empty, and the caller makes the quads again. One time
// for each change of the text sizes, and one time more for a display
// of `other_part` of the page (a scroll past the part that was shown):
// when the glyphs of one display are more than the atlas holds (text in
// Chinese or many emoji at a large zoom), the displays of that part
// after it keep the glyphs that have pixels, and the others stay without
// pixels (`w == 0`). Each display (an edit, each frame of a scroll)
// would empty it again otherwise, for 30 to 65 ms.
cache_retry_full :: proc(c: ^Glyph_Cache, other_part := false) -> bool {
	if !cache_full(c) || (c.emptied_for == c.sizes && !other_part) {
		return false
	}
	c.emptied_for = c.sizes
	cache_empty(c)
	return true
}

cache_destroy :: proc(c: ^Glyph_Cache) {
	rasterizer_destroy(&c.rasterizer)
	for &f in c.fonts {
		font_release(f.font)
		slots_free(&f)
	}
	delete(c.fonts)
	delete(c.shapes)
	delete(c.gray.pixels)
	delete(c.color.pixels)
	c^ = {}
}

// The number of a font in the cache. A caller that draws a run of glyphs of
// one font asks one time and uses `cache_get` with the number.
font_id :: proc(c: ^Glyph_Cache, font: base.Font) -> u16 {
	// The same object first: a comparison of two fonts by what they
	// are costs much more, and the font of a run is most often an
	// object that the cache has.
	for f, i in c.fonts {
		if f.font == font {
			return u16(i)
		}
	}
	for f, i in c.fonts {
		if font_equal(f.font, font) {
			return u16(i)
		}
	}
	append(&c.fonts, Cached_Font{font = font_retain(font), is_color = font_has_color(font)})
	return u16(len(c.fonts) - 1)
}

// The place of a glyph in its atlas. The glyph is drawn the first time.
// `bin` is the part of a pixel that the pen stands right of a pixel edge,
// in 1/SUBPIXEL_BINS.
// Inline by force: the compiler puts a procedure with one caller inline,
// and this one has two (the page and the panel of front matter). As a
// call for each glyph it was 3 to 5 percent more instructions for the
// frame of a typed character.
cache_get :: #force_inline proc(c: ^Glyph_Cache, fid: u16, glyph: u16, bin: u8) -> Glyph_Entry {
	if entry, found := slot_find(&c.fonts[fid], slot_key(glyph, bin)); found {
		return entry
	}
	return cache_add(c, fid, glyph, bin)
}

// Copies a bitmap into an atlas. An atlas at its largest size has no
// room: the entry is without pixels then (w == 0), and the glyph is
// tried again only after the cache is emptied.
@(private)
atlas_put :: proc(atlas: ^Atlas, bitmap: Bitmap, is_color: bool) -> (entry: Glyph_Entry) {
	x, y, fits := atlas_alloc(atlas, bitmap.w, bitmap.h)
	if !fits {
		return
	}
	bpp := atlas.bpp
	for row in 0 ..< bitmap.h {
		dst := atlas.pixels[((y + row) * atlas.w + x) * bpp:]
		copy(dst[:bitmap.w * bpp], bitmap.pixels[row * bitmap.stride:][:bitmap.w * bpp])
	}
	return {x = u16(x), y = u16(y), w = u16(bitmap.w), h = u16(bitmap.h), left = i16(bitmap.left), top = i16(bitmap.top), is_color = is_color}
}

// Draws a glyph that was not asked for before, and keeps its entry.
@(private)
cache_add :: proc(c: ^Glyph_Cache, fid: u16, glyph: u16, bin: u8) -> Glyph_Entry {
	f := &c.fonts[fid]
	entry: Glyph_Entry
	if bitmap, ok := rasterize(&c.rasterizer, f.font, glyph, bin, f.is_color); ok {
		entry = atlas_put(f.is_color ? &c.color : &c.gray, bitmap, f.is_color)
	}
	slot_add(f, slot_key(glyph, bin), entry)
	return entry
}

// The quad of a glyph of a font of the cache, with its pen at `px` and
// the line that it stands on at the whole pixel `py` (device pixels).
// False for a glyph with no pixels. Inline by force: it is the work of
// the loop over the glyphs of a frame.
glyph_quad :: #force_inline proc(cache: ^Glyph_Cache, font: u16, id: u16, px, py: f32, color: base.Color) -> (quad: base.Quad, ok: bool) {
	fx := math.floor(px)
	bin := u8(clamp((px - fx) * SUBPIXEL_BINS, 0, SUBPIXEL_BINS - 1))
	e := cache_get(cache, font, id, bin)
	if e.w == 0 {
		return
	}
	return entry_quad(e, fx, py, color), true
}

// The quad of pixels of the atlas (a glyph, a shape of a formula) with
// their origin at the whole pixels `fx`, `py`.
entry_quad :: #force_inline proc(e: Glyph_Entry, fx, py: f32, color: base.Color) -> base.Quad {
	return {
		pos = {fx + f32(e.left), py - f32(e.top)},
		size = {f32(e.w), f32(e.h)},
		uv = {f32(e.x), f32(e.y)},
		uvsize = {f32(e.w), f32(e.h)},
		color = color,
		kind = e.is_color ? .Color_Glyph : .Gray_Glyph,
	}
}
