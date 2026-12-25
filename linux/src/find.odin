package main

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:strings"

import mdcore "../../markdown-core/src"
import adw "gtk:adwaita"
import "gtk:glib"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

FIND_ROOM :: 60
FIND_WIDTH :: 34

Find :: struct {
	bar:   ^gtk.Widget,
	entry: ^gtk.Widget,
	count: ^gtk.Widget,
	page:  ^Page,
	asked: string,
}

find_init :: proc(f: ^Find, page: ^Page) {
	f.page = page
	f.entry = gtk.search_entry_new()
	gtk.search_entry_set_placeholder_text(cast(^gtk.SearchEntry)f.entry, "Find")
	gtk.editable_set_width_chars(cast(^gtk.Editable)f.entry, 6)
	gtk.editable_set_max_width_chars(cast(^gtk.Editable)f.entry, FIND_WIDTH)
	gobj.signal_connect(f.entry, "search-changed", find_typed, f)
	gobj.signal_connect(f.entry, "activate", find_next, f)
	gobj.signal_connect(f.entry, "next-match", find_next, f)
	gobj.signal_connect(f.entry, "previous-match", find_previous, f)
	keys := gtk.event_controller_key_new()
	gtk.event_controller_set_propagation_phase(keys, .PHASE_CAPTURE)
	gobj.signal_connect(keys, "key-pressed", find_key, f)
	gtk.widget_add_controller(f.entry, keys)

	f.count = gtk.label_new(nil)
	gtk.widget_add_css_class(f.count, "dim-label")
	gtk.widget_add_css_class(f.count, "numeric")
	up := gtk.button_new_from_icon_name("go-up-symbolic")
	gtk.widget_set_tooltip_text(up, "Previous Match")
	gobj.signal_connect(up, "clicked", find_previous, f)
	down := gtk.button_new_from_icon_name("go-down-symbolic")
	gtk.widget_set_tooltip_text(down, "Next Match")
	gobj.signal_connect(down, "clicked", find_next, f)

	row := gtk.box_new(.HORIZONTAL, 6)
	for part in ([]^gtk.Widget{f.entry, up, down, f.count}) {
		gtk.box_append(cast(^gtk.Box)row, part)
	}
	f.bar = gtk.search_bar_new()
	gtk.search_bar_set_child(cast(^gtk.SearchBar)f.bar, row)
	gtk.search_bar_connect_entry(cast(^gtk.SearchBar)f.bar, cast(^gtk.Editable)f.entry)
	gtk.search_bar_set_show_close_button(cast(^gtk.SearchBar)f.bar, true)
	gobj.signal_connect(f.bar, "notify::search-mode-enabled", find_switched, f)
}

find_free :: proc(f: ^Find) {
	delete(f.asked)
}

find_open :: proc(f: ^Find) {
	length: c.long
	if bytes := mdcore.mdcore_selection_text(f.page.frames.core, &length); bytes != nil && length > 0 {
		selected := string(bytes[:length])
		if !strings.contains_any(selected, "\r\n") {
			text := strings.clone_to_cstring(selected)
			gtk.editable_set_text(cast(^gtk.Editable)f.entry, text)
			delete(text)
		}
	}
	gtk.search_bar_set_search_mode(cast(^gtk.SearchBar)f.bar, true)
	gtk.widget_grab_focus(f.entry)
	gtk.editable_select_region(cast(^gtk.Editable)f.entry, 0, -1)
	find_new(f)
}

find_go :: proc(f: ^Find, backwards := false) {
	if !gtk.search_bar_get_search_mode(cast(^gtk.SearchBar)f.bar) {
		find_open(f)
		return
	}
	find_ask(f, backwards)
}

@(private = "file")
find_ask :: proc(f: ^Find, backwards := false) {
	delete(f.asked)
	f.asked = strings.clone(string(gtk.editable_get_text(cast(^gtk.Editable)f.entry)))
	bounce := bool(adw.get_enable_animations(f.page))
	index, total: c.long
	top, height: f64
	if mdcore.mdcore_find(f.page.frames.core, raw_data(f.asked), c.long(len(f.asked)), false, backwards, bounce, &index, &total, &top, &height) {
		page_reveal(f.page, top, height)
		f.page.wide.revision = -1
	}
	find_count(f)
	ask_frame(f.page)
}

find_count :: proc(f: ^Find) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	index, total: c.long
	mdcore.mdcore_find_count(f.page.frames.core, &index, &total)
	text: cstring
	if total > 0 {
		text = fmt.ctprintf("%d of %d", index, total)
	} else if f.asked != "" {
		text = "No Results"
	}
	gtk.label_set_text(cast(^gtk.Label)f.count, text)
}

@(private = "file")
find_typed :: proc "c" (_: ^gtk.SearchEntry, f: ^Find) {
	context = runtime.default_context()
	if gtk.search_bar_get_search_mode(cast(^gtk.SearchBar)f.bar) {
		find_new(f)
	}
}

@(private = "file")
find_new :: proc(f: ^Find) {
	if string(gtk.editable_get_text(cast(^gtk.Editable)f.entry)) != f.asked {
		find_ask(f)
	}
}

@(private = "file")
find_next :: proc "c" (_: ^gtk.Widget, f: ^Find) {
	context = runtime.default_context()
	find_go(f)
}

@(private = "file")
find_previous :: proc "c" (_: ^gtk.Widget, f: ^Find) {
	context = runtime.default_context()
	find_go(f, backwards = true)
}

@(private = "file")
find_key :: proc "c" (_: ^gtk.EventControllerKey, key, _: glib.uint_, state: gtk.ModifierType, f: ^Find) -> glib.boolean {
	context = runtime.default_context()
	enter := key == gtk.KEY_Return || key == gtk.KEY_KP_Enter
	if !enter || u32(state) & u32(gtk.ModifierType.SHIFT_MASK) == 0 {
		return false
	}
	find_go(f, backwards = true)
	return true
}

@(private = "file")
find_switched :: proc "c" (bar: ^gtk.SearchBar, _: ^gobj.ParamSpec, f: ^Find) {
	context = runtime.default_context()
	if gtk.search_bar_get_search_mode(bar) {
		return
	}
	delete(f.asked)
	f.asked = ""
	index, total: c.long
	top, height: f64
	mdcore.mdcore_find(f.page.frames.core, nil, 0, false, false, false, &index, &total, &top, &height)
	find_count(f)
	ask_frame(f.page)
	gtk.widget_grab_focus(f.page)
}
