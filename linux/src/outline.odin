package main

import "base:runtime"
import "core:c"
import "core:strings"

import mdcore "../../markdown-core/src"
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
	factory := gtk.signal_list_item_factory_new()
	gobj.signal_connect(factory, "setup", row_made, o)
	gobj.signal_connect(factory, "bind", row_filled, o)
	scroller: ^gtk.Widget
	o.list, scroller = pane_list(o.selection, factory)
	outline_mark(o, NO_ROW)
	gobj.signal_connect(o.selection, "notify::selected", row_selected, o)
	gobj.signal_connect(o.list, "activate", row_activated, o)

	o.empty = gtk.label_new("No Headings")
	gtk.widget_add_css_class(o.empty, "dim-label")
	o.view = gtk.stack_new()
	gtk.stack_add_child(cast(^gtk.Stack)o.view, o.empty)
	gtk.stack_add_child(cast(^gtk.Stack)o.view, scroller)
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
	gtk.stack_set_visible_child(cast(^gtk.Stack)o.view, len(headings) == 0 ? o.empty : gtk.widget_get_parent(o.list))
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
