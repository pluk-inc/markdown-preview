package main

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:strings"
import "core:time"

import mdcore "../../markdown-core/src"
import adw "gtk:adwaita"
import "gtk:glib"
import gobj "gtk:glib/gobject"
import "gtk:graphene"
import "gtk:gtk"

LINE_STEP :: 64
PAGE_OVERLAP :: 60
FRAME_WAIT :: 8 * time.Millisecond
SIZE_WAIT :: 100 * time.Millisecond
TIMES :: #config(TIMES, false)

Page :: struct {
	using widget:  gtk.Widget,
	frames:        ^Frames,
	adjustments:   [gtk.Orientation]^gtk.Adjustment,
	handlers:      [gtk.Orientation]glib.ulong,
	policies:      [gtk.Orientation]gtk.ScrollablePolicy,
	surface:       ^gtk.Surface,
	fitted:        Place,
	revision:      int,
	shown:         int,
	goal:          Maybe(f64),
	goal_distance: f64,
	has_document:  bool,
	stale_style:   bool,
	refreshes:     bool,
	ink:           gtk.RGBA,
	pointer:       Pointer,
	figures:       Figures,
	boxes:         Boxes,
	hues:          Hues,
	wide:          Wide,
	images:        Images,
	folder:        string,
	waiting_place: string,
	link_opened:   Link_Opened,
	link_data:     rawptr,
	framed:        proc(data: rawptr),
	framed_data:   rawptr,
}

Page_Class :: struct {
	parent_class: gtk.WidgetClass,
}

Place :: struct {
	x, y, width, height: i32,
	left, top, scale:    f64,
}

@(private = "file")
Property :: enum glib.uint_ {
	None,
	HAdjustment,
	VAdjustment,
	HScroll_Policy,
	VScroll_Policy,
}

@(private = "file")
parent_class: ^gtk.WidgetClass
@(private = "file")
page_type: gobj.Type

page_get_type :: proc "c" () -> gobj.Type {
	if page_type == 0 {
		page_type = gobj.type_register_static_simple(
			gtk.widget_get_type(), "MdPage", size_of(Page_Class), class_init, size_of(Page), instance_init, .FINAL,
		)
		scrollable := gobj.InterfaceInfo{}
		gobj.type_add_interface_static(page_type, gtk.scrollable_get_type(), &scrollable)
	}
	return page_type
}

page_new :: proc() -> ^Page {
	return cast(^Page)gobj.object_new(page_get_type(), nil)
}

page_open :: proc(page: ^Page, markdown, folder, fragment: string) {
	delete(page.folder)
	page.folder = strings.clone(folder)
	page.has_document = true
	page.goal = nil
	mdcore.mdcore_select_none(page.frames.core)
	mdcore.mdcore_set_markdown(page.frames.core, raw_data(markdown), i64(len(markdown)))
	images_open(page)
	mdcore.mdcore_forget_code_views(page.frames.core)
	wide_end(page)
	page.figures.dragged = nil
	page_lay_out(page)
	scroll_to(page, gtk.adjustment_get_lower(page.adjustments[.VERTICAL]))
	pointer_forget(page)
	page_go_later(page, fragment)
	gtk.widget_queue_draw(page)
}

page_go_later :: proc(page: ^Page, fragment: string) {
	delete(page.waiting_place)
	page.waiting_place = strings.clone(fragment)
	go_to_waiting_place(page)
}

page_reload :: proc(page: ^Page, markdown: string, moved: bool) {
	mdcore.mdcore_set_markdown(page.frames.core, raw_data(markdown), i64(len(markdown)))
	if moved {
		images_open(page)
	}
	page.goal = nil
	press_forget(page)
	pointer_forget(page)
	update_area(page)
	ask_frame(page)
}

@(private = "file")
go_to_waiting_place :: proc(page: ^Page) {
	if page.waiting_place != "" && page.fitted.scale != 0 {
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
		page_go(page, page.waiting_place)
		delete(page.waiting_place)
		page.waiting_place = ""
	}
}

page_frame_done :: proc(page: ^Page) {
	update_area(page)
	pointer_update(page)
	figures_ask(page)
	figures_wait(page)
	images_ask(page)
	wide_update(page)
	if page.shown < page.frames.done {
		gtk.widget_queue_draw(page)
	}
	if mdcore.mdcore_animates(page.frames.core) {
		refresh_later(page)
	}
	if page.framed != nil {
		page.framed(page.framed_data)
	}
}

@(private = "file")
refresh_later :: proc(page: ^Page) {
	if !page.refreshes {
		page.refreshes = true
		gtk.widget_add_tick_callback(page, refresh, nil, nil)
	}
}

@(private = "file")
refresh :: proc "c" (widget: ^gtk.Widget, _: ^gtk.FrameClock, _: rawptr) -> glib.boolean {
	context = runtime.default_context()
	page := cast(^Page)widget
	page.refreshes = false
	fit(page)
	if mdcore.mdcore_animates(page.frames.core) {
		ask_frame(page)
	}
	return false
}

@(private = "file")
class_init :: proc "c" (class: ^gobj.TypeClass, _: glib.pointer) {
	parent_class = cast(^gtk.WidgetClass)gobj.type_class_peek_parent(class)
	object := cast(^gobj.ObjectClass)class
	object.set_property = set_property
	object.get_property = get_property
	object.dispose = dispose
	widget := cast(^gtk.WidgetClass)class
	widget.size_allocate = size_allocate
	widget.snapshot = snapshot
	widget.realize = realize
	widget.unrealize = unrealize
	widget.map_m = map_page
	widget.unmap = unmap_page
	widget.css_changed = css_changed
	gobj.object_class_override_property(object, u32(Property.HAdjustment), "hadjustment")
	gobj.object_class_override_property(object, u32(Property.VAdjustment), "vadjustment")
	gobj.object_class_override_property(object, u32(Property.HScroll_Policy), "hscroll-policy")
	gobj.object_class_override_property(object, u32(Property.VScroll_Policy), "vscroll-policy")
	pointer_class(widget)
	gtk.widget_class_set_css_name(widget, "mdpage")
}

@(private = "file")
instance_init :: proc "c" (instance: ^gobj.TypeInstance, _: glib.pointer) {
	context = runtime.default_context()
	page := cast(^Page)instance
	page.frames = frames_start(page)
	page.stale_style = true
	gtk.widget_set_focusable(page, true)
	gtk.widget_set_hexpand(page, true)
	gtk.widget_set_vexpand(page, true)
	gtk.widget_set_overflow(page, .HIDDEN)
	gtk.widget_add_css_class(page, "view")

	keys := gtk.event_controller_key_new()
	gobj.signal_connect(keys, "key-pressed", key_pressed, page)
	gtk.widget_add_controller(page, keys)
	pointer_init(page)
	figures_init(page)
	boxes_init(page)
	hues_init(page)

	manager := adw.style_manager_get_default()
	for signal in ([]cstring{"notify::dark", "notify::accent-color", "notify::document-font-name", "notify::monospace-font-name"}) {
		gobj.signal_connect(manager, signal, style_changed, page)
	}
	gobj.signal_connect(settings, "changed::theme", style_changed, page)
	gobj.signal_connect(settings, "changed::zoom", style_changed, page)
}

@(private = "file")
dispose :: proc "c" (object: ^gobj.Object) {
	context = runtime.default_context()
	page := cast(^Page)object
	gobj.signal_handlers_disconnect_matched(adw.style_manager_get_default(), .MATCH_DATA, 0, 0, nil, nil, page)
	gobj.signal_handlers_disconnect_matched(settings, .MATCH_DATA, 0, 0, nil, nil, page)
	for orientation in gtk.Orientation {
		drop_adjustment(page, orientation)
	}
	if page.frames != nil {
		pointer_end(page)
		figures_end(page)
		boxes_end(page)
		hues_end(page)
		wide_end(page)
		images_close(page)
		delete(page.folder)
		delete(page.waiting_place)
		frames_stop(page.frames)
		page.frames = nil
	}
	parent_class.parent_class.dispose(object)
}

@(private = "file")
set_property :: proc "c" (object: ^gobj.Object, id: glib.uint_, value: ^gobj.Value, spec: ^gobj.ParamSpec) {
	context = runtime.default_context()
	page := cast(^Page)object
	#partial switch Property(id) {
	case .HAdjustment:
		set_adjustment(page, .HORIZONTAL, cast(^gtk.Adjustment)gobj.value_get_object(value))
	case .VAdjustment:
		set_adjustment(page, .VERTICAL, cast(^gtk.Adjustment)gobj.value_get_object(value))
	case .HScroll_Policy:
		page.policies[.HORIZONTAL] = gtk.ScrollablePolicy(gobj.value_get_enum(value))
	case .VScroll_Policy:
		page.policies[.VERTICAL] = gtk.ScrollablePolicy(gobj.value_get_enum(value))
	}
}

@(private = "file")
get_property :: proc "c" (object: ^gobj.Object, id: glib.uint_, value: ^gobj.Value, spec: ^gobj.ParamSpec) {
	page := cast(^Page)object
	#partial switch Property(id) {
	case .HAdjustment:
		gobj.value_set_object(value, page.adjustments[.HORIZONTAL])
	case .VAdjustment:
		gobj.value_set_object(value, page.adjustments[.VERTICAL])
	case .HScroll_Policy:
		gobj.value_set_enum(value, i32(page.policies[.HORIZONTAL]))
	case .VScroll_Policy:
		gobj.value_set_enum(value, i32(page.policies[.VERTICAL]))
	}
}

@(private = "file")
drop_adjustment :: proc(page: ^Page, orientation: gtk.Orientation) {
	if adjustment := page.adjustments[orientation]; adjustment != nil {
		gobj.signal_handler_disconnect(adjustment, page.handlers[orientation])
		gobj.object_unref(adjustment)
		page.adjustments[orientation] = nil
	}
}

@(private = "file")
set_adjustment :: proc(page: ^Page, orientation: gtk.Orientation, wanted: ^gtk.Adjustment) {
	if wanted != nil && wanted == page.adjustments[orientation] {
		return
	}
	adjustment := wanted != nil ? wanted : gtk.adjustment_new(0, 0, 0, 0, 0, 0)
	gobj.object_ref_sink(adjustment)
	drop_adjustment(page, orientation)
	page.adjustments[orientation] = adjustment
	page.handlers[orientation] = gobj.signal_connect(adjustment, "value-changed", scrolled, page)
	update_area(page)
}

update_area :: proc(page: ^Page) {
	vertical, horizontal := page.adjustments[.VERTICAL], page.adjustments[.HORIZONTAL]
	if page.frames == nil || vertical == nil || page.fitted.scale == 0 {
		return
	}
	width := f64(gtk.widget_get_width(page))
	view := f64(page.fitted.height) / page.fitted.scale
	top, height: f64
	page.revision = int(mdcore.mdcore_page_area(page.frames.core, &top, &height))
	upper := max(top + height, top + view)
	gtk.adjustment_configure(
		vertical, clamp(gtk.adjustment_get_value(vertical), top, upper - view),
		top, upper, LINE_STEP, max(view - PAGE_OVERLAP, LINE_STEP), view,
	)
	if horizontal != nil {
		gtk.adjustment_configure(horizontal, 0, 0, width, 0, 0, width)
	}
}

scroll_to :: proc(page: ^Page, y: f64) {
	page.goal = nil
	gtk.adjustment_set_value(page.adjustments[.VERTICAL], y)
	ask_frame(page)
}

page_reveal :: proc(page: ^Page, top, height: f64) {
	update_area(page)
	vertical := page.adjustments[.VERTICAL]
	y, view := gtk.adjustment_get_value(vertical), gtk.adjustment_get_page_size(vertical)
	if top < y + FIND_ROOM || top + height > y + view - FIND_ROOM {
		scroll_to(page, top - view / 3)
	}
}

@(private = "file")
scrolled :: proc "c" (_: ^gtk.Adjustment, page: ^Page) {
	context = runtime.default_context()
	y := gtk.adjustment_get_value(page.adjustments[.VERTICAL])
	if goal, has := page.goal.?; has {
		distance := abs(goal - y)
		if distance < 1 || distance > page.goal_distance {
			page.goal = nil
		}
		page.goal_distance = distance
	}
	mdcore.mdcore_note_scroll(page.frames.core, y)
	wide_scrolled(page)
	ask_frame(page)
}

ask_frame :: proc(page: ^Page) {
	if !page.has_document || page.fitted.scale == 0 || !gtk.widget_get_mapped(page) {
		return
	}
	y := gtk.adjustment_get_value(page.adjustments[.VERTICAL])
	frames_ask(page.frames, {y = y, target = page.goal.? or_else y, height = f64(page.fitted.height) / page.fitted.scale})
	gtk.widget_queue_draw(page)
}

@(private = "file")
page_place :: proc(page: ^Page) -> (place: Place, ok: bool) {
	native := gtk.widget_get_native(page)
	if native == nil {
		return
	}
	surface := gtk.native_get_surface(native)
	at: graphene.point_t
	if surface == nil || !gtk.widget_compute_point(page, cast(^gtk.Widget)native, &graphene.point_t{}, &at) {
		return
	}
	dx, dy: f64
	gtk.native_get_surface_transform(native, &dx, &dy)
	left, top := f64(at.x) + dx, f64(at.y) + dy
	width, height := f64(gtk.widget_get_width(page)), f64(gtk.widget_get_height(page))
	place.scale = gtk.gdk_surface_get_scale(surface)
	place.x = i32(math.round(left * place.scale))
	place.y = i32(math.round(top * place.scale))
	place.width = i32(math.round((left + width) * place.scale)) - place.x
	place.height = i32(math.round((top + height) * place.scale)) - place.y
	place.left = f64(place.x) / place.scale - left
	place.top = f64(place.y) / place.scale - top
	return place, place.width > 0 && place.height > 0
}

page_lay_out :: proc(page: ^Page) {
	place, ok := page_place(page)
	if !ok {
		return
	}
	core := page.frames.core
	if page.stale_style {
		page.stale_style = false
		style_give(core, page)
	}
	page.fitted = place
	clear(&page.pointer.note_returns)
	mdcore.mdcore_resize(core, f64(place.width) / place.scale, f64(place.height) / place.scale, place.scale)
	update_area(page)
	ask_frame(page)
}

@(private = "file")
fit :: proc(page: ^Page) {
	place, ok := page_place(page)
	if !ok {
		return
	}
	old := page.fitted
	if page.stale_style || place.width != old.width || place.height != old.height || place.scale != old.scale {
		page_lay_out(page)
	} else {
		page.fitted = place
	}
}

@(private = "file")
size_allocate :: proc "c" (widget: ^gtk.Widget, width, height, baseline: i32) {
	context = runtime.default_context()
	page := cast(^Page)widget
	fit(page)
	go_to_waiting_place(page)
	boxes_place(page)
	hues_place(page)
	wide_place(page)
	if page.pointer.menu != nil {
		gtk.popover_present(cast(^gtk.Popover)page.pointer.menu)
	}
}

@(private = "file")
snapshot :: proc "c" (widget: ^gtk.Widget, target: ^gtk.Snapshot) {
	context = runtime.default_context()
	page := cast(^Page)widget
	place, placed := page_place(page)
	if !placed || !page.has_document || page.fitted.scale == 0 {
		return
	}
	if place.width != page.fitted.width || place.height != page.fitted.height || place.scale != page.fitted.scale {
		refresh_later(page)
	}
	start := time.tick_now()
	defer free_all(context.temp_allocator)
	frame, tasks := frames_newest(page.frames, place.width, place.height, FRAME_WAIT, SIZE_WAIT)
	when TIMES {
		fits := frame.width == place.width && frame.height == place.height
		fmt.eprintfln("snapshot %.2f %v %v", time.duration_milliseconds(time.tick_since(start)), frame.number == page.frames.number, fits)
	}
	defer frame_drop(&frame)
	if frame.texture == nil {
		return
	}
	page.shown = frame.number
	rect :: proc(place: Place, width, height: i32) -> graphene.rect_t {
		return {{f32(place.left), f32(place.top)}, {f32(f64(width) / place.scale), f32(f64(height) / place.scale)}}
	}
	clip, bounds := rect(place, place.width, place.height), rect(place, frame.width, frame.height)
	gtk.snapshot_push_clip(target, &clip)
	gtk.snapshot_append_texture(target, frame.texture, &bounds)
	boxes_snapshot(page, target, place, tasks, frame.y)
	gtk.snapshot_pop(target)
	wide_snapshot(page, target)
}

@(private = "file")
scale_changed :: proc "c" (_: ^gtk.Surface, _: ^gobj.ParamSpec, page: ^Page) {
	gtk.widget_queue_allocate(page)
}

@(private = "file")
animations_changed :: proc "c" (_: ^gtk.Settings, _: ^gobj.ParamSpec, page: ^Page) {
	context = runtime.default_context()
	images_ask(page)
}

@(private = "file")
state_changed :: proc "c" (_: ^gtk.Surface, _: ^gobj.ParamSpec, page: ^Page) {
	context = runtime.default_context()
	images_ask(page)
}

@(private = "file")
realize :: proc "c" (widget: ^gtk.Widget) {
	parent_class.realize(widget)
	page := cast(^Page)widget
	page.surface = gtk.native_get_surface(gtk.widget_get_native(widget))
	gobj.signal_connect(page.surface, "notify::scale", scale_changed, page)
	gobj.signal_connect(page.surface, "notify::state", state_changed, page)
	gobj.signal_connect(gtk.settings_get_default(), "notify::gtk-enable-animations", animations_changed, page)
}

@(private = "file")
unrealize :: proc "c" (widget: ^gtk.Widget) {
	page := cast(^Page)widget
	gobj.signal_handlers_disconnect_matched(page.surface, .MATCH_DATA, 0, 0, nil, nil, page)
	gobj.signal_handlers_disconnect_matched(gtk.settings_get_default(), .MATCH_DATA, 0, 0, nil, nil, page)
	page.surface = nil
	parent_class.unrealize(widget)
}

@(private = "file")
map_page :: proc "c" (widget: ^gtk.Widget) {
	context = runtime.default_context()
	parent_class.map_m(widget)
	frames_show((cast(^Page)widget).frames)
	ask_frame(cast(^Page)widget)
}

@(private = "file")
unmap_page :: proc "c" (widget: ^gtk.Widget) {
	context = runtime.default_context()
	parent_class.unmap(widget)
	frames_forget((cast(^Page)widget).frames)
}

@(private = "file")
css_changed :: proc "c" (widget: ^gtk.Widget, change: ^gtk.CssStyleChange) {
	parent_class.css_changed(widget, change)
	page := cast(^Page)widget
	ink: gtk.RGBA
	gtk.widget_get_color(widget, &ink)
	if ink != page.ink {
		page.ink = ink
		page.stale_style = true
		gtk.widget_queue_allocate(widget)
	}
}

style_changed :: proc "c" (_, _: rawptr, page: ^Page) {
	page.stale_style = true
	gtk.widget_queue_allocate(page)
}

@(private = "file")
key_pressed :: proc "c" (_: ^gtk.EventControllerKey, key, _: glib.uint_, state: gtk.ModifierType, page: ^Page) -> glib.boolean {
	context = runtime.default_context()
	held := u32(state) & (u32(gtk.ModifierType.CONTROL_MASK) | u32(gtk.ModifierType.ALT_MASK) | u32(gtk.ModifierType.SUPER_MASK))
	end := key == gtk.KEY_Home || key == gtk.KEY_KP_Home || key == gtk.KEY_End || key == gtk.KEY_KP_End
	if held != 0 && !(end && held == u32(gtk.ModifierType.CONTROL_MASK)) {
		return false
	}
	scroll: gtk.ScrollType
	switch key {
	case gtk.KEY_Down, gtk.KEY_KP_Down:
		scroll = .SCROLL_STEP_DOWN
	case gtk.KEY_Up, gtk.KEY_KP_Up:
		scroll = .SCROLL_STEP_UP
	case gtk.KEY_Page_Down, gtk.KEY_KP_Page_Down:
		scroll = .SCROLL_PAGE_DOWN
	case gtk.KEY_Page_Up, gtk.KEY_KP_Page_Up:
		scroll = .SCROLL_PAGE_UP
	case gtk.KEY_space, gtk.KEY_KP_Space:
		scroll = u32(state) & u32(gtk.ModifierType.SHIFT_MASK) != 0 ? .SCROLL_PAGE_UP : .SCROLL_PAGE_DOWN
	case gtk.KEY_Home, gtk.KEY_KP_Home:
		scroll = .SCROLL_START
	case gtk.KEY_End, gtk.KEY_KP_End:
		scroll = .SCROLL_END
	case:
		return false
	}
	scroller := gtk.widget_get_ancestor(page, gtk.scrolled_window_get_type())
	if scroller == nil {
		return false
	}
	vertical := page.adjustments[.VERTICAL]
	page.goal = nil
	#partial switch scroll {
	case .SCROLL_START:
		page.goal = gtk.adjustment_get_lower(vertical)
	case .SCROLL_END:
		mdcore.mdcore_layout_end(page.frames.core)
		update_area(page)
		page.goal = gtk.adjustment_get_upper(vertical) - gtk.adjustment_get_page_size(vertical)
	}
	if goal, has := page.goal.?; has {
		page.goal_distance = abs(goal - gtk.adjustment_get_value(vertical))
		if page.goal_distance < 1 {
			page.goal = nil
		}
	}
	step, sheet := gtk.adjustment_get_step_increment(vertical), gtk.adjustment_get_page_increment(vertical)
	#partial switch scroll {
	case .SCROLL_STEP_DOWN:
	case .SCROLL_STEP_UP:
		step = -step
	case .SCROLL_PAGE_DOWN:
		step = sheet
	case .SCROLL_PAGE_UP:
		step = -sheet
	case:
		done: glib.boolean
		gobj.signal_emit_by_name(scroller, "scroll-child", scroll, glib.boolean(false), &done)
		return true
	}
	gtk.adjustment_set_value(vertical, gtk.adjustment_get_value(vertical) + step)
	return true
}
