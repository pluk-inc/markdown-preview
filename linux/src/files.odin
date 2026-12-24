package main

import "base:runtime"
import "core:strings"

import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

FILE_ATTRIBUTES :: "standard::name,standard::display-name,standard::type,standard::is-hidden"

Files :: struct {
	view:      ^gtk.Widget,
	list:      ^gtk.Widget,
	selection: ^gtk.SingleSelection,
	root:      ^gio.File,
	current:   ^gio.File,
	marked:    ^gtk.TreeListRow,
	waiting:   glib.uint_,
	reveals:   bool,
	opened:    int,
	chosen:    proc(data: rawptr, file: ^gio.File),
	data:      rawptr,
}

files_init :: proc(f: ^Files) {
	f.selection = gtk.single_selection_new(nil)
	gobj.signal_connect(f.selection, "notify::selected", row_selected, f)
	gobj.signal_connect(f.selection, "items-changed", rows_changed, f)
	factory := gtk.signal_list_item_factory_new()
	gobj.signal_connect(factory, "setup", row_made, f)
	gobj.signal_connect(factory, "bind", row_filled, f)
	gobj.signal_connect(factory, "unbind", row_emptied, f)
	f.list, f.view = pane_list(f.selection, factory)
	gobj.signal_connect(f.list, "activate", row_activated, f)
	gobj.signal_connect(f.list, "map", files_mapped, f)
}

files_end :: proc(f: ^Files) {
	gobj.signal_handlers_disconnect_matched(f.selection, .MATCH_DATA, 0, 0, nil, nil, f)
	gobj.signal_handlers_disconnect_matched(f.list, .MATCH_DATA, 0, 0, nil, nil, f)
	if f.waiting != 0 {
		glib.source_remove(f.waiting)
		f.waiting = 0
	}
	keep(&f.root, nil)
	keep(&f.current, nil)
	keep(&f.marked, nil)
}

files_show :: proc(f: ^Files, file: ^gio.File) {
	keep(&f.current, file)
	files_reveal(f)
}

files_up :: proc(f: ^Files) {
	if f.root == nil {
		return
	}
	if parent := gio.file_get_parent(f.root); parent != nil {
		root_set(f, parent)
		gobj.object_unref(parent)
		files_reveal(f)
	}
}

@(private = "file")
files_reveal :: proc(f: ^Files) {
	if !gtk.widget_get_mapped(f.list) {
		return
	}
	if f.current != nil && (f.root == nil || !gio.file_has_prefix(f.current, f.root)) {
		if parent := gio.file_get_parent(f.current); parent != nil {
			root_set(f, parent)
			gobj.object_unref(parent)
		}
	}
	f.reveals, f.opened = true, 0
	mark_later(f)
}

@(private = "file")
keep :: proc(place: ^^$T, object: ^T) {
	if object != nil {
		gobj.object_ref(object)
	}
	if place^ != nil {
		gobj.object_unref(place^)
	}
	place^ = object
}

@(private = "file")
root_set :: proc(f: ^Files, root: ^gio.File) {
	keep(&f.root, root)
	tree := gtk.tree_list_model_new(folder_model(root), false, false, folder_opened, nil, nil)
	gtk.single_selection_set_model(f.selection, cast(^gio.ListModel)tree)
	gobj.object_unref(tree)
}

@(private = "file")
folder_model :: proc(folder: ^gio.File) -> ^gio.ListModel {
	entries := gtk.directory_list_new(FILE_ATTRIBUTES, nil)
	unread := new_clone(Unread{entries, cast(^gio.File)gobj.object_ref(folder)})
	gobj.object_add_weak_pointer(cast(^gobj.Object)entries, cast(^glib.pointer)&unread.entries)
	glib.idle_add_full(glib.PRIORITY_HIGH_IDLE, folder_read, unread, nil)
	shown := gtk.filter_list_model_new(cast(^gio.ListModel)entries, cast(^gtk.Filter)gtk.custom_filter_new(entry_shows, nil, nil))
	sorted := gtk.sort_list_model_new(cast(^gio.ListModel)shown, cast(^gtk.Sorter)gtk.custom_sorter_new(entries_order, nil, nil))
	return cast(^gio.ListModel)sorted
}

@(private = "file")
Unread :: struct {
	entries: ^gtk.DirectoryList,
	folder:  ^gio.File,
}

@(private = "file")
folder_read :: proc "c" (data: glib.pointer) -> glib.boolean {
	context = runtime.default_context()
	unread := cast(^Unread)data
	if unread.entries != nil {
		gobj.object_remove_weak_pointer(cast(^gobj.Object)unread.entries, cast(^glib.pointer)&unread.entries)
		gtk.directory_list_set_file(unread.entries, unread.folder)
	}
	gobj.object_unref(unread.folder)
	free(unread)
	return false
}

@(private = "file")
folder_opened :: proc "c" (item: glib.pointer, _: glib.pointer) -> ^gio.ListModel {
	context = runtime.default_context()
	info := cast(^gio.FileInfo)item
	return is_folder(info) ? folder_model(info_file(info)) : nil
}

@(private = "file")
is_folder :: proc "contextless" (info: ^gio.FileInfo) -> bool {
	return gio.file_info_get_file_type(info) == .DIRECTORY
}

@(private = "file")
info_file :: proc "contextless" (info: ^gio.FileInfo) -> ^gio.File {
	return cast(^gio.File)gio.file_info_get_attribute_object(info, "standard::file")
}

@(private = "file")
entry_shows :: proc "c" (item: glib.pointer, _: glib.pointer) -> glib.boolean {
	context = runtime.default_context()
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	info := cast(^gio.FileInfo)item
	if gio.file_info_get_is_hidden(info) {
		return false
	}
	return glib.boolean(is_folder(info) || is_markdown(string(gio.file_info_get_name(info))))
}

@(private = "file")
entries_order :: proc "c" (a, b: glib.constpointer, _: glib.pointer) -> glib.int_ {
	context = runtime.default_context()
	one, other := cast(^gio.FileInfo)a, cast(^gio.FileInfo)b
	if is_folder(one) != is_folder(other) {
		return is_folder(one) ? -1 : 1
	}
	return glib.int_(strings.compare(string(entry_key(one)), string(entry_key(other))))
}

@(private = "file")
entry_key :: proc(info: ^gio.FileInfo) -> cstring {
	key := cast(cstring)gobj.object_get_data(cast(^gobj.Object)info, "md-key")
	if key == nil {
		key = glib.utf8_collate_key_for_filename(gio.file_info_get_display_name(info), -1)
		gobj.object_set_data_full(cast(^gobj.Object)info, "md-key", rawptr(key), glib.free)
	}
	return key
}

@(private = "file")
row_info :: proc(row: ^gtk.TreeListRow) -> ^gio.FileInfo {
	info := cast(^gio.FileInfo)gtk.tree_list_row_get_item(row)
	if info != nil {
		gobj.object_unref(info)
	}
	return info
}

@(private = "file")
mark_later :: proc(f: ^Files) {
	if f.waiting == 0 {
		f.waiting = glib.idle_add_full(glib.PRIORITY_HIGH_IDLE, mark, f, nil)
	}
}

@(private = "file")
mark :: proc "c" (data: glib.pointer) -> glib.boolean {
	context = runtime.default_context()
	f := cast(^Files)data
	f.waiting = 0
	rows := cast(^gio.ListModel)f.selection
	count := f.current == nil ? 0 : gio.list_model_get_n_items(rows)
	for i in 0 ..< count {
		row := cast(^gtk.TreeListRow)gio.list_model_get_item(rows, i)
		defer gobj.object_unref(row)
		info := row_info(row)
		if info == nil {
			continue
		}
		file := info_file(info)
		if gio.file_equal(file, f.current) {
			keep(&f.marked, row)
			gtk.single_selection_set_selected(f.selection, i)
			if f.reveals {
				f.reveals = false
				gtk.list_view_scroll_to(cast(^gtk.ListView)f.list, i, .LIST_SCROLL_NONE, nil)
			}
			return false
		}
		depth := int(gtk.tree_list_row_get_depth(row))
		if f.reveals && depth >= f.opened && is_folder(info) && gio.file_has_prefix(f.current, file) {
			f.opened = depth + 1
			if !gtk.tree_list_row_get_expanded(row) {
				gtk.tree_list_row_set_expanded(row, true)
				mark_later(f)
				return false
			}
		}
	}
	keep(&f.marked, nil)
	gtk.single_selection_set_selected(f.selection, NO_ROW)
	return false
}

@(private = "file")
rows_changed :: proc "c" (_: ^gio.ListModel, _, _, _: glib.uint_, f: ^Files) {
	context = runtime.default_context()
	mark_later(f)
}

@(private = "file")
row_selected :: proc "c" (selection: ^gtk.SingleSelection, _: ^gobj.ParamSpec, f: ^Files) {
	context = runtime.default_context()
	selected := gtk.single_selection_get_selected_item(selection)
	if selected != nil && selected != f.marked {
		mark_later(f)
	}
}

@(private = "file")
files_mapped :: proc "c" (_: ^gtk.Widget, f: ^Files) {
	context = runtime.default_context()
	files_reveal(f)
}

@(private = "file")
row_made :: proc "c" (_: ^gtk.SignalListItemFactory, item: ^gtk.ListItem, _: ^Files) {
	label := gtk.label_new(nil)
	gtk.label_set_xalign(cast(^gtk.Label)label, 0)
	gtk.label_set_ellipsize(cast(^gtk.Label)label, .ELLIPSIZE_MIDDLE)
	box := gtk.box_new(.HORIZONTAL, 6)
	gtk.box_append(cast(^gtk.Box)box, gtk.image_new_from_icon_name("folder-symbolic"))
	gtk.box_append(cast(^gtk.Box)box, label)
	expander := gtk.tree_expander_new()
	gtk.tree_expander_set_child(cast(^gtk.TreeExpander)expander, box)
	gtk.list_item_set_child(item, expander)
}

@(private = "file")
row_filled :: proc "c" (_: ^gtk.SignalListItemFactory, item: ^gtk.ListItem, _: ^Files) {
	context = runtime.default_context()
	row := cast(^gtk.TreeListRow)gtk.list_item_get_item(item)
	expander := cast(^gtk.TreeExpander)gtk.list_item_get_child(item)
	gtk.tree_expander_set_list_row(expander, row)
	info := row_info(row)
	if info == nil {
		return
	}
	icon := gtk.widget_get_first_child(gtk.tree_expander_get_child(expander))
	gtk.image_set_from_icon_name(cast(^gtk.Image)icon, is_folder(info) ? "folder-symbolic" : "text-x-generic-symbolic")
	name := gio.file_info_get_display_name(info)
	gtk.label_set_text(cast(^gtk.Label)gtk.widget_get_next_sibling(icon), name)
	gtk.widget_set_tooltip_text(cast(^gtk.Widget)expander, name)
}

@(private = "file")
row_emptied :: proc "c" (_: ^gtk.SignalListItemFactory, item: ^gtk.ListItem, _: ^Files) {
	gtk.tree_expander_set_list_row(cast(^gtk.TreeExpander)gtk.list_item_get_child(item), nil)
}

@(private = "file")
row_activated :: proc "c" (_: ^gtk.ListView, position: glib.uint_, f: ^Files) {
	context = runtime.default_context()
	row := cast(^gtk.TreeListRow)gio.list_model_get_item(cast(^gio.ListModel)f.selection, position)
	if row == nil {
		return
	}
	defer gobj.object_unref(row)
	info := row_info(row)
	if info == nil {
		return
	}
	if is_folder(info) {
		gtk.tree_list_row_set_expanded(row, !gtk.tree_list_row_get_expanded(row))
		return
	}
	file := info_file(info)
	gobj.object_ref(file)
	f.chosen(f.data, file)
	gobj.object_unref(file)
}
