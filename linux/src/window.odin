package main

import "base:runtime"
import "core:strings"
import "core:sys/posix"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

APP_NAME :: "Markdown Preview"
WINDOW_KEY :: "md-window"

Window :: struct {
	window:  ^gtk.Window,
	title:   ^adw.WindowTitle,
	split:   ^adw.OverlaySplitView,
	stack:   ^gtk.Stack,
	empty:   ^gtk.Widget,
	tabs:    ^adw.TabView,
	marked:  ^adw.TabPage,
	sidebar: Sidebar,
	beside:  bool,
	divider: Divider,
}

@(private = "file")
WINDOW_SETTINGS := [?]struct {
	key, property: cstring,
}{{"window-width", "default-width"}, {"window-height", "default-height"}, {"window-maximized", "maximized"}}

window_new :: proc(app: ^gtk.Application) -> ^Window {
	w := new(Window)
	w.window = cast(^gtk.Window)adw.application_window_new(app)
	gobj.object_set_data_full(cast(^gobj.Object)w.window, WINDOW_KEY, w, window_free)
	entries := []gio.ActionEntry {
		{name = "open", activate = open_activated},
		{name = "find", activate = find_activated},
		{name = "find-next", activate = find_next_activated},
		{name = "find-previous", activate = find_previous_activated},
		{name = "close", activate = close_activated},
		{name = "tab-close", activate = tab_close_activated},
		{name = "tab-close-others", activate = tab_close_others_activated},
		{name = "tab-move", activate = tab_move_activated},
	}
	gio.action_map_add_action_entries(cast(^gio.ActionMap)w.window, raw_data(entries), i32(len(entries)), w)

	w.title = cast(^adw.WindowTitle)adw.window_title_new(APP_NAME, "")
	header := cast(^adw.HeaderBar)adw.header_bar_new()
	adw.header_bar_set_title_widget(header, cast(^gtk.Widget)w.title)
	adw.header_bar_pack_start(header, outline_button())
	adw.header_bar_pack_start(header, open_button())
	adw.header_bar_pack_end(header, menu_button())
	adw.header_bar_pack_end(header, find_button())

	w.empty = adw.status_page_new()
	status := cast(^adw.StatusPage)w.empty
	adw.status_page_set_icon_name(status, "document-open-symbolic")
	adw.status_page_set_title(status, "Open a Markdown File")
	adw.status_page_set_description(status, "Or drop one here")

	w.tabs = adw.tab_view_new()
	adw.tab_view_remove_shortcuts(w.tabs, .CONTROL_HOME)
	adw.tab_view_remove_shortcuts(w.tabs, .CONTROL_END)
	menu := gio.menu_new()
	gio.menu_append(menu, "_Move to New Window", "win.tab-move")
	gio.menu_append(menu, "Close _Other Tabs", "win.tab-close-others")
	gio.menu_append(menu, "_Close", "win.tab-close")
	adw.tab_view_set_menu_model(w.tabs, cast(^gio.MenuModel)menu)
	gobj.object_unref(menu)
	gobj.signal_connect(w.tabs, "notify::selected-page", tab_selected, w)
	gobj.signal_connect(w.tabs, "page-detached", tab_detached, w)
	gobj.signal_connect(w.tabs, "create-window", tab_window, w)
	gobj.signal_connect(w.tabs, "setup-menu", tab_menu, w)
	bar := adw.tab_bar_new()
	adw.tab_bar_set_view(bar, w.tabs)

	w.stack = cast(^gtk.Stack)gtk.stack_new()
	gtk.stack_add_child(w.stack, w.empty)
	gtk.stack_add_child(w.stack, cast(^gtk.Widget)w.tabs)
	content := cast(^adw.ToolbarView)adw.toolbar_view_new()
	gtk.widget_add_css_class(cast(^gtk.Widget)content, "view")
	adw.toolbar_view_add_top_bar(content, cast(^gtk.Widget)header)
	adw.toolbar_view_add_top_bar(content, cast(^gtk.Widget)bar)
	adw.toolbar_view_set_content(content, cast(^gtk.Widget)w.stack)

	sidebar_init(&w.sidebar)
	w.sidebar.outline.chosen, w.sidebar.outline.data = outline_uncover, w
	w.sidebar.files.chosen, w.sidebar.files.data = file_chosen, w
	w.split = cast(^adw.OverlaySplitView)adw.overlay_split_view_new()
	w.beside = bool(gio.settings_get_boolean(settings, "outline"))
	adw.overlay_split_view_set_pin_sidebar(w.split, true)
	adw.overlay_split_view_set_show_sidebar(w.split, glib.boolean(w.beside))
	gobj.signal_connect(w.split, "notify::show-sidebar", outline_toggled, w)
	gobj.signal_connect(w.split, "notify::collapsed", outline_collapsed, w)
	adw.overlay_split_view_set_sidebar(w.split, w.sidebar.view)
	adw.overlay_split_view_set_content(w.split, divider_init(&w.divider, w.split, cast(^gtk.Widget)content))
	action := gio.property_action_new("outline", w.split, "show-sidebar")
	gio.action_map_add_action(cast(^gio.ActionMap)w.window, cast(^gio.Action)action)
	gobj.object_unref(action)
	narrow := adw.breakpoint_new(adw.breakpoint_condition_parse("max-width: 640sp"))
	collapsed: gobj.Value
	gobj.value_init(&collapsed, gobj.TYPE_BOOLEAN)
	gobj.value_set_boolean(&collapsed, true)
	adw.breakpoint_add_setter(narrow, cast(^gobj.Object)w.split, "collapsed", &collapsed)
	adw.application_window_add_breakpoint(cast(^adw.ApplicationWindow)w.window, narrow)
	gtk.widget_set_size_request(cast(^gtk.Widget)w.window, 360, 240)
	adw.application_window_set_content(cast(^adw.ApplicationWindow)w.window, cast(^gtk.Widget)w.split)

	gobj.signal_connect(w.window, "notify::is-active", window_activated, w)
	gobj.signal_connect(w.window, "destroy", window_destroyed, w)
	drop := gtk.drop_target_new(gtk.gdk_file_list_get_type(), .ACTION_COPY)
	gobj.signal_connect(drop, "drop", files_dropped, w)
	gtk.widget_add_controller(cast(^gtk.Widget)w.window, cast(^gtk.EventController)drop)

	tab_selected(nil, nil, w)
	for bound in WINDOW_SETTINGS {
		gio.settings_bind(settings, bound.key, w.window, bound.property, KEPT)
	}
	gtk.window_present(w.window)
	return w
}

window_active :: proc(app: ^gtk.Application) -> ^Window {
	window := gtk.application_get_active_window(app)
	return window == nil ? nil : window_of(cast(^gobj.Object)window)
}

@(private = "file")
leads_to :: proc(file: ^gio.File, target: cstring) -> bool {
	path := real_path(file)
	defer posix.free(rawptr(path))
	return path != nil && path == target
}

window_open :: proc(w: ^Window, file: ^gio.File, fragment := "", source: ^adw.TabPage = nil) {
	app := gtk.window_get_application(w.window)
	target := real_path(file)
	defer posix.free(rawptr(target))
	for item := gtk.application_get_windows(app); item != nil; item = item.next {
		other := window_of(cast(^gobj.Object)item.data)
		if other == nil {
			continue
		}
		for i in 0 ..< adw.tab_view_get_n_pages(other.tabs) {
			tab := adw.tab_view_get_nth_page(other.tabs, i)
			d := document_of(adw.tab_page_get_child(tab))
			if gio.file_equal(d.file, file) || (target != nil && leads_to(d.file, target)) {
				outline_uncover(other)
				adw.tab_view_set_selected_page(other.tabs, tab)
				gtk.window_present(other.window)
				document_focus(d)
				if fragment != "" {
					document_go(d, fragment)
				}
				return
			}
		}
	}
	outline_uncover(w)
	d := document_new(file, fragment, document_changed)
	d.page.link_opened, d.page.link_data = link_opened, d
	d.page.framed, d.page.framed_data = document_framed, d
	tab := adw.tab_view_add_page(w.tabs, d.view, source)
	adw.tab_page_set_title(tab, d.name)
	path := gio.file_get_parse_name(file)
	tooltip := glib.markup_escape_text(path, -1)
	adw.tab_page_set_tooltip(tab, tooltip)
	glib.free(rawptr(tooltip))
	glib.free(rawptr(path))
	adw.tab_view_set_selected_page(w.tabs, tab)
	document_focus(d)
	gtk.window_present(w.window)
}

@(private = "file")
window_activated :: proc "c" (window: ^gtk.Window, _: ^gobj.ParamSpec, w: ^Window) {
	context = runtime.default_context()
	if !gtk.window_is_active(window) {
		return
	}
	colors_check()
	if d := selected_document(w); d != nil {
		document_check(d)
	}
}

@(private = "file")
selected_document :: proc(w: ^Window) -> ^Document {
	tab := adw.tab_view_get_selected_page(w.tabs)
	return tab == nil ? nil : document_of(adw.tab_page_get_child(tab))
}

@(private = "file")
tab_selected :: proc "c" (_: ^adw.TabView, _: ^gobj.ParamSpec, w: ^Window) {
	context = runtime.default_context()
	d := selected_document(w)
	name: cstring = d == nil ? APP_NAME : d.name
	adw.window_title_set_title(w.title, name)
	gtk.window_set_title(w.window, name)
	gtk.stack_set_visible_child(w.stack, d == nil ? w.empty : cast(^gtk.Widget)w.tabs)
	sidebar_show(&w.sidebar, d)
	for action in ([]cstring{"find", "find-next", "find-previous"}) {
		found := gio.action_map_lookup_action(cast(^gio.ActionMap)w.window, action)
		gio.simple_action_set_enabled(cast(^gio.SimpleAction)found, d != nil)
	}
	if d != nil {
		document_check(d)
	}
}

@(private = "file")
tab_detached :: proc "c" (tabs: ^adw.TabView, tab: ^adw.TabPage, _: i32, w: ^Window) {
	if w.marked == tab {
		w.marked = nil
	}
	if adw.tab_view_get_n_pages(tabs) == 0 {
		gtk.window_close(w.window)
	}
}

@(private = "file")
tab_window :: proc "c" (_: ^adw.TabView, w: ^Window) -> ^adw.TabView {
	context = runtime.default_context()
	return window_new(gtk.window_get_application(w.window)).tabs
}

@(private = "file")
tab_menu :: proc "c" (_: ^adw.TabView, tab: ^adw.TabPage, w: ^Window) {
	w.marked = tab
}

@(private = "file")
tab_close_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, data: rawptr) {
	if w := cast(^Window)data; w.marked != nil {
		adw.tab_view_close_page(w.tabs, w.marked)
	}
}

@(private = "file")
tab_close_others_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, data: rawptr) {
	if w := cast(^Window)data; w.marked != nil {
		adw.tab_view_close_other_pages(w.tabs, w.marked)
	}
}

@(private = "file")
tab_move_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, data: rawptr) {
	context = runtime.default_context()
	if w := cast(^Window)data; w.marked != nil {
		other := window_new(gtk.window_get_application(w.window))
		adw.tab_view_transfer_page(w.tabs, w.marked, other.tabs, 0)
	}
}

@(private = "file")
close_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, data: rawptr) {
	w := cast(^Window)data
	if tab := adw.tab_view_get_selected_page(w.tabs); tab != nil {
		adw.tab_view_close_page(w.tabs, tab)
	} else {
		gtk.window_close(w.window)
	}
}

@(private = "file")
find_button :: proc() -> ^gtk.Widget {
	button := gtk.button_new_from_icon_name("edit-find-symbolic")
	gtk.widget_set_tooltip_text(button, "Find")
	gtk.actionable_set_action_name(cast(^gtk.Actionable)button, "win.find")
	return button
}

@(private = "file")
find_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, data: rawptr) {
	context = runtime.default_context()
	outline_uncover(data)
	find_open(&selected_document(cast(^Window)data).find)
}

@(private = "file")
find_next_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, data: rawptr) {
	context = runtime.default_context()
	outline_uncover(data)
	find_go(&selected_document(cast(^Window)data).find)
}

@(private = "file")
find_previous_activated :: proc "c" (_: ^gio.SimpleAction, _: ^glib.Variant, data: rawptr) {
	context = runtime.default_context()
	outline_uncover(data)
	find_go(&selected_document(cast(^Window)data).find, backwards = true)
}

@(private = "file")
outline_button :: proc() -> ^gtk.Widget {
	button := gtk.toggle_button_new()
	gtk.button_set_icon_name(cast(^gtk.Button)button, "sidebar-show-symbolic")
	gtk.widget_set_tooltip_text(button, "Sidebar")
	gtk.actionable_set_action_name(cast(^gtk.Actionable)button, "win.outline")
	return button
}

@(private = "file")
outline_toggled :: proc "c" (split: ^adw.OverlaySplitView, _: ^gobj.ParamSpec, w: ^Window) {
	if !adw.overlay_split_view_get_collapsed(split) {
		w.beside = bool(adw.overlay_split_view_get_show_sidebar(split))
		gio.settings_set_boolean(settings, "outline", glib.boolean(w.beside))
	}
	divider_update(&w.divider)
}

@(private = "file")
menu_button :: proc() -> ^gtk.Widget {
	Item :: struct {
		label, action: cstring,
	}
	sections := [][]Item {
		{{"_New Window", "app.new-window"}},
		{{"Zoom _In", "app.zoom-in"}, {"Zoom _Out", "app.zoom-out"}, {"Normal _Size", "app.zoom-normal"}},
		{{"_Preferences", "app.preferences"}, {"_Keyboard Shortcuts", "app.shortcuts"}, {"_About " + APP_NAME, "app.about"}},
	}
	menu := gio.menu_new()
	for items in sections {
		section := gio.menu_new()
		for item in items {
			gio.menu_append(section, item.label, item.action)
		}
		gio.menu_append_section(menu, nil, cast(^gio.MenuModel)section)
		gobj.object_unref(section)
	}
	button := gtk.menu_button_new()
	gtk.menu_button_set_icon_name(cast(^gtk.MenuButton)button, "open-menu-symbolic")
	gtk.menu_button_set_menu_model(cast(^gtk.MenuButton)button, cast(^gio.MenuModel)menu)
	gtk.menu_button_set_primary(cast(^gtk.MenuButton)button, true)
	gtk.widget_set_tooltip_text(button, "Main Menu")
	gobj.object_unref(menu)
	return button
}

@(private = "file")
outline_collapsed :: proc "c" (split: ^adw.OverlaySplitView, _: ^gobj.ParamSpec, w: ^Window) {
	collapsed := bool(adw.overlay_split_view_get_collapsed(split))
	adw.overlay_split_view_set_show_sidebar(split, glib.boolean(!collapsed && w.beside))
	divider_update(&w.divider)
}

@(private = "file")
outline_uncover :: proc(data: rawptr) {
	w := cast(^Window)data
	if adw.overlay_split_view_get_collapsed(w.split) {
		adw.overlay_split_view_set_show_sidebar(w.split, false)
	}
}

@(private = "file")
file_chosen :: proc(data: rawptr, file: ^gio.File) {
	window_open(cast(^Window)data, file)
}

@(private = "file")
document_window :: proc(d: ^Document) -> ^Window {
	root := gtk.widget_get_root(d.view)
	return root == nil ? nil : window_of(cast(^gobj.Object)root)
}

@(private = "file")
document_changed :: proc(d: ^Document) {
	if w := document_window(d); w != nil && selected_document(w) == d {
		outline_show(&w.sidebar.outline, d.page)
	}
}

@(private = "file")
document_framed :: proc(data: rawptr) {
	d := cast(^Document)data
	if w := document_window(d); w != nil && selected_document(w) == d {
		outline_follow(&w.sidebar.outline)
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
window_destroyed :: proc "c" (_: ^gtk.Widget, w: ^Window) {
	context = runtime.default_context()
	gobj.signal_handlers_disconnect_matched(w.tabs, .MATCH_DATA, 0, 0, nil, nil, w)
	gobj.signal_handlers_disconnect_matched(w.split, .MATCH_DATA, 0, 0, nil, nil, w)
	sidebar_end(&w.sidebar)
}

@(private = "file")
window_free :: proc "c" (data: rawptr) {
	context = runtime.default_context()
	w := cast(^Window)data
	sidebar_free(&w.sidebar)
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
	if d := selected_document(w); d != nil {
		if folder := gio.file_get_parent(d.file); folder != nil {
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
	d := cast(^Document)data
	w := document_window(d)
	if w == nil {
		return
	}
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
			window_open(w, file, link.fragment, adw.tab_view_get_page(w.tabs, d.view))
			return
		}
		launcher := gtk.file_launcher_new(file)
		gtk.file_launcher_launch(launcher, w.window, nil, nil, nil)
		gobj.object_unref(launcher)
	}
}
