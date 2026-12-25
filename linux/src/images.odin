package main

import "base:runtime"
import "core:c"
import "core:math"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:sys/posix"

import mdcore "../../markdown-core/src"
import adw "gtk:adwaita"
import pixbuf "gtk:gdk-pixbuf"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

KEPT_PIXELS :: 128 << 20
LARGEST_STILL :: 4 << 20
LARGEST_MOVING :: 4 << 20
LARGEST_FILE :: 64 << 20
LARGEST_SIDE :: 4096
SIZES_AT_ONCE :: 8
SHORT_DELAY :: 20
SHORT_DELAY_SHOWN :: 100

Images :: struct {
	store:  ^Image_Store,
	moving: map[string]^Moving,
	web:    Downloads,
}

Moving :: struct {
	users:   int,
	page:    ^Page,
	address: string,
	bytes:   ^glib.Bytes,
	frames:  ^pixbuf.PixbufAnimationIter,
	clock:   int,
	delay:   int,
	pixels:  []u8,
	size:    [2]int,
	next:    bool,
	works:   bool,
	resized: bool,
	timer:   glib.uint_,
}

Image_Store :: struct {
	page:     ^Page,
	users:    int,
	folder:   string,
	closed:   bool,
	lock:     sync.Mutex,
	pictures: map[string]Picture,
	kept:     int,
}

Picture :: struct {
	still:   ^pixbuf.Pixbuf,
	bytes:   ^glib.Bytes,
	size:    [2]int,
	drawing: bool,
}

Image_Job :: struct {
	store: ^Image_Store,
	items: [dynamic]Image_Item,
}

Image_Item :: struct {
	address: string,
	wanted:  [2]int,
	size:    [2]int,
	across:  int,
	pixels:  []u8,
	moving:  ^glib.Bytes,
	bytes:   ^glib.Bytes,
	held:    Maybe(Picture),
}

images_open :: proc(page: ^Page) {
	images_close(page)
	page.images.store = new_clone(Image_Store{page = page, users = 1, folder = strings.clone(page.folder)})
	mdcore.mdcore_forget_images(page.frames.core)
}

images_close :: proc(page: ^Page) {
	for _, moving in page.images.moving {
		if moving.timer != 0 {
			glib.source_remove(moving.timer)
		}
		moving.page = nil
		moving_leave(moving)
	}
	delete(page.images.moving)
	downloads_close(&page.images.web)
	if store := page.images.store; store != nil {
		store.page = nil
		sync.atomic_store(&store.closed, true)
		store_leave(store)
	}
	page.images = {}
}

images_ask :: proc(page: ^Page) {
	for _, moving in page.images.moving {
		moving_start(moving)
	}
	core := page.frames.core
	if page.images.store == nil || !mdcore.mdcore_wants_images(core) {
		return
	}
	sizes: ^Image_Job
	for {
		length, width, height: c.long
		bytes := mdcore.mdcore_image_wanted(core, &length, &width, &height)
		if bytes == nil {
			break
		}
		item := Image_Item{address = strings.clone(string(bytes[:length])), wanted = {int(width), int(height)}}
		if address, web := web_address(item.address); web {
			web_ask(&page.images.web, job_new(page.images.store, item), address)
		} else if width > 0 && height > 0 {
			job_run(job_new(page.images.store, item))
		} else if sizes == nil {
			sizes = job_new(page.images.store, item)
		} else {
			append(&sizes.items, item)
			if len(sizes.items) == SIZES_AT_ONCE {
				job_run(sizes)
				sizes = nil
			}
		}
	}
	if sizes != nil {
		job_run(sizes)
	}
	free_all(context.temp_allocator)
}

@(private = "file")
job_new :: proc(store: ^Image_Store, item: Image_Item) -> ^Image_Job {
	sync.atomic_add(&store.users, 1)
	job := new_clone(Image_Job{store = store})
	append(&job.items, item)
	return job
}

job_run :: proc(job: ^Image_Job) {
	task := gio.task_new(nil, nil, job_done, nil)
	gio.task_set_task_data(task, job, job_free)
	gio.task_run_in_thread(task, job_work)
	gobj.object_unref(task)
}

@(private = "file")
job_free :: proc "c" (data: rawptr) {
	context = runtime.default_context()
	job := cast(^Image_Job)data
	for item in job.items {
		delete(item.address)
		delete(item.pixels)
		if item.moving != nil {
			glib.bytes_unref(item.moving)
		}
		if item.bytes != nil {
			glib.bytes_unref(item.bytes)
		}
		if held, has := item.held.?; has {
			picture_drop(held)
		}
	}
	delete(job.items)
	store_leave(job.store)
	free(job)
}

@(private = "file")
store_leave :: proc(store: ^Image_Store) {
	if sync.atomic_sub(&store.users, 1) != 1 {
		return
	}
	store_empty(store)
	delete(store.pictures)
	delete(store.folder)
	free(store)
}

@(private = "file")
store_empty :: proc(store: ^Image_Store) {
	for address, picture in store.pictures {
		delete(address)
		picture_drop(picture)
	}
	clear(&store.pictures)
	store.kept = 0
}

@(private = "file")
picture_drop :: proc(picture: Picture) {
	if picture.still != nil {
		gobj.object_unref(picture.still)
	}
	if picture.bytes != nil {
		glib.bytes_unref(picture.bytes)
	}
}

@(private = "file")
job_work :: proc "c" (task: ^gio.Task, _, data: rawptr, _: ^gio.Cancellable) {
	context = runtime.default_context()
	defer runtime.default_temp_allocator_destroy(cast(^runtime.Default_Temp_Allocator)context.temp_allocator.data)
	job := cast(^Image_Job)data
	for &item in job.items {
		if sync.atomic_load(&job.store.closed) {
			break
		}
		picture, ok := store_picture(job.store, item)
		if !ok {
			continue
		}
		defer picture_drop(picture)
		item.size = picture.size
		item.across = picture.drawing ? 0 : picture.size.x
		if item.wanted.x > 0 {
			item.wanted = fitted(item.wanted, LARGEST_SIDE)
			item.pixels = picture_pixels(picture, item.wanted)
			if picture.bytes != nil && !picture.drawing {
				item.moving = glib.bytes_ref(picture.bytes)
			}
		}
	}
	gio.task_return_boolean(task, true)
}

@(private = "file")
fitted :: proc(size: [2]int, side: int) -> [2]int {
	most := max(size.x, size.y)
	if most <= side {
		return size
	}
	return {max(size.x * side / most, 1), max(size.y * side / most, 1)}
}

@(private = "file")
store_find :: proc(store: ^Image_Store, address: string, wanted: [2]int) -> (picture: Picture, ok: bool) {
	picture, ok = store.pictures[address]
	if ok && !picture.drawing {
		across := int(pixbuf.pixbuf_get_width(picture.still))
		ok = across >= wanted.x || across == picture.size.x
	}
	return
}

store_hold :: proc(store: ^Image_Store, address: string, wanted: [2]int) -> (picture: Picture, ok: bool) {
	sync.guard(&store.lock)
	picture = store_find(store, address, wanted) or_return
	return picture_hold(picture), true
}

@(private = "file")
picture_hold :: proc(picture: Picture) -> Picture {
	if picture.still != nil {
		gobj.object_ref(picture.still)
	}
	if picture.bytes != nil {
		glib.bytes_ref(picture.bytes)
	}
	return picture
}

@(private = "file")
store_picture :: proc(store: ^Image_Store, item: Image_Item) -> (picture: Picture, ok: bool) {
	address, wanted := item.address, item.wanted
	if held, has := item.held.?; has {
		return picture_hold(held), true
	}
	if picture, ok = store_hold(store, address, wanted); ok {
		return
	}
	bytes := item.bytes != nil ? glib.bytes_ref(item.bytes) : image_bytes(address, store.folder)
	if bytes == nil {
		return {}, false
	}
	defer glib.bytes_unref(bytes)
	picture = picture_read(bytes, item.bytes == nil) or_return
	kept := picture_hold(picture)
	if area := picture.size.x * picture.size.y; !picture.drawing && area > LARGEST_STILL {
		scale := max(math.sqrt(f64(LARGEST_STILL) / f64(area)), min(f64(wanted.x) / f64(picture.size.x), 1))
		size := [2]int{max(int(f64(picture.size.x) * scale), 1), max(int(f64(picture.size.y) * scale), 1)}
		gobj.object_unref(kept.still)
		kept.still = pixbuf.pixbuf_scale_simple(picture.still, i32(size.x), i32(size.y), .BILINEAR)
	}
	cost := picture_cost(kept)
	sync.guard(&store.lock)
	older, has := store.pictures[address]
	wider := has && !kept.drawing && kept.still != nil && pixbuf.pixbuf_get_width(kept.still) > pixbuf.pixbuf_get_width(older.still)
	if cost > KEPT_PIXELS || (has && !wider) || (kept.still == nil && !kept.drawing) {
		picture_drop(kept)
		return picture, true
	}
	if has {
		name, _ := delete_key(&store.pictures, address)
		store.kept -= picture_cost(older)
		delete(name)
		picture_drop(older)
	}
	for store.kept + cost > KEPT_PIXELS && len(store.pictures) > 0 {
		old: string
		for name in store.pictures {
			old = name
			break
		}
		name, other := delete_key(&store.pictures, old)
		store.kept -= picture_cost(other)
		delete(name)
		picture_drop(other)
	}
	store.kept += cost
	store.pictures[strings.clone(address)] = kept
	return picture, true
}

@(private = "file")
picture_cost :: proc(picture: Picture) -> (cost: int) {
	if picture.still != nil {
		cost += int(pixbuf.pixbuf_get_rowstride(picture.still)) * int(pixbuf.pixbuf_get_height(picture.still))
	}
	if picture.bytes != nil {
		cost += int(glib.bytes_get_size(picture.bytes))
	}
	return
}

image_bytes :: proc(address, folder: string) -> ^glib.Bytes {
	if len(address) > 5 && strings.equal_fold(address[:5], "data:") {
		return data_bytes(address[5:])
	}
	file, is_file := link_resolve(address, folder).(File_Link)
	if !is_file {
		return nil
	}
	name := strings.clone_to_cstring(file.path, context.temp_allocator)
	handle := posix.open(name, {.NONBLOCK, .CLOEXEC, .NOCTTY})
	if handle < 0 {
		return nil
	}
	defer posix.close(handle)
	about: posix.stat_t
	if posix.fstat(handle, &about) != .OK || !posix.S_ISREG(about.st_mode) || about.st_size <= 0 || about.st_size > LARGEST_FILE {
		return nil
	}
	contents := cast([^]u8)glib.try_malloc(glib.size(about.st_size))
	if contents == nil {
		return nil
	}
	length := 0
	for length < int(about.st_size) {
		count := posix.read(handle, contents[length:], uint(int(about.st_size) - length))
		if count < 0 && posix.errno() == .EINTR {
			continue
		}
		if count <= 0 {
			glib.free(contents)
			return nil
		}
		length += int(count)
	}
	return glib.bytes_new_take(contents, glib.size(length))
}

@(private = "file")
data_bytes :: proc(address: string) -> ^glib.Bytes {
	comma := strings.index_byte(address, ',')
	if comma < 0 {
		return nil
	}
	plain := glib.uri_unescape_bytes(strings.clone_to_cstring(address[comma + 1:], context.temp_allocator), -1, nil, nil)
	if plain == nil || !strings.has_suffix(strings.to_lower(address[:comma], context.temp_allocator), ";base64") {
		return plain
	}
	defer glib.bytes_unref(plain)
	length: glib.size
	text := cast([^]u8)glib.bytes_get_data(plain, &length)
	decoded := glib.base64_decode(strings.clone_to_cstring(string(text[:length]), context.temp_allocator), &length)
	return glib.bytes_new_take(decoded, length)
}

picture_read :: proc(bytes: ^glib.Bytes, local: bool) -> (picture: Picture, ok: bool) {
	length: glib.size
	data := cast([^]u8)glib.bytes_get_data(bytes, &length)
	if text := svg_text(string(data[:length])); text != "" {
		return drawing_read(bytes, text)
	}
	if area, known := picture_area(data[:length]); area > LARGEST_DECODE || (!known && !local) {
		return
	}
	stream := gio.memory_input_stream_new_from_bytes(bytes)
	defer gobj.object_unref(stream)
	frames := pixbuf.pixbuf_animation_new_from_stream(stream, nil, nil)
	if frames == nil {
		return
	}
	defer gobj.object_unref(frames)
	still := pixbuf.pixbuf_apply_embedded_orientation(pixbuf.pixbuf_animation_get_static_image(frames))
	if still == nil {
		return
	}
	picture.size = {int(pixbuf.pixbuf_get_width(still)), int(pixbuf.pixbuf_get_height(still))}
	picture.still = still
	moves := !pixbuf.pixbuf_animation_is_static_image(frames) && picture.size.x * picture.size.y <= LARGEST_MOVING
	if moves {
		picture.bytes = glib.bytes_ref(bytes)
	}
	return picture, true
}

@(private = "file")
drawing_read :: proc(bytes: ^glib.Bytes, text: string) -> (picture: Picture, ok: bool) {
	stream := gio.memory_input_stream_new_from_bytes(bytes)
	defer gobj.object_unref(stream)
	drawn := pixbuf.pixbuf_new_from_stream_at_scale(stream, 300, 150, true, nil, nil)
	if drawn == nil {
		return
	}
	defer gobj.object_unref(drawn)
	picture.size = {int(pixbuf.pixbuf_get_width(drawn)), int(pixbuf.pixbuf_get_height(drawn))}
	if size, known := svg_size(text); known {
		picture.size = {int(math.round(size.x)), int(math.round(size.y))}
	}
	picture.drawing, picture.bytes = true, glib.bytes_ref(bytes)
	return picture, true
}

picture_pixels :: proc(picture: Picture, wanted: [2]int) -> []u8 {
	if !picture.drawing {
		return pixels_of(picture.still, wanted)
	}
	stream := gio.memory_input_stream_new_from_bytes(picture.bytes)
	defer gobj.object_unref(stream)
	drawn := pixbuf.pixbuf_new_from_stream_at_scale(stream, glib.int_(wanted.x), glib.int_(wanted.y), false, nil, nil)
	if drawn == nil {
		return nil
	}
	defer gobj.object_unref(drawn)
	return pixels_of(drawn, wanted)
}

pixels_of :: proc(source: ^pixbuf.Pixbuf, wanted: [2]int) -> []u8 {
	from := source
	if int(pixbuf.pixbuf_get_width(source)) != wanted.x || int(pixbuf.pixbuf_get_height(source)) != wanted.y {
		from = pixbuf.pixbuf_scale_simple(source, i32(wanted.x), i32(wanted.y), .BILINEAR)
		if from == nil {
			return nil
		}
	}
	defer if from != source {
		gobj.object_unref(from)
	}
	rows := cast([^]u8)pixbuf.pixbuf_read_pixels(from)
	stride := int(pixbuf.pixbuf_get_rowstride(from))
	channels := int(pixbuf.pixbuf_get_n_channels(from))
	pixels, failed := make([]u8, wanted.x * wanted.y * 4)
	if failed != nil {
		return nil
	}
	for y in 0 ..< wanted.y {
		row, out := rows[y * stride:], pixels[y * wanted.x * 4:]
		for x in 0 ..< wanted.x {
			pixel := row[x * channels:]
			alpha := channels == 4 ? u32(pixel[3]) : 255
			for i in 0 ..< 3 {
				out[x * 4 + i] = u8((u32(pixel[2 - i]) * alpha + 127) / 255)
			}
			out[x * 4 + 3] = u8(alpha)
		}
	}
	return pixels
}

@(private = "file")
job_done :: proc "c" (_: ^gobj.Object, result: [^]gio.AsyncResult, _: rawptr) {
	context = runtime.default_context()
	job := cast(^Image_Job)gio.task_get_task_data(cast(^gio.Task)result)
	page := job.store.page
	if page == nil {
		return
	}
	core := page.frames.core
	if job.items[0].wanted.x > 0 {
		item := &job.items[0]
		if item.pixels == nil {
			return
		}
		if moving, has := page.images.moving[item.address]; has && moving.clock > 0 {
			moving.resized = true
			moving_start(moving)
			return
		}
		mdcore.mdcore_set_image_pixels(core, raw_data(item.address), c.long(len(item.address)), raw_data(item.pixels), c.long(item.wanted.x), c.long(item.wanted.y), c.long(item.wanted.x * 4))
		if item.moving != nil && item.address not_in page.images.moving {
			moving := new_clone(Moving{users = 1, page = page, address = strings.clone(item.address), bytes = glib.bytes_ref(item.moving), delay = -1})
			page.images.moving[moving.address] = moving
		}
	} else {
		sizes := slice.mapper(job.items[:], proc(item: Image_Item) -> mdcore.Host_Image_Size {
			return {raw_data(item.address), c.long(len(item.address)), f64(item.size.x), f64(item.size.y), c.long(item.across)}
		})
		defer delete(sizes)
		mdcore.mdcore_set_image_sizes(core, raw_data(sizes), c.long(len(sizes)))
		update_area(page)
	}
	ask_frame(page)
}

@(private = "file")
moving_shows :: proc(moving: ^Moving) -> (size: [2]int, shows: bool) {
	page := moving.page
	if !gtk.widget_get_mapped(page) || page.surface == nil {
		return
	}
	if u32(gtk.gdk_toplevel_get_state(cast(^gtk.Toplevel)page.surface)) & u32(gtk.ToplevelState.SUSPENDED) != 0 {
		return
	}
	width, height: c.long
	shows = mdcore.mdcore_image_shown(page.frames.core, raw_data(moving.address), c.long(len(moving.address)), &width, &height)
	return {int(width), int(height)}, shows && width > 0 && height > 0
}

@(private = "file")
moving_start :: proc(moving: ^Moving) {
	if moving.works || (moving.timer != 0 && !moving.resized) {
		return
	}
	plays := bool(adw.get_enable_animations(moving.page))
	if moving.clock == 0 && plays {
		if _, shows := moving_shows(moving); shows {
			moving_work(moving, true)
		}
	} else if moving.resized {
		moving_work(moving, false)
	} else if moving.delay >= 0 && plays {
		if _, shows := moving_shows(moving); shows {
			moving_wait(moving)
		}
	}
}

@(private = "file")
moving_wait :: proc(moving: ^Moving) {
	shown := moving.delay < SHORT_DELAY ? SHORT_DELAY_SHOWN : moving.delay
	moving.timer = glib.timeout_add(glib.uint_(shown), moving_due, moving)
}

@(private = "file")
moving_rest :: proc(moving: ^Moving) {
	if moving.frames != nil {
		gobj.object_unref(moving.frames)
	}
	moving.frames, moving.clock, moving.delay = nil, 0, -1
}

@(private = "file")
moving_due :: proc "c" (data: rawptr) -> glib.boolean {
	context = runtime.default_context()
	moving := cast(^Moving)data
	moving.timer = 0
	if moving.works {
		return false
	}
	if _, shows := moving_shows(moving); !shows {
		moving_rest(moving)
	} else if bool(adw.get_enable_animations(moving.page)) {
		moving_work(moving, true)
	}
	return false
}

@(private = "file")
moving_work :: proc(moving: ^Moving, next: bool) {
	size, shows := moving_shows(moving)
	if !shows {
		return
	}
	moving.works, moving.resized, moving.next, moving.size = true, false, next, size
	sync.atomic_add(&moving.users, 1)
	task := gio.task_new(nil, nil, moving_done, nil)
	gio.task_set_task_data(task, moving, moving_left)
	gio.task_run_in_thread(task, moving_decode)
	gobj.object_unref(task)
}

@(private = "file")
moving_decode :: proc "c" (task: ^gio.Task, _, data: rawptr, _: ^gio.Cancellable) {
	context = runtime.default_context()
	moving := cast(^Moving)data
	time: glib.TimeVal
	if moving.frames == nil {
		stream := gio.memory_input_stream_new_from_bytes(moving.bytes)
		defer gobj.object_unref(stream)
		if frames := pixbuf.pixbuf_animation_new_from_stream(stream, nil, nil); frames != nil {
			moving.frames = pixbuf.pixbuf_animation_get_iter(frames, &time)
			gobj.object_unref(frames)
		}
	}
	if moving.frames != nil {
		if moving.next {
			moving.clock += moving.clock == 0 ? 1 : max(moving.delay, 1)
			time.tv_sec, time.tv_usec = glib.long(moving.clock / 1000), glib.long(moving.clock % 1000 * 1000)
			pixbuf.pixbuf_animation_iter_advance(moving.frames, &time)
			moving.delay = int(pixbuf.pixbuf_animation_iter_get_delay_time(moving.frames))
		}
		delete(moving.pixels)
		moving.pixels = pixels_of(pixbuf.pixbuf_animation_iter_get_pixbuf(moving.frames), moving.size)
	}
	gio.task_return_boolean(task, true)
}

@(private = "file")
moving_done :: proc "c" (_: ^gobj.Object, result: [^]gio.AsyncResult, _: rawptr) {
	context = runtime.default_context()
	moving := cast(^Moving)gio.task_get_task_data(cast(^gio.Task)result)
	page := moving.page
	moving.works = false
	if page == nil || moving.pixels == nil {
		return
	}
	width, height := c.long(moving.size.x), c.long(moving.size.y)
	mdcore.mdcore_set_image_frame(page.frames.core, raw_data(moving.address), c.long(len(moving.address)), raw_data(moving.pixels), width, height, width * 4)
	delete(moving.pixels)
	moving.pixels = nil
	ask_frame(page)
	if _, shows := moving_shows(moving); shows {
		moving_start(moving)
	} else {
		moving_rest(moving)
	}
}

@(private = "file")
moving_left :: proc "c" (data: rawptr) {
	context = runtime.default_context()
	moving_leave(cast(^Moving)data)
}

@(private = "file")
moving_leave :: proc(moving: ^Moving) {
	if sync.atomic_sub(&moving.users, 1) != 1 {
		return
	}
	if moving.frames != nil {
		gobj.object_unref(moving.frames)
	}
	glib.bytes_unref(moving.bytes)
	delete(moving.address)
	delete(moving.pixels)
	free(moving)
}
