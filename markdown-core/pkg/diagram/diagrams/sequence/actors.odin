// Port of src/diagrams/sequence/actors.ts.
package diagram_sequence

import "core:strings"
import shared "../../shared"

@(private = "file")
PAD_X :: 16
@(private = "file")
PAD_Y :: 10
@(private = "file")
GLYPH :: 34
@(private = "file")
GLYPH_GAP :: 4
@(private = "file")
STACK :: 5
@(private = "file")
CAP :: 6
@(private = "file")
SHAPE :: ` fill="var(--_s)" stroke="var(--_b)"`
@(private = "file")
LINE :: ` fill="none" stroke="var(--_b)"`

@(private = "file")
KINDS := [?]string{"participant", "actor", "boundary", "control", "entity", "database", "collections", "queue"}
@(private = "file")
FIGURES := [?]string{"actor", "boundary", "control", "entity", "database"}

Actor_Size :: struct {
	w: f64,
	h: f64,
}

actor_kind :: proc(type: string) -> string {
	for k in KINDS {
		if k == type {
			return k
		}
	}
	return "participant"
}

// A figure stands above its label. The other kinds hold the label inside.
is_figure :: proc(kind: string) -> bool {
	for k in FIGURES {
		if k == kind {
			return true
		}
	}
	return false
}

actor_size :: proc(kind: string, label: shared.Label, min_w: f64, min_h: f64, padding_x: f64 = PAD_X) -> Actor_Size {
	if is_figure(kind) {
		return {max(40, label.width + 8), GLYPH + (label.height > 0 ? GLYPH_GAP + label.height : 0)}
	}
	extra: f64 = kind == "collections" ? STACK : kind == "queue" ? 2 * CAP : 0
	return {
		max(min_w, label.width + 2 * padding_x) + extra,
		max(min_h, label.height + 2 * PAD_Y) + (kind == "collections" ? STACK : 0),
	}
}

@(private = "file")
figure :: proc(kind: string, cx: f64, top: f64) -> string {
	num :: shared.num
	x := num(cx)
	y :: proc(top: f64, dy: f64) -> string {
		return shared.num(top + dy)
	}
	switch kind {
	case "actor":
		return strings.concatenate(
			{
				`<circle cx="`, x, `" cy="`, y(top, 7), `" r="6"`, SHAPE, `/>`,
				`<path d="M`, x, ",", y(top, 13), "V", y(top, 24), "M", num(cx - 10), ",", y(top, 17), "H", num(cx + 10),
				"M", num(cx - 8), ",", y(top, 34), "L", x, ",", y(top, 24), "L", num(cx + 8), ",", y(top, 34), `"`, LINE, `/>`,
			},
		)
	case "boundary":
		return strings.concatenate(
			{
				`<path d="M`, num(cx - 19), ",", y(top, 6), "V", y(top, 28), "M", num(cx - 19), ",", y(top, 17), "H", num(cx - 8), `"`, LINE, `/>`,
				`<circle cx="`, num(cx + 3), `" cy="`, y(top, 17), `" r="11"`, SHAPE, `/>`,
			},
		)
	case "control":
		return strings.concatenate(
			{
				`<circle cx="`, x, `" cy="`, y(top, 21), `" r="11"`, SHAPE, `/>`,
				`<path d="M`, num(cx + 5), ",", y(top, 5), "L", num(cx - 1), ",", y(top, 10), "L", num(cx + 5), ",", y(top, 15), `"`, LINE, `/>`,
			},
		)
	case "entity":
		return strings.concatenate(
			{
				`<circle cx="`, x, `" cy="`, y(top, 15), `" r="11"`, SHAPE, `/>`,
				`<path d="M`, num(cx - 11), ",", y(top, 30), "H", num(cx + 11), `"`, LINE, `/>`,
			},
		)
	case:
		l := num(cx - 14)
		r := num(cx + 14)
		return strings.concatenate(
			{
				`<path d="M`, l, ",", y(top, 7), "V", y(top, 27), "A14,5 0 0 0 ", r, ",", y(top, 27), "V", y(top, 7), "A14,5 0 0 0 ", l, ",", y(top, 7), `Z"`, SHAPE, `/>`,
				`<path d="M`, l, ",", y(top, 7), "A14,5 0 0 0 ", r, ",", y(top, 7), `"`, LINE, `/>`,
			},
		)
	}
}

// Draws a participant whose bounding box has its top center at (cx, top).
draw_actor :: proc(
	kind: string,
	cx: f64,
	top: f64,
	size: Actor_Size,
	label: shared.Label,
	icons: Maybe(shared.Icon_Resolver),
	// The fill attribute for a figure's label, which sits on whatever is behind the figure.
	ink := "",
) -> string {
	num :: shared.num
	w, h := size.w, size.h
	text :: ` class="diagram-label"`
	if is_figure(kind) {
		return strings.concatenate(
			{figure(kind, cx, top), shared.label_svg(label, cx, top + GLYPH + GLYPH_GAP + label.height / 2, strings.concatenate({text, ink}), icons)},
		)
	}
	left := cx - w / 2
	if kind == "collections" {
		bw := w - STACK
		bh := h - STACK
		back := strings.concatenate(
			{`<rect x="`, num(left + STACK), `" y="`, num(top), `" width="`, num(bw), `" height="`, num(bh), `"`, SHAPE, shared.ROUNDED, "/>"},
		)
		front := strings.concatenate(
			{`<rect x="`, num(left), `" y="`, num(top + STACK), `" width="`, num(bw), `" height="`, num(bh), `"`, SHAPE, shared.ROUNDED, "/>"},
		)
		return strings.concatenate({back, front, shared.label_svg(label, left + bw / 2, top + STACK + bh / 2, text, icons)})
	}
	if kind == "queue" {
		l := num(left + CAP)
		r := num(left + w - CAP)
		b := num(top + h)
		ry := num(h / 2)
		t := num(top)
		return strings.concatenate(
			{
				`<path d="M`, l, ",", t, "H", r, "A", shared.js_number(CAP), ",", ry, " 0 0 1 ", r, ",", b, "H", l, "A", shared.js_number(CAP), ",", ry, " 0 0 1 ", l, ",", t, `Z"`, SHAPE, "/>",
				`<path d="M`, r, ",", t, "A", shared.js_number(CAP), ",", ry, " 0 0 0 ", r, ",", b, `"`, LINE, "/>",
				shared.label_svg(label, cx - CAP / 2, top + h / 2, text, icons),
			},
		)
	}
	return strings.concatenate(
		{
			`<rect x="`, num(left), `" y="`, num(top), `" width="`, num(w), `" height="`, num(h), `"`, SHAPE, shared.ROUNDED, "/>",
			shared.label_svg(label, cx, top + h / 2, text, icons),
		},
	)
}
