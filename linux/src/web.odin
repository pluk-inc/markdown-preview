package main

import "base:runtime"
import "core:c"
import "core:strings"

import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"

foreign import soup "system:soup-3.0"

LARGEST_DOWNLOAD :: 32 << 20
KEPT_DOWNLOADS :: 64 << 20
WEB_TIMEOUT :: 30
WEB_PIECE :: 64 << 10
MOST_REDIRECTS :: 5
MOST_DOWNLOADS :: 6
SOUP_MESSAGE_NO_REDIRECT :: 1 << 1

Soup_Session :: struct {}
Soup_Message :: struct {}
Soup_Headers :: struct {}

@(default_calling_convention = "c", private = "file")
foreign soup {
	soup_session_new :: proc() -> ^Soup_Session ---
	soup_session_send_async :: proc(session: ^Soup_Session, message: ^Soup_Message, priority: c.int, stop: ^gio.Cancellable, done: gio.AsyncReadyCallback, data: rawptr) ---
	soup_session_send_finish :: proc(session: ^Soup_Session, result: [^]gio.AsyncResult, error: ^^glib.Error) -> ^gio.InputStream ---
	soup_message_new :: proc(method, address: cstring) -> ^Soup_Message ---
	soup_message_get_status :: proc(message: ^Soup_Message) -> c.uint ---
	soup_message_get_uri :: proc(message: ^Soup_Message) -> ^glib.Uri ---
	soup_message_add_flags :: proc(message: ^Soup_Message, flags: c.uint) ---
	soup_message_get_response_headers :: proc(message: ^Soup_Message) -> ^Soup_Headers ---
	soup_message_headers_get_one :: proc(headers: ^Soup_Headers, name: cstring) -> cstring ---
	soup_message_headers_get_content_length :: proc(headers: ^Soup_Headers) -> i64 ---
}

Downloads :: struct {
	session: ^Soup_Session,
	running: map[^Download]struct {},
	waiting: [dynamic]Waiting_Download,
	pieces:  map[string]^glib.Bytes,
	kept:    int,
}

Waiting_Download :: struct {
	job:     ^Image_Job,
	address: string,
}

Download :: struct {
	job:     ^Image_Job,
	stop:    ^gio.Cancellable,
	hops:    int,
	message: ^Soup_Message,
	stream:  ^gio.InputStream,
	bytes:   ^glib.ByteArray,
}

downloads_close :: proc(d: ^Downloads) {
	for download in d.running {
		gio.cancellable_cancel(download.stop)
	}
	if d.session != nil {
		gobj.object_unref(d.session)
	}
	for address, bytes in d.pieces {
		delete(address)
		glib.bytes_unref(bytes)
	}
	for waiting in d.waiting {
		delete(waiting.address)
		job_run(waiting.job)
	}
	delete(d.waiting)
	delete(d.running)
	delete(d.pieces)
	d^ = {}
}

web_address :: proc(address: string) -> (secure: string, ok: bool) {
	uri := glib.uri_parse(strings.clone_to_cstring(strings.trim_space(address), context.temp_allocator), .ENCODED, nil)
	if uri == nil {
		return
	}
	defer glib.uri_unref(uri)
	host := string(glib.uri_get_host(uri))
	if host == "" {
		return
	}
	switch string(glib.uri_get_scheme(uri)) {
	case "https":
		return strings.trim_space(address), true
	case "http":
		if local_host(host) {
			return strings.trim_space(address), true
		}
		return strings.concatenate({"https", strings.trim_space(address)[len("http"):]}, context.temp_allocator), true
	}
	return
}

@(private = "file")
local_host :: proc(host: string) -> bool {
	return host == "127.0.0.1" && glib.getenv("MARKDOWN_PREVIEW_TEST_WEB") != nil
}

web_ask :: proc(d: ^Downloads, job: ^Image_Job, address: string) {
	item := &job.items[0]
	if bytes, has := d.pieces[item.address]; has {
		item.bytes = glib.bytes_ref(bytes)
		job_run(job)
		return
	}
	if held, has := store_hold(job.store, item.address, item.wanted); has {
		item.held = held
		job_run(job)
		return
	}
	if len(d.running) >= MOST_DOWNLOADS {
		append(&d.waiting, Waiting_Download{job, strings.clone(address)})
		return
	}
	if d.session == nil {
		d.session = soup_session_new()
		value: gobj.Value
		gobj.value_init(&value, gobj.TYPE_UINT)
		gobj.value_set_uint(&value, WEB_TIMEOUT)
		gobj.object_set_property(cast(^gobj.Object)d.session, "timeout", &value)
		gobj.value_unset(&value)
		gobj.value_init(&value, gobj.TYPE_STRING)
		gobj.value_set_string(&value, "MarkdownPreview")
		gobj.object_set_property(cast(^gobj.Object)d.session, "user-agent", &value)
		gobj.value_unset(&value)
	}
	download := new_clone(Download{job = job, stop = gio.cancellable_new(), bytes = glib.byte_array_new()})
	d.running[download] = {}
	web_send(d.session, download, address)
}

@(private = "file")
web_send :: proc(session: ^Soup_Session, download: ^Download, address: string) {
	if download.message != nil {
		gobj.object_unref(download.message)
	}
	download.message = soup_message_new("GET", strings.clone_to_cstring(address, context.temp_allocator))
	if download.message == nil {
		web_end(download, false)
		return
	}
	soup_message_add_flags(download.message, SOUP_MESSAGE_NO_REDIRECT)
	gobj.signal_connect(download.message, "got-headers", web_headers, download)
	soup_session_send_async(session, download.message, glib.PRIORITY_DEFAULT, download.stop, web_answers, download)
}

@(private = "file")
web_redirects :: proc(status: c.uint) -> bool {
	switch status {
	case 301, 302, 303, 307, 308:
		return true
	}
	return false
}

@(private = "file")
web_headers :: proc "c" (message: ^Soup_Message, download: ^Download) {
	context = runtime.default_context()
	status := soup_message_get_status(message)
	length := soup_message_headers_get_content_length(soup_message_get_response_headers(message))
	if (status != 200 && !web_redirects(status)) || length > LARGEST_DOWNLOAD {
		gio.cancellable_cancel(download.stop)
	}
}

@(private = "file")
web_answers :: proc "c" (source: ^gobj.Object, result: [^]gio.AsyncResult, data: rawptr) {
	context = runtime.default_context()
	defer free_all(context.temp_allocator)
	download := cast(^Download)data
	session := cast(^Soup_Session)source
	download.stream = soup_session_send_finish(session, result, nil)
	if download.stream == nil || download.job.store.page == nil {
		web_end(download, false)
		return
	}
	status := soup_message_get_status(download.message)
	if !web_redirects(status) {
		web_read(download)
		return
	}
	gobj.object_unref(download.stream)
	download.stream = nil
	download.hops += 1
	target := soup_message_headers_get_one(soup_message_get_response_headers(download.message), "Location")
	if target == nil || download.hops > MOST_REDIRECTS {
		web_end(download, false)
		return
	}
	uri := glib.uri_parse_relative(soup_message_get_uri(download.message), target, .ENCODED, nil)
	if uri == nil {
		web_end(download, false)
		return
	}
	defer glib.uri_unref(uri)
	text := glib.uri_to_string(uri)
	defer glib.free(rawptr(text))
	if address, ok := web_address(string(text)); ok {
		web_send(session, download, address)
	} else {
		web_end(download, false)
	}
}

@(private = "file")
web_read :: proc(download: ^Download) {
	gio.input_stream_read_bytes_async(download.stream, WEB_PIECE, glib.PRIORITY_DEFAULT, download.stop, web_piece, download)
}

@(private = "file")
web_piece :: proc "c" (_: ^gobj.Object, result: [^]gio.AsyncResult, data: rawptr) {
	context = runtime.default_context()
	download := cast(^Download)data
	piece := gio.input_stream_read_bytes_finish(download.stream, result, nil)
	if piece == nil {
		web_end(download, false)
		return
	}
	defer glib.bytes_unref(piece)
	length: glib.size
	bytes := cast([^]u8)glib.bytes_get_data(piece, &length)
	if length == 0 {
		web_end(download, download.bytes.len > 0)
		return
	}
	if int(download.bytes.len) + int(length) > LARGEST_DOWNLOAD {
		web_end(download, false)
		return
	}
	glib.byte_array_append(download.bytes, bytes, glib.uint_(length))
	web_read(download)
}

@(private = "file")
web_end :: proc(download: ^Download, whole: bool) {
	job := download.job
	bytes := glib.byte_array_free_to_bytes(download.bytes)
	if download.stream != nil {
		gobj.object_unref(download.stream)
	}
	if download.message != nil {
		gobj.object_unref(download.message)
	}
	gobj.object_unref(download.stop)
	page := job.store.page
	if page != nil {
		delete_key(&page.images.web.running, download)
	}
	free(download)
	if whole && page != nil {
		d := &page.images.web
		item := &job.items[0]
		item.bytes = glib.bytes_ref(bytes)
		size := int(glib.bytes_get_size(bytes))
		if item.address not_in d.pieces {
			for d.kept + size > KEPT_DOWNLOADS && len(d.pieces) > 0 {
				old: string
				for name in d.pieces {
					old = name
					break
				}
				name, other := delete_key(&d.pieces, old)
				d.kept -= int(glib.bytes_get_size(other))
				delete(name)
				glib.bytes_unref(other)
			}
			d.kept += size
			d.pieces[strings.clone(item.address)] = glib.bytes_ref(bytes)
		}
	}
	glib.bytes_unref(bytes)
	job_run(job)
	for page != nil && len(page.images.web.waiting) > 0 && len(page.images.web.running) < MOST_DOWNLOADS {
		next := page.images.web.waiting[0]
		ordered_remove(&page.images.web.waiting, 0)
		web_ask(&page.images.web, next.job, next.address)
		delete(next.address)
	}
}
