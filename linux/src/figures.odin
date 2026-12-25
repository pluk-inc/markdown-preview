package main

import "base:runtime"
import "core:c"
import "core:math"
import "core:sync"

import mdcore "../../markdown-core/src"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

FIGURE_ZOOM :: 0.01
WHEEL_LINE :: 40

Figures :: struct {
	drawer:  ^Figure_Drawer,
	draws:   bool,
	retry:   glib.uint_,
	dragged: Maybe(c.long),
	last:    [2]f64,
}

Figure_Drawer :: struct {
	core:   rawptr,
	page:   ^Page,
	users:  int,
	closed: bool,
	lock:   sync.Mutex,
}

figures_init :: proc(page: ^Page) {
	page.figures.drawer = new_clone(Figure_Drawer{core = page.frames.core, page = page, users = 1})
	wheel := gtk.event_controller_scroll_new(.EVENT_CONTROLLER_SCROLL_BOTH_AXES)
	gtk.event_controller_set_propagation_phase(wheel, .PHASE_CAPTURE)
	gobj.signal_connect(wheel, "scroll-begin", wide_begins, page)
	gobj.signal_connect(wheel, "scroll", wheel_moved, page)
	gtk.widget_add_controller(page, wheel)
}

figures_end :: proc(page: ^Page) {
	f := &page.figures
	if f.retry != 0 {
		glib.source_remove(f.retry)
	}
	f.drawer.page = nil
	mdcore.mdcore_stop_figures(f.drawer.core)
	sync.lock(&f.drawer.lock)
	f.drawer.closed = true
	sync.unlock(&f.drawer.lock)
	drawer_leave(f.drawer)
	f^ = {}
}

figures_ask :: proc(page: ^Page) {
	f := &page.figures
	if f.draws || !mdcore.mdcore_wants_figures(page.frames.core) {
		return
	}
	f.draws = true
	sync.atomic_add(&f.drawer.users, 1)
	task := gio.task_new(nil, nil, figures_drawn, nil)
	gio.task_set_task_data(task, f.drawer, drawer_left)
	gio.task_run_in_thread(task, figures_draw)
	gobj.object_unref(task)
}

figures_wait :: proc(page: ^Page) {
	wait := mdcore.mdcore_figures_retry_in(page.frames.core)
	if wait >= 0 {
		if page.figures.retry != 0 {
			glib.source_remove(page.figures.retry)
		}
		page.figures.retry = glib.timeout_add(glib.uint_(math.ceil(wait * 1000)), figures_again, page)
	}
}

figure_pressed :: proc(page: ^Page, at: [2]f64, presses: i32) -> bool {
	core := page.frames.core
	figure, has := figure_at(page, at)
	if !has {
		return false
	}
	page.figures.dragged = figure.block
	page.figures.last = page.pointer.at
	if presses == 2 {
		changed: bool
		if figure.percent != 100 {
			changed = mdcore.mdcore_figure_reset(core, figure.block)
		} else {
			changed = mdcore.mdcore_figure_zoom(core, figure.block, 2, at.x, at.y)
		}
		if changed {
			ask_frame(page)
		}
	}
	return true
}

figure_dragged :: proc(page: ^Page, at: [2]f64) -> bool {
	f := &page.figures
	block, has := f.dragged.?
	if !has {
		return false
	}
	by := at - f.last
	f.last = at
	if mdcore.mdcore_figure_pan(page.frames.core, block, by.x, by.y) {
		ask_frame(page)
	}
	return true
}

@(private = "file")
figure_at :: proc(page: ^Page, at: [2]f64) -> (figure: mdcore.Host_Figure, has: bool) {
	core := page.frames.core
	for _ in 0 ..< 4 {
		found := mdcore.mdcore_figure_at(core, at.x, at.y, &figure)
		if found >= 0 {
			return figure, found == 1
		}
		top, height: f64
		mdcore.mdcore_page_area(core, &top, &height)
	}
	return
}

@(private = "file")
wheel_moved :: proc "c" (wheel: ^gtk.EventControllerScroll, dx, dy: f64, page: ^Page) -> glib.boolean {
	context = runtime.default_context()
	held := gtk.event_controller_get_current_event_state(cast(^gtk.EventController)wheel)
	shift := u32(held) & u32(gtk.ModifierType.SHIFT_MASK) != 0
	wide_direct(page, shift || abs(dx) > abs(dy), gtk.event_controller_scroll_get_unit(wheel) == .WHEEL)
	if u32(held) & u32(gtk.ModifierType.CONTROL_MASK) == 0 || dy == 0 || !page.has_document {
		return false
	}
	core := page.frames.core
	at := document_point(page, page.pointer.at)
	figure, has := figure_at(page, at)
	if !has {
		return false
	}
	distance := gtk.event_controller_scroll_get_unit(wheel) == .WHEEL ? dy * WHEEL_LINE : dy
	if mdcore.mdcore_figure_zoom(core, figure.block, math.exp(-distance * FIGURE_ZOOM), at.x, at.y) {
		ask_frame(page)
	}
	return true
}

@(private = "file")
drawer_leave :: proc(d: ^Figure_Drawer) {
	if sync.atomic_sub(&d.users, 1) == 1 {
		free(d)
	}
}

@(private = "file")
drawer_left :: proc "c" (data: rawptr) {
	context = runtime.default_context()
	drawer_leave(cast(^Figure_Drawer)data)
}

@(private = "file")
figures_draw :: proc "c" (task: ^gio.Task, _, data: rawptr, _: ^gio.Cancellable) {
	context = runtime.default_context()
	d := cast(^Figure_Drawer)data
	sync.lock(&d.lock)
	gave := !d.closed && mdcore.mdcore_draw_figures(d.core)
	sync.unlock(&d.lock)
	gio.task_return_boolean(task, b32(gave))
}

@(private = "file")
figures_drawn :: proc "c" (_: ^gobj.Object, result: [^]gio.AsyncResult, _: rawptr) {
	context = runtime.default_context()
	page := (cast(^Figure_Drawer)gio.task_get_task_data(cast(^gio.Task)result)).page
	if page == nil {
		return
	}
	f := &page.figures
	f.draws = false
	if gio.task_propagate_boolean(cast(^gio.Task)result, nil) {
		ask_frame(page)
	} else {
		figures_ask(page)
	}
	figures_wait(page)
}

@(private = "file")
figures_again :: proc "c" (data: rawptr) -> glib.boolean {
	context = runtime.default_context()
	page := cast(^Page)data
	page.figures.retry = 0
	ask_frame(page)
	return false
}
