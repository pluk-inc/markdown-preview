package main

import "base:runtime"
import "core:slice"
import "core:sync"
import "core:thread"
import "core:time"

import mdcore "../../markdown-core/src"
import "../../markdown-core/src/renderer"
import "gtk:glib"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

Frame :: struct {
	texture:       ^gtk.Texture,
	width, height: i32,
	number:        int,
	y:             f64,
}

Request :: struct {
	y, target: f64,
	height:    f64,
}

Frames :: struct {
	core:    rawptr,
	display: ^gtk.Display,
	surface: renderer.Surface,
	page:    ^Page,
	pool:    ^Pool,
	thread:  ^thread.Thread,
	lock:    sync.Mutex,
	asked:   sync.Cond,
	made:    sync.Cond,
	request: Request,
	number:  int,
	drawing: int,
	done:    int,
	newest:  Frame,
	drawn:   Frame,
	tasks:   [dynamic]mdcore.Host_Task,
	stops:   bool,
	told:    uint,
	emptied: glib.uint_,
	hidden:  bool,
	size:    [2]i32,
}

Pool :: struct {
	lock:  sync.Mutex,
	users: int,
	size:  int,
	free:  [dynamic][^]u8,
}

Piece :: struct {
	pool:   ^Pool,
	pixels: [^]u8,
	size:   int,
}

@(private = "file")
shown: int

frames_start :: proc(page: ^Page) -> ^Frames {
	f := new(Frames)
	f.page = page
	f.pool = new(Pool)
	f.pool.users = 1
	f.display = gtk.gdk_display_get_default()
	gtk.gdk_display_get_dmabuf_formats(f.display)
	f.surface = {f, frame_take, frame_give, frame_share}
	f.core = mdcore.mdcore_create(&f.surface)
	f.thread = thread.create_and_start_with_poly_data(f, frames_run)
	return f
}

frames_stop :: proc(f: ^Frames) {
	sync.lock(&f.lock)
	f.stops = true
	sync.cond_signal(&f.asked)
	sync.unlock(&f.lock)
	thread.destroy(f.thread)
	if f.told != 0 {
		glib.source_remove(glib.uint_(f.told))
	}
	if f.emptied != 0 {
		glib.source_remove(f.emptied)
		mdcore.mdcore_release_drawables(f.core)
	}
	frame_drop(&f.newest)
	mdcore.mdcore_destroy(f.core)
	pool_leave(f.pool)
	delete(f.tasks)
	free(f)
}

frames_ask :: proc(f: ^Frames, request: Request) {
	sync.guard(&f.lock)
	f.request = request
	f.number += 1
	sync.cond_signal(&f.asked)
}

frames_newest :: proc(f: ^Frames, width, height: i32, wait, wait_size: time.Duration) -> (Frame, []mdcore.Host_Task) {
	sync.guard(&f.lock)
	start := time.tick_now()
	for f.done < f.number {
		fits := f.newest.width == width && f.newest.height == height
		left := (fits ? wait : wait_size) - time.tick_since(start)
		if left <= 0 || !sync.cond_wait_with_timeout(&f.made, &f.lock, left) {
			break
		}
	}
	if f.newest.texture != nil {
		gobj.object_ref(f.newest.texture)
	}
	return f.newest, slice.clone(f.tasks[:], context.temp_allocator)
}

frames_show :: proc(f: ^Frames) {
	shown += 1
	sync.guard(&f.lock)
	f.hidden = false
	sync.cond_signal(&f.asked)
}

frames_forget :: proc(f: ^Frames) {
	shown -= 1
	if shown == 0 && f.emptied == 0 {
		f.emptied = glib.idle_add(frames_empty, f)
	}
	sync.guard(&f.lock)
	f.hidden = true
	frame_drop(&f.newest)
	sync.guard(&f.pool.lock)
	pool_empty(f.pool)
	f.pool.size = 0
}

@(private = "file")
frames_empty :: proc "c" (data: rawptr) -> glib.boolean {
	context = runtime.default_context()
	f := cast(^Frames)data
	f.emptied = 0
	if shown == 0 {
		mdcore.mdcore_release_drawables(f.core)
	}
	return false
}

frame_drop :: proc(frame: ^Frame) {
	if frame.texture != nil {
		gobj.object_unref(frame.texture)
	}
	frame^ = {}
}

@(private = "file")
frames_run :: proc(f: ^Frames) {
	tasks: [dynamic]mdcore.Host_Task
	defer delete(tasks)
	for {
		sync.lock(&f.lock)
		for !f.stops && (f.hidden || f.done == f.number) {
			sync.cond_wait(&f.asked, &f.lock)
		}
		if f.stops {
			sync.unlock(&f.lock)
			return
		}
		request := f.request
		f.drawing = f.number
		sync.unlock(&f.lock)

		mdcore.mdcore_draw_toward(f.core, request.y, request.target)
		tasks_read(f.core, request.y, request.y + request.height, &tasks)

		sync.lock(&f.lock)
		f.done = f.drawing
		if f.hidden {
			frame_drop(&f.drawn)
		} else if f.drawn.texture != nil {
			frame_drop(&f.newest)
			f.newest, f.drawn = f.drawn, {}
			f.newest.y = request.y
			f.tasks, tasks = tasks, f.tasks
		}
		if f.told == 0 && !f.stops {
			f.told = uint(glib.idle_add_full(glib.PRIORITY_HIGH, frame_done, f, nil))
		}
		sync.cond_broadcast(&f.made)
		sync.unlock(&f.lock)
	}
}

@(private = "file")
frame_done :: proc "c" (data: rawptr) -> glib.boolean {
	context = runtime.default_context()
	f := cast(^Frames)data
	sync.lock(&f.lock)
	f.told = 0
	sync.unlock(&f.lock)
	page_frame_done(f.page)
	return false
}

@(private = "file")
frame_take :: proc "c" (user: rawptr, width, height: i32, stride: ^i32) -> [^]u8 {
	context = runtime.default_context()
	f := cast(^Frames)user
	f.size = {width, height}
	stride^ = width * 4
	return pool_take(f.pool, int(width) * int(height) * 4)
}

@(private = "file")
frame_give :: proc "c" (user: rawptr, pixels: [^]u8, drawn, with_window: bool) {
	context = runtime.default_context()
	f := cast(^Frames)user
	width, height := f.size.x, f.size.y
	size := int(width) * int(height) * 4
	if !drawn {
		pool_give(f.pool, pixels, size)
		return
	}
	pool_enter(f.pool)
	bytes := glib.bytes_new_with_free_func(pixels, glib.size(size), piece_free, new_clone(Piece{f.pool, pixels, size}))
	texture := gtk.gdk_memory_texture_new(width, height, .MEMORY_R8G8B8A8_PREMULTIPLIED, bytes, glib.size(width) * 4)
	glib.bytes_unref(bytes)
	frame_drop(&f.drawn)
	f.drawn = {texture = texture, width = width, height = height, number = f.drawing}
}

@(private = "file")
frame_share :: proc "c" (user: rawptr, image: ^renderer.Shared_Image, with_window: bool) -> bool {
	context = runtime.default_context()
	f := cast(^Frames)user
	builder := gtk.gdk_dmabuf_texture_builder_new()
	defer gobj.object_unref(builder)
	gtk.gdk_dmabuf_texture_builder_set_display(builder, f.display)
	gtk.gdk_dmabuf_texture_builder_set_width(builder, u32(image.width))
	gtk.gdk_dmabuf_texture_builder_set_height(builder, u32(image.height))
	gtk.gdk_dmabuf_texture_builder_set_fourcc(builder, glib.uint32(image.fourcc))
	gtk.gdk_dmabuf_texture_builder_set_modifier(builder, glib.uint64(image.modifier))
	gtk.gdk_dmabuf_texture_builder_set_premultiplied(builder, true)
	gtk.gdk_dmabuf_texture_builder_set_n_planes(builder, u32(image.planes))
	for i in 0 ..< image.planes {
		gtk.gdk_dmabuf_texture_builder_set_fd(builder, u32(i), image.fds[i])
		gtk.gdk_dmabuf_texture_builder_set_stride(builder, u32(i), u32(image.strides[i]))
		gtk.gdk_dmabuf_texture_builder_set_offset(builder, u32(i), u32(image.offsets[i]))
	}
	error: ^glib.Error
	texture := gtk.gdk_dmabuf_texture_builder_build(builder, cast(glib.DestroyNotify)rawptr(image.release), image, &error)
	if texture == nil {
		glib.clear_error(&error)
		return false
	}
	frame_drop(&f.drawn)
	f.drawn = {texture = texture, width = image.width, height = image.height, number = f.drawing}
	return true
}

@(private = "file")
piece_free :: proc "c" (data: rawptr) {
	context = runtime.default_context()
	piece := cast(^Piece)data
	pool_give(piece.pool, piece.pixels, piece.size)
	pool_leave(piece.pool)
	free(piece)
}

@(private = "file")
pool_enter :: proc(p: ^Pool) {
	sync.guard(&p.lock)
	p.users += 1
}

@(private = "file")
pool_leave :: proc(p: ^Pool) {
	sync.lock(&p.lock)
	p.users -= 1
	last := p.users == 0
	sync.unlock(&p.lock)
	if last {
		pool_empty(p)
		delete(p.free)
		free(p)
	}
}

@(private = "file")
pool_empty :: proc(p: ^Pool) {
	for pixels in p.free {
		glib.free(pixels)
	}
	clear(&p.free)
}

@(private = "file")
pool_take :: proc(p: ^Pool, size: int) -> [^]u8 {
	sync.guard(&p.lock)
	if p.size != size {
		pool_empty(p)
		p.size = size
	}
	if pixels, ok := pop_safe(&p.free); ok {
		return pixels
	}
	return cast([^]u8)glib.try_malloc(glib.size(size))
}

@(private = "file")
pool_give :: proc(p: ^Pool, pixels: [^]u8, size: int) {
	sync.guard(&p.lock)
	if p.size == size && len(p.free) < 3 {
		append(&p.free, pixels)
	} else {
		glib.free(pixels)
	}
}
