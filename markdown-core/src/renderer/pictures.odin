// The pixels of the pictures of a renderer, by their numbers: which ones
// it has, and which ones go when they are too many. The same on each
// platform. `renderer.odin` says what a backend gives for it.
package renderer

import "../base"

// The memory of the textures of pictures that the display list does not
// have, at most: a reader who goes back finds them. The pictures of the
// display list are not counted.
PICTURES_KEPT :: 64 * 1024 * 1024

// The pixels of a picture on the GPU.
Picture_Texture :: struct {
	texture:       Picture_Pixels, // nil: none
	width, height: int, // px
	used:          u64, // the display list that had it last (`Picture_Store.shown`)
}

// One picture of a display list: its number, and its quad in the
// instances of `picture_quads`. `texture`: only in the list of a frame, the
// pixels that the picture had when the frame started; the renderer's
// list has the number only, so other pixels for a picture need no new
// list.
@(private)
Picture_Draw :: struct {
	id:      u32,
	quad:    int,
	texture: Picture_Pixels,
}

// The pictures of a renderer: their pixels by number, and the ones that
// the display list draws. `shown` counts the display lists.
Picture_Store :: struct {
	textures: map[u32]Picture_Texture,
	draws:    [dynamic]Picture_Draw,
	shown:    u64,
}

// The instances of the pictures of a new display list for the shader,
// in working memory, and in `draws` the ones that the renderer has pixels
// for. An instance has the part of the pixels that its quad shows in
// `uv` and `uvsize`, and the radius of its corners (`uv.x` of the
// display list) as the bits of its color, which a picture does not use.
picture_quads :: proc(r: ^Renderer, pictures: []base.Shown_Picture) -> []base.Quad {
	r.shown += 1
	clear(&r.draws)
	quads := make([]base.Quad, len(pictures), context.temp_allocator)
	for picture, i in pictures {
		quad := picture.quad
		radius := quad.uv[0]
		quad.uv = {picture.view[0], picture.view[1]}
		quad.uvsize = {picture.view[2], picture.view[3]}
		quad.color = transmute(base.Color)radius
		quads[i] = quad
		if entry, has := &r.textures[picture.id]; has {
			entry.used = r.shown
			append(&r.draws, Picture_Draw{id = picture.id, quad = i})
		}
	}
	return quads
}

// Gives a renderer the pixels of the picture with a number, in the
// place of the ones that it had: the display list draws them with no
// change. With `sharper_stays`, fewer pixels than it has are freed and
// not taken; with false they are taken at each size (the next picture
// of an animation). True for a picture that had no pixels: it is in no
// display list, and the caller makes a new one.
picture_put :: proc(r: ^Renderer, id: u32, picture: Picture_Texture, sharper_stays := true) -> (first: bool) {
	if picture.texture == nil {
		return false
	}
	old, has := r.textures[id]
	if has {
		// An answer that comes late, after one with more pixels (the
		// window got wider while it was made): the sharper one stays.
		if sharper_stays && old.width >= picture.width {
			picture_drop(picture)
			return false
		}
		picture_drop(old)
	}
	picture := picture
	// A picture that is not in the display list now keeps its age.
	picture.used = has ? old.used : r.shown
	r.textures[id] = picture
	return !has
}

// Frees the pixels of a picture that went: its number can be another
// picture's later.
picture_remove :: proc(r: ^Renderer, id: u32) {
	if entry, has := r.textures[id]; has {
		picture_drop(entry)
		delete_key(&r.textures, id)
	}
}

// The size of the pixels that the renderer has for a picture, in px.
picture_size :: proc(r: ^Renderer, id: u32) -> (width, height: int, has: bool) {
	entry := r.textures[id] or_return
	return entry.width, entry.height, true
}

// Frees the textures of pictures that the display list does not have,
// the ones that were shown longest ago first, until the rest of them is
// in the limit (`PICTURES_KEPT`). `evicted` gets their numbers.
pictures_trim :: proc(r: ^Renderer, evicted: ^[dynamic]u32) {
	kept := 0
	for _, entry in r.textures {
		if entry.used != r.shown {
			kept += entry.width * entry.height * 4
		}
	}
	for kept > PICTURES_KEPT {
		oldest: u32
		used := r.shown
		for id, entry in r.textures {
			if entry.used < used {
				oldest, used = id, entry.used
			}
		}
		entry := r.textures[oldest]
		kept -= entry.width * entry.height * 4
		picture_drop(entry)
		delete_key(&r.textures, oldest)
		append(evicted, oldest)
	}
}

pictures_clear :: proc(r: ^Renderer) {
	for _, entry in r.textures {
		picture_drop(entry)
	}
	clear(&r.textures)
	clear(&r.draws)
}

pictures_destroy :: proc(r: ^Renderer) {
	pictures_clear(r)
	delete(r.textures)
	delete(r.draws)
}
