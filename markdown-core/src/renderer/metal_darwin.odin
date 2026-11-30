package renderer

import "../base"
import "../text"
import "core:fmt"
import "core:mem"
import "core:sync"
import CF "core:sys/darwin/CoreFoundation"
import CG "core:sys/darwin/CoreGraphics"
import NS "core:sys/darwin/Foundation"
import MTL "vendor:darwin/Metal"
import CA "vendor:darwin/QuartzCore"

// build.sh compiles shaders/quad.metal to this file, next to the source copy.
@(private)
SHADERS := #load("quad.metallib")

foreign import libobjc "system:objc"
foreign libobjc {
	objc_release :: proc "c" (object: rawptr) ---
	objc_retain :: proc "c" (object: rawptr) -> rawptr ---
}

@(private)
Uniforms :: struct {
	viewport: [2]f32,
	scroll:   [2]f32,
}

// The device, the command queue and the pipeline are the same for every
// document, so all renderers of the process share them.
@(private)
shared: struct {
	device:   ^MTL.Device,
	queue:    ^MTL.CommandQueue,
	pipeline: ^MTL.RenderPipelineState,
}

// One time for the process, also when two threads make their first
// renderer at the same time: the second one waits until all of it is
// there.
@(private)
shared_made: sync.Once

@(private)
shared_init :: proc() {
	sync.once_do(&shared_made, shared_make)
}

@(private)
shared_make :: proc() {
	shared.device = MTL.CreateSystemDefaultDevice()
	shared.queue = shared.device->newCommandQueue()

	data := CF.dispatch_data_create(raw_data(SHADERS), len(SHADERS), nil, nil)
	library, _ := shared.device->newLibraryWithData(data)
	objc_release(data)
	if library == nil {
		fmt.eprintln("mdcore: shader library failed")
		return
	}
	vertex := library->newFunctionWithName(NS.AT("vs_main"))
	fragment := library->newFunctionWithName(NS.AT("fs_main"))
	desc := MTL.RenderPipelineDescriptor.alloc()->init()
	desc->setVertexFunction(vertex)
	desc->setFragmentFunction(fragment)
	att := desc->colorAttachments()->objectAtIndexedSubscript(0)
	att->setPixelFormat(.BGRA8Unorm)
	// Premultiplied alpha.
	att->setBlendingEnabled(true)
	att->setSourceRGBBlendFactor(.One)
	att->setSourceAlphaBlendFactor(.One)
	att->setDestinationRGBBlendFactor(.OneMinusSourceAlpha)
	att->setDestinationAlphaBlendFactor(.OneMinusSourceAlpha)
	shared.pipeline, _ = shared.device->newRenderPipelineStateWithDescriptor(desc)
	if shared.pipeline == nil {
		fmt.eprintln("mdcore: pipeline failed")
	}
	objc_release(desc)
	objc_release(vertex)
	objc_release(fragment)
	objc_release(library)
}

// Quads on the GPU. Each new list gets a new buffer, so a frame that the
// GPU still draws keeps the buffer it was given.
@(private)
Quad_Buffer :: struct {
	buffer: ^MTL.Buffer,
	count:  int,
}

@(private)
Atlas_Texture :: struct {
	texture:    ^MTL.Texture,
	generation: int,
}

// The pixels of a picture on the GPU: a texture of its own, not a place
// in an atlas, so a picture of any size is one more texture and goes
// when it is not shown.
Picture_Texture :: struct {
	texture:       ^MTL.Texture,
	width, height: int, // px
	used:          u64, // the display list that had it last (`Renderer.shown`)
	// Of an animation: the texture of the picture before this one, which
	// gets the pixels of the next one (`picture_frame`).
	spare:         ^MTL.Texture,
}

// One picture of a display list: its texture, and its quad in the buffer
// of the picture quads.
@(private)
Picture_Draw :: struct {
	texture: ^MTL.Texture,
	quad:    int,
}

// The memory of the textures of pictures that the display list does not
// have, at most: a reader who goes back finds them. The pictures of the
// display list are not counted.
PICTURES_KEPT :: 64 * 1024 * 1024

Renderer :: struct {
	layer:         ^CA.MetalLayer,
	width, height: f32, // points
	scale:         f32,
	page_width:    f32, // points from the left that the page is drawn in
	rects:         Quad_Buffer,
	selection:     Quad_Buffer,
	glyphs:        Quad_Buffer,
	overlay:       Quad_Buffer,
	gray:          Atlas_Texture,
	color:         Atlas_Texture,
	// The pictures: their textures by number, the quads of the ones in
	// the display list, and which texture each quad draws. `shown`
	// counts the display lists.
	textures:      map[u32]Picture_Texture,
	pictures:      Quad_Buffer,
	draws:         [dynamic]Picture_Draw,
	shown:         u64,
}

init :: proc(r: ^Renderer, surface: rawptr) {
	shared_init()
	r.layer = cast(^CA.MetalLayer)surface
	r.layer->setDevice(shared.device)
	r.layer->setPixelFormat(.BGRA8Unorm)
	r.layer->setFramebufferOnly(true)
}

destroy :: proc(r: ^Renderer) {
	release_objects(r)
	pictures_clear(r)
	delete(r.textures)
	delete(r.draws)
	r^ = {}
}

// `page_width`: nothing of the page is drawn right of it, also not a table
// that is wider than the page.
resize :: proc(r: ^Renderer, width, height, scale, page_width: f32) {
	r.width, r.height, r.scale = width, height, scale
	r.page_width = page_width
	r.layer->setContentsScale(f64(scale))
	r.layer->setDrawableSize(CG.Size{f64(width * scale), f64(height * scale)})
}

@(private)
replace_quads :: proc(q: ^Quad_Buffer, quads: []base.Quad) {
	fresh: ^MTL.Buffer
	if len(quads) > 0 {
		size := len(quads) * size_of(base.Quad)
		fresh = shared.device->newBufferWithLength(NS.UInteger(size), {})
		if fresh == nil {
			return // out of memory: keep what the GPU has
		}
		mem.copy_non_overlapping(fresh->contents(), raw_data(quads), size)
	}
	if q.buffer != nil {
		objc_release(q.buffer)
	}
	q.buffer, q.count = fresh, len(quads)
}

set_display :: proc(r: ^Renderer, rects, glyphs: []base.Quad, pictures: []base.Shown_Picture) {
	replace_quads(&r.rects, rects)
	replace_quads(&r.glyphs, glyphs)
	r.shown += 1
	clear(&r.draws)
	quads := make([]base.Quad, len(pictures), context.temp_allocator)
	for picture, i in pictures {
		quads[i] = picture.quad
		if entry, has := &r.textures[picture.id]; has {
			entry.used = r.shown
			append(&r.draws, Picture_Draw{entry.texture, i})
		}
	}
	replace_quads(&r.pictures, quads)
	// With no room for the new quads the buffer is the one of before:
	// no picture is drawn from it with the numbers of the new list.
	if r.pictures.count != len(quads) {
		clear(&r.draws)
	}
}

// Makes the pixels of a picture on the GPU: rows of premultiplied BGRA
// from the top down, `stride` bytes from one row to the next. With no
// renderer: the caller does this copy with no view's state held, and
// gives the result to a renderer (`picture_put`). A new texture each
// time, so a frame that the GPU still draws keeps the pixels that it
// has. No texture in the result when the GPU has no room.
picture_make :: proc(pixels: [^]u8, width, height, stride: int) -> (picture: Picture_Texture) {
	if pixels == nil || width <= 0 || height <= 0 {
		return
	}
	shared_init()
	desc := MTL.TextureDescriptor.texture2DDescriptorWithPixelFormat(.BGRA8Unorm, NS.UInteger(width), NS.UInteger(height), false)
	texture := shared.device->newTextureWithDescriptor(desc)
	if texture == nil {
		return
	}
	texture_fill(texture, pixels, width, height, stride)
	return {texture = texture, width = width, height = height}
}

@(private)
texture_fill :: proc(texture: ^MTL.Texture, pixels: [^]u8, width, height, stride: int) {
	region := MTL.Region{{0, 0, 0}, {NS.UInteger(width), NS.UInteger(height), 1}}
	texture->replaceRegion(region, 0, pixels, NS.UInteger(stride))
}

// The display list draws other pixels in the places of a picture: it is
// not made again for them.
@(private)
draws_follow :: proc(r: ^Renderer, old, new: ^MTL.Texture) {
	for &draw in r.draws {
		if draw.texture == old {
			draw.texture = new
		}
	}
}

@(private)
picture_bytes :: proc(entry: Picture_Texture) -> int {
	return entry.width * entry.height * 4 * (entry.spare == nil ? 1 : 2)
}

@(private)
picture_release :: proc(entry: Picture_Texture) {
	objc_release(entry.texture)
	if entry.spare != nil {
		objc_release(entry.spare)
	}
}

// The next picture of an animation, for a picture that has pixels: the
// same rows as `picture_make` takes. An animation has two textures and
// each next picture goes to the one that does not show, so a picture
// that moves makes no texture for each of its pictures. (A frame that
// the GPU still draws after the time of two pictures of the animation
// can show a part of the newer one.) Pixels of another size take the
// place of the two. False, with nothing done, for a picture with no
// pixels yet: `picture_make` and `picture_put` are for it.
picture_frame :: proc(r: ^Renderer, id: u32, pixels: [^]u8, width, height, stride: int) -> bool {
	entry, has := &r.textures[id]
	if !has || pixels == nil || width <= 0 || height <= 0 {
		return false
	}
	if entry.width != width || entry.height != height {
		next := picture_make(pixels, width, height, stride)
		if next.texture == nil {
			return true
		}
		draws_follow(r, entry.texture, next.texture)
		picture_release(entry^)
		entry.texture, entry.spare = next.texture, nil
		entry.width, entry.height = width, height
		return true
	}
	if entry.spare == nil {
		next := picture_make(pixels, width, height, stride)
		if next.texture == nil {
			return true
		}
		entry.spare = next.texture
	} else {
		texture_fill(entry.spare, pixels, width, height, stride)
	}
	draws_follow(r, entry.texture, entry.spare)
	entry.texture, entry.spare = entry.spare, entry.texture
	return true
}

// Gives a renderer the pixels of the picture with a number, in the
// place of the ones that it had. False for pixels that could not be
// made, and for fewer pixels than it has: those are freed. `first`: the
// picture had no pixels.
picture_put :: proc(r: ^Renderer, id: u32, picture: Picture_Texture) -> (put, first: bool) {
	if picture.texture == nil {
		return false, false
	}
	old, has := r.textures[id]
	if has {
		// An answer that comes late, after one with more pixels (the
		// window got wider while it was made): the sharper one stays.
		if old.width >= picture.width {
			objc_release(picture.texture)
			return false, false
		}
		draws_follow(r, old.texture, picture.texture)
		picture_release(old)
	}
	picture := picture
	// A picture that is not in the display list now keeps its age.
	picture.used = has ? old.used : r.shown
	r.textures[id] = picture
	return true, !has
}

// Frees pixels that no renderer took.
picture_drop :: proc(picture: Picture_Texture) {
	if picture.texture != nil {
		objc_release(picture.texture)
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
			kept += picture_bytes(entry)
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
		kept -= picture_bytes(entry)
		picture_release(entry)
		delete_key(&r.textures, oldest)
		append(evicted, oldest)
	}
}

pictures_clear :: proc(r: ^Renderer) {
	for _, entry in r.textures {
		picture_release(entry)
	}
	clear(&r.textures)
	clear(&r.draws)
}

set_selection :: proc(r: ^Renderer, quads: []base.Quad) {
	replace_quads(&r.selection, quads)
}

set_overlay :: proc(r: ^Renderer, quads: []base.Quad) {
	replace_quads(&r.overlay, quads)
}

// Sends the atlas rows that changed since the last call. `always` makes the
// texture also when the atlas is empty.
@(private)
sync_atlas :: proc(atlas: ^text.Atlas, t: ^Atlas_Texture, format: MTL.PixelFormat, always := false) {
	dirty := atlas.dirty_y1 > atlas.dirty_y0 && atlas.pixels != nil
	if t.texture != nil && t.generation != atlas.generation {
		// The atlas was emptied or grew. A new texture, so a frame that the
		// GPU still draws keeps the old pixels.
		objc_release(t.texture)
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
		desc := MTL.TextureDescriptor.texture2DDescriptorWithPixelFormat(format, NS.UInteger(atlas.w), NS.UInteger(atlas.h), false)
		t.texture = shared.device->newTextureWithDescriptor(desc)
		t.generation = atlas.generation
	}
	if t.texture == nil || !dirty {
		return // no texture: the rows stay dirty for the next call
	}
	y0, rows := atlas.dirty_y0, atlas.dirty_y1 - atlas.dirty_y0
	region := MTL.Region{{0, NS.UInteger(y0), 0}, {NS.UInteger(atlas.w), NS.UInteger(rows), 1}}
	t.texture->replaceRegion(region, 0, &atlas.pixels[y0 * atlas.w * atlas.bpp], NS.UInteger(atlas.w * atlas.bpp))
	atlas.dirty_y0, atlas.dirty_y1 = atlas.h, 0
}

sync_atlases :: proc(r: ^Renderer, cache: ^text.Glyph_Cache) {
	if cache.gray.w == 0 {
		return // no scale yet
	}
	// The gray texture always exists, so a page with no text (a rule, only
	// emoji) still draws.
	sync_atlas(&cache.gray, &r.gray, .R8Unorm, true)
	sync_atlas(&cache.color, &r.color, .BGRA8Unorm)
}

@(private)
draw_quads :: proc(enc: ^MTL.RenderCommandEncoder, q: ^Quad_Buffer) {
	if q.count == 0 {
		return
	}
	enc->setVertexBuffer(q.buffer, 0, 0)
	enc->drawPrimitives(.TriangleStrip, 0, 4, NS.UInteger(q.count))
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
}

// The GPU objects that a renderer, or a frame, has a reference to: the
// buffers and the textures of the glyphs. The textures of the pictures
// are the renderer's (`Renderer.textures`); a frame has its own
// references to the ones that it draws.
@(private)
objects :: proc(r: ^Renderer) -> [7]rawptr {
	return {r.rects.buffer, r.selection.buffer, r.glyphs.buffer, r.overlay.buffer, r.gray.texture, r.color.texture, r.pictures.buffer}
}

@(private)
release_objects :: proc(r: ^Renderer) {
	for object in objects(r) {
		if object != nil {
			objc_release(object)
		}
	}
}

frame_begin :: proc(r: ^Renderer, scroll_px: f32) -> Frame {
	for object in objects(r) {
		if object != nil {
			objc_retain(object)
		}
	}
	frame := Frame{state = r^, scroll_px = scroll_px}
	frame.textures, frame.draws = nil, nil
	if len(r.draws) > 0 {
		frame.draws = make([dynamic]Picture_Draw, len(r.draws))
		copy(frame.draws[:], r.draws[:])
		for draw in frame.draws {
			objc_retain(draw.texture)
		}
	}
	return frame
}

@(private)
frame_release :: proc(f: ^Frame) {
	release_objects(&f.state)
	for draw in f.draws {
		objc_release(draw.texture)
	}
	delete(f.draws)
	f.draws = nil
}

// Draws the frame and gives its references back. `with_window`: the frame
// goes to the screen in the caller's Core Animation transaction, together
// with the changes of the window and of the views in it (a new size), and
// not at once. This is state of the layer, set for each frame: the caller
// lets one frame at a time run for a layer.
frame_draw :: proc(f: ^Frame, with_window: bool) {
	defer frame_release(f)
	if shared.pipeline == nil || f.width <= 0 || f.height <= 0 {
		return
	}
	f.layer->setPresentsWithTransaction(with_window)
	drawable := f.layer->nextDrawable()
	if drawable == nil {
		return
	}
	pass := MTL.RenderPassDescriptor.renderPassDescriptor()
	att := pass->colorAttachments()->objectAtIndexedSubscript(0)
	att->setTexture(drawable->texture())
	att->setLoadAction(.Clear)
	att->setStoreAction(.Store)
	// Transparent: the host view behind the layer paints the page color.
	att->setClearColor(MTL.ClearColor{0, 0, 0, 0})

	cb := shared.queue->commandBuffer()
	enc := cb->renderCommandEncoderWithDescriptor(pass)
	if f.gray.texture != nil {
		uniforms := Uniforms {
			viewport = {f.width * f.scale, f.height * f.scale},
			scroll   = {0, f.scroll_px},
		}
		texture := drawable->texture()
		clip := MTL.ScissorRect {
			width  = min(NS.UInteger(max(f.page_width * f.scale, 1)), texture->width()),
			height = texture->height(),
		}
		MTL.RenderCommandEncoder_setScissorRects_slice(enc, {clip})
		enc->setRenderPipelineState(shared.pipeline)
		enc->setVertexBytes(&uniforms, size_of(Uniforms), 1)
		enc->setFragmentTexture(f.gray.texture, 0)
		enc->setFragmentTexture(f.color.texture != nil ? f.color.texture : f.gray.texture, 1)
		// A texture in each place that the shader has, also with no picture.
		enc->setFragmentTexture(f.gray.texture, 2)
		draw_quads(enc, &f.rects)
		draw_quads(enc, &f.selection)
		// Each picture is a draw of one quad with its texture. Over the
		// selection, as the text is: a selection that has a picture in
		// it shows around the picture and does not cover it.
		for draw in f.draws {
			enc->setVertexBuffer(f.pictures.buffer, NS.UInteger(draw.quad * size_of(base.Quad)), 0)
			enc->setFragmentTexture(draw.texture, 2)
			enc->drawPrimitives(.TriangleStrip, 0, 4, 1)
		}
		draw_quads(enc, &f.glyphs)
		draw_quads(enc, &f.overlay)
	}
	enc->endEncoding()
	if with_window {
		cb->commit()
		cb->waitUntilScheduled()
		drawable->present()
		return
	}
	cb->presentDrawable(drawable)
	cb->commit()
}
