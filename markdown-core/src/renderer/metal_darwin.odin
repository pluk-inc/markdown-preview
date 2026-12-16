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
	fade:     [2]f32, // x: how much of each quad shows, 0 to 1; y: not used
}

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
}

// One picture of a display list: its number, and its quad in the buffer
// of the picture quads. `texture`: only in the list of a frame, the
// pixels that the picture had when the frame started; the renderer's
// list has the number only, so other pixels for a picture need no new
// list.
@(private)
Picture_Draw :: struct {
	id:      u32,
	quad:    int,
	texture: ^MTL.Texture,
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

// With no surface (`surface` nil, for paper) the renderer makes no GPU
// object, and has no size: a frame of it draws nothing.
init :: proc(r: ^Renderer, surface: rawptr) {
	if surface == nil {
		return
	}
	shared_init()
	r.layer = cast(^CA.MetalLayer)surface
	r.layer->setDevice(shared.device)
	r.layer->setPixelFormat(.BGRA8Unorm)
	// The values that the shader writes are sRGB values, as the colors of
	// the style, the glyph images, and the pixels of pictures are: the
	// layer says so, and the system matches them to the display, as it
	// does for the views of the window and for a web page. A layer with no
	// color space has its values go to the display as they are, which on
	// a display of wider colors (P3) shows each color stronger than the
	// same color in the rest of the window. The format stays one of plain
	// values (not `_sRGB`): the blend of the shader is in sRGB values, as
	// it is in CoreGraphics and in a web page.
	srgb := CG.ColorSpaceCreateWithName(CG.ColorSpaceSRGB)
	r.layer->setColorspace(srgb)
	CG.ColorSpaceRelease(srgb)
	r.layer->setFramebufferOnly(true)
}

has_surface :: proc(r: ^Renderer) -> bool {
	return r.layer != nil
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
	if r.layer == nil {
		return
	}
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
	if r.layer == nil {
		return
	}
	replace_quads(&r.rects, rects)
	replace_quads(&r.glyphs, glyphs)
	r.shown += 1
	clear(&r.draws)
	quads := make([]base.Quad, len(pictures), context.temp_allocator)
	for picture, i in pictures {
		// The instance of a picture for the shader: the part of its
		// pixels that it shows in `uv` and `uvsize`, and the radius of
		// its corners (`uv.x` of the display list) as the bits of its
		// color, which a picture does not use.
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
	region := MTL.Region{{0, 0, 0}, {NS.UInteger(width), NS.UInteger(height), 1}}
	texture->replaceRegion(region, 0, pixels, NS.UInteger(stride))
	return {texture = texture, width = width, height = height}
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
			objc_release(picture.texture)
			return false
		}
		// A frame that the GPU still draws has its own reference.
		objc_release(old.texture)
	}
	picture := picture
	// A picture that is not in the display list now keeps its age.
	picture.used = has ? old.used : r.shown
	r.textures[id] = picture
	return !has
}

// Frees pixels that no renderer took.
picture_drop :: proc(picture: Picture_Texture) {
	if picture.texture != nil {
		objc_release(picture.texture)
	}
}

// Frees the pixels of a picture that went: its number can be another
// picture's later.
picture_remove :: proc(r: ^Renderer, id: u32) {
	if entry, has := r.textures[id]; has {
		objc_release(entry.texture)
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
		objc_release(entry.texture)
		delete_key(&r.textures, oldest)
		append(evicted, oldest)
	}
}

pictures_clear :: proc(r: ^Renderer) {
	for _, entry in r.textures {
		objc_release(entry.texture)
	}
	clear(&r.textures)
	clear(&r.draws)
}

set_selection :: proc(r: ^Renderer, quads: []base.Quad) {
	if r.layer == nil {
		return
	}
	replace_quads(&r.selection, quads)
}

set_overlay :: proc(r: ^Renderer, quads: []base.Quad) {
	if r.layer == nil {
		return
	}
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
	if r.layer == nil || cache.gray.w == 0 {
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
	slide:       Maybe(Slide),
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

frame_begin :: proc(r: ^Renderer, scroll_px: f32, slide: Maybe(Slide) = nil) -> Frame {
	for object in objects(r) {
		if object != nil {
			objc_retain(object)
		}
	}
	frame := Frame{state = r^, scroll_px = scroll_px, slide = slide}
	frame.textures, frame.draws = nil, nil
	if len(r.draws) > 0 {
		frame.draws = make([dynamic]Picture_Draw, 0, len(r.draws))
		for draw in r.draws {
			if entry, has := r.textures[draw.id]; has {
				objc_retain(entry.texture)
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
		objc_release(draw.texture)
	}
	delete(f.draws)
	f.draws = nil
}

// An image of the layer that a frame draws into.
Drawable :: ^CA.MetalDrawable

// The layer has a size, and a frame of it draws into a drawable.
has_size :: proc(r: ^Renderer) -> bool {
	return r.layer != nil && r.width > 0 && r.height > 0
}

// Waits for a free drawable of the layer and keeps it for a frame (a
// reference of its own): a frame can then take the state of the view
// after the wait, not before it. Nil when the layer has no size, or after
// the timeout of the layer.
drawable_wait :: proc(r: ^Renderer) -> Drawable {
	if !has_size(r) {
		return nil
	}
	drawable := r.layer->nextDrawable()
	if drawable != nil {
		objc_retain(drawable)
	}
	return drawable
}

// Lets the layer give its drawables back to the system. It has no call
// for that, but a new size lets the old images go; the size goes back at
// once, so the next frame has the right one.
release_drawables :: proc(r: ^Renderer) {
	if !has_size(r) {
		return
	}
	size := r.layer->drawableSize()
	r.layer->setDrawableSize(CG.Size{size.width + 1, size.height})
	r.layer->setDrawableSize(size)
}

// Gives back a drawable of `drawable_wait` that no frame used.
drawable_drop :: proc(drawable: Drawable) {
	if drawable != nil {
		objc_release(drawable)
	}
}

// Draws the frame and gives its references back. `with_window`: the frame
// goes to the screen in the caller's Core Animation transaction, together
// with the changes of the window and of the views in it (a new size), and
// not at once. This is state of the layer, set for each frame: the caller
// lets one frame at a time run for a layer. `drawable`: one of
// `drawable_wait`, of the size of the layer now, which this takes; with
// none (no size, or the layer's timeout) the frame draws nothing.
frame_draw :: proc(f: ^Frame, with_window: bool, drawable: Drawable) {
	defer frame_release(f)
	defer drawable_drop(drawable)
	if shared.pipeline == nil || drawable == nil {
		return
	}
	f.layer->setPresentsWithTransaction(with_window)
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
		texture := drawable->texture()
		width := min(NS.UInteger(max(f.page_width * f.scale, 1)), texture->width())
		height := texture->height()
		enc->setRenderPipelineState(shared.pipeline)
		enc->setFragmentTexture(f.gray.texture, 0)
		enc->setFragmentTexture(f.color.texture != nil ? f.color.texture : f.gray.texture, 1)
		// The bands of a slide (`Slide`): the page down to the part that
		// fades, that part down to the cut, and from the cut on what is
		// `shift` below it. With no slide, all of the view is the last.
		slide := f.slide.? or_else Slide{}
		cut := min(NS.UInteger(max(slide.cut, 0)), height)
		top := min(NS.UInteger(max(slide.fade_top, 0)), cut)
		bands := [3]struct {
			y, end:        NS.UInteger,
			scroll, alpha: f32,
		}{{0, top, f.scroll_px, 1}, {top, cut, f.scroll_px, slide.alpha}, {cut, height, f.scroll_px + slide.shift, 1}}
		for band in bands {
			if band.end <= band.y {
				continue
			}
			uniforms := Uniforms {
				viewport = {f.width * f.scale, f.height * f.scale},
				scroll   = {0, band.scroll},
				fade     = {1, 0},
			}
			MTL.RenderCommandEncoder_setScissorRects_slice(enc, {MTL.ScissorRect{y = band.y, width = width, height = band.end - band.y}})
			enc->setVertexBytes(&uniforms, size_of(Uniforms), 1)
			// A texture in each place that the shader has, also with no picture.
			enc->setFragmentTexture(f.gray.texture, 2)
			draw_quads(enc, &f.rects)
			draw_quads(enc, &f.selection)
			// The text and the pictures of a band that fades.
			if band.alpha != 1 {
				uniforms.fade.x = band.alpha
				enc->setVertexBytes(&uniforms, size_of(Uniforms), 1)
			}
			// Each picture is a draw of one quad with its texture. Over the
			// selection, as the text is: a selection that has a picture in
			// it shows around the picture and does not cover it.
			for draw in f.draws {
				enc->setVertexBuffer(f.pictures.buffer, NS.UInteger(draw.quad * size_of(base.Quad)), 0)
				enc->setFragmentTexture(draw.texture, 2)
				enc->drawPrimitives(.TriangleStrip, 0, 4, 1)
			}
			draw_quads(enc, &f.glyphs)
			if band.alpha != 1 {
				uniforms.fade.x = 1
				enc->setVertexBytes(&uniforms, size_of(Uniforms), 1)
			}
			draw_quads(enc, &f.overlay)
		}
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
