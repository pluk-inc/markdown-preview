package main

import "base:runtime"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:graphene"
import "gtk:gtk"

SIDEBAR_NARROWEST :: 180
SIDEBAR_WIDEST :: 400
SIDEBAR_WIDEST_OVER :: 280
DIVIDER_GRIP :: 6

Divider :: struct {
	split:   ^adw.OverlaySplitView,
	grip:    ^gtk.Widget,
	width:   f64,
	grabbed: f64,
}

divider_init :: proc(d: ^Divider, split: ^adw.OverlaySplitView, content: ^gtk.Widget) -> ^gtk.Widget {
	d.split = split
	d.width = f64(gio.settings_get_int(settings, "sidebar-width"))
	adw.overlay_split_view_set_sidebar_width_unit(split, .PX)
	adw.overlay_split_view_set_min_sidebar_width(split, SIDEBAR_NARROWEST)
	adw.overlay_split_view_set_sidebar_width_fraction(split, 1)

	d.grip = adw.bin_new()
	gtk.widget_set_size_request(d.grip, DIVIDER_GRIP, -1)
	gtk.widget_set_halign(d.grip, .START)
	gtk.widget_set_cursor_from_name(d.grip, "col-resize")
	drag := gtk.gesture_drag_new()
	gobj.signal_connect(drag, "drag-begin", drag_begun, d)
	gobj.signal_connect(drag, "drag-update", drag_moved, d)
	gobj.signal_connect(drag, "drag-end", drag_ended, d)
	gtk.widget_add_controller(d.grip, cast(^gtk.EventController)drag)

	overlay := gtk.overlay_new()
	gtk.overlay_set_child(cast(^gtk.Overlay)overlay, content)
	gtk.overlay_add_overlay(cast(^gtk.Overlay)overlay, d.grip)
	divider_update(d)
	return overlay
}

divider_update :: proc "contextless" (d: ^Divider) {
	collapsed := bool(adw.overlay_split_view_get_collapsed(d.split))
	adw.overlay_split_view_set_max_sidebar_width(d.split, collapsed ? min(d.width, SIDEBAR_WIDEST_OVER) : d.width)
	gtk.widget_set_visible(d.grip, glib.boolean(!collapsed && bool(adw.overlay_split_view_get_show_sidebar(d.split))))
}

@(private = "file")
from_side :: proc(d: ^Divider, x: f64) -> f64 {
	split := cast(^gtk.Widget)d.split
	at, place := graphene.point_t{f32(x), 0}, graphene.point_t{}
	if !gtk.widget_compute_point(d.grip, split, &at, &place) {
		return d.width + d.grabbed
	}
	if gtk.widget_get_direction(split) == .TEXT_DIR_RTL {
		return f64(gtk.widget_get_width(split)) - f64(place.x)
	}
	return f64(place.x)
}

@(private = "file")
drag_begun :: proc "c" (gesture: ^gtk.GestureDrag, x, _: f64, d: ^Divider) {
	context = runtime.default_context()
	gtk.gesture_set_state(cast(^gtk.Gesture)gesture, .EVENT_SEQUENCE_CLAIMED)
	d.grabbed = 0
	d.grabbed = from_side(d, x) - min(d.width, from_side(d, 0))
}

@(private = "file")
drag_moved :: proc "c" (gesture: ^gtk.GestureDrag, moved, _: f64, d: ^Divider) {
	context = runtime.default_context()
	x, y: f64
	if !gtk.gesture_drag_get_start_point(gesture, &x, &y) {
		return
	}
	d.width = clamp(from_side(d, x + moved) - d.grabbed, SIDEBAR_NARROWEST, SIDEBAR_WIDEST)
	divider_update(d)
}

@(private = "file")
drag_ended :: proc "c" (_: ^gtk.GestureDrag, _, _: f64, d: ^Divider) {
	gio.settings_set_int(settings, "sidebar-width", glib.int_(d.width))
}
