package main

import "base:runtime"
import "core:c"
import "core:strings"

import mdcore "../../markdown-core/src"
import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

INDENT :: 14
NO_HEADING :: -1
BUSY :: -2
NO_ROW :: max(glib.uint_)

Outline :: struct {
	view:      ^gtk.Widget,
	stack:     ^gtk.Stack,
	empty:     ^gtk.Widget,
	list:      ^gtk.Widget,
	titles:    ^gtk.StringList,
	selection: ^gtk.SingleSelection,
	levels:    [dynamic]i32,
	page:      ^Page,
	marked:    glib.uint_,
	jumped:    Maybe(f64),
	chosen:    proc(data: rawptr),
	data:      rawptr,
}

outline_init :: proc(o: ^Outline) {
	o.titles = gtk.string_list_new(nil)
	o.selection = gtk.single_selection_new(cast(^gio.ListModel)o.titles)
	gtk.single_selection_set_autoselect(o.selection, false)
	gtk.single_selection_set_can_unselect(o.selection, true)
	outline_mark(o, NO_ROW)
	gobj.signal_connect(o.selection, "notify::selected", row_selected, o)
	factory := gtk.signal_list_item_factory_new()
	gobj.signal_connect(factory, "setup", row_made, o)
	gobj.signal_connect(factory, "bind", row_filled, o)
	o.list = gtk.list_view_new(cast(^gtk.SelectionModel)o.selection, factory)
	gtk.list_view_set_single_click_activate(cast(^gtk.ListView)o.list, true)
	gtk.widget_add_css_class(o.list, "navigation-sidebar")
	gobj.signal_connect(o.list, "activate", row_activated, o)

	scroller := gtk.scrolled_window_new()
	gtk.scrolled_window_set_policy(cast(^gtk.ScrolledWindow)scroller, .POLICY_NEVER, .POLICY_AUTOMATIC)
	gtk.scrolled_window_set_child(cast(^gtk.ScrolledWindow)scroller, o.list)
	o.empty = gtk.label_new("No Headings")
	gtk.widget_add_css_class(o.empty, "dim-label")
	o.stack = cast(^gtk.Stack)gtk.stack_new()
	gtk.stack_add_child(o.stack, o.empty)
	gtk.stack_add_child(o.stack, scroller)

	header := cast(^adw.HeaderBar)adw.header_bar_new()
	adw.header_bar_set_title_widget(header, cast(^gtk.Widget)adw.window_title_new("Outline", ""))
	content := cast(^adw.ToolbarView)adw.toolbar_view_new()
	adw.toolbar_view_add_top_bar(content, cast(^gtk.Widget)header)
	adw.toolbar_view_set_content(content, cast(^gtk.Widget)o.stack)
	o.view = cast(^gtk.Widget)content
	gobj.signal_connect(o.view, "map", outline_mapped, o)
}

outline_free :: proc(o: ^Outline) {
	delete(o.levels)
}

outline_show :: proc(o: ^Outline, page: ^Page) {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	o.page = page
	o.jumped = nil
	headings: []Heading
	if page != nil {
		headings = page_headings(page)
	}
	if !outline_has(o, headings) {
		outline_mark(o, NO_ROW)
		clear(&o.levels)
		titles := make([]cstring, len(headings) + 1, context.temp_allocator)
		top: i32 = max(i32)
		for heading in headings {
			top = min(top, heading.level)
		}
		for heading, i in headings {
			append(&o.levels, heading.level - top)
			titles[i] = strings.clone_to_cstring(heading.title, context.temp_allocator)
		}
		count := gio.list_model_get_n_items(cast(^gio.ListModel)o.titles)
		gtk.string_list_splice(o.titles, 0, count, raw_data(titles))
	}
	gtk.stack_set_visible_child(o.stack, len(headings) == 0 ? o.empty : gtk.widget_get_parent(o.list))
	outline_follow(o)
}

outline_follow :: proc(o: ^Outline) {
	if o.page == nil || !gtk.widget_get_mapped(o.view) {
		return
	}
	y := gtk.adjustment_get_value(o.page.adjustments[.VERTICAL])
	if o.jumped != nil && o.jumped == y {
		return
	}
	o.jumped = nil
	at := mdcore.mdcore_heading_at(o.page.frames.core, y + PAGE_PADDING * zoom_now() + 1)
	if at == BUSY || at >= c.long(len(o.levels)) {
		return
	}
	wanted := at == NO_HEADING ? NO_ROW : glib.uint_(at)
	if o.marked == wanted {
		return
	}
	outline_mark(o, wanted)
	if at != NO_HEADING {
		gtk.list_view_scroll_to(cast(^gtk.ListView)o.list, wanted, .LIST_SCROLL_NONE, nil)
	}
}

@(private = "file")
outline_mark :: proc "contextless" (o: ^Outline, row: glib.uint_) {
	o.marked = row
	gtk.single_selection_set_selected(o.selection, row)
}

@(private = "file")
row_selected :: proc "c" (selection: ^gtk.SingleSelection, _: ^gobj.ParamSpec, o: ^Outline) {
	if gtk.single_selection_get_selected(selection) != o.marked {
		outline_mark(o, o.marked)
	}
}

@(private = "file")
outline_mapped :: proc "c" (_: ^gtk.Widget, o: ^Outline) {
	context = runtime.default_context()
	outline_follow(o)
}

@(private = "file")
outline_has :: proc(o: ^Outline, headings: []Heading) -> bool {
	if len(headings) != len(o.levels) || len(headings) == 0 {
		return len(headings) == len(o.levels)
	}
	shift := headings[0].level - o.levels[0]
	for heading, i in headings {
		if heading.level - o.levels[i] != shift || string(gtk.string_list_get_string(o.titles, glib.uint_(i))) != heading.title {
			return false
		}
	}
	return true
}

@(private = "file")
row_made :: proc "c" (_: ^gtk.SignalListItemFactory, item: ^gtk.ListItem, _: ^Outline) {
	label := gtk.label_new(nil)
	gtk.label_set_xalign(cast(^gtk.Label)label, 0)
	gtk.label_set_ellipsize(cast(^gtk.Label)label, .ELLIPSIZE_END)
	gtk.list_item_set_child(item, label)
}

@(private = "file")
row_filled :: proc "c" (_: ^gtk.SignalListItemFactory, item: ^gtk.ListItem, o: ^Outline) {
	context = runtime.default_context()
	label := gtk.list_item_get_child(item)
	title := gtk.string_object_get_string(cast(^gtk.StringObject)gtk.list_item_get_item(item))
	gtk.label_set_text(cast(^gtk.Label)label, title == "" ? "Untitled" : title)
	gtk.widget_set_tooltip_text(label, title)
	gtk.widget_set_margin_start(label, o.levels[gtk.list_item_get_position(item)] * INDENT)
}

@(private = "file")
row_activated :: proc "c" (_: ^gtk.ListView, position: glib.uint_, o: ^Outline) {
	context = runtime.default_context()
	if o.page != nil && page_go_heading(o.page, int(position)) {
		o.jumped = gtk.adjustment_get_value(o.page.adjustments[.VERTICAL])
		outline_mark(o, position)
		o.chosen(o.data)
	}
}
