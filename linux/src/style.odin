package main

import "core:math"
import "core:strings"

import mdcore "../../markdown-core/src"
import "../../markdown-core/src/base"
import "../../markdown-core/src/text"
import adw "gtk:adwaita"
import "gtk:glib"
import gobj "gtk:glib/gobject"
import "gtk:gtk"
import "gtk:pango"

BODY_SIZE :: 15
COLUMN_WIDTH :: 820
PAGE_PADDING :: 40

CODE_LIGHT := [13]u32{0x9b2393, 0xc41a16, 0x5d6c79, 0x4a5560, 0x1c00cf, 0x3900a0, 0x6c36a9, 0x0b4f79, 0x0f68a0, 0x326d74, 0x643820, 0x815f03, 0x0e0eff}
CODE_DARK := [13]u32{0xfc5fa3, 0xfc6a5d, 0x6c7986, 0x92a1b1, 0xd0bf69, 0xd0a8ff, 0xa167e6, 0x5dd8ff, 0x41a1c0, 0x67b7a4, 0xfd8f3f, 0xbf8555, 0x5482ff}
ALERT_LIGHT := [7]u32{0x0969da, 0x1a7f37, 0x8250df, 0x9a6700, 0xd1242f, 0x1b7c83, 0xbc4c00}
ALERT_DARK := [7]u32{0x4493f8, 0x3fb950, 0xab7df8, 0xd29922, 0xf85149, 0x39c5cf, 0xdb6d28}
CHART_CODE := [7]int{0, 9, 11, 1, 5, 10, 2}
CRITICAL_CODE :: 1

Hue :: enum {
	Page,
	Link,
	Accent,
}

Hues :: [Hue]^gtk.Widget

@(private = "file")
hue_type: gobj.Type

@(private = "file")
hue_parent: ^gtk.WidgetClass

HUE_CLASSES := [Hue]cstring {
	.Page   = "md-page-color",
	.Link   = "md-link-color",
	.Accent = "md-accent-color",
}

hues_init :: proc(page: ^Page) {
	if hue_type == 0 {
		hue_type = gobj.type_register_static_simple(
			gtk.widget_get_type(), "MdHue", size_of(gtk.WidgetClass), hue_class, size_of(gtk.Widget), nil, .FINAL,
		)
	}
	for &hue, kind in page.hues {
		hue = cast(^gtk.Widget)gobj.object_new(hue_type, nil)
		gtk.widget_set_can_target(hue, false)
		gtk.widget_add_css_class(hue, HUE_CLASSES[kind])
		gtk.widget_set_parent(hue, page)
	}
}

hues_end :: proc(page: ^Page) {
	for &hue in page.hues {
		gtk.widget_unparent(hue)
		hue = nil
	}
}

hues_place :: proc(page: ^Page) {
	for hue in page.hues {
		gtk.widget_measure(hue, .HORIZONTAL, -1, nil, nil, nil, nil)
		gtk.widget_allocate(hue, 0, 0, -1, nil)
	}
}

@(private = "file")
hue_class :: proc "c" (class: ^gobj.TypeClass, _: glib.pointer) {
	hue_parent = cast(^gtk.WidgetClass)gobj.type_class_peek_parent(class)
	(cast(^gtk.WidgetClass)class).css_changed = hue_changed
}

@(private = "file")
hue_changed :: proc "c" (hue: ^gtk.Widget, change: ^gtk.CssStyleChange) {
	hue_parent.css_changed(hue, change)
	if page := gtk.widget_get_parent(hue); page != nil {
		style_changed(nil, nil, cast(^Page)page)
	}
}

style_give :: proc(core: rawptr, page: ^Page) {
	manager := adw.style_manager_get_default()
	dark := bool(adw.style_manager_get_dark(manager))
	ink, paper, link, edge: gtk.RGBA
	gtk.widget_get_color(page, &ink)
	gtk.widget_get_color(page.hues[.Page], &paper)
	gtk.widget_get_color(page.hues[.Link], &link)
	gtk.widget_get_color(page.hues[.Accent], &edge)

	theme, zoom := theme_now(), zoom_now()
	size := BODY_SIZE * zoom
	style := base.Style {
		body_size    = size,
		line_height  = 1.6,
		column_width = COLUMN_WIDTH * zoom,
		page_padding = PAGE_PADDING * zoom,
		zoom         = zoom,
		dark         = dark,
	}
	defer free_all(context.temp_allocator)
	body := theme.serif ? "serif" : font_family(adw.style_manager_get_document_font_name(manager), "sans-serif")
	code := font_family(adw.style_manager_get_monospace_font_name(manager), "monospace")
	style.body_font = text.font_styled(body, f32(size), theme.bold ? 600 : 400, false)
	style.bold_font = text.font_styled(body, f32(size), 700, false)
	style.heading_font = text.font_styled(body, f32(size), 600, false)
	style.code_font = text.font_styled(code, f32(size), 400, false)

	style.text = color(ink)
	style.secondary = color(ink, 0.55)
	style.link = color(link)
	style.rule = color(ink, 0.15)
	style.quote_bar = color(ink, 0.15)
	style.selection = color(edge, 0.3)
	style.selection_edge = color(edge)
	style.token = color(edge, 0.25)
	style.token_hover = color(edge, 0.4)
	style.code_background = tint(paper, ink, dark ? 0.06 : 0.03)
	style.code_border = tint(paper, ink, dark ? 0.11 : 0.075)
	style.code_block = tint(paper, ink, dark ? 0.05 : 0.045)
	if theme.look != .DEFAULT {
		style.code_background = hex(theme.code)
		style.code_block = hex(theme.code)
	}
	style.find = hex(dark ? 0x6b5a12 : 0xffd84d)
	style.find_active = hex(dark ? 0xb07500 : 0xffbf00)
	style.highlight = hex(0xffd84d)
	style.highlight.a = dark ? 77 : 140
	for &role, i in style.code {
		role = hex(theme.roles[i].? or_else (dark ? CODE_DARK[i] : CODE_LIGHT[i]))
	}
	for &kind, i in style.alert {
		kind = hex(dark ? ALERT_DARK[i] : ALERT_LIGHT[i])
	}
	style.chart[0] = style.link
	for role, i in CHART_CODE {
		style.chart[i + 1] = style.code[role]
	}
	style.critical = style.code[CRITICAL_CODE]

	mdcore.mdcore_set_style(core, &style)
	text.font_release(style.body_font)
	text.font_release(style.bold_font)
	text.font_release(style.heading_font)
	text.font_release(style.code_font)
}

@(private = "file")
font_family :: proc(name: cstring, other: string) -> string {
	font := pango.font_description_from_string(name)
	defer pango.font_description_free(font)
	family := pango.font_description_get_family(font)
	if family == nil {
		return other
	}
	result := string(family)
	for r, i in result {
		if r == ',' {
			result = result[:i]
			break
		}
	}
	return strings.clone(result, context.temp_allocator)
}

@(private = "file")
color :: proc(c: gtk.RGBA, alpha: f32 = 1) -> base.Color {
	byte :: proc(value: f32) -> u8 {return u8(math.round(clamp(value, 0, 1) * 255))}
	return {byte(c.red), byte(c.green), byte(c.blue), byte(c.alpha * alpha)}
}

@(private = "file")
tint :: proc(paper, ink: gtk.RGBA, amount: f32) -> base.Color {
	part := amount * ink.alpha
	alpha := part + paper.alpha * (1 - part)
	share := alpha > 0 ? part / alpha : 0
	return color({
		red   = math.lerp(paper.red, ink.red, share),
		green = math.lerp(paper.green, ink.green, share),
		blue  = math.lerp(paper.blue, ink.blue, share),
		alpha = alpha,
	})
}

@(private = "file")
hex :: proc(value: u32) -> base.Color {
	return {u8(value >> 16), u8(value >> 8), u8(value), 255}
}
