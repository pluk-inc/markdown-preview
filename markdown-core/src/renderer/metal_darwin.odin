package renderer

import "../base"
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
object_retain :: proc(object: rawptr) {
	if object != nil {
		objc_retain(object)
	}
}

@(private)
object_release :: proc(object: rawptr) {
	if object != nil {
		objc_release(object)
	}
}

@(private)
buffer_make :: proc(quads: []base.Quad) -> Buffer {
	size := len(quads) * size_of(base.Quad)
	buffer := shared.device->newBufferWithLength(NS.UInteger(size), {})
	if buffer != nil {
		mem.copy_non_overlapping(buffer->contents(), raw_data(quads), size)
	}
	return buffer
}

@(private)
texture_make :: proc(kind: Texture_Kind, width, height: int) -> Texture {
	format: MTL.PixelFormat = kind == .Gray ? .R8Unorm : .BGRA8Unorm
	desc := MTL.TextureDescriptor.texture2DDescriptorWithPixelFormat(format, NS.UInteger(width), NS.UInteger(height), false)
	return shared.device->newTextureWithDescriptor(desc)
}

@(private)
texture_write :: proc(texture: Texture, y, rows, row_size, stride: int, pixels: [^]u8) -> bool {
	region := MTL.Region{{0, NS.UInteger(y), 0}, {texture->width(), NS.UInteger(rows), 1}}
	texture->replaceRegion(region, 0, pixels, NS.UInteger(stride))
	return true
}

@(private)
Uniforms :: struct {
	viewport: [2]f32,
	scroll:   [2]f32,
	fade:     [2]f32, // x: how much of each quad shows, 0 to 1; y: not used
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

// The pixels of a picture on the GPU: a texture of its own, not a place
// in an atlas, so a picture of any size is one more texture and goes
// when it is not shown.
Picture_Pixels :: Texture

@(private)
Buffer :: ^MTL.Buffer

@(private)
Texture :: ^MTL.Texture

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
	pictures:      Quad_Buffer,
	using store:   Picture_Store,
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

// `page_width`: nothing of the page is drawn right of it, also not a table
// that is wider than the page.
resize :: proc(r: ^Renderer, width, height, scale, page_width: f32) {
	r.width, r.height, r.scale = width, height, scale
	r.page_width = page_width
	if !has_surface(r) {
		return
	}
	r.layer->setContentsScale(f64(scale))
	r.layer->setDrawableSize(CG.Size{f64(width * scale), f64(height * scale)})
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
	texture := texture_make(.Color, width, height)
	if texture == nil {
		return
	}
	texture_write(texture, 0, height, width * 4, stride, pixels)
	return {texture = texture, width = width, height = height}
}

picture_drop :: proc(picture: Picture_Texture) {
	object_release(picture.texture)
}

@(private)
draw_quads :: proc(enc: ^MTL.RenderCommandEncoder, q: ^Quad_Buffer) {
	if q.count == 0 {
		return
	}
	enc->setVertexBuffer(q.buffer, 0, 0)
	enc->drawPrimitives(.TriangleStrip, 0, 4, NS.UInteger(q.count))
}

// An image of the layer that a frame draws into.
Drawable :: ^CA.MetalDrawable

// The layer has a size, and a frame of it draws into a drawable.
has_size :: proc(r: ^Renderer) -> bool {
	return has_surface(r) && r.width > 0 && r.height > 0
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
	last := shared.queue->commandBuffer()
	last->commit()
	last->waitUntilScheduled()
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
		for band in frame_bands(f, int(height)) {
			if band.end <= band.y {
				continue
			}
			uniforms := Uniforms {
				viewport = {f.width * f.scale, f.height * f.scale},
				scroll   = {0, band.scroll},
				fade     = {1, 0},
			}
			MTL.RenderCommandEncoder_setScissorRects_slice(enc, {MTL.ScissorRect{y = NS.UInteger(band.y), width = width, height = NS.UInteger(band.end - band.y)}})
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
