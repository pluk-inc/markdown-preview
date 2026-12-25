package main

import "base:runtime"
import "core:os"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

APP_ID :: "sh.pluk.MarkdownPreview"

@(private = "file")
Shortcut :: struct {
	action, keys: cstring,
}

@(private = "file")
SHORTCUTS := []Shortcut{
	{"win.open", "<Control>o"},
	{"win.close", "<Control>w"},
	{"window.close", "<Control><Shift>w"},
	{"win.find", "<Control>f"},
	{"win.find-next", "<Control>g"},
	{"win.find-previous", "<Control><Shift>g"},
	{"win.outline", "F9"},
	{"app.new-window", "<Control>n"},
	{"app.quit", "<Control>q"},
}

main :: proc() {
	app := adw.application_new(APP_ID, .APPLICATION_HANDLES_OPEN)
	gobj.signal_connect(app, "startup", started)
	gobj.signal_connect(app, "activate", activated)
	gobj.signal_connect(app, "open", files_opened)
	status := gio.application_run(app, os.args)
	gobj.object_unref(app)
	os.exit(int(status))
}

@(private = "file")
started :: proc "c" (app: ^gtk.Application, _: rawptr) {
	entries := [?]gio.ActionEntry {
		{name = "new-window", activate = new_window_activated},
		{name = "quit", activate = quit_activated},
	}
	gio.action_map_add_action_entries(cast(^gio.ActionMap)app, &entries[0], len(entries), app)
	for shortcut in SHORTCUTS {
		keys := [2]cstring{shortcut.keys, nil}
		gtk.application_set_accels_for_action(app, shortcut.action, &keys[0])
	}
}

@(private = "file")
new_window_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, app: rawptr) {
	context = runtime.default_context()
	window_new(cast(^gtk.Application)app)
}

@(private = "file")
quit_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, app: rawptr) {
	for {
		windows := gtk.application_get_windows(cast(^gtk.Application)app)
		if windows == nil {
			break
		}
		gtk.window_destroy(cast(^gtk.Window)windows.data)
	}
}

@(private = "file")
activated :: proc "c" (app: ^gtk.Application, _: rawptr) {
	context = runtime.default_context()
	if w := window_active(app); w != nil {
		gtk.window_present(w.window)
		return
	}
	window_new(app)
}

@(private = "file")
files_opened :: proc "c" (app: ^gtk.Application, files: [^]^gio.File, count: i32, _: cstring, _: rawptr) {
	context = runtime.default_context()
	w := window_active(app)
	if w == nil {
		w = window_new(app)
	}
	for file in files[:count] {
		window_open(w, file)
	}
}
