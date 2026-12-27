package renderer

import gl "../../pkg/gles"
import "../base"
import "../text"
import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:sync"

Surface :: struct {
	user: rawptr,
	take: proc "c" (user: rawptr, width, height: i32, stride: ^i32) -> [^]u8,
	give: proc "c" (user: rawptr, pixels: [^]u8, drawn, with_window: bool),
	share: proc "c" (user: rawptr, image: ^Shared_Image, with_window: bool) -> bool,
}

@(private)
Kind :: enum u8 {
	Quads,
	Gray,
	Color,
	Picture,
}

@(private)
Upload :: struct {
	y, rows: int,
	pixels:  []u8,
}

@(private)
Object :: struct {
	refs:    int,
	kind:    Kind,
	name:    u32,
	w, h:    int,
	lock:    sync.Mutex,
	uploads: [dynamic]Upload,
}

@(private)
Buffer :: ^Object

@(private)
Texture :: ^Object

Picture_Pixels :: Texture

Renderer :: struct {
	surface:       Maybe(Surface),
	width, height: f32,
	scale:         f32,
	page_width:    f32,
	rects:         Quad_Buffer,
	selection:     Quad_Buffer,
	glyphs:        Quad_Buffer,
	overlay:       Quad_Buffer,
	gray:          Atlas_Texture,
	color:         Atlas_Texture,
	pictures:      Quad_Buffer,
	using store:   Picture_Store,
}

@(private)
object_make :: proc(kind: Kind, w, h: int) -> ^Object {
	object := new(Object, runtime.default_allocator())
	if object != nil {
		object^ = {refs = 1, kind = kind, w = w, h = h}
		object.uploads.allocator = runtime.default_allocator()
	}
	return object
}

@(private)
buffer_make :: proc(quads: []base.Quad) -> Buffer {
	size := len(quads) * size_of(base.Quad)
	buffer := object_make(.Quads, size, 1)
	if buffer != nil && !texture_write(buffer, 0, 1, size, size, cast([^]u8)raw_data(quads)) {
		object_release(buffer)
		return nil
	}
	return buffer
}

@(private)
texture_make :: proc(kind: Texture_Kind, width, height: int) -> Texture {
	return object_make(kind == .Gray ? .Gray : .Color, width, height)
}

@(private)
texture_write :: proc(object: ^Object, y, rows, row_size, stride: int, pixels: [^]u8) -> bool {
	bytes, err := mem.make_aligned([]u8, rows * row_size, 16, runtime.default_allocator())
	if err != nil {
		return false
	}
	if stride == row_size {
		copy(bytes, pixels[:rows * row_size])
	} else {
		for row in 0 ..< rows {
			copy(bytes[row * row_size:][:row_size], pixels[row * stride:][:row_size])
		}
	}
	sync.guard(&object.lock)
	#reverse for waits, i in object.uploads {
		if waits.y >= y && waits.y + waits.rows <= y + rows {
			delete(waits.pixels, runtime.default_allocator())
			ordered_remove(&object.uploads, i)
		}
	}
	if _, full := append(&object.uploads, Upload{y, rows, bytes}); full != nil {
		delete(bytes, runtime.default_allocator())
		return false
	}
	return true
}

@(private)
object_retain :: proc(object: rawptr) {
	if object != nil {
		sync.atomic_add(&(cast(^Object)object).refs, 1)
	}
}

@(private)
object_release :: proc(object: rawptr) {
	object := cast(^Object)object
	if object == nil || sync.atomic_sub(&object.refs, 1) != 1 {
		return
	}
	uploads_free(object)
	delete(object.uploads)
	if object.name != 0 {
		sync.guard(&gpu.dead_lock)
		dead := object.kind == .Quads ? &gpu.dead_buffers : &gpu.dead_textures
		dead.allocator = runtime.default_allocator()
		append(dead, object.name)
	}
	free(object, runtime.default_allocator())
}

@(private)
uploads_free :: proc(object: ^Object) {
	for upload in object.uploads {
		delete(upload.pixels, runtime.default_allocator())
	}
	clear(&object.uploads)
}

init :: proc(r: ^Renderer, surface: rawptr) {
	if surface != nil {
		r.surface = (cast(^Surface)surface)^
	}
}

has_surface :: proc(r: ^Renderer) -> bool {
	return r.surface != nil
}

resize :: proc(r: ^Renderer, width, height, scale, page_width: f32) {
	r.width, r.height, r.scale = width, height, scale
	r.page_width = page_width
}

picture_make :: proc(pixels: [^]u8, width, height, stride: int) -> (picture: Picture_Texture) {
	if pixels == nil || width <= 0 || height <= 0 || stride < width * 4 {
		return
	}
	every := (max(width, height) + text.TEXTURE_MOST - 1) / text.TEXTURE_MOST
	from, w, h, row := pixels, width, height, stride
	if every > 1 {
		w, h = max(width / every, 1), max(height / every, 1)
		row = w * 4
		smaller, err := make([]u8, row * h, runtime.default_allocator())
		if err != nil {
			return
		}
		for y in 0 ..< h {
			for x in 0 ..< w {
				left, top := x * width / w, y * height / h
				right, bottom := (x + 1) * width / w, (y + 1) * height / h
				sums: [4]int
				count := 0
				for sy in top ..< bottom {
					for sx in left ..< right {
						for c in 0 ..< 4 {
							sums[c] += int(pixels[sy * stride + sx * 4 + c])
						}
						count += 1
					}
				}
				for c in 0 ..< 4 {
					smaller[y * row + x * 4 + c] = u8(sums[c] / count)
				}
			}
		}
		from = raw_data(smaller)
	}
	defer if every > 1 {
		free(from, runtime.default_allocator())
	}
	texture := object_make(.Picture, w, h)
	if texture == nil {
		return
	}
	if !texture_write(texture, 0, h, w * 4, row, from) {
		object_release(texture)
		return
	}
	return {texture = texture, width = width, height = height}
}

picture_drop :: proc(picture: Picture_Texture) {
	object_release(picture.texture)
}

Drawable :: ^Image

Image :: struct {
	surface:      Surface,
	pixels:       [^]u8,
	w, h, stride: i32,
}

@(private)
pixel_size :: proc(r: ^Renderer) -> (w, h: i32) {
	return i32(r.width * r.scale + 0.5), i32(r.height * r.scale + 0.5)
}

has_size :: proc(r: ^Renderer) -> bool {
	w, h := pixel_size(r)
	return has_surface(r) && w > 0 && h > 0
}

drawable_wait :: proc(r: ^Renderer) -> Drawable {
	if !has_size(r) {
		return nil
	}
	w, h := pixel_size(r)
	drawable := new(Image, runtime.default_allocator())
	drawable^ = {surface = r.surface.?, w = w, h = h}
	if (drawable.surface.share == nil || sync.atomic_load(&shared.off)) && !drawable_take(drawable) {
		free(drawable, runtime.default_allocator())
		return nil
	}
	return drawable
}

@(private)
drawable_take :: proc(d: Drawable) -> bool {
	d.pixels = d.surface.take(d.surface.user, d.w, d.h, &d.stride)
	return d.pixels != nil
}

release_drawables :: proc(r: ^Renderer) {
	if surface, has := r.surface.?; has && surface.share != nil {
		shared_empty()
	}
}

drawable_drop :: proc(drawable: Drawable) {
	drawable_give(drawable, false, false)
}

@(private)
drawable_give :: proc(d: Drawable, drawn, with_window: bool) {
	if d != nil {
		if d.pixels != nil {
			d.surface.give(d.surface.user, d.pixels, drawn, with_window)
		}
		free(d, runtime.default_allocator())
	}
}

@(private)
gpu: struct {
	lock:          sync.Mutex,
	made, failed:  bool,
	display:       rawptr,
	ctx:           rawptr,
	program, vao:  u32,
	viewport:      i32,
	scroll:        i32,
	fade:          i32,
	target, frame: u32,
	w, h:          i32,
	dead_lock:     sync.Mutex,
	dead_buffers:  [dynamic]u32,
	dead_textures: [dynamic]u32,
}

@(private)
Current :: struct {
	api:                      u32,
	display, draw, read, ctx: rawptr,
}

@(private)
gpu_enter :: proc() -> (before: Current, ok: bool) {
	before = {gl.eglQueryAPI(), gl.eglGetCurrentDisplay(), gl.eglGetCurrentSurface(gl.EGL_DRAW), gl.eglGetCurrentSurface(gl.EGL_READ), gl.eglGetCurrentContext()}
	if gpu.failed {
		return
	}
	if !gpu.made {
		gpu.made = true
		gpu.display = gl.eglGetPlatformDisplay(gl.EGL_PLATFORM_SURFACELESS_MESA, nil, nil)
		if gpu.display == nil || gl.eglInitialize(gpu.display, nil, nil) == 0 {
			gpu.failed = true
			fmt.eprintln("mdcore: no EGL display")
			return
		}
		gl.eglBindAPI(gl.EGL_OPENGL_ES_API)
		attributes := [?]i32{gl.EGL_CONTEXT_MAJOR_VERSION, 3, gl.EGL_NONE}
		gpu.ctx = gl.eglCreateContext(gpu.display, nil, nil, &attributes[0])
		if gpu.ctx == nil || gl.eglMakeCurrent(gpu.display, nil, nil, gpu.ctx) == 0 || !gpu_make() {
			gpu.failed = true
			fmt.eprintln("mdcore: no OpenGL ES 3 context")
			gpu_leave(before)
			return
		}
		return before, true
	}
	gl.eglBindAPI(gl.EGL_OPENGL_ES_API)
	ok = gl.eglMakeCurrent(gpu.display, nil, nil, gpu.ctx) != 0
	if !ok {
		gpu_leave(before)
	}
	return
}

@(private)
gpu_leave :: proc(before: Current) {
	gl.eglMakeCurrent(gpu.display, nil, nil, nil)
	gl.eglBindAPI(before.api)
	if before.ctx != nil {
		gl.eglMakeCurrent(before.display, before.draw, before.read, before.ctx)
	}
}

@(private)
gpu_fault :: proc() -> (fault: bool) {
	for _ in 0 ..< 8 {
		if gl.glGetError() == 0 {
			break
		}
		fault = true
	}
	return
}

@(private)
gpu_make :: proc() -> bool {
	shader :: proc(kind: u32, source: string) -> u32 {
		made := gl.glCreateShader(kind)
		text, size := cstring(raw_data(source)), i32(len(source))
		gl.glShaderSource(made, 1, &text, &size)
		gl.glCompileShader(made)
		ok: i32
		gl.glGetShaderiv(made, gl.COMPILE_STATUS, &ok)
		if ok == 0 {
			log: [1024]u8
			length: i32
			gl.glGetShaderInfoLog(made, len(log), &length, &log[0])
			fmt.eprintln("mdcore: shader:", string(log[:length]))
		}
		return made
	}
	vertex, fragment := shader(gl.VERTEX_SHADER, #load("shaders/quad.vert", string)), shader(gl.FRAGMENT_SHADER, #load("shaders/quad.frag", string))
	gpu.program = gl.glCreateProgram()
	gl.glAttachShader(gpu.program, vertex)
	gl.glAttachShader(gpu.program, fragment)
	gl.glLinkProgram(gpu.program)
	gl.glDeleteShader(vertex)
	gl.glDeleteShader(fragment)
	ok: i32
	gl.glGetProgramiv(gpu.program, gl.LINK_STATUS, &ok)
	if ok == 0 {
		return false
	}
	gl.glUseProgram(gpu.program)
	for name, i in ([]cstring{"u_gray", "u_color", "u_picture"}) {
		gl.glUniform1i(gl.glGetUniformLocation(gpu.program, name), i32(i))
	}
	gpu.viewport = gl.glGetUniformLocation(gpu.program, "u_viewport")
	gpu.scroll = gl.glGetUniformLocation(gpu.program, "u_scroll")
	gpu.fade = gl.glGetUniformLocation(gpu.program, "u_fade")
	gl.glGenVertexArrays(1, &gpu.vao)
	gl.glBindVertexArray(gpu.vao)
	for i in u32(0) ..< 7 {
		gl.glEnableVertexAttribArray(i)
		gl.glVertexAttribDivisor(i, 1)
	}
	gl.glEnable(gl.BLEND)
	gl.glEnable(gl.SCISSOR_TEST)
	gl.glBlendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
	gl.glPixelStorei(gl.UNPACK_ALIGNMENT, 1)
	gl.glGenRenderbuffers(1, &gpu.target)
	gl.glGenFramebuffers(1, &gpu.frame)
	return !gpu_fault()
}

@(private)
gpu_size :: proc(w, h: i32) -> bool {
	if gpu.w >= w && gpu.h >= h {
		return true
	}
	w, h := max(w, gpu.w), max(h, gpu.h)
	gl.glBindRenderbuffer(gl.RENDERBUFFER, gpu.target)
	gl.glRenderbufferStorage(gl.RENDERBUFFER, gl.RGBA8, w, h)
	gl.glBindFramebuffer(gl.FRAMEBUFFER, gpu.frame)
	gl.glFramebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, gpu.target)
	ok := gl.glCheckFramebufferStatus(gl.FRAMEBUFFER) == gl.FRAMEBUFFER_COMPLETE
	gpu.w, gpu.h = ok ? w : 0, ok ? h : 0
	return ok
}

@(private)
gpu_bury :: proc() {
	sync.guard(&gpu.dead_lock)
	if len(gpu.dead_buffers) > 0 {
		gl.glDeleteBuffers(i32(len(gpu.dead_buffers)), raw_data(gpu.dead_buffers))
	}
	if len(gpu.dead_textures) > 0 {
		gl.glDeleteTextures(i32(len(gpu.dead_textures)), raw_data(gpu.dead_textures))
	}
	clear(&gpu.dead_buffers)
	clear(&gpu.dead_textures)
	shared_bury()
}

@(private)
object_ready :: proc(object: ^Object) -> bool {
	if object == nil {
		return false
	}
	sync.guard(&object.lock)
	if len(object.uploads) == 0 && object.name != 0 {
		return true
	}
	if object.kind == .Quads {
		pixels := object.uploads[0].pixels
		gl.glGenBuffers(1, &object.name)
		gl.glBindBuffer(gl.ARRAY_BUFFER, object.name)
		gl.glBufferData(gl.ARRAY_BUFFER, len(pixels), raw_data(pixels), gl.STATIC_DRAW)
		if gpu_fault() {
			gl.glDeleteBuffers(1, &object.name)
			object.name = 0
			return false
		}
		uploads_free(object)
		return true
	}
	format, inside := u32(gl.RGBA), u32(gl.RGBA8)
	if object.kind == .Gray {
		format, inside = gl.RED, gl.R8
	}
	made := object.name == 0
	if made {
		gl.glGenTextures(1, &object.name)
	}
	gl.glBindTexture(gl.TEXTURE_2D, object.name)
	if made {
		filter := i32(object.kind == .Picture ? gl.LINEAR : gl.NEAREST)
		gl.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter)
		gl.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter)
		gl.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
		gl.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
		if object.kind != .Gray {
			gl.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_SWIZZLE_R, gl.BLUE)
			gl.glTexParameteri(gl.TEXTURE_2D, gl.TEXTURE_SWIZZLE_B, gl.RED)
		}
		gl.glTexStorage2D(gl.TEXTURE_2D, 1, inside, i32(object.w), i32(object.h))
	}
	for upload in object.uploads {
		gl.glTexSubImage2D(gl.TEXTURE_2D, 0, 0, i32(upload.y), i32(object.w), i32(upload.rows), format, gl.UNSIGNED_BYTE, raw_data(upload.pixels))
	}
	if gpu_fault() {
		if made {
			gl.glDeleteTextures(1, &object.name)
			object.name = 0
		}
		return false
	}
	uploads_free(object)
	return true
}

@(private)
texture_use :: proc(unit: u32, object: ^Object) {
	gl.glActiveTexture(gl.TEXTURE0 + unit)
	gl.glBindTexture(gl.TEXTURE_2D, object.name)
}

@(private)
draw_quads :: proc(q: Quad_Buffer, from := 0, count := -1) {
	count := count < 0 ? q.count : count
	if count == 0 || q.buffer == nil {
		return
	}
	SIZE :: size_of(base.Quad)
	at := uintptr(from * SIZE)
	gl.glBindBuffer(gl.ARRAY_BUFFER, q.buffer.name)
	gl.glVertexAttribPointer(0, 2, gl.FLOAT, false, SIZE, at + offset_of(base.Quad, pos))
	gl.glVertexAttribPointer(1, 2, gl.FLOAT, false, SIZE, at + offset_of(base.Quad, size))
	gl.glVertexAttribPointer(2, 2, gl.FLOAT, false, SIZE, at + offset_of(base.Quad, uv))
	gl.glVertexAttribPointer(3, 2, gl.FLOAT, false, SIZE, at + offset_of(base.Quad, uvsize))
	gl.glVertexAttribPointer(4, 4, gl.UNSIGNED_BYTE, true, SIZE, at + offset_of(base.Quad, color))
	gl.glVertexAttribIPointer(5, 1, gl.UNSIGNED_INT, SIZE, at + offset_of(base.Quad, kind))
	gl.glVertexAttribIPointer(6, 1, gl.UNSIGNED_INT, SIZE, at + offset_of(base.Quad, color))
	gl.glDrawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, i32(count))
}

frame_draw :: proc(f: ^Frame, with_window: bool, drawable: Drawable) {
	defer frame_release(f)
	if drawable == nil {
		return
	}
	drawn, needs_memory := frame_paint(f, with_window, drawable)
	if needs_memory && drawable_take(drawable) {
		drawn, _ = frame_paint(f, with_window, drawable)
	}
	drawable_give(drawable, drawn, with_window)
}

@(private)
frame_paint :: proc(f: ^Frame, with_window: bool, drawable: Drawable) -> (drawn, needs_memory: bool) {
	sync.guard(&gpu.lock)
	before, entered := gpu_enter()
	if !entered {
		return
	}
	defer gpu_leave(before)
	gpu_fault()
	gpu_bury()
	w, h := drawable.w, drawable.h
	image: ^Shared
	if drawable.pixels == nil {
		image = shared_take(w, h)
		if image == nil {
			return false, true
		}
	}
	defer if image != nil {
		shared_release(image)
	}
	if image == nil && !gpu_size(w, h) {
		return
	}
	gl.glBindFramebuffer(gl.FRAMEBUFFER, image != nil ? image.frame : gpu.frame)
	gl.glViewport(0, 0, w, h)
	gl.glScissor(0, 0, w, h)
	gl.glClearColor(0, 0, 0, 0)
	gl.glClear(gl.COLOR_BUFFER_BIT)
	gl.glActiveTexture(gl.TEXTURE0)
	for object in objects(&f.state) {
		if object != nil && !object_ready(cast(^Object)object) {
			return
		}
	}
	if f.gray.texture != nil {
		color := f.color.texture != nil ? f.color.texture : f.gray.texture
		texture_use(0, f.gray.texture)
		texture_use(1, color)
		gl.glUniform2f(gpu.viewport, f.width * f.scale, f.height * f.scale)
		width := min(i32(max(f.page_width * f.scale, 1)), w)
		for band in frame_bands(f, int(h)) {
			if band.end <= band.y {
				continue
			}
			gl.glScissor(0, i32(band.y), width, i32(band.end - band.y))
			gl.glUniform2f(gpu.scroll, 0, band.scroll)
			gl.glUniform1f(gpu.fade, 1)
			texture_use(2, f.gray.texture)
			draw_quads(f.rects)
			draw_quads(f.selection)
			gl.glUniform1f(gpu.fade, band.alpha)
			for draw in f.draws {
				gl.glActiveTexture(gl.TEXTURE0 + 2)
				if !object_ready(draw.texture) {
					return
				}
				texture_use(2, draw.texture)
				draw_quads(f.pictures, draw.quad, 1)
			}
			draw_quads(f.glyphs)
			gl.glUniform1f(gpu.fade, 1)
			draw_quads(f.overlay)
		}
	}
	if image != nil {
		gl.glFinish()
		if gpu_fault() {
			return
		}
		if drawable.surface.share(drawable.surface.user, image, with_window) {
			image = nil
			return
		}
		sync.atomic_store(&shared.off, true)
		return false, true
	}
	gl.glPixelStorei(gl.PACK_ROW_LENGTH, drawable.stride / 4)
	gl.glReadPixels(0, 0, w, h, gl.RGBA, gl.UNSIGNED_BYTE, drawable.pixels)
	return !gpu_fault(), false
}
