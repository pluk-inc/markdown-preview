package main

import "base:runtime"
import "core:os"
import "core:strings"
import "core:sys/posix"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

DOCUMENT_KEY :: "md-document"

Document :: struct {
	view:     ^gtk.Widget,
	stack:    ^gtk.Stack,
	find:     Find,
	page:     ^Page,
	scroller: ^gtk.Widget,
	failure:  ^gtk.Widget,
	file:     ^gio.File,
	name:     cstring,
	folder:   string,
	fragment: string,
	reading:  ^Reading,
	again:    bool,
	changed:  proc(d: ^Document),
	real:     string,
	moved:    bool,
	monitors: [Watched]^gio.FileMonitor,
}

Watched :: enum {
	Name,
	Target,
}

@(private = "file")
Reading :: struct {
	document: ^Document,
	stop:     ^gio.Cancellable,
}

document_new :: proc(file: ^gio.File, fragment: string, changed: proc(d: ^Document)) -> ^Document {
	d := new(Document)
	d.changed = changed
	d.file = file
	gobj.object_ref(file)
	base := gio.file_get_basename(file)
	d.name = glib.filename_display_name(base)
	glib.free(rawptr(base))
	if parent := gio.file_get_parent(file); parent != nil {
		path := gio.file_get_path(parent)
		d.folder = strings.clone(string(path))
		glib.free(rawptr(path))
		gobj.object_unref(parent)
	}
	d.fragment = strings.clone(fragment)

	d.page = page_new()
	d.scroller = gtk.scrolled_window_new()
	gtk.scrolled_window_set_policy(cast(^gtk.ScrolledWindow)d.scroller, .POLICY_NEVER, .POLICY_AUTOMATIC)
	gtk.scrolled_window_set_child(cast(^gtk.ScrolledWindow)d.scroller, d.page)
	d.stack = cast(^gtk.Stack)gtk.stack_new()
	gtk.stack_add_child(d.stack, d.scroller)
	find_init(&d.find, d.page)
	d.view = gtk.box_new(.VERTICAL, 0)
	gtk.box_append(cast(^gtk.Box)d.view, d.find.bar)
	gtk.box_append(cast(^gtk.Box)d.view, cast(^gtk.Widget)d.stack)
	gobj.object_set_data(cast(^gobj.Object)d.view, DOCUMENT_KEY, d)
	gobj.signal_connect(d.view, "destroy", document_end, d)

	watch(d, .Name, d.file)
	read(d)
	return d
}

document_of :: proc(view: ^gtk.Widget) -> ^Document {
	return cast(^Document)gobj.object_get_data(cast(^gobj.Object)view, DOCUMENT_KEY)
}

document_go :: proc(d: ^Document, fragment: string) {
	if d.page.has_document {
		page_go_later(d.page, fragment)
		return
	}
	delete(d.fragment)
	d.fragment = strings.clone(fragment)
}

document_focus :: proc(d: ^Document) {
	gtk.widget_grab_focus(d.page)
}

document_check :: proc(d: ^Document) {
	target := real_path(d.file)
	defer posix.free(rawptr(target))
	if target != nil && string(target) != d.real {
		read(d)
	}
}

@(private = "file")
document_end :: proc "c" (view: ^gtk.Widget, d: ^Document) {
	context = runtime.default_context()
	gobj.object_set_data(cast(^gobj.Object)view, DOCUMENT_KEY, nil)
	if d.reading != nil {
		d.reading.document = nil
		gio.cancellable_cancel(d.reading.stop)
	}
	for which in Watched {
		watch_end(d, which)
	}
	gobj.object_unref(d.file)
	glib.free(rawptr(d.name))
	delete(d.folder)
	delete(d.fragment)
	delete(d.real)
	find_free(&d.find)
	free(d)
}

@(private = "file")
watch :: proc(d: ^Document, which: Watched, file: ^gio.File) {
	watch_end(d, which)
	if monitor := gio.file_monitor_file(file, .NONE, nil, nil); monitor != nil {
		d.monitors[which] = monitor
		gobj.signal_connect(monitor, "changed", file_changed, d)
	}
}

@(private = "file")
watch_end :: proc(d: ^Document, which: Watched) {
	if monitor := d.monitors[which]; monitor != nil {
		gobj.signal_handlers_disconnect_matched(monitor, .MATCH_DATA, 0, 0, nil, nil, d)
		gio.file_monitor_cancel(monitor)
		gobj.object_unref(monitor)
		d.monitors[which] = nil
	}
}

real_path :: proc(file: ^gio.File) -> cstring {
	path := gio.file_get_path(file)
	defer glib.free(rawptr(path))
	return path == nil ? nil : posix.realpath(path)
}

link_chain :: proc(file: ^gio.File) -> []string {
	name := gio.file_get_path(file)
	defer glib.free(rawptr(name))
	chain := make([dynamic]string, context.temp_allocator)
	path := strings.clone(string(name), context.temp_allocator)
	for _ in 0 ..< MAX_LINKS {
		append(&chain, path)
		next, err := os.read_link(path, context.temp_allocator)
		if err != nil {
			break
		}
		if !strings.has_prefix(next, "/") {
			next = strings.concatenate({path[:strings.last_index_byte(path, '/') + 1], next}, context.temp_allocator)
		}
		path = next
		at := strings.last_index_byte(path, '/')
		if folder := posix.realpath(strings.clone_to_cstring(path[:at + 1], context.temp_allocator)); folder != nil {
			path = strings.concatenate({string(folder), "/", path[at + 1:]}, context.temp_allocator)
			posix.free(rawptr(folder))
		}
	}
	return chain[:]
}

@(private = "file")
MAX_LINKS :: 40

@(private = "file")
watch_target :: proc(d: ^Document) {
	target := real_path(d.file)
	defer posix.free(rawptr(target))
	if target == nil && d.real == "" {
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
		if chain := link_chain(d.file); len(chain) > 1 {
			end := gio.file_new_for_path(strings.clone_to_cstring(chain[len(chain) - 1], context.temp_allocator))
			watch(d, .Target, end)
			gobj.object_unref(end)
		}
	}
	if target == nil || string(target) == d.real {
		return
	}
	d.moved = d.real != ""
	delete(d.real)
	d.real = strings.clone(string(target))
	file := gio.file_new_for_path(target)
	defer gobj.object_unref(file)
	if gio.file_equal(file, d.file) {
		watch_end(d, .Target)
	} else {
		watch(d, .Target, file)
	}
}

@(private = "file")
file_changed :: proc "c" (_: ^gio.FileMonitor, _, _: ^gio.File, event: gio.FileMonitorEvent, d: ^Document) {
	context = runtime.default_context()
	if event == .EVENT_CHANGES_DONE_HINT || event == .EVENT_ATTRIBUTE_CHANGED && d.failure != nil {
		read(d)
	}
}

@(private = "file")
read :: proc(d: ^Document) {
	if d.reading != nil {
		d.again = true
		return
	}
	watch_target(d)
	d.reading = new_clone(Reading{d, gio.cancellable_new()})
	gio.file_load_contents_async(d.file, d.reading.stop, read_done, d.reading)
}

@(private = "file")
read_done :: proc "c" (source: ^gobj.Object, result: [^]gio.AsyncResult, data: rawptr) {
	context = runtime.default_context()
	reading := cast(^Reading)data
	contents: cstring
	length: glib.size
	error: ^glib.Error
	ok := bool(gio.file_load_contents_finish(cast(^gio.File)source, result, &contents, &length, nil, &error))
	d := reading.document
	gobj.object_unref(reading.stop)
	free(reading)
	defer glib.free(rawptr(contents))
	defer if error != nil {
		glib.error_free(error)
	}
	if d == nil {
		return
	}
	d.reading = nil
	shown := d.page.has_document
	if ok && !(shown && d.again) {
		show(d, string((cast([^]u8)contents)[:length]))
		d.changed(d)
	} else if !ok && !shown {
		show_failure(d, error.message)
	}
	if d.again {
		d.again = false
		read(d)
	}
}

@(private = "file")
show :: proc(d: ^Document, markdown: string) {
	if d.page.has_document {
		page_reload(d.page, markdown, d.moved)
		d.moved = false
		find_count(&d.find)
		return
	}
	page_open(d.page, markdown, d.folder, d.fragment)
	if d.failure != nil {
		gtk.stack_set_visible_child(d.stack, d.scroller)
		gtk.stack_remove(d.stack, d.failure)
		d.failure = nil
	}
	find_count(&d.find)
}

@(private = "file")
show_failure :: proc(d: ^Document, message: cstring) {
	if d.failure == nil {
		d.failure = adw.status_page_new()
		status := cast(^adw.StatusPage)d.failure
		adw.status_page_set_icon_name(status, "dialog-warning-symbolic")
		adw.status_page_set_title(status, "The file could not be opened")
		gtk.stack_add_child(d.stack, d.failure)
		gtk.stack_set_visible_child(d.stack, d.failure)
	}
	text := glib.markup_escape_text(message, -1)
	adw.status_page_set_description(cast(^adw.StatusPage)d.failure, text)
	glib.free(rawptr(text))
}
