package main

import "base:runtime"
import "core:os"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

APP_ID :: "sh.pluk.md-preview"

VERSION :: #config(VERSION, "0")

@(private = "file")
Shortcut :: struct {
	title, action: cstring,
	keys:          [4]cstring,
}

@(private = "file")
SHORTCUTS := []Shortcut {
	{"Open", "win.open", {0 = "<Control>o"}},
	{"Find", "win.find", {0 = "<Control>f"}},
	{"Next Match", "win.find-next", {0 = "<Control>g"}},
	{"Previous Match", "win.find-previous", {0 = "<Control><Shift>g"}},
	{"Outline", "win.outline", {0 = "F9"}},
	{"Zoom In", "app.zoom-in", {0 = "<Control>plus", 1 = "<Control>equal", 2 = "<Control>KP_Add"}},
	{"Zoom Out", "app.zoom-out", {0 = "<Control>minus", 1 = "<Control>KP_Subtract"}},
	{"Normal Size", "app.zoom-normal", {0 = "<Control>0", 1 = "<Control>KP_0"}},
	{"New Window", "app.new-window", {0 = "<Control>n"}},
	{"Close Tab", "win.close", {0 = "<Control>w"}},
	{"Close Window", "window.close", {0 = "<Control><Shift>w"}},
	{"Preferences", "app.preferences", {0 = "<Control>comma"}},
	{"Keyboard Shortcuts", "app.shortcuts", {0 = "<Control>question"}},
	{"Quit", "app.quit", {0 = "<Control>q"}},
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
	context = runtime.default_context()
	settings_open()
	entries := [?]gio.ActionEntry {
		{name = "new-window", activate = new_window_activated},
		{name = "zoom-in", activate = zoom_in_activated},
		{name = "zoom-out", activate = zoom_out_activated},
		{name = "zoom-normal", activate = zoom_normal_activated},
		{name = "preferences", activate = preferences_activated},
		{name = "shortcuts", activate = shortcuts_activated},
		{name = "about", activate = about_activated},
		{name = "quit", activate = quit_activated},
	}
	gio.action_map_add_action_entries(cast(^gio.ActionMap)app, &entries[0], len(entries), app)
	for &shortcut in SHORTCUTS {
		gtk.application_set_accels_for_action(app, shortcut.action, &shortcut.keys[0])
	}
}

@(private = "file")
zoom_in_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, _: rawptr) {
	context = runtime.default_context()
	zoom_step(1)
}

@(private = "file")
zoom_out_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, _: rawptr) {
	context = runtime.default_context()
	zoom_step(-1)
}

@(private = "file")
zoom_normal_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, _: rawptr) {
	context = runtime.default_context()
	zoom_step(0)
}

@(private = "file")
preferences_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, app: rawptr) {
	context = runtime.default_context()
	preferences_present(active_widget(app))
}

@(private = "file")
shortcuts_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, app: rawptr) {
	context = runtime.default_context()
	section := adw.shortcuts_section_new(nil)
	for shortcut in SHORTCUTS {
		adw.shortcuts_section_add(section, adw.shortcuts_item_new_from_action(shortcut.title, shortcut.action))
	}
	dialog := adw.shortcuts_dialog_new()
	adw.shortcuts_dialog_add(cast(^adw.ShortcutsDialog)dialog, section)
	adw.dialog_present(dialog, active_widget(app))
}

@(private = "file")
about_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, app: rawptr) {
	context = runtime.default_context()
	dialog := adw.about_dialog_new()
	about := cast(^adw.AboutDialog)dialog
	adw.about_dialog_set_application_name(about, APP_NAME)
	adw.about_dialog_set_application_icon(about, APP_ID)
	adw.about_dialog_set_version(about, VERSION)
	adw.about_dialog_set_developer_name(about, "Pluk")
	adw.about_dialog_set_copyright(about, "© 2026 Pluk")
	adw.about_dialog_set_license_type(about, .MIT_X11)
	adw.about_dialog_set_website(about, "https://github.com/pluk-inc/markdown-preview")
	adw.about_dialog_set_issue_url(about, "https://github.com/pluk-inc/markdown-preview/issues")
	adw.dialog_present(dialog, active_widget(app))
}

@(private = "file")
active_widget :: proc(app: rawptr) -> ^gtk.Widget {
	return cast(^gtk.Widget)gtk.application_get_active_window(cast(^gtk.Application)app)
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
