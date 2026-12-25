package main

import "base:runtime"
import "core:encoding/ini"
import "core:math"
import "core:slice"
import "core:strconv"
import "core:strings"

import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"

Color_Name :: enum {
	Page,
	Text,
	Accent,
	Code,
	Sidebar,
}

COLOR_NAMES := [Color_Name]string {
	.Page    = "background",
	.Text    = "foreground",
	.Accent  = "accent",
	.Code    = "code-background",
	.Sidebar = "sidebar-background",
}

CODE_NAMES := [?]string {
	"code-keyword", "code-string", "code-comment", "code-doc-keyword", "code-number", "code-type", "code-builtin",
	"code-declaration", "code-function", "code-variable", "code-preprocessor", "code-attribute", "code-url",
}

TEXT_CONTRAST :: 9.4

Colors :: struct {
	named: [Color_Name]Maybe(u32),
	roles: [len(CODE_NAMES)]Maybe(u32),
}

@(private = "file")
colors_file: ^gio.File

@(private = "file")
colors_chain: string

@(private = "file")
colors_monitors: [dynamic]^gio.FileMonitor

colors_open :: proc() {
	folder := glib.getenv("HOST_XDG_CONFIG_HOME")
	if folder == nil {
		folder = glib.get_user_config_dir()
	}
	path := glib.build_filename(folder, cstring("markdown-preview"), cstring("colors"), cstring(nil))
	colors_file = gio.file_new_for_path(path)
	glib.free(rawptr(path))
	colors_load()
}

@(private = "file")
colors_watch :: proc() {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	paths := link_chain(colors_file)
	chain := strings.join(paths, "\n", context.temp_allocator)
	if chain == colors_chain {
		return
	}
	delete(colors_chain)
	colors_chain = strings.clone(chain)
	for monitor in colors_monitors {
		gio.file_monitor_cancel(monitor)
		gobj.object_unref(monitor)
	}
	clear(&colors_monitors)
	for path in paths {
		file := gio.file_new_for_path(strings.clone_to_cstring(path, context.temp_allocator))
		if monitor := gio.file_monitor_file(file, .NONE, nil, nil); monitor != nil {
			gobj.signal_connect(monitor, "changed", colors_changed, nil)
			append(&colors_monitors, monitor)
		}
		gobj.object_unref(file)
	}
}

colors_check :: proc() {
	if colors_load() && theme_now().id == SYSTEM.id {
		gobj.signal_emit_by_name(settings, "changed::theme", glib.intern_static_string("theme"))
	}
}

colors_theme :: proc(found: Colors) -> Theme {
	theme := SYSTEM
	page, has_page := found.named[.Page].?
	text, has_text := found.named[.Text].?
	if !has_page || !has_text {
		return theme
	}
	theme.look = luminance(page) < 0.5 ? .FORCE_DARK : .FORCE_LIGHT
	theme.page, theme.text = page, text
	theme.accent, theme.sidebar = found.named[.Accent], found.named[.Sidebar]
	theme.code = found.named[.Code].? or_else mix(page, text, 0.05)
	theme.roles = found.roles
	theme.controls = true
	if theme.look == .FORCE_LIGHT {
		for part: f32 = 0; part < 1 && contrast(page, theme.text) < TEXT_CONTRAST; part += 0.01 {
			theme.text = mix(text, 0x000000, part)
		}
	}
	return theme
}

colors_parse :: proc(contents: string) -> (found: Colors) {
	lines := ini.iterator_from_string(contents, {comment = "#"})
	for name, text in ini.iterate(&lines) {
		digits := strings.trim_prefix(strings.trim(text, "\""), "#")
		value, ok := strconv.parse_uint(digits, 16)
		if !ok || len(digits) != 6 {
			continue
		}
		for known, i in COLOR_NAMES {
			if name == known {
				found.named[i] = u32(value)
			}
		}
		if i, known := slice.linear_search(CODE_NAMES[:], name); known {
			found.roles[i] = u32(value)
		}
	}
	return
}

luminance :: proc(color: u32) -> f32 {
	return (0.299 * f32(color >> 16 & 0xff) + 0.587 * f32(color >> 8 & 0xff) + 0.114 * f32(color & 0xff)) / 255
}

@(private = "file")
contrast :: proc(page, text: u32) -> f32 {
	light :: proc(color: u32) -> (sum: f32) {
		weights := [3]f32{0.0722, 0.7152, 0.2126}
		for weight, i in weights {
			part := f32(color >> u32(i * 8) & 0xff) / 255
			sum += weight * (part <= 0.04045 ? part / 12.92 : math.pow((part + 0.055) / 1.055, 2.4))
		}
		return
	}
	return (light(page) + 0.05) / (light(text) + 0.05)
}

@(private = "file")
mix :: proc(from, to: u32, part: f32) -> (mixed: u32) {
	for shift in ([]u32{16, 8, 0}) {
		a, b := f32(from >> shift & 0xff), f32(to >> shift & 0xff)
		mixed |= u32(math.round(math.lerp(a, b, part))) << shift
	}
	return
}

@(private = "file")
colors_load :: proc() -> (changed: bool) {
	colors_watch()
	contents: cstring
	length: glib.size
	found: Colors
	if gio.file_load_contents(colors_file, nil, &contents, &length, nil, nil) {
		found = colors_parse(string((cast([^]u8)contents)[:length]))
		glib.free(rawptr(contents))
	}
	theme := colors_theme(found)
	row := &THEMES[theme_index(SYSTEM.id)]
	changed = row^ != theme
	row^ = theme
	return
}

@(private = "file")
colors_changed :: proc "c" (_: ^gio.FileMonitor, _, _: ^gio.File, event: gio.FileMonitorEvent, _: rawptr) {
	context = runtime.default_context()
	#partial switch event {
	case .EVENT_CREATED, .EVENT_CHANGES_DONE_HINT, .EVENT_DELETED:
		colors_check()
	}
}
