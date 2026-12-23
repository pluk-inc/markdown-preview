package main

import "base:runtime"
import "core:c"
import "core:math"

import mdcore "../../markdown-core/src"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:graphene"
import "gtk:gtk"

Wide :: struct {
	blocks:      [dynamic]Wide_Block,
	revision:    int,
	top, bottom: f64,
	sideways:    Maybe(bool),
}

Wide_Block :: struct {
	using block: mdcore.Host_Scrolling_Code,
	window:      ^gtk.Widget,
	lines:       ^gtk.Widget,
	listed:      bool,
	shown:       bool,
	wheels:      [4]Wide_Wheel,
}

Wide_Wheel :: struct {
	controller: ^gtk.EventController,
	phase:      gtk.PropagationPhase,
}

WIDE_ID :: "wide-id"

wide_end :: proc(page: ^Page) {
	for wide in page.wide.blocks {
		wide_close(page, wide)
	}
	delete(page.wide.blocks)
	page.wide = {}
}

wide_update :: proc(page: ^Page) {
	view := f64(gtk.widget_get_height(page))
	y := gtk.adjustment_get_value(page.adjustments[.VERTICAL])
	w := &page.wide
	if w.revision == page.revision && y >= w.top && y + view <= w.bottom && !mdcore.mdcore_animates(page.frames.core) {
		return
	}
	w.revision, w.top, w.bottom = page.revision, y - view, y + 2 * view
	blocks := make([dynamic]mdcore.Host_Scrolling_Code, 64)
	defer delete(blocks)
	count := 0
	for {
		count = int(mdcore.mdcore_scrolling_codes(page.frames.core, w.top, w.bottom, raw_data(blocks), c.long(len(blocks))))
		if count <= len(blocks) {
			break
		}
		resize(&blocks, count)
	}
	changed := false
	for &wide in page.wide.blocks {
		wide.listed = false
	}
	next: for block in blocks[:count] {
		for &wide in page.wide.blocks {
			if wide.id == block.id {
				wide.listed = true
				horizontal := gtk.scrolled_window_get_hadjustment(cast(^gtk.ScrolledWindow)wide.window)
				if abs(gtk.adjustment_get_value(horizontal) - block.scroll_x) >= 1 {
					gtk.adjustment_configure(horizontal, block.scroll_x, 0, block.width + block.most_x, 0, 0, block.width)
				}
				moved := wide.block
				moved.scroll_x = block.scroll_x
				if moved != block {
					wide.block = block
					gtk.widget_set_size_request(wide.lines, i32(math.round(block.width + block.most_x)), 1)
					changed = true
				}
				continue next
			}
		}
		wide := wide_open(page, block)
		if sideways, known := w.sideways.?; known {
			wide_aim(wide, sideways)
		}
		append(&page.wide.blocks, wide)
		changed = true
	}
	#reverse for wide, i in page.wide.blocks {
		if !wide.listed {
			wide_close(page, wide)
			unordered_remove(&page.wide.blocks, i)
			changed = true
		}
	}
	if changed {
		gtk.widget_queue_allocate(page)
	}
}

wide_scrolled :: proc(page: ^Page) {
	y := gtk.adjustment_get_value(page.adjustments[.VERTICAL])
	for wide in page.wide.blocks {
		if wide.shown || wide_shows(page, wide, y) {
			gtk.widget_queue_allocate(page)
			return
		}
	}
}

wide_place :: proc(page: ^Page) {
	y := gtk.adjustment_get_value(page.adjustments[.VERTICAL])
	for &wide in page.wide.blocks {
		wide.shown = wide_shows(page, wide, y)
		width, height := i32(math.round(wide.width)), i32(math.round(wide.height))
		least: i32
		gtk.widget_measure(wide.window, .HORIZONTAL, -1, &least, nil, nil, nil)
		width = max(width, least)
		gtk.widget_measure(wide.window, .VERTICAL, width, &least, nil, nil, nil)
		height = max(height, least)
		at := graphene.point_t{f32(wide.x), f32(wide.y - y)}
		gtk.widget_allocate(wide.window, width, height, -1, gtk.gsk_transform_translate(nil, &at))
	}
}

wide_snapshot :: proc(page: ^Page, target: ^gtk.Snapshot) {
	for wide in page.wide.blocks {
		if wide.shown {
			gtk.widget_snapshot_child(page, wide.window, target)
		}
	}
}

wide_begins :: proc "c" (_: ^gtk.EventControllerScroll, page: ^Page) {
	page.wide.sideways = nil
}

wide_direct :: proc(page: ^Page, sideways, wheel: bool) {
	if !wheel && page.wide.sideways != nil {
		return
	}
	page.wide.sideways = sideways
	for wide in page.wide.blocks {
		wide_aim(wide, sideways)
	}
}

@(private = "file")
wide_aim :: proc(wide: Wide_Block, sideways: bool) {
	for w in wide.wheels {
		if w.controller != nil {
			gtk.event_controller_set_propagation_phase(w.controller, sideways ? w.phase : .PHASE_NONE)
		}
	}
}

@(private = "file")
wide_shows :: proc(page: ^Page, wide: Wide_Block, y: f64) -> bool {
	return wide.y + wide.height > y && wide.y < y + f64(gtk.widget_get_height(page))
}

@(private = "file")
wide_open :: proc(page: ^Page, block: mdcore.Host_Scrolling_Code) -> Wide_Block {
	window, lines := gtk.scrolled_window_new(), gtk.drawing_area_new()
	scrolled := cast(^gtk.ScrolledWindow)window
	gtk.scrolled_window_set_policy(scrolled, .POLICY_AUTOMATIC, .POLICY_NEVER)
	gtk.widget_set_size_request(lines, i32(math.round(block.width + block.most_x)), 1)
	gtk.scrolled_window_set_child(scrolled, lines)
	gtk.widget_set_direction(gtk.scrolled_window_get_child(scrolled), .TEXT_DIR_LTR)
	gtk.widget_set_can_focus(window, false)
	gtk.widget_set_parent(window, page)
	horizontal := gtk.scrolled_window_get_hadjustment(scrolled)
	gtk.adjustment_configure(horizontal, block.scroll_x, 0, block.width + block.most_x, 0, 0, block.width)
	gobj.object_set_data(cast(^gobj.Object)horizontal, WIDE_ID, rawptr(uintptr(block.id)))
	gobj.signal_connect(horizontal, "value-changed", wide_moved, page)
	return {block = block, window = window, lines = lines, listed = true, wheels = wheels_of(window)}
}

@(private = "file")
wheels_of :: proc(window: ^gtk.Widget) -> (wheels: [4]Wide_Wheel) {
	controllers := gtk.widget_observe_controllers(window)
	defer gobj.object_unref(controllers)
	count := 0
	for i in 0 ..< gio.list_model_get_n_items(controllers) {
		controller := cast(^gtk.EventController)gio.list_model_get_item(controllers, i)
		defer gobj.object_unref(controller)
		if count < len(wheels) && gobj.type_check_instance_is_a(cast(^gobj.TypeInstance)controller, gtk.event_controller_scroll_get_type()) {
			wheels[count] = {controller, gtk.event_controller_get_propagation_phase(controller)}
			count += 1
		}
	}
	return
}

@(private = "file")
wide_close :: proc(page: ^Page, wide: Wide_Block) {
	gobj.signal_handlers_disconnect_matched(gtk.scrolled_window_get_hadjustment(cast(^gtk.ScrolledWindow)wide.window), .MATCH_DATA, 0, 0, nil, nil, page)
	gtk.widget_unparent(wide.window)
}

@(private = "file")
wide_moved :: proc "c" (horizontal: ^gtk.Adjustment, page: ^Page) {
	context = runtime.default_context()
	id := c.long(uintptr(gobj.object_get_data(cast(^gobj.Object)horizontal, WIDE_ID)))
	if mdcore.mdcore_code_scroll_to(page.frames.core, id, gtk.adjustment_get_value(horizontal)) {
		ask_frame(page)
	}
}
