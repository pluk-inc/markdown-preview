package main

import "base:runtime"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

Sidebar :: struct {
	view:    ^gtk.Widget,
	panes:   ^adw.ViewStack,
	title:   ^adw.WindowTitle,
	up:      ^gtk.Widget,
	outline: Outline,
	files:   Files,
}

sidebar_init :: proc(s: ^Sidebar) {
	outline_init(&s.outline)
	files_init(&s.files)

	panes := adw.view_stack_new()
	s.panes = cast(^adw.ViewStack)panes
	adw.view_stack_add_titled_with_icon(s.panes, s.outline.view, "outline", "Outline", "view-list-bullet-symbolic")
	adw.view_stack_add_titled_with_icon(s.panes, s.files.view, "files", "Files", "folder-symbolic")

	s.title = cast(^adw.WindowTitle)adw.window_title_new("Outline", "")
	s.up = gtk.button_new_from_icon_name("go-up-symbolic")
	gtk.widget_set_tooltip_text(s.up, "Enclosing Folder")
	gobj.signal_connect(s.up, "clicked", up_clicked, s)
	header := cast(^adw.HeaderBar)adw.header_bar_new()
	adw.header_bar_set_title_widget(header, cast(^gtk.Widget)s.title)
	adw.header_bar_pack_start(header, s.up)

	switcher := adw.inline_view_switcher_new()
	adw.inline_view_switcher_set_stack(cast(^adw.InlineViewSwitcher)switcher, s.panes)
	adw.inline_view_switcher_set_display_mode(cast(^adw.InlineViewSwitcher)switcher, .INLINE_VIEW_SWITCHER_ICONS)
	adw.inline_view_switcher_set_homogeneous(cast(^adw.InlineViewSwitcher)switcher, true)
	gtk.widget_add_css_class(switcher, "flat")
	gtk.widget_add_css_class(switcher, "md-panes")

	content := cast(^adw.ToolbarView)adw.toolbar_view_new()
	adw.toolbar_view_add_top_bar(content, cast(^gtk.Widget)header)
	adw.toolbar_view_set_content(content, panes)
	adw.toolbar_view_add_bottom_bar(content, switcher)
	adw.toolbar_view_set_bottom_bar_style(content, .RAISED_BORDER)
	s.view = cast(^gtk.Widget)content
	gtk.widget_add_css_class(s.view, "md-sidebar")

	gobj.signal_connect(s.panes, "notify::visible-child", pane_changed, s)
	gobj.signal_connect(s.files.selection, "notify::model", pane_changed, s)
	gio.settings_bind(settings, "sidebar", s.panes, "visible-child-name", KEPT)
	titled(s)
}

sidebar_end :: proc(s: ^Sidebar) {
	gobj.signal_handlers_disconnect_matched(s.panes, .MATCH_DATA, 0, 0, nil, nil, s)
	gobj.signal_handlers_disconnect_matched(s.files.selection, .MATCH_DATA, 0, 0, nil, nil, s)
	files_end(&s.files)
}

sidebar_free :: proc(s: ^Sidebar) {
	outline_free(&s.outline)
}

sidebar_show :: proc(s: ^Sidebar, d: ^Document) {
	outline_show(&s.outline, d == nil ? nil : d.page)
	files_show(&s.files, d == nil ? nil : d.file)
}

pane_list :: proc(selection: ^gtk.SingleSelection, factory: ^gtk.ListItemFactory) -> (list, scroller: ^gtk.Widget) {
	gtk.single_selection_set_autoselect(selection, false)
	gtk.single_selection_set_can_unselect(selection, true)
	list = gtk.list_view_new(cast(^gtk.SelectionModel)selection, factory)
	gtk.list_view_set_single_click_activate(cast(^gtk.ListView)list, true)
	gtk.widget_add_css_class(list, "navigation-sidebar")
	gtk.widget_add_css_class(list, "md-pane")
	scroller = gtk.scrolled_window_new()
	gtk.scrolled_window_set_policy(cast(^gtk.ScrolledWindow)scroller, .POLICY_NEVER, .POLICY_AUTOMATIC)
	gtk.scrolled_window_set_child(cast(^gtk.ScrolledWindow)scroller, list)
	return
}

@(private = "file")
titled :: proc(s: ^Sidebar) {
	files := adw.view_stack_get_visible_child(s.panes) == s.files.view
	gtk.widget_set_visible(s.up, glib.boolean(files))
	if !files {
		adw.window_title_set_title(s.title, "Outline")
		return
	}
	root := s.files.root
	if root == nil {
		adw.window_title_set_title(s.title, "Files")
		gtk.widget_set_sensitive(s.up, false)
		return
	}
	base := gio.file_get_basename(root)
	name := glib.filename_display_name(base)
	adw.window_title_set_title(s.title, name)
	glib.free(rawptr(name))
	glib.free(rawptr(base))
	parent := gio.file_get_parent(root)
	gtk.widget_set_sensitive(s.up, parent != nil)
	if parent != nil {
		gobj.object_unref(parent)
	}
}

@(private = "file")
pane_changed :: proc "c" (_: ^gobj.Object, _: ^gobj.ParamSpec, s: ^Sidebar) {
	context = runtime.default_context()
	titled(s)
}

@(private = "file")
up_clicked :: proc "c" (_: ^gtk.Button, s: ^Sidebar) {
	context = runtime.default_context()
	files_up(&s.files)
}
