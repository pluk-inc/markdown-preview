package main

import "base:runtime"
import "core:c"
import "core:math"
import "core:strings"

import mdcore "../../markdown-core/src"
import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

CLICK_SLOP :: 3
HEADING_ROOM :: 12
NOTE_ROOM :: 24
CURSOR_RETRY :: 50
DRAG_SCROLL_SPEED :: 12

Pointer :: struct {
	inside:       bool,
	at:           [2]f64,
	cursor:       cstring,
	shape:        mdcore.Pointer_Shape,
	retry:        glib.uint_,
	presses:      i32,
	down:         [2]f64,
	link:         string,
	note:         Maybe(Note),
	fold:         bool,
	dragging:     bool,
	scroll:       glib.uint_,
	scroll_time:  i64,
	note_returns: map[c.long]f64,
	menu:         ^gtk.Widget,
	menu_link:    string,
}

Note :: struct {
	number:     c.long,
	definition: bool,
}

Link_Opened :: #type proc(data: rawptr, target: Link_Target)

pointer_class :: proc "contextless" (class: ^gtk.WidgetClass) {
	gtk.widget_class_install_action(class, "clipboard.copy", nil, copy_action)
	gtk.widget_class_install_action(class, "selection.select-all", nil, select_all_action)
	gtk.widget_class_install_action(class, "link.open", nil, open_link_action)
	gtk.widget_class_install_action(class, "link.copy", nil, copy_link_action)
}

pointer_init :: proc(page: ^Page) {
	drag := gtk.gesture_drag_new()
	gobj.signal_connect(drag, "drag-update", dragged, page)
	gobj.signal_connect(drag, "drag-end", drag_ended, page)
	gobj.signal_connect(drag, "cancel", press_cancelled, page)
	gtk.widget_add_controller(page, cast(^gtk.EventController)drag)

	click := gtk.gesture_click_new()
	gobj.signal_connect(click, "pressed", pressed, page)
	gtk.widget_add_controller(page, cast(^gtk.EventController)click)
	gtk.gesture_group(click, drag)

	menu := gtk.gesture_click_new()
	gtk.gesture_single_set_button(cast(^gtk.GestureSingle)menu, 3)
	gobj.signal_connect(menu, "pressed", menu_pressed, page)
	gtk.widget_add_controller(page, cast(^gtk.EventController)menu)

	motion := gtk.event_controller_motion_new()
	gobj.signal_connect(motion, "enter", moved, page)
	gobj.signal_connect(motion, "motion", moved, page)
	gobj.signal_connect(motion, "leave", left, page)
	gtk.widget_add_controller(page, motion)

	shortcuts := gtk.shortcut_controller_new()
	for shortcut in ([]struct {
			key:    glib.uint_,
			action: cstring,
		} {
			{gtk.KEY_Insert, "clipboard.copy"},
			{gtk.KEY_c, "clipboard.copy"},
			{gtk.KEY_a, "selection.select-all"},
		}) {
		gtk.shortcut_controller_add_shortcut(
			cast(^gtk.ShortcutController)shortcuts,
			gtk.shortcut_new(gtk.keyval_trigger_new(shortcut.key, .CONTROL_MASK), gtk.named_action_new(shortcut.action)),
		)
	}
	gtk.widget_add_controller(page, shortcuts)

	gtk.widget_set_has_tooltip(page, true)
	gobj.signal_connect(page, "query-tooltip", tooltip_asked, nil)
	actions_update(page)
}

pointer_end :: proc(page: ^Page) {
	p := &page.pointer
	drag_scroll_stop(page)
	if p.retry != 0 {
		glib.source_remove(p.retry)
	}
	if p.menu != nil {
		gtk.widget_unparent(p.menu)
	}
	delete(p.link)
	delete(p.menu_link)
	delete(p.note_returns)
	p^ = {}
}

pointer_forget :: proc(page: ^Page) {
	clear(&page.pointer.note_returns)
	page.pointer.shape = .Default
	actions_update(page)
}

pointer_update :: proc(page: ^Page) {
	p := &page.pointer
	if !p.inside || !page.has_document || p.dragging {
		return
	}
	at := document_point(page, p.at)
	name: cstring = "default"
	shape := mdcore.mdcore_pointer_shape(page.frames.core, at.x, at.y, nil, nil)
	if shape != .Busy {
		p.shape = shape
	}
	switch shape {
	case .Busy:
		if p.retry == 0 {
			p.retry = glib.timeout_add(CURSOR_RETRY, cursor_retry, page)
		}
		return
	case .Text:
		name = "text"
	case .Link, .Note, .Picture:
		name = "pointer"
	case .Figure:
		name = "grab"
	case .Default, .Column:
	}
	if name != p.cursor {
		p.cursor = name
		gtk.widget_set_cursor_from_name(page, name)
	}
}

Heading :: struct {
	level: i32,
	title: string,
}

page_headings :: proc(page: ^Page) -> []Heading {
	count: c.long
	bytes: [^]u8
	outline := mdcore.mdcore_outline(page.frames.core, &count, &bytes)
	headings := make([]Heading, int(count), context.temp_allocator)
	for &heading, i in headings {
		heading = {i32(outline[i].level), string(bytes[outline[i].title_start:outline[i].title_end])}
	}
	return headings
}

page_go_heading :: proc(page: ^Page, index: int) -> bool {
	y: f64
	if !mdcore.mdcore_heading_top(page.frames.core, c.long(index), &y) {
		return false
	}
	update_area(page)
	scroll_to(page, y - HEADING_ROOM)
	return true
}

page_go :: proc(page: ^Page, fragment: string) -> bool {
	headings := page_headings(page)
	titles := make([]string, len(headings), context.temp_allocator)
	for heading, i in headings {
		titles[i] = heading.title
	}
	switch place in fragment_place(fragment, titles) {
	case Top:
		update_area(page)
		scroll_to(page, gtk.adjustment_get_lower(page.adjustments[.VERTICAL]))
		return true
	case int:
		return page_go_heading(page, place)
	}
	return false
}

document_point :: proc(page: ^Page, at: [2]f64) -> [2]f64 {
	return {at.x, at.y + gtk.adjustment_get_value(page.adjustments[.VERTICAL])}
}

@(private = "file")
cursor_retry :: proc "c" (data: rawptr) -> glib.boolean {
	context = runtime.default_context()
	page := cast(^Page)data
	page.pointer.retry = 0
	pointer_update(page)
	return false
}

@(private = "file")
moved :: proc "c" (_: ^gtk.EventControllerMotion, x, y: f64, page: ^Page) {
	context = runtime.default_context()
	page.pointer.inside = true
	page.pointer.at = {x, y}
	pointer_update(page)
}

@(private = "file")
left :: proc "c" (_: ^gtk.EventControllerMotion, page: ^Page) {
	page.pointer.inside = false
}

@(private = "file")
link_at :: proc(page: ^Page, at: [2]f64) -> string {
	length: c.long
	bytes := mdcore.mdcore_link_at(page.frames.core, at.x, at.y, &length)
	return bytes == nil ? "" : string(bytes[:length])
}

@(private = "file")
note_at :: proc(page: ^Page, at: [2]f64) -> Maybe(Note) {
	note: Note
	if mdcore.mdcore_note_at(page.frames.core, at.x, at.y, &note.number, &note.definition) {
		return note
	}
	return nil
}

@(private = "file")
pressed :: proc "c" (_: ^gtk.GestureClick, presses: i32, x, y: f64, page: ^Page) {
	context = runtime.default_context()
	gtk.widget_grab_focus(page)
	if !page.has_document {
		return
	}
	p := &page.pointer
	at := document_point(page, {x, y})
	p.at = {x, y}
	p.down, p.presses, p.dragging = at, presses, false
	if figure_pressed(page, at, presses) {
		p.note, p.fold = nil, false
		return
	}
	p.note = note_at(page, at)
	delete(p.link)
	p.link = strings.clone(p.note == nil ? link_at(page, at) : "")
	p.fold = p.note == nil && p.link == "" && mdcore.mdcore_fold_at(page.frames.core, at.x, at.y)
	mouse(page, at, presses >= 2 && !p.fold ? min(presses, 3) : 0)
}

@(private = "file")
mouse :: proc(page: ^Page, at: [2]f64, phase: i32) {
	mdcore.mdcore_mouse(page.frames.core, at.x, at.y, c.int(phase))
	actions_update(page)
	ask_frame(page)
}

@(private = "file")
dragged :: proc "c" (gesture: ^gtk.GestureDrag, dx, dy: f64, page: ^Page) {
	context = runtime.default_context()
	p := &page.pointer
	if !page.has_document || p.presses == 0 {
		return
	}
	start: [2]f64
	gtk.gesture_drag_get_start_point(gesture, &start.x, &start.y)
	p.at = start + {dx, dy}
	at := document_point(page, p.at)
	moved_by := at - p.down
	if !p.dragging && abs(moved_by.x) + abs(moved_by.y) < CLICK_SLOP {
		return
	}
	p.dragging = true
	if figure_dragged(page, p.at) {
		p.cursor = "grabbing"
		gtk.widget_set_cursor_from_name(page, p.cursor)
		return
	}
	mouse(page, at, 1)
	height := f64(gtk.widget_get_height(page))
	outside := p.at.y < 0 || p.at.y > height
	if outside && p.scroll == 0 {
		p.scroll_time = 0
		p.scroll = gtk.widget_add_tick_callback(page, drag_scroll, nil, nil)
	} else if !outside {
		drag_scroll_stop(page)
	}
}

@(private = "file")
drag_scroll_stop :: proc(page: ^Page) {
	if page.pointer.scroll != 0 {
		gtk.widget_remove_tick_callback(page, page.pointer.scroll)
		page.pointer.scroll = 0
	}
}

@(private = "file")
drag_scroll :: proc "c" (widget: ^gtk.Widget, clock: ^gtk.FrameClock, _: rawptr) -> glib.boolean {
	context = runtime.default_context()
	page := cast(^Page)widget
	p := &page.pointer
	now := i64(gtk.gdk_frame_clock_get_frame_time(clock))
	seconds := p.scroll_time == 0 ? 0 : f64(now - p.scroll_time) / 1e6
	p.scroll_time = now
	past := p.at.y < 0 ? p.at.y : p.at.y - f64(gtk.widget_get_height(page))
	vertical := page.adjustments[.VERTICAL]
	before := gtk.adjustment_get_value(vertical)
	top := gtk.adjustment_get_lower(vertical)
	end := max(top, gtk.adjustment_get_upper(vertical) - gtk.adjustment_get_page_size(vertical))
	to := clamp(before + past * DRAG_SCROLL_SPEED * min(seconds, 0.1), top, end)
	if to != before {
		mdcore.mdcore_mouse(page.frames.core, p.at.x, p.at.y + to, 1)
		scroll_to(page, to)
	}
	return true
}

@(private = "file")
press_cancelled :: proc "c" (_: ^gtk.Gesture, _: ^gtk.EventSequence, page: ^Page) {
	context = runtime.default_context()
	press_forget(page)
}

press_forget :: proc(page: ^Page) {
	p := &page.pointer
	drag_scroll_stop(page)
	p.presses, p.dragging, p.note, p.fold = 0, false, nil, false
	page.figures.dragged = nil
}

@(private = "file")
drag_ended :: proc "c" (_: ^gtk.GestureDrag, _, _: f64, page: ^Page) {
	context = runtime.default_context()
	p := &page.pointer
	if !page.has_document || p.presses == 0 {
		return
	}
	drag_scroll_stop(page)
	was_drag := p.dragging
	p.dragging = false
	if page.figures.dragged != nil {
		page.figures.dragged = nil
		pointer_update(page)
		return
	}
	if was_drag || p.presses >= 2 {
		selection_offer(page)
	}
	if !was_drag {
		clicked(page)
	}
	pointer_update(page)
}

@(private = "file")
clicked :: proc(page: ^Page) {
	p := &page.pointer
	if note, has := p.note.?; has {
		note_clicked(page, note)
	} else if p.fold {
		if mdcore.mdcore_fold_toggle(page.frames.core, p.down.x, p.down.y, bool(adw.get_enable_animations(page))) {
			page.goal = nil
			update_area(page)
			ask_frame(page)
		}
	} else if p.link != "" && p.presses == 1 {
		link_follow(page, p.link)
	}
}

@(private = "file")
note_clicked :: proc(page: ^Page, note: Note) {
	returns := &page.pointer.note_returns
	if note.definition && note.number in returns {
		_, y := delete_key(returns, note.number)
		scroll_to(page, y)
		return
	}
	y: f64
	if !mdcore.mdcore_note_top(page.frames.core, note.number, note.definition ? 1 : 0, &y) {
		return
	}
	if !note.definition {
		returns[note.number] = gtk.adjustment_get_value(page.adjustments[.VERTICAL])
	}
	update_area(page)
	scroll_to(page, y - NOTE_ROOM)
}

@(private = "file")
link_follow :: proc(page: ^Page, href: string) {
	defer free_all(context.temp_allocator)
	target := link_resolve(href, page.folder)
	if fragment, here := target.(Fragment); here {
		page_go(page, string(fragment))
	} else if target != nil && page.link_opened != nil {
		page.link_opened(page.link_data, target)
	}
}

@(private = "file")
selection :: proc(page: ^Page) -> cstring {
	length: c.long
	bytes := mdcore.mdcore_selection_reader_copy(page.frames.core, &length)
	if bytes == nil || length == 0 {
		return nil
	}
	return strings.clone_to_cstring(string(bytes[:length]))
}

@(private = "file")
selection_offer :: proc(page: ^Page) {
	if copied := selection(page); copied != nil {
		gtk.gdk_clipboard_set_text(gtk.widget_get_primary_clipboard(page), copied)
		delete(copied)
	}
}

@(private = "file")
actions_update :: proc(page: ^Page) {
	has := page.has_document && mdcore.mdcore_has_selection(page.frames.core)
	gtk.widget_action_set_enabled(page, "clipboard.copy", b32(has))
	gtk.widget_action_set_enabled(page, "selection.select-all", b32(page.has_document))
}

@(private = "file")
copy_action :: proc "c" (widget: ^gtk.Widget, _: cstring, _: ^glib.Variant) {
	context = runtime.default_context()
	if copied := selection(cast(^Page)widget); copied != nil {
		gtk.gdk_clipboard_set_text(gtk.widget_get_clipboard(widget), copied)
		delete(copied)
	}
}

@(private = "file")
select_all_action :: proc "c" (widget: ^gtk.Widget, _: cstring, _: ^glib.Variant) {
	context = runtime.default_context()
	page := cast(^Page)widget
	mdcore.mdcore_select_all(page.frames.core)
	selection_offer(page)
	actions_update(page)
	ask_frame(page)
}

@(private = "file")
open_link_action :: proc "c" (widget: ^gtk.Widget, _: cstring, _: ^glib.Variant) {
	context = runtime.default_context()
	page := cast(^Page)widget
	link_follow(page, page.pointer.menu_link)
}

@(private = "file")
copy_link_action :: proc "c" (widget: ^gtk.Widget, _: cstring, _: ^glib.Variant) {
	context = runtime.default_context()
	page := cast(^Page)widget
	defer free_all(context.temp_allocator)
	gtk.gdk_clipboard_set_text(gtk.widget_get_clipboard(widget), shown_target(page, page.pointer.menu_link))
}

@(private = "file")
shown_target :: proc(page: ^Page, href: string) -> cstring {
	shown := href
	switch target in link_resolve(href, page.folder) {
	case Fragment:
		shown = strings.concatenate({"#", string(target)}, context.temp_allocator)
	case External:
		shown = string(target)
	case File_Link:
		shown = target.path
		if target.fragment != "" {
			shown = strings.concatenate({shown, "#", target.fragment}, context.temp_allocator)
		}
	}
	return strings.clone_to_cstring(shown, context.temp_allocator)
}

@(private = "file")
menu_pressed :: proc "c" (gesture: ^gtk.GestureClick, _: i32, x, y: f64, page: ^Page) {
	context = runtime.default_context()
	gtk.widget_grab_focus(page)
	if !page.has_document {
		return
	}
	gtk.gesture_set_state(cast(^gtk.Gesture)gesture, .EVENT_SEQUENCE_CLAIMED)
	p := &page.pointer
	at := document_point(page, {x, y})
	delete(p.menu_link)
	p.menu_link = strings.clone(link_at(page, at))
	if link_resolve(p.menu_link, page.folder) == nil {
		delete(p.menu_link)
		p.menu_link = ""
		mdcore.mdcore_select_word(page.frames.core, at.x, at.y)
		selection_offer(page)
		actions_update(page)
		ask_frame(page)
	}
	free_all(context.temp_allocator)

	menu := gio.menu_new()
	defer gobj.object_unref(menu)
	if p.menu_link != "" {
		links := gio.menu_new()
		gio.menu_append(links, "_Open Link", "link.open")
		gio.menu_append(links, "Copy _Link", "link.copy")
		gio.menu_append_section(menu, nil, cast(^gio.MenuModel)links)
		gobj.object_unref(links)
	}
	edits := gio.menu_new()
	gio.menu_append(edits, "_Copy", "clipboard.copy")
	gio.menu_append(edits, "Select _All", "selection.select-all")
	gio.menu_append_section(menu, nil, cast(^gio.MenuModel)edits)
	gobj.object_unref(edits)

	if p.menu == nil {
		p.menu = gtk.popover_menu_new_from_model(nil)
		gtk.widget_set_parent(p.menu, page)
		gtk.popover_set_has_arrow(cast(^gtk.Popover)p.menu, false)
		gtk.widget_set_halign(p.menu, .START)
	}
	gtk.popover_menu_set_menu_model(cast(^gtk.PopoverMenu)p.menu, cast(^gio.MenuModel)menu)
	spot := gtk.Rectangle{i32(math.round(x)), i32(math.round(y)), 1, 1}
	gtk.popover_set_pointing_to(cast(^gtk.Popover)p.menu, &spot)
	gtk.popover_popup(cast(^gtk.Popover)p.menu)
}

@(private = "file")
tooltip_asked :: proc "c" (page: ^Page, x, y: i32, keyboard: glib.boolean, tooltip: ^gtk.Tooltip, _: rawptr) -> glib.boolean {
	context = runtime.default_context()
	defer free_all(context.temp_allocator)
	if bool(keyboard) || !page.has_document || page.pointer.dragging {
		return false
	}
	#partial switch page.pointer.shape {
	case .Link, .Note, .Picture:
	case:
		return false
	}
	at := document_point(page, {f64(x), f64(y)})
	shown: cstring
	if note, has := note_at(page, at).?; has {
		length: c.long
		bytes := mdcore.mdcore_note_text(page.frames.core, note.number, &length)
		if note.definition || bytes == nil {
			return false
		}
		shown = strings.clone_to_cstring(string(bytes[:length]), context.temp_allocator)
	} else if link := link_at(page, at); link != "" {
		shown = shown_target(page, link)
	} else {
		return false
	}
	gtk.tooltip_set_text(tooltip, shown)
	return true
}
