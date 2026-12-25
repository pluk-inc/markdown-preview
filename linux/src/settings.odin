package main

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"

import adw "gtk:adwaita"
import "gtk:glib"
import "gtk:glib/gio"
import gobj "gtk:glib/gobject"
import "gtk:gtk"

Theme :: struct {
	id, name:                 cstring,
	look:                     adw.ColorScheme,
	page, code, text:         u32,
	accent, sidebar:          Maybe(u32),
	serif, bold, controls:    bool,
	roles:                    [len(CODE_NAMES)]Maybe(u32),
}

SYSTEM :: Theme {
	id   = "system",
	name = "System",
	look = .DEFAULT,
}

THEMES := [?]Theme {
	SYSTEM,
	{id = "original", name = "Original", look = .DEFAULT},
	{id = "quiet", name = "Quiet", look = .FORCE_DARK, page = 0x4a4a4d, code = 0x59595d, text = 0xebebf4, accent = 0x99b7c4},
	{id = "paper", name = "Paper", look = .FORCE_LIGHT, page = 0xeeeded, code = 0xe3e1e1, text = 0x262626, accent = 0xde4a4f, serif = true},
	{id = "bold", name = "Bold", look = .FORCE_LIGHT, page = 0xffffff, code = 0xf2f2f2, text = 0x1c1c1e, accent = 0x007aff, bold = true},
	{id = "calm", name = "Calm", look = .FORCE_LIGHT, page = 0xfdf6e3, code = 0xf6eddb, text = 0x313d45, accent = 0xa0630f, serif = true},
	{id = "focus", name = "Focus", look = .FORCE_LIGHT, page = 0xfffcf5, code = 0xf5f1e4, text = 0x14120b, accent = 0xa0630f, serif = true},
	{id = "graphite", name = "Graphite", look = .FORCE_DARK, page = 0x1d1e1f, code = 0x2e2f30, text = 0xe0e1e0, accent = 0x42a2e6},
	{id = "dusk", name = "Dusk", look = .FORCE_DARK, page = 0x0c3742, code = 0x103e49, text = 0xc3cfcc, accent = 0x299385},
	{id = "midnight", name = "Midnight", look = .FORCE_DARK, page = 0x363846, code = 0x313343, text = 0xffffff, accent = 0x8be9fd},
}

@(private = "file")
Appearance :: struct {
	id, name: cstring,
	look:     adw.ColorScheme,
}

@(private = "file")
APPEARANCES := [?]Appearance{{"system", "Follow System", .DEFAULT}, {"light", "Light", .FORCE_LIGHT}, {"dark", "Dark", .FORCE_DARK}}

@(private = "file")
ZOOMS := [?]f64{0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3}

settings: [^]gio.Settings

@(private = "file")
theme_css: ^gtk.CssProvider

KEPT :: gio.SettingsBindFlags(u32(gio.SettingsBindFlags.GET) | u32(gio.SettingsBindFlags.SET) | u32(gio.SettingsBindFlags.GET_NO_CHANGES) | u32(gio.SettingsBindFlags.NO_SENSITIVITY))

@(private = "file")
APP_CSS :: `
.md-page-color { color: var(--view-bg-color); }
.md-link-color { color: var(--accent-color); }
.md-accent-color { color: var(--accent-bg-color); }
.md-pane > row { min-height: 28px; }
.md-panes { margin: 6px; }
.md-sidebar > .bottom-bar { background: none; }
`

@(private = "file")
CONTROLS_CSS :: ":root { --dialog-bg-color: var(--window-bg-color); --dialog-fg-color: var(--window-fg-color); " +
	"--popover-bg-color: var(--window-bg-color); --popover-fg-color: var(--window-fg-color); }"

settings_open :: proc() {
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	source := gio.settings_schema_source_get_default()
	own: ^gio.SettingsSchemaSource
	if folder, err := os.get_executable_directory(context.temp_allocator); err == nil {
		own = gio.settings_schema_source_new_from_directory(strings.clone_to_cstring(folder, context.temp_allocator), source, false, nil)
	}
	if own != nil {
		source = own
	}
	schema: ^gio.SettingsSchema
	if source != nil {
		schema = gio.settings_schema_source_lookup(source, APP_ID, true)
	}
	if schema == nil {
		fmt.eprintln("error: the settings of the app are not installed")
		os.exit(1)
	}
	settings = cast([^]gio.Settings)gio.settings_new_full(schema, nil, nil)
	gio.settings_schema_unref(schema)
	if own != nil {
		gio.settings_schema_source_unref(own)
	}

	app_css := gtk.css_provider_new()
	gtk.css_provider_load_from_string(app_css, APP_CSS)
	gtk.style_context_add_provider_for_display(gtk.gdk_display_get_default(), cast(^gtk.StyleProvider)app_css, gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
	gobj.object_unref(app_css)
	colors_open()
	theme_css = gtk.css_provider_new()
	gtk.style_context_add_provider_for_display(gtk.gdk_display_get_default(), cast(^gtk.StyleProvider)theme_css, gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
	gobj.signal_connect(settings, "changed::theme", look_changed, nil)
	gobj.signal_connect(settings, "changed::appearance", look_changed, nil)
	look_changed(nil, nil, nil)
}

theme_now :: proc() -> Theme {
	id := gio.settings_get_string(settings, "theme")
	defer glib.free(rawptr(id))
	return THEMES[theme_index(id)]
}

theme_index :: proc "contextless" (id: cstring) -> int {
	for theme, i in THEMES {
		if theme.id == id {
			return i
		}
	}
	return 0
}

@(private = "file")
appearance_index :: proc "contextless" (id: cstring) -> int {
	for appearance, i in APPEARANCES {
		if appearance.id == id {
			return i
		}
	}
	return 0
}

zoom_now :: proc() -> f64 {
	return f64(gio.settings_get_double(settings, "zoom"))
}

zoom_step :: proc(step: int) {
	if step == 0 {
		gio.settings_reset(settings, "zoom")
		return
	}
	now := zoom_now()
	next := step > 0 ? ZOOMS[len(ZOOMS) - 1] : ZOOMS[0]
	for zoom in ZOOMS {
		if step > 0 && zoom > now + 0.001 {
			next = zoom
			break
		} else if step < 0 && zoom < now - 0.001 {
			next = zoom
		}
	}
	gio.settings_set_double(settings, "zoom", glib.double(next))
}

@(private = "file")
look_changed :: proc "c" (_: [^]gio.Settings, _: cstring, _: rawptr) {
	context = runtime.default_context()
	runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
	theme := theme_now()
	css: cstring = ""
	look := theme.look
	if look == .DEFAULT {
		appearance := gio.settings_get_string(settings, "appearance")
		look = APPEARANCES[appearance_index(appearance)].look
		glib.free(rawptr(appearance))
	} else {
		side := theme.sidebar.? or_else theme.code
		css = fmt.ctprintf(
			":root {{ --window-bg-color: #%06x; --window-fg-color: #%06x; --view-bg-color: #%06x; --view-fg-color: #%06x; " +
			"--headerbar-bg-color: #%06x; --headerbar-fg-color: #%06x; --headerbar-backdrop-color: #%06x; " +
			"--sidebar-bg-color: #%06x; --sidebar-fg-color: #%06x; --sidebar-backdrop-color: #%06x; }}",
			theme.page, theme.text, theme.page, theme.text, theme.page, theme.text, theme.page, side, theme.text, side,
		)
		accent, has_accent := theme.accent.?
		if theme.controls {
			css = fmt.ctprintf("%s %s", css, CONTROLS_CSS)
			if has_accent {
				css = fmt.ctprintf(
					"%s :root {{ --accent-color: #%06x; --accent-bg-color: #%06x; --accent-fg-color: %s; }}",
					css, accent, accent, luminance(accent) > 0.6 ? "black" : "white",
				)
			}
		} else if has_accent {
			css = fmt.ctprintf("%s .md-link-color {{ color: #%06x; }}", css, accent)
		}
	}
	gtk.css_provider_load_from_string(theme_css, css)
	adw.style_manager_set_color_scheme(adw.style_manager_get_default(), look)
}

preferences_present :: proc(parent: ^gtk.Widget) {
	themes: [len(THEMES) + 1]cstring
	for theme, i in THEMES {
		themes[i] = theme.name
	}
	appearances: [len(APPEARANCES) + 1]cstring
	for appearance, i in APPEARANCES {
		appearances[i] = appearance.name
	}
	theme := choice_row("Theme", &themes[0])
	appearance := choice_row("Appearance", &appearances[0])
	gobj.signal_connect_object(settings, "changed::theme", cast(gobj.Callback)theme_chosen, appearance, {})
	gio.settings_bind_with_mapping(settings, "theme", theme, "selected", CHOICE, theme_shown, theme_kept, nil, nil)
	gio.settings_bind_with_mapping(settings, "appearance", appearance, "selected", CHOICE, appearance_shown, appearance_kept, nil, nil)
	theme_chosen(nil, nil, appearance)

	group := cast(^adw.PreferencesGroup)adw.preferences_group_new()
	adw.preferences_group_add(group, theme)
	adw.preferences_group_add(group, appearance)
	page := cast(^adw.PreferencesPage)adw.preferences_page_new()
	adw.preferences_page_add(page, group)
	dialog := adw.preferences_dialog_new()
	adw.preferences_dialog_add(cast(^adw.PreferencesDialog)dialog, page)
	adw.dialog_present(dialog, parent)
}

@(private = "file")
CHOICE :: gio.SettingsBindFlags.NO_SENSITIVITY

@(private = "file")
choice_row :: proc(title: cstring, names: [^]cstring) -> ^gtk.Widget {
	row := adw.combo_row_new()
	adw.preferences_row_set_title(cast(^adw.PreferencesRow)row, title)
	model := gtk.string_list_new(names)
	adw.combo_row_set_model(cast(^adw.ComboRow)row, cast(^gio.ListModel)model)
	gobj.object_unref(model)
	return row
}

@(private = "file")
theme_chosen :: proc "c" (_: [^]gio.Settings, _: cstring, appearance: ^gtk.Widget) {
	context = runtime.default_context()
	gtk.widget_set_sensitive(appearance, theme_now().look == .DEFAULT)
}

@(private = "file")
theme_shown :: proc "c" (value: ^gobj.Value, id: ^glib.Variant, _: rawptr) -> glib.boolean {
	gobj.value_set_uint(value, glib.uint_(theme_index(glib.variant_get_string(id, nil))))
	return true
}

@(private = "file")
theme_kept :: proc "c" (value: ^gobj.Value, _: ^glib.VariantType, _: rawptr) -> ^glib.Variant {
	context = runtime.default_context()
	return glib.variant_new_string(THEMES[gobj.value_get_uint(value)].id)
}

@(private = "file")
appearance_shown :: proc "c" (value: ^gobj.Value, id: ^glib.Variant, _: rawptr) -> glib.boolean {
	gobj.value_set_uint(value, glib.uint_(appearance_index(glib.variant_get_string(id, nil))))
	return true
}

@(private = "file")
appearance_kept :: proc "c" (value: ^gobj.Value, _: ^glib.VariantType, _: rawptr) -> ^glib.Variant {
	context = runtime.default_context()
	return glib.variant_new_string(APPEARANCES[gobj.value_get_uint(value)].id)
}
