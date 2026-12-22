package main

import "base:runtime"
import "core:os"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

APP_ID :: "sh.pluk.MarkdownPreview"
WINDOW_KEY :: "md-window"

main :: proc() {
	app := adw.application_new(APP_ID, .APPLICATION_HANDLES_OPEN)
	gobj.signal_connect(app, "activate", activate)
	gobj.signal_connect(app, "open", open_files)
	status := gio.application_run(app, os.args)
	gobj.object_unref(app)
	os.exit(int(status))
}

@(private = "file")
Window :: struct {
	window: ^gtk.Window,
	title:  ^adw.WindowTitle,
	page:   ^Page,
}

@(private = "file")
activate :: proc "c" (app: ^gtk.Application, _: rawptr) {
	context = runtime.default_context()
	window := window_new(app)
	choose_file(nil, window)
}

@(private = "file")
open_files :: proc "c" (app: ^gtk.Application, files: [^]^gio.File, count: i32, _: cstring, _: rawptr) {
	context = runtime.default_context()
	for file in files[:count] {
		load(window_new(app), file)
	}
}

@(private = "file")
window_new :: proc(app: ^gtk.Application) -> ^Window {
	w := new(Window)
	w.window = cast(^gtk.Window)adw.application_window_new(app)
	w.page = page_new()
	w.title = cast(^adw.WindowTitle)adw.window_title_new("Markdown Preview", "")

	scroller := cast(^gtk.ScrolledWindow)gtk.scrolled_window_new()
	gtk.scrolled_window_set_policy(scroller, .POLICY_NEVER, .POLICY_AUTOMATIC)
	gtk.scrolled_window_set_child(scroller, w.page)

	open := gtk.button_new_with_mnemonic("_Open")
	gobj.signal_connect(open, "clicked", choose_file, w)
	header := cast(^adw.HeaderBar)adw.header_bar_new()
	adw.header_bar_set_title_widget(header, cast(^gtk.Widget)w.title)
	adw.header_bar_pack_start(header, open)

	content := cast(^adw.ToolbarView)adw.toolbar_view_new()
	adw.toolbar_view_add_top_bar(content, cast(^gtk.Widget)header)
	adw.toolbar_view_set_content(content, cast(^gtk.Widget)scroller)
	adw.application_window_set_content(cast(^adw.ApplicationWindow)w.window, cast(^gtk.Widget)content)
	gtk.window_set_title(w.window, "Markdown Preview")
	gtk.window_set_default_size(w.window, 940, 860)
	gobj.object_set_data_full(cast(^gobj.Object)w.window, WINDOW_KEY, w, window_free)
	gtk.window_present(w.window)
	gtk.widget_grab_focus(w.page)
	return w
}

@(private = "file")
window_free :: proc "c" (w: rawptr) {
	context = runtime.default_context()
	free(w)
}

@(private = "file")
choose_file :: proc "c" (_: ^gtk.Button, w: ^Window) {
	context = runtime.default_context()
	dialog := gtk.file_dialog_new()
	filter := gtk.file_filter_new()
	gtk.file_filter_set_name(filter, "Markdown")
	gtk.file_filter_add_mime_type(filter, "text/markdown")
	for suffix in ([]cstring{"md", "markdown", "mdown", "mdx"}) {
		gtk.file_filter_add_suffix(filter, suffix)
	}
	gtk.file_dialog_set_default_filter(dialog, filter)
	gobj.object_unref(filter)
	gobj.object_ref(w.window)
	gtk.file_dialog_open(dialog, w.window, nil, file_chosen, w.window)
	gobj.object_unref(dialog)
}

@(private = "file")
file_chosen :: proc "c" (dialog: ^gobj.Object, result: [^]gio.AsyncResult, data: rawptr) {
	context = runtime.default_context()
	window := cast(^gobj.Object)data
	defer gobj.object_unref(window)
	file := gtk.file_dialog_open_finish(cast(^gtk.FileDialog)dialog, result, nil)
	if file == nil {
		return
	}
	defer gobj.object_unref(file)
	w := cast(^Window)gobj.object_get_data(window, WINDOW_KEY)
	if w != nil && gtk.window_get_application(w.window) != nil {
		load(w, file)
	}
}

@(private = "file")
load :: proc(w: ^Window, file: ^gio.File) {
	contents: cstring
	length: glib.size
	error: ^glib.Error
	name := gio.file_get_basename(file)
	defer glib.free(rawptr(name))
	if !gio.file_load_contents(file, nil, &contents, &length, nil, &error) {
		alert := gtk.alert_dialog_new("%s", cstring("The file could not be opened"))
		gtk.alert_dialog_set_detail(alert, error.message)
		gtk.alert_dialog_show(alert, w.window)
		gobj.object_unref(alert)
		glib.error_free(error)
		return
	}
	defer glib.free(rawptr(contents))
	page_open(w.page, string((cast([^]u8)contents)[:length]))
	adw.window_title_set_title(w.title, name)
	gtk.window_set_title(w.window, name)
}
