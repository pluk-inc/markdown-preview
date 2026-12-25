package main

import "base:runtime"
import "core:strings"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

APP_NAME :: "Markdown Preview"
WINDOW_KEY :: "md-window"

Window :: struct {
	window:   ^gtk.Window,
	title:    ^adw.WindowTitle,
	content:  ^adw.ToolbarView,
	document: ^Document,
}

window_new :: proc(app: ^gtk.Application) -> ^Window {
	w := new(Window)
	w.window = cast(^gtk.Window)adw.application_window_new(app)
	gobj.object_set_data_full(cast(^gobj.Object)w.window, WINDOW_KEY, w, window_free)
	entry := gio.ActionEntry{name = "open", activate = open_activated}
	gio.action_map_add_action_entries(cast(^gio.ActionMap)w.window, &entry, 1, w)

	w.title = cast(^adw.WindowTitle)adw.window_title_new(APP_NAME, "")
	header := cast(^adw.HeaderBar)adw.header_bar_new()
	adw.header_bar_set_title_widget(header, cast(^gtk.Widget)w.title)
	adw.header_bar_pack_start(header, open_button())

	empty := adw.status_page_new()
	adw.status_page_set_icon_name(cast(^adw.StatusPage)empty, "document-open-symbolic")
	adw.status_page_set_title(cast(^adw.StatusPage)empty, "Open a Markdown File")
	adw.status_page_set_description(cast(^adw.StatusPage)empty, "Or drop one here")

	w.content = cast(^adw.ToolbarView)adw.toolbar_view_new()
	adw.toolbar_view_add_top_bar(w.content, cast(^gtk.Widget)header)
	adw.toolbar_view_set_content(w.content, empty)
	adw.application_window_set_content(cast(^adw.ApplicationWindow)w.window, cast(^gtk.Widget)w.content)

	gobj.signal_connect(w.window, "notify::is-active", window_activated, w)
	drop := gtk.drop_target_new(gtk.gdk_file_list_get_type(), .ACTION_COPY)
	gobj.signal_connect(drop, "drop", files_dropped, w)
	gtk.widget_add_controller(cast(^gtk.Widget)w.window, cast(^gtk.EventController)drop)

	gtk.window_set_title(w.window, APP_NAME)
	gtk.window_set_default_size(w.window, 940, 860)
	gtk.window_present(w.window)
	return w
}

window_active :: proc(app: ^gtk.Application) -> ^Window {
	window := gtk.application_get_active_window(app)
	return window == nil ? nil : window_of(cast(^gobj.Object)window)
}

window_open :: proc(w: ^Window, file: ^gio.File, fragment := "") {
	w := w
	if w.document != nil {
		w = window_new(gtk.window_get_application(w.window))
	}
	d := document_new(file, fragment)
	d.page.link_opened, d.page.link_data = link_opened, w
	w.document = d
	adw.toolbar_view_set_content(w.content, d.view)
	adw.window_title_set_title(w.title, d.name)
	gtk.window_set_title(w.window, d.name)
	document_focus(d)
	gtk.window_present(w.window)
}

@(private = "file")
window_activated :: proc "c" (window: ^gtk.Window, _: ^gobj.ParamSpec, w: ^Window) {
	context = runtime.default_context()
	if w.document != nil && gtk.window_is_active(window) {
		document_check(w.document)
	}
}

@(private = "file")
open_button :: proc() -> ^gtk.Widget {
	button := gtk.button_new_with_mnemonic("_Open")
	gtk.actionable_set_action_name(cast(^gtk.Actionable)button, "win.open")
	return button
}

@(private = "file")
window_of :: proc(window: ^gobj.Object) -> ^Window {
	return cast(^Window)gobj.object_get_data(window, WINDOW_KEY)
}

@(private = "file")
window_free :: proc "c" (w: rawptr) {
	context = runtime.default_context()
	free(w)
}

@(private = "file")
open_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, data: rawptr) {
	context = runtime.default_context()
	w := cast(^Window)data
	dialog := gtk.file_dialog_new()
	filter := gtk.file_filter_new()
	gtk.file_filter_set_name(filter, "Markdown")
	gtk.file_filter_add_mime_type(filter, "text/markdown")
	for suffix in MARKDOWN_SUFFIXES {
		gtk.file_filter_add_suffix(filter, strings.clone_to_cstring(suffix[1:], context.temp_allocator))
	}
	free_all(context.temp_allocator)
	gtk.file_dialog_set_default_filter(dialog, filter)
	gobj.object_unref(filter)
	if w.document != nil {
		if folder := gio.file_get_parent(w.document.file); folder != nil {
			gtk.file_dialog_set_initial_folder(dialog, folder)
			gobj.object_unref(folder)
		}
	}
	gobj.object_ref(w.window)
	gtk.file_dialog_open_multiple(dialog, w.window, nil, files_chosen, w.window)
	gobj.object_unref(dialog)
}

@(private = "file")
files_chosen :: proc "c" (dialog: ^gobj.Object, result: [^]gio.AsyncResult, data: rawptr) {
	context = runtime.default_context()
	window := cast(^gobj.Object)data
	defer gobj.object_unref(window)
	files := gtk.file_dialog_open_multiple_finish(cast(^gtk.FileDialog)dialog, result, nil)
	if files == nil {
		return
	}
	defer gobj.object_unref(files)
	w := window_of(window)
	if w == nil || gtk.window_get_application(w.window) == nil {
		return
	}
	for i in 0 ..< gio.list_model_get_n_items(files) {
		file := cast(^gio.File)gio.list_model_get_item(files, i)
		window_open(w, file)
		gobj.object_unref(file)
	}
}

@(private = "file")
files_dropped :: proc "c" (_: ^gtk.DropTarget, value: ^gobj.Value, _, _: f64, w: ^Window) -> glib.boolean {
	context = runtime.default_context()
	files := gtk.gdk_file_list_get_files(cast(^gtk.FileList)gobj.value_get_boxed(value))
	defer glib.slist_free(files)
	for item := files; item != nil; item = item.next {
		window_open(w, cast(^gio.File)item.data)
	}
	return files != nil
}

@(private = "file")
link_opened :: proc(data: rawptr, target: Link_Target) {
	w := cast(^Window)data
	switch link in target {
	case Fragment:
	case External:
		launcher := gtk.uri_launcher_new(strings.clone_to_cstring(string(link), context.temp_allocator))
		gtk.uri_launcher_launch(launcher, w.window, nil, nil, nil)
		gobj.object_unref(launcher)
	case File_Link:
		file := gio.file_new_for_path(strings.clone_to_cstring(link.path, context.temp_allocator))
		defer gobj.object_unref(file)
		if link.markdown {
			window_open(w, file, link.fragment)
			return
		}
		launcher := gtk.file_launcher_new(file)
		gtk.file_launcher_launch(launcher, w.window, nil, nil, nil)
		gobj.object_unref(launcher)
	}
}
